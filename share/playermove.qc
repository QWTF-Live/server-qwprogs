// Player movement in QuakeC: the engine's pmove.c, run by the server for each
// command (SV_RunClientCommand, ssqc/playermove.qc) and by the client's replay
// (csqc/pmove.qc) for a player predicting movement.  One body in both progs,
// so the integrator cannot disagree with itself: what the two sides can still
// differ on is what they trace against, which is each side's own problem.
//
// Ported from fteqw common/pmove.c and pmovetst.c, function for function and
// in the same order of operations, since a float added in another order can
// land a value on the other side of a comparison.  Left out, none of it in
// use here: portals, ladders (skin -16 brushes), wallwalk and 6dof movement,
// capsules, and the contents of brush entities (func_water) -- pointcontents
// reads the world alone.  Coordinates are floats on the wire (sv_bigcoords 1
// is required by server.cfg), so PM_NudgePosition's 1/8 rounding is the
// identity and is not carried.
//
// PM_PlayerTrace is tracebox with the player as the passed entity, which
// skips what the player owns as the physent list did (and its owner, which a
// player has none of), and the contents mask the engine gives a
// SOLID_SLIDEBOX: solid, playerclip, body.  It is set on the entity for the
// move and put back after, since a body that is SOLID_NOT -- a corpse, a
// death ghost, the client's stand-in for another player -- would otherwise
// trace as a projectile does: through playerclip and into corpses.  A trace
// that starts solid is given fraction 0, as PM_PlayerTrace does ("needed to
// avoid *2 friction").

enum {
    PMQC_NORMAL,
    PMQC_OLD_SPECTATOR,
    PMQC_SPECTATOR,
    PMQC_DEAD,
    PMQC_FLY,
    PMQC_NONE,
    PMQC_FREEZE,
};

const float PMQC_JUMPSPEED = 270;      // movevars_jumpspeed
const float PMQC_MAXAIRSPEED = 30;     // movevars_maxairspeed
const float PMQC_STEP_NORMAL = 0.7;    // MIN_STEP_NORMAL, roughly 45 degrees
const float PMQC_STOP_EPSILON = 0.1;
const float PMQC_MAX_PLANES = 5;       // MAX_CLIP_PLANES
const float PMQC_VIEWHEIGHT = 22;      // DEFAULT_VIEWHEIGHT
const float PMQC_TOUCH_MAX = 16;

const float PMQC_BLOCKED_FLOOR = 1;
const float PMQC_BLOCKED_STEP = 2;
const float PMQC_BLOCKED_OTHER = 4;

const int PMQC_SOLIDMASK = CONTENTBIT_SOLID | CONTENTBIT_PLAYERCLIP | CONTENTBIT_BODY;

// movevars_t: what SV_SetMoveVars reads from the sv_* cvars and SV_RunCmd from
// the pm_* ones.  Each side fills it once a frame (PMQC_ServerVars,
// PMQC_ClientVars); maxspeed and entgravity are per player and set per move.
struct PMQC_Vars {
    float gravity, stopspeed, maxspeed, spectatormaxspeed;
    float accelerate, wateraccelerate;   // the move accelerates by `accelerate` in the air too
    float friction, waterfriction, flyfriction, entgravity;
    float bunnyspeedcap, watersinkspeed, ktjump, edgefriction;
    float walljump, slidefix, airstep, pground, stepdown, slidyslopes;
    float autobunny, bunnyfriction;
    float stepheight;
    float qwedgebox;    // MOVEFLAG_QWEDGEBOX: edge friction probes with the box
};
PMQC_Vars pmqc_vars;

// playermove_t.
struct PMQC_State {
    entity ent;                 // traced for: skipped by its own traces
    vector origin, velocity, angles, gravitydir;
    vector mins, maxs;
    float jump_held, jump_msec, waterjumptime, pm_type;
    float onground;
    entity groundent;
    float waterlevel, watertype;    // watertype in CONTENT_* terms
    // the command
    float fmove, smove, upmove, buttons, msec;
    float jump_released;    // a half ended with the jump held under auto-bunny
    // results
    float numtouch;
    entity touched[PMQC_TOUCH_MAX];
};
PMQC_State pmqc;

static float pmqc_frametime;
static vector pmqc_forward, pmqc_right;
static vector pmqc_groundnormal;    // groundplane.normal

// ---- traces --------------------------------------------------------------

static void PMQC_Trace(vector start, vector end) {
    tracebox(start, pmqc.mins, pmqc.maxs, end, MOVE_NORMAL, pmqc.ent);
    if (trace_startsolid)
        trace_fraction = 0;
}

// PM_TraceLine: the player trace with no box.
static void PMQC_TraceLine(vector start, vector end) {
    tracebox(start, '0 0 0', '0 0 0', end, MOVE_NORMAL, pmqc.ent);
    if (trace_startsolid)
        trace_fraction = 0;
}

// PM_TestPlayerPosition: is the box free here?
static float PMQC_TestPosition(vector pos) {
    tracebox(pos, pmqc.mins, pmqc.maxs, pos, MOVE_NORMAL, pmqc.ent);
    return !trace_startsolid && !trace_allsolid;
}

static float PMQC_IsFluid(float contents) {
    // FTECONTENTS_FLUID: water, slime, lava and sky.
    return contents == CONTENT_WATER || contents == CONTENT_SLIME ||
           contents == CONTENT_LAVA || contents == CONTENT_SKY;
}

// PM_AddTouchedEnt, discarding a repeat of the last.
static void PMQC_AddTouched(entity e) {
    if (!e || pmqc.numtouch == PMQC_TOUCH_MAX)
        return;
    if (pmqc.numtouch && pmqc.touched[pmqc.numtouch - 1] == e)
        return;
    pmqc.touched[pmqc.numtouch] = e;
    pmqc.numtouch++;
}

static vector PMQC_Cross(vector a, vector b) {
    return [a[1] * b[2] - a[2] * b[1],
            a[2] * b[0] - a[0] * b[2],
            a[0] * b[1] - a[1] * b[0]];
}

// VectorNormalize: the engine's, which returns the length and leaves a zero
// vector alone.  normalize() is the same arithmetic.
static float PMQC_Normalize(__inout vector v) {
    float len = sqrt(v * v);
    if (len) {
        float ilen = 1 / len;
        v = v * ilen;
    }
    return len;
}

// ---- PM_ClipVelocity -----------------------------------------------------

static vector PMQC_ClipVelocity(vector in, vector normal, float overbounce) {
    float backoff = (in * normal) * overbounce;
    vector out = '0 0 0';
    for (float i = 0; i < 3; i++) {
        float change = normal[i] * backoff;
        out[i] = in[i] - change;
        if (out[i] > -PMQC_STOP_EPSILON && out[i] < PMQC_STOP_EPSILON)
            out[i] = 0;
    }
    return out;
}

// ---- PM_SlideMove --------------------------------------------------------

static float PMQC_SlideMove() {
    vector planes[PMQC_MAX_PLANES];
    float numplanes = 0, blocked = 0;
    vector original_velocity = pmqc.velocity, primal_velocity = pmqc.velocity;
    float time_left = pmqc_frametime;
    float i, j;

    for (float bumpcount = 0; bumpcount < 4; bumpcount++) {
        vector end = '0 0 0';
        for (i = 0; i < 3; i++)
            end[i] = pmqc.origin[i] + time_left * pmqc.velocity[i];

        PMQC_Trace(pmqc.origin, end);

        if (trace_startsolid || trace_allsolid) {
            // entity is trapped in another solid
            pmqc.velocity = '0 0 0';
            return 3;
        }

        if (trace_fraction > 0) {
            // actually covered some distance
            pmqc.origin = trace_endpos;
            numplanes = 0;
        }

        if (trace_fraction == 1)
            break;      // moved the entire distance

        // save entity for contact
        PMQC_AddTouched(trace_ent);

        vector normal = trace_plane_normal;
        if (normal[2] >= PMQC_STEP_NORMAL)
            blocked |= PMQC_BLOCKED_FLOOR;
        else if (!normal[2])
            blocked |= PMQC_BLOCKED_STEP;
        else
            blocked |= PMQC_BLOCKED_OTHER;

        time_left -= time_left * trace_fraction;

        // clipped to another plane
        if (numplanes >= PMQC_MAX_PLANES) {
            // this shouldn't really happen
            pmqc.velocity = '0 0 0';
            break;
        }

        planes[numplanes] = normal;
        numplanes++;

        // modify original_velocity so it parallels all of the clip planes
        for (i = 0; i < numplanes; i++) {
            if (pmqc_vars.walljump == 2) {
                // just bounce off: pinball
                pmqc.velocity = PMQC_ClipVelocity(original_velocity, planes[i], 2);
                return blocked;
            }
            // regular run at a wall and jump off
            if (pmqc_vars.walljump && planes[i][2] != 1 &&
                vlen(pmqc.velocity) > 200 && (pmqc.buttons & 2) &&
                !pmqc.jump_held && !pmqc.waterjumptime) {
                pmqc.velocity = PMQC_ClipVelocity(original_velocity, planes[i], 2);
                if (pmqc.velocity[2] < PMQC_JUMPSPEED)
                    pmqc.velocity[2] = PMQC_JUMPSPEED;
                pmqc.jump_msec = pmqc.msec;
                pmqc.jump_held = TRUE;
                pmqc.waterjumptime = 0;
                return blocked;
            }
            pmqc.velocity = PMQC_ClipVelocity(original_velocity, planes[i], 1);
            for (j = 0; j < numplanes; j++)
                if (j != i) {
                    if (pmqc.velocity * planes[j] < 0)
                        break;      // not ok
                }
            if (j == numplanes)
                break;
        }

        if (i != numplanes) {
            // go along this plane
        } else {
            // go along the crease
            if (numplanes != 2) {
                pmqc.velocity = '0 0 0';
                break;
            }
            vector dir = PMQC_Cross(planes[0], planes[1]);
            float d = dir * pmqc.velocity;
            pmqc.velocity = dir * d;
        }

        // if velocity is against the original velocity, stop dead
        // to avoid tiny occilations in sloping corners
        if (pmqc.velocity * primal_velocity <= 0) {
            pmqc.velocity = '0 0 0';
            break;
        }
    }

    if (pmqc.waterjumptime)
        pmqc.velocity = primal_velocity;
    return blocked;
}

// ---- PM_StepSlideMove ----------------------------------------------------
//
// Each intersection will try to step over the obstruction instead of
// sliding along it.

static float PMQC_StepSlideMove(float in_air) {
    vector original = pmqc.origin, originalvel = pmqc.velocity;
    vector dest;
    float stepsize;

    // try sliding forward both on ground and up 16 pixels
    // take the move that goes farthest
    float blocked = PMQC_SlideMove();

    if (!blocked) {
        if (!in_air && pmqc_vars.stepdown) {
            // if we were onground, try stepping down after the move to try to
            // stay on said ground.
            dest = pmqc.origin + pmqc.gravitydir * pmqc_vars.stepheight;
            PMQC_Trace(pmqc.origin, dest);
            if (trace_fraction != 1 && -(pmqc.gravitydir * trace_plane_normal) > PMQC_STEP_NORMAL) {
                if (!trace_startsolid && !trace_allsolid)
                    pmqc.origin = trace_endpos;
            }
        }
        return blocked;     // moved the entire distance
    }

    if (in_air) {
        // don't let us step up unless it's indeed a step we bumped in
        // (that is, there's solid ground below)
        if (!(blocked & PMQC_BLOCKED_STEP))
            return blocked;

        vector org = (-(pmqc.gravitydir * originalvel) < 0) ? pmqc.origin : original;
        dest = org + pmqc.gravitydir * pmqc_vars.stepheight;
        PMQC_Trace(org, dest);
        if (trace_fraction == 1 || -(pmqc.gravitydir * trace_plane_normal) < PMQC_STEP_NORMAL)
            return blocked;

        // adjust stepsize, otherwise it would be possible to walk up a
        // a step higher than STEPSIZE
        stepsize = pmqc_vars.stepheight - (org[2] - trace_endpos[2]);
    } else
        stepsize = pmqc_vars.stepheight;

    vector down = pmqc.origin, downvel = pmqc.velocity;

    pmqc.origin = original;
    pmqc.velocity = originalvel;

    // move up a stair height
    dest = pmqc.origin - pmqc.gravitydir * stepsize;
    PMQC_Trace(pmqc.origin, dest);
    if (!trace_startsolid && !trace_allsolid)
        pmqc.origin = trace_endpos;

    if (in_air && -(pmqc.gravitydir * original) < 0)
        pmqc.velocity -= pmqc.gravitydir * (pmqc.velocity * pmqc.gravitydir);   // z=0

    PMQC_SlideMove();

    // press down the stepheight
    dest = pmqc.origin + pmqc.gravitydir * stepsize;
    PMQC_Trace(pmqc.origin, dest);
    float usedown = FALSE;
    if (trace_fraction != 1 && -(pmqc.gravitydir * trace_plane_normal) < PMQC_STEP_NORMAL)
        usedown = TRUE;
    else {
        if (!trace_startsolid && !trace_allsolid)
            pmqc.origin = trace_endpos;

        if (-(pmqc.gravitydir * pmqc.origin) < -(pmqc.gravitydir * original))
            usedown = TRUE;
    }

    if (!usedown) {
        vector up = pmqc.origin;

        // decide which one went farther (in the forwards direction regardless
        // of step values)
        dest = down - original;
        dest -= pmqc.gravitydir * (dest * pmqc.gravitydir);    // z=0
        float downdist = dest * dest;
        dest = up - original;
        dest -= pmqc.gravitydir * (dest * pmqc.gravitydir);    // z=0
        float updist = dest * dest;

        if (downdist >= updist)
            usedown = TRUE;
    }

    if (usedown) {
        pmqc.origin = down;
        pmqc.velocity = downvel;
        return blocked;
    }

    // copy z value from slide move
    pmqc.velocity += pmqc.gravitydir *
        ((downvel * pmqc.gravitydir) - (pmqc.velocity * pmqc.gravitydir));   // z=downvel

    if (!pmqc.onground && pmqc.waterlevel < 2 && (blocked & PMQC_BLOCKED_STEP)) {
        // in pm_airstep mode, walking up a 16 unit high step
        // will kill 16% of horizontal velocity
        float scale = 1 - 0.01 * (pmqc.origin[2] - original[2]);
        pmqc.velocity[0] *= scale;
        pmqc.velocity[1] *= scale;
    }

    return blocked;
}

// ---- PM_Friction ---------------------------------------------------------
//
// Handles both ground friction and water friction.

static void PMQC_Friction() {
    if (pmqc.waterjumptime)
        return;

    float speed = vlen(pmqc.velocity);
    if (speed < 1) {
        pmqc.velocity[0] = 0;
        pmqc.velocity[1] = 0;
        if (pmqc.pm_type == PMQC_FLY)
            pmqc.velocity[2] = 0;
        return;
    }

    float drop;
    if (pmqc.waterlevel >= 2) {
        // apply water friction, even if in fly mode
        drop = speed * pmqc_vars.waterfriction * pmqc.waterlevel * pmqc_frametime;
    } else if (pmqc.pm_type == PMQC_FLY) {
        // apply flymode friction
        drop = speed * pmqc_vars.flyfriction * pmqc_frametime;
    } else if (pmqc.onground) {
        // apply ground friction
        float friction = pmqc_vars.friction;
        if (pmqc_vars.edgefriction != 1.0) {
            // if the leading edge is over a dropoff, increase friction
            vector start, stop;
            start[0] = stop[0] = pmqc.origin[0] + pmqc.velocity[0] / speed * 16;
            start[1] = stop[1] = pmqc.origin[1] + pmqc.velocity[1] / speed * 16;
            // id quirk: this is a tracebox, NOT a traceline, yet still starts
            // BELOW the player.
            start[2] = pmqc.origin[2] + pmqc.mins[2];
            stop[2] = start[2] - 34;
            if (pmqc_vars.qwedgebox)
                PMQC_Trace(start, stop);    // vanilla qw: the box, which makes it almost unnoticeable
            else
                PMQC_TraceLine(start, stop);
            if (trace_fraction == 1 && !trace_startsolid)
                friction *= pmqc_vars.edgefriction;
        }
        float control = speed < pmqc_vars.stopspeed ? pmqc_vars.stopspeed : speed;
        drop = control * friction * pmqc_frametime;
    } else
        return;     // in air, no friction

    // scale the velocity
    float newspeed = speed - drop;
    if (newspeed < 0)
        newspeed = 0;

    pmqc.velocity = pmqc.velocity * (newspeed / speed);
}

// ---- PM_Accelerate / PM_AirAccelerate ------------------------------------

static void PMQC_Accelerate(vector wishdir, float wishspeed, float accel) {
    if (pmqc.pm_type == PMQC_DEAD)
        return;
    if (pmqc.waterjumptime)
        return;

    float currentspeed = pmqc.velocity * wishdir;
    float addspeed = wishspeed - currentspeed;
    if (addspeed <= 0)
        return;
    float accelspeed = accel * pmqc_frametime * wishspeed;
    if (accelspeed > addspeed)
        accelspeed = addspeed;

    for (float i = 0; i < 3; i++)
        pmqc.velocity[i] += accelspeed * wishdir[i];
}

static void PMQC_AirAccelerate(vector wishdir, float wishspeed, float accel) {
    float wishspd = wishspeed;
    float originalspeed = 0;

    if (pmqc.pm_type == PMQC_DEAD)
        return;
    if (pmqc.waterjumptime)
        return;

    if (pmqc_vars.bunnyspeedcap > 0)
        originalspeed = sqrt(pmqc.velocity[0] * pmqc.velocity[0] +
                             pmqc.velocity[1] * pmqc.velocity[1]);

    if (wishspd > PMQC_MAXAIRSPEED)
        wishspd = PMQC_MAXAIRSPEED;
    float currentspeed = pmqc.velocity * wishdir;
    float addspeed = wishspd - currentspeed;
    if (addspeed <= 0)
        return;
    float accelspeed = accel * wishspeed * pmqc_frametime;
    if (accelspeed > addspeed)
        accelspeed = addspeed;

    for (float i = 0; i < 3; i++)
        pmqc.velocity[i] += accelspeed * wishdir[i];

    if (pmqc_vars.bunnyspeedcap > 0) {
        float newspeed = sqrt(pmqc.velocity[0] * pmqc.velocity[0] +
                              pmqc.velocity[1] * pmqc.velocity[1]);
        if (newspeed > originalspeed) {
            float speedcap = pmqc_vars.maxspeed * pmqc_vars.bunnyspeedcap;
            if (newspeed > speedcap) {
                if (originalspeed < speedcap)
                    originalspeed = speedcap;
                pmqc.velocity[0] *= originalspeed / newspeed;
                pmqc.velocity[1] *= originalspeed / newspeed;
            }
        }
    }
}

// ---- PM_WaterMove --------------------------------------------------------

static void PMQC_WaterMove() {
    vector wishvel = '0 0 0';
    for (float i = 0; i < 3; i++)
        wishvel[i] = pmqc_forward[i] * pmqc.fmove + pmqc_right[i] * pmqc.smove;

    if (pmqc.pm_type != PMQC_FLY && !pmqc.fmove && !pmqc.smove && !pmqc.upmove)
        wishvel += pmqc.gravitydir * pmqc_vars.watersinkspeed;
    else
        wishvel -= pmqc.gravitydir * pmqc.upmove;

    vector wishdir = wishvel;
    float wishspeed = PMQC_Normalize(wishdir);

    if (wishspeed > pmqc_vars.maxspeed) {
        wishvel = wishvel * (pmqc_vars.maxspeed / wishspeed);
        wishspeed = pmqc_vars.maxspeed;
    }
    wishspeed *= 0.7;

    // water acceleration
    PMQC_Accelerate(wishdir, wishspeed, pmqc_vars.wateraccelerate);

    PMQC_StepSlideMove(FALSE);
}

// ---- PM_FlyMove ----------------------------------------------------------

static void PMQC_FlyMove() {
    vector wishvel = '0 0 0';
    for (float i = 0; i < 3; i++)
        wishvel[i] = pmqc_forward[i] * pmqc.fmove + pmqc_right[i] * pmqc.smove;
    wishvel -= pmqc.gravitydir * pmqc.upmove;

    vector wishdir = wishvel;
    float wishspeed = PMQC_Normalize(wishdir);

    if (wishspeed > pmqc_vars.maxspeed) {
        wishvel = wishvel * (pmqc_vars.maxspeed / wishspeed);
        wishspeed = pmqc_vars.maxspeed;
    }

    PMQC_Accelerate(wishdir, wishspeed, pmqc_vars.accelerate);

    PMQC_StepSlideMove(FALSE);
}

// ---- PM_AirMove ----------------------------------------------------------

static void PMQC_AirMove() {
    vector forward = pmqc_forward, right = pmqc_right;

    if (pmqc.gravitydir[2] == -1 && (pmqc.angles[0] == 90 || pmqc.angles[0] == -90)) {
        // HACK: attempt to avoid a stupid numerical precision issue.
        // You know its a hack because I'm comparing exact angles.
        vector tmp = [pmqc.angles[0] * 0.99, pmqc.angles[1], pmqc.angles[2]];
        makevectors(tmp);
        forward = v_forward;
        right = v_right;
    }

    float fmove = pmqc.fmove, smove = pmqc.smove;
    forward -= pmqc.gravitydir * (forward * pmqc.gravitydir);   // z=0
    right -= pmqc.gravitydir * (right * pmqc.gravitydir);       // z=0
    PMQC_Normalize(forward);
    PMQC_Normalize(right);

    vector wishdir = '0 0 0';
    for (float i = 0; i < 3; i++)
        wishdir[i] = forward[i] * fmove + right[i] * smove;
    wishdir -= pmqc.gravitydir * (wishdir * pmqc.gravitydir);  // z=0

    float wishspeed = PMQC_Normalize(wishdir);

    // clamp to server defined max speed
    if (wishspeed > pmqc_vars.maxspeed)
        wishspeed = pmqc_vars.maxspeed;

    if (pmqc.onground) {
        if (pmqc_vars.slidefix) {
            if (pmqc.velocity * pmqc.gravitydir < 0)
                pmqc.velocity -= pmqc.gravitydir * (pmqc.velocity * pmqc.gravitydir);   // z=0
            PMQC_Accelerate(wishdir, wishspeed, pmqc_vars.accelerate);
            // add gravity
            pmqc.velocity += pmqc.gravitydir *
                (pmqc_vars.entgravity * pmqc_vars.gravity * pmqc_frametime);
        } else {
            pmqc.velocity -= pmqc.gravitydir * (pmqc.velocity * pmqc.gravitydir);   // z=0
            PMQC_Accelerate(wishdir, wishspeed, pmqc_vars.accelerate);
        }

        // clear the z out, so we can test if we're moving horizontally
        // relative to gravity
        wishdir = pmqc.velocity - pmqc.gravitydir * (pmqc.velocity * pmqc.gravitydir);
        if (!(wishdir * wishdir) && !pmqc_vars.slidyslopes) {
            // clear z if we're not moving
            pmqc.velocity = '0 0 0';
            return;
        } else if (!pmqc_vars.slidefix && !pmqc_vars.slidyslopes)
            pmqc.velocity -= pmqc.gravitydir * (pmqc.velocity * pmqc.gravitydir);   // z=0

        PMQC_StepSlideMove(FALSE);
    } else {
        float blocked;

        // not on ground, so little effect on velocity
        PMQC_AirAccelerate(wishdir, wishspeed, pmqc_vars.accelerate);

        // add gravity
        pmqc.velocity += pmqc.gravitydir *
            (pmqc_vars.entgravity * pmqc_vars.gravity * pmqc_frametime);

        if (pmqc.velocity * pmqc.velocity > 1000 * 1000) {
            // when in a windtunnel, step up from where we are rather than the
            // actual ground in order to more closely match nq.
            blocked = PMQC_StepSlideMove(FALSE);
        } else if (pmqc_vars.airstep)
            blocked = PMQC_StepSlideMove(TRUE);
        else
            blocked = PMQC_SlideMove();

        if (pmqc_vars.pground && (blocked & PMQC_BLOCKED_FLOOR))
            pmqc.onground = TRUE;
    }
}

// ---- PM_CategorizePosition -----------------------------------------------

static void PMQC_CategorizePosition() {
    vector point;

    if (pmqc.gravitydir == '0 0 0')
        pmqc.gravitydir = '0 0 -1';

    // if the player hull point one unit down is solid, the player
    // is on ground

    // see if standing on something solid
    point = pmqc.origin + pmqc.gravitydir;
    float had_trace = FALSE;
    if (-(pmqc.gravitydir * pmqc.velocity) > 180) {
        pmqc.onground = FALSE;
    } else if (!pmqc_vars.pground || pmqc.onground) {
        PMQC_Trace(pmqc.origin, point);
        had_trace = TRUE;
        if (!trace_startsolid && trace_fraction < 1 &&
            -(pmqc.gravitydir * trace_plane_normal) < PMQC_STEP_NORMAL) {
            // if the trace hit a slope, slide down the slope to see if we can
            // find ground below. this should fix the 'base-of-slope-is-slide' bug.
            vector bounce = PMQC_ClipVelocity(pmqc.gravitydir, trace_plane_normal, 2);
            point = trace_endpos + bounce * (1 - trace_fraction);
            PMQC_Trace(trace_endpos, point);
        }

        if (!trace_startsolid &&
            (trace_fraction == 1 || -(pmqc.gravitydir * trace_plane_normal) < PMQC_STEP_NORMAL))
            pmqc.onground = FALSE;
        else {
            pmqc.onground = !trace_startsolid;
            pmqc.groundent = trace_ent;
            pmqc_groundnormal = trace_plane_normal;
            pmqc.waterjumptime = 0;
        }

        // standing on an entity other than the world
        if (trace_ent != world)
            PMQC_AddTouched(trace_ent);
    }

    // get waterlevel
    pmqc.waterlevel = 0;
    pmqc.watertype = CONTENT_EMPTY;

    point = pmqc.origin;
    point[2] = pmqc.origin[2] + pmqc.mins[2] + 1;
    float cont = pointcontents(point);

    if (PMQC_IsFluid(cont)) {
        pmqc.watertype = cont;
        pmqc.waterlevel = 1;
        point[2] = pmqc.origin[2] + (pmqc.mins[2] + pmqc.maxs[2]) * 0.5;
        cont = pointcontents(point);
        if (PMQC_IsFluid(cont)) {
            pmqc.waterlevel = 2;
            point[2] = pmqc.origin[2] + pmqc.mins[2] + 24 + PMQC_VIEWHEIGHT;
            cont = pointcontents(point);
            if (PMQC_IsFluid(cont))
                pmqc.waterlevel = 3;
        }
    }

    if (!pmqc_vars.pground && pmqc.onground && pmqc.pm_type != PMQC_FLY && pmqc.waterlevel < 2) {
        // snap to ground so that we can't jump higher than we're supposed to
        // (the trace globals still hold the ground trace: nothing above
        // traced since)
        if (had_trace && !trace_startsolid && !trace_allsolid)
            pmqc.origin = trace_endpos;
    }
}

// ---- PM_CheckJump --------------------------------------------------------

static void PMQC_CheckJump() {
    if (pmqc.pm_type == PMQC_FLY)
        return;

    if (pmqc.pm_type == PMQC_DEAD) {
        pmqc.jump_held = TRUE;      // don't jump on respawn
        return;
    }

    if (!(pmqc.buttons & BUTTON_JUMP)) {
        pmqc.jump_held = FALSE;
        return;
    }

    if (pmqc.waterjumptime)
        return;

    if (pmqc.waterlevel >= 2) {
        // swimming, not jumping
        float speed;
        pmqc.onground = FALSE;

        if (pmqc.watertype == CONTENT_WATER)
            speed = 100;
        else if (pmqc.watertype == CONTENT_SLIME)
            speed = 80;
        else
            speed = 50;

        pmqc.velocity += pmqc.gravitydir * (-speed - (pmqc.velocity * pmqc.gravitydir));
        return;
    }

    if (!pmqc.onground)
        return;     // in air, so no effect

    if (pmqc.jump_held && !pmqc.jump_msec)
        return;     // don't pogo stick

    // check for jump bug
    // groundplane normal was set in the call to PM_CategorizePosition
    if (!pmqc_vars.pground && -(pmqc.gravitydir * pmqc.velocity) < 0 &&
        pmqc.velocity * pmqc_groundnormal < -0.1) {
        // pmove.velocity is pointing into the ground, clip it
        pmqc.velocity = PMQC_ClipVelocity(pmqc.velocity, pmqc_groundnormal, 1);
    }

    pmqc.onground = FALSE;
    pmqc.velocity -= pmqc.gravitydir * PMQC_JUMPSPEED;

    if (pmqc_vars.ktjump > 0) {
        float ktjump = pmqc_vars.ktjump;
        if (ktjump > 1)
            ktjump = 1;
        if (pmqc.velocity[2] < PMQC_JUMPSPEED)
            pmqc.velocity[2] = pmqc.velocity[2] * (1 - ktjump) + PMQC_JUMPSPEED * ktjump;
    }

    pmqc.jump_held = TRUE;      // don't jump again until released
    pmqc.jump_msec = pmqc.msec;
}

// ---- PM_CheckWaterJump ---------------------------------------------------

static void PMQC_CheckWaterJump() {
    if (pmqc.waterjumptime > 0)
        return;
    if (pmqc.pm_type == PMQC_DEAD)
        return;

    // don't hop out if we just jumped in
    if (pmqc.velocity[2] < -180)
        return;

    // see if near an edge
    vector flatforward = [pmqc_forward[0], pmqc_forward[1], 0];
    PMQC_Normalize(flatforward);

    // NQ does a traceline, which gives more permissive results. This is
    // required for various maps that have awkward water jumps.
    vector spot = pmqc.origin;
    spot[2] += 8 + 24 + pmqc.mins[2];   // hexen2 fix. calculated from the normal bottom of bbox
    vector spot2 = spot + flatforward * 24;
    PMQC_TraceLine(spot, spot2);
    if (trace_fraction == 1) {
        // (possibly) give up if open at waist.  NQ bug workaround: try again
        // 2qu up.
        spot[2] += 2;
        spot2[2] += 2;
        PMQC_TraceLine(spot, spot2);
        if (trace_fraction == 1)    // give up if open at waist
            return;
    }
    spot[2] += 24;
    spot2[2] += 24;
    PMQC_TraceLine(spot, spot2);
    if (trace_fraction < 1)     // give up if blocked at eye
        return;

    // jump out of water
    pmqc.velocity = flatforward * 50;
    pmqc.velocity[2] = 310;
    pmqc.waterjumptime = 2;     // safety net
    pmqc.jump_held = TRUE;      // don't jump again until released
}

// ---- PM_NudgePosition ----------------------------------------------------
//
// If pmove.origin is in a solid position, try nudging slightly on all axis
// to allow for the cut precision of the net coordinates.  Float coordinates
// on the wire, so the position itself is the first try.

static const float pmqc_sign[3] = {0, -0.125, 0.125};
static void PMQC_NudgePosition() {
    vector base = pmqc.origin, nudged = pmqc.origin;
    float x, y, z;

    // this is potentially 27 tests, and required for qw compat...
    for (z = 0; z < 3; z++) {
        for (x = 0; x < 3; x++) {
            for (y = 0; y < 3; y++) {
                pmqc.origin[0] = nudged[0] + pmqc_sign[x];
                pmqc.origin[1] = nudged[1] + pmqc_sign[y];
                pmqc.origin[2] = nudged[2] + pmqc_sign[z];
                if (PMQC_TestPosition(pmqc.origin))
                    return;
            }
        }
    }

    // still not managed it... be more agressive axially.
    for (z = 0; z < 3; z++) {
        pmqc.origin = base;
        pmqc.origin[z] = nudged[z] + (2 / 8.0);
        if (PMQC_TestPosition(pmqc.origin))
            return;

        pmqc.origin = base;
        pmqc.origin[z] = nudged[z] - (2 / 8.0);
        if (PMQC_TestPosition(pmqc.origin))
            return;
    }

    // be more aggresssive at moving up, to match NQ
    for (z = 1; z < pmqc_vars.stepheight; z++) {
        for (x = 0; x < 3; x++) {
            for (y = 0; y < 3; y++) {
                pmqc.origin[0] = nudged[0] + pmqc_sign[x];
                pmqc.origin[1] = nudged[1] + pmqc_sign[y];
                pmqc.origin[2] = nudged[2] + z;
                if (PMQC_TestPosition(pmqc.origin))
                    return;
            }
        }
    }

    pmqc.origin = base;
}

// ---- PM_SpectatorMove ----------------------------------------------------

static void PMQC_SpectatorMove() {
    // friction
    float speed = vlen(pmqc.velocity);
    if (speed < 1) {
        pmqc.velocity = '0 0 0';
    } else {
        float drop = 0;
        float friction = pmqc_vars.friction * 1.5;   // extra friction
        float control = speed < pmqc_vars.stopspeed ? pmqc_vars.stopspeed : speed;
        drop += control * friction * pmqc_frametime;

        // scale the velocity
        float newspeed = speed - drop;
        if (newspeed < 0)
            newspeed = 0;
        newspeed /= speed;

        pmqc.velocity = pmqc.velocity * newspeed;
    }

    // accelerate
    float fmove = pmqc.fmove, smove = pmqc.smove;
    vector forward = pmqc_forward, right = pmqc_right;
    PMQC_Normalize(forward);
    PMQC_Normalize(right);

    vector wishvel = '0 0 0';
    for (float i = 0; i < 3; i++)
        wishvel[i] = forward[i] * fmove + right[i] * smove;
    wishvel[2] += pmqc.upmove;

    vector wishdir = wishvel;
    float wishspeed = PMQC_Normalize(wishdir);

    // clamp to server defined max speed
    if (wishspeed > pmqc_vars.spectatormaxspeed) {
        wishvel = wishvel * (pmqc_vars.spectatormaxspeed / wishspeed);
        wishspeed = pmqc_vars.spectatormaxspeed;
    }

    float currentspeed = pmqc.velocity * wishdir;
    float addspeed = wishspeed - currentspeed;

    // Buggy QW spectator mode, kept for compatibility
    if (pmqc.pm_type == PMQC_OLD_SPECTATOR) {
        if (addspeed <= 0)
            return;
    }

    if (addspeed > 0) {
        float accelspeed = pmqc_vars.accelerate * pmqc_frametime * wishspeed;
        if (accelspeed > addspeed)
            accelspeed = addspeed;

        for (float i = 0; i < 3; i++)
            pmqc.velocity[i] += accelspeed * wishdir[i];
    }

    // move
    pmqc.origin += pmqc.velocity * pmqc_frametime;
}

// ---- PM_PlayerMove -------------------------------------------------------
//
// One command of at most 50 ms: origin, angles and velocity modified in place.

static void PMQC_PlayerMove() {
    // The engine's product is in double: msec / 1000 is the float it rounds
    // to for every length, msec * 0.001 in float is a unit off for 141 of
    // 1..255 (5, 10, 29 and 30 among them).
    pmqc_frametime = pmqc.msec / 1000;

    if (pmqc.pm_type == PMQC_NONE || pmqc.pm_type == PMQC_FREEZE) {
        PMQC_CategorizePosition();
        return;
    }

    makevectors(pmqc.angles);
    pmqc_forward = v_forward;
    pmqc_right = v_right;

    if (pmqc.pm_type == PMQC_SPECTATOR || pmqc.pm_type == PMQC_OLD_SPECTATOR) {
        PMQC_SpectatorMove();
        pmqc.onground = FALSE;
        return;
    }

    PMQC_NudgePosition();

    // set onground, watertype, and waterlevel
    PMQC_CategorizePosition();

    if (pmqc_vars.autobunny && !pmqc.onground)
        pmqc.jump_held = FALSE;

    if (pmqc.waterlevel == 2 && pmqc.pm_type != PMQC_FLY)
        PMQC_CheckWaterJump();

    if (-(pmqc.gravitydir * pmqc.velocity) < 0 || pmqc.pm_type == PMQC_DEAD)
        pmqc.waterjumptime = 0;

    if (pmqc.waterjumptime) {
        pmqc.waterjumptime -= pmqc_frametime;
        if (pmqc.waterjumptime < 0)
            pmqc.waterjumptime = 0;
    }

    if (pmqc.jump_msec) {
        pmqc.jump_msec += pmqc.msec;
        if (pmqc.jump_msec > 50)
            pmqc.jump_msec = 0;
    }

    if (!pmqc_vars.bunnyfriction)
        PMQC_CheckJump();   // qw-style bunny
    PMQC_Friction();

    if (pmqc.waterlevel >= 2)
        PMQC_WaterMove();
    else if (pmqc.pm_type == PMQC_FLY)
        PMQC_FlyMove();
    else
        PMQC_AirMove();

    if (pmqc_vars.bunnyfriction)
        PMQC_CheckJump();   // nq-style bunny. note tick rate differences too.

    // set onground, watertype, and waterlevel for final spot
    PMQC_CategorizePosition();

    // this is to make sure landing sound is not played twice
    // and falling damage is calculated correctly
    if (!pmqc_vars.pground && pmqc.onground && -(pmqc.gravitydir * pmqc.velocity) < -300 &&
        pmqc.velocity * pmqc_groundnormal < -0.1) {
        pmqc.velocity = PMQC_ClipVelocity(pmqc.velocity, pmqc_groundnormal, 1);
    }
}

#ifdef SSQC
float pmqc_maxvelocity;   // sv_maxvelocity, read once a frame (PMQC_ServerVars)
#endif

// WPhys_CheckVelocity bounds velocity before PreThink, once per command --
// radially; its axial bound belongs to sv_nqplayerphysics, which disables
// the command path this runs under.  Restoring a death ghost happens after
// that check on the real body.
void PMQC_LimitVelocity(entity ent, float maxvelocity) {
    float speed = vlen(ent.velocity);
    if (speed > maxvelocity) {
        // Native VectorScale re-evaluates Length after each component
        // write. Keep its result when the source and destination alias.
        ent.velocity.x *= maxvelocity / speed;
        ent.velocity.y *= maxvelocity / vlen(ent.velocity);
        ent.velocity.z *= maxvelocity / vlen(ent.velocity);
    }
}

// ---- the entity boundary -------------------------------------------------

// SV_PMTypeForClient.  `dead` is health <= 0: the server reads it off the
// entity, the client off its own state (no health on a replay body).  The
// engine names a dead player PM_DEAD only for a connected client, which a
// player always is.
float PMQC_TypeFor(entity e, float dead) {
    switch (e.movetype) {
        case MOVETYPE_NOCLIP:
            return PMQC_SPECTATOR;
        case MOVETYPE_FLY:
            return PMQC_FLY;
        case MOVETYPE_NONE:
            return PMQC_NONE;
        default:
            return dead ? PMQC_DEAD : PMQC_NORMAL;
    }
}

static int pmqc_held_mask;
static float pmqc_held_dim;

// Load the move state from the entity, as SV_RunCmd and the builtin do.  The
// waterjump timer is the caller's: on the server it is the entity's
// teleport_time, which QW reads as a duration (a teleporter's time + 0.7 is
// a very long one, cleared by the first fall or landing -- a quirk the
// client's effective copy of it carries too).
void PMQC_Begin(entity e, float pm_type, float waterjumptime) {
    pmqc.ent = e;
    pmqc.pm_type = pm_type;
    pmqc.origin = e.origin;
    pmqc.velocity = e.velocity;
    pmqc.mins = e.mins;
    pmqc.maxs = e.maxs;
    pmqc.gravitydir = e.gravitydir;
    if (pmqc.gravitydir == '0 0 0')
        pmqc.gravitydir = '0 0 -1';
    pmqc.onground = (e.flags & FL_ONGROUND) != 0;
    pmqc.groundent = world;
    pmqc.jump_held = (e.pmove_flags & PMF_JUMP_HELD) != 0;
    pmqc.jump_msec = 0;
    pmqc.waterjumptime = waterjumptime;
    pmqc.waterlevel = 0;
    pmqc.watertype = 0;
    pmqc.numtouch = 0;
    pmqc.jump_released = FALSE;
    pmqc_held_mask = e.hitcontentsmaski;
    e.hitcontentsmaski = PMQC_SOLIDMASK;
    // What blocks a player's movement is dimension_move when the mod set one
    // (the fork's AddLinksToPmove), dimension_hit otherwise; tracebox reads
    // dimension_hit, so the move borrows it.  Spawn pass-through is the
    // case: traces hit everything, movement passes the phased.
    pmqc_held_dim = e.dimension_hit;
    if (e.dimension_move)
        e.dimension_hit = e.dimension_move;
}

// A command: SV_RunCmd halves one longer than 50 ms, the odd millisecond to
// the second half, each half its own move with jump_msec starting over.
// Angles as the command carries them (the engine's short-quantised ones on
// the server; the client quantises its own the same way, PMQC_CmdAngles).
static void PMQC_RunHalf(float msec) {
    if (msec > 50) {
        float first = floor(msec / 2);
        PMQC_RunHalf(first);
        PMQC_RunHalf(msec - first);
        return;
    }
    pmqc.msec = msec;
    pmqc.jump_msec = 0;
    pmqc.numtouch = 0;   // PM_PlayerMove starts each half's list afresh
    PMQC_PlayerMove();
    // SV_RunCmd, after each half's move: with auto-bunny the QC is told the
    // button was released, so the next jump sounds and counts.  Per half, as
    // the engine's clear of jump_held in the air can follow in the second.
    if (pmqc.jump_held && pmqc_vars.autobunny)
        pmqc.jump_released = TRUE;
}

void PMQC_RunCommand(float msec, vector angles, vector move, float buttons) {
    // The move clobbers v_forward: hand them back as they were.
    vector f = v_forward, r = v_right, u = v_up;
    pmqc.angles = angles;
    pmqc.fmove = bound(-32767, move[0], 32767);
    pmqc.smove = bound(-32767, move[1], 32767);
    pmqc.upmove = bound(-32767, move[2], 32767);
    pmqc.buttons = buttons;
    PMQC_RunHalf(msec);
    v_forward = f;
    v_right = r;
    v_up = u;
}

// A shadow run: give the trace mask and dimension back and write nothing.
void PMQC_Abandon(entity e) {
    e.hitcontentsmaski = pmqc_held_mask;
    e.dimension_hit = pmqc_held_dim;
}

// Write the move back, as the builtin does: origin, velocity, the ground,
// the fluid, the held jump.  The waterjump timer and the touch list are left
// in pmqc for the caller, whose fields and whose side effects they are.
void PMQC_Finish(entity e) {
    e.hitcontentsmaski = pmqc_held_mask;
    e.dimension_hit = pmqc_held_dim;
    e.origin = pmqc.origin;
    e.velocity = pmqc.velocity;
    e.waterlevel = pmqc.waterlevel;
    e.watertype = pmqc.watertype;
    if (pmqc.onground) {
        e.flags |= FL_ONGROUND;
        e.groundentity = pmqc.groundent;
    } else
        e.flags &= ~FL_ONGROUND;
    e.pmove_flags = pmqc.jump_held ? PMF_JUMP_HELD : 0;
    if (pmqc.jump_released)
        e.flags |= FL_JUMPRELEASED;
}

#ifdef CSQC
// ANGLE2SHORT then SHORT2ANGLE: what the command carries on the wire, and so
// what the server moves by.  The int conversion truncates, as the engine's
// cast does, and the server reads the short signed: a yaw of 270 arrives as
// -90, whose cos/sin differ from 270's in the last bits (measured: 1.7e-6 u/s
// in x on a command walking at -90; a fuzzed walk had a quarter of its
// commands off, and none once folded).
vector PMQC_CmdAngles(vector a) {
    vector q = '0 0 0';
    for (float i = 0; i < 3; i++) {
        int s = (int)(a[i] * (65536 / 360)) & 65535i;
        if (s >= 32768i)
            s -= 65536i;
        q[i] = s * (360 / 65536);
    }
    return q;
}
#endif
