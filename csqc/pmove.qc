DEFCVAR_FLOAT(fo_jumpvolume, 1);

// Quake's V_CalcRefdef step-smoothing constants.
#define STEP_RAMP    80   // units/sec the view catches up
#define STEP_MAX_LAG 12   // units the view may trail the true z

// `seq` is the start of the first frame after which all input_*s are handled.
// Running to `seq` will result in being on frame `seq + 1` in the resultant
// state.  In the case that `seq == commandclientframe` this could only be
// partially true since the input_*s (in particular, timelength) are not
// constant for this frame.
const static float PM_NUDGES = 8;

static struct PMS_Data {
    vector org, vel, gravitydir, mins, maxs;
    float flags, pmove_flags;
    float maxvelocity;
    float seq, server_seq;
    float interp_t, clock_skew;
    // Concussion advances with this movement lineage, including cached and
    // error replays. The weapon predictor's scratch state is restored later.
    ConcState conc_state;
    int conc_prng;
    float conc_tfstate, conc_cap_time;
    float waterjump_time;
    float waterlevel, watertype;
    float feign_tfstate, feign_movetype;
    // Race (share/race.qc): this lineage's phase, run clock, arming deadline,
    // its own copy of the command chain the deadline is on, and the last
    // command whose boundary it has decided.
    float race_phase, race_ms, race_armed_at, race_clock, race_seq;
    // Per nudge slot, the command its push landed on in the lineage that
    // produced this state -- so a replay resumed from it does not land the
    // push again.  Part of the state rather than a global: a replay that
    // resumes the cache (or the error pass's prior state) is a continuation
    // whose starting velocity already carries the push, while a fresh replay
    // from the snapshot is not and must land it.  A backward clock correction
    // is what makes the window reopen; with the clock folded into one command
    // the next command's window can contain a due the lineage already fired
    // on, and the server consumes its queued push once.
    float nudge_fired[PM_NUDGES];
    // The pusher the state stands on (PM_Ride*): its anchor from the
    // acknowledged command, and whether this lineage is still riding it.  Per
    // state for the same reason: the error pass replays the prior state, and
    // that prior prediction was carried from its own anchor.
    float ride_ent, riding;
    vector ride_o, ride_vel;
    float ride_wait, ride_rem, ride_t, ride_hz;
    // What this lineage's own touches did to each door (doorpred.qc).
    float dp_t[DP_MAX], dp_close[DP_MAX], dp_ready[DP_MAX];
} pm_s, pm_so, pm_c;

static struct {
    entity ent;
    float last_vel_z;
    PMS_Data* active_pmsd;

    float seq, server_seq;
    float interp_t, clock_skew;
    ConcState conc_state;
    int conc_prng;
    float conc_tfstate, conc_cap_time;
    float waterjump_time;
    float waterlevel, watertype;
    float feign_tfstate;
    float race_phase, race_ms, race_armed_at, race_clock, race_seq;
    float maxvelocity;
    float last_nudge;
    float nudge_fired[PM_NUDGES];   // the running copy of the state's
    float ride_ent, riding;         // and of its ride
    vector ride_o, ride_vel;
    float ride_wait, ride_rem, ride_t, ride_hz;

    vector error;
    float errortime;
    float errorspan;   // how long this particular error is being glided over

    float step, steptime, step_oldz, step_prevz;

    vector vieworg;
} pm;

// Where we were at the end of each command, kept so a projectile simulated on
// its own clock can be collided against where we actually were rather than
// where we have since got to.  The replay walks every command anyway, and a
// command of our travel is five to ten units against a bbox thirty-two wide.
//
// Power of two, indexed by sequence: a replay rewrites the same entries with
// the same values, so there is nothing to invalidate.
// The chain clock at the end of the last command we have predicted.  What a
// projectile of somebody else's should be advanced to: our own copy of the
// world has reached exactly here and no further.
float PM_CmdClock() { return pm.interp_t; }

vector PM_Org() { return PM_Enabled() ? pm.ent.origin : pmove_org; }
vector PM_Vel() { return PM_Enabled() ? pm.ent.velocity : pmove_vel; }
float PM_onground() { return PM_Enabled() ? pm.ent.flags & FL_ONGROUND : pmove_onground; }
inline entity PM_Ent() { return pm.ent; }

float CSQC_JumpSounds_Active() {
    if (PM_Enabled())
            return TRUE;  // PM sounds are accurate.
    return CVARF(fo_csjumpsounds);
}

// Sets *type to whatever is at the feet of `point`.
static float PM_GetWaterLevel(vector point, float* type) {
    float waterlevel = 0;
    float offsets[] = { pm.ent.mins.z + 1, (pm.ent.mins.z + pm.ent.maxs.z) / 2,
                        pm.ent.mins.z + 24 + DEFAULT_VIEWHEIGHT };
    for (int i = 0; i < 3; i++) {
        float cont = pointcontents(point + offsets[i] * '0 0 1');
        if (i == 0)
            *type = cont;
        if (cont == CONTENT_WATER || cont == CONTENT_SLIME || cont == CONTENT_LAVA)
            waterlevel++;
        else
            break;
    }
    return waterlevel;
}

static void PM_Sounds(float is_jumping, float is_jumpframe,
                      float is_landing,
                      float last_vel_z) {
    float fluidtype;
    static float last_waterlevel;  // Hacky ...
    float waterlevel = PM_GetWaterLevel(PM_Org(), &fluidtype);

    if (is_landing && last_vel_z < -300) {  // Hard or water land.
        if (fluidtype == CONTENT_WATER)
            Predicted_Sound("player/h2ojump.wav", CHAN_BODY, 1);
        else if (last_vel_z < -650)  // Will take damage.
            Predicted_Sound("player/land2.wav", CHAN_BODY, 1);
        else
            Predicted_Sound("player/land.wav", CHAN_BODY, 1);
    }

    // TODO: Model health above and not play jump when landing into death.
    if (is_jumping) {
        static float swimsound_next;
        if (waterlevel >= 2) {
           if (time > swimsound_next) {
               swimsound_next = time + 1;
               float rand = shared_prng(PRNG_MOVE);
               Predicted_Sound(rand < 0.5 ? "misc/water1.wav" : "misc/water2.wav",
                               CHAN_BODY, 1);
           }
        } else if (is_jumpframe) {
            // The default pmove implementation and server behave slightly
            // differently here in two important ways here:
            // 1) Jump calculations run _prior_ to movement rather than post,
            //    meaning you can test for jumping and onground directly.  We
            //    get around this by just using prior frame's onground.
            // 2) Something (probably airstep) masks on-grounds that get
            //    skipped, which otherwise results in false jumps moving up
            //    stairs when combined with (1).  We can test for this by
            //    watching to see whether we actually got a sufficiently large
            //    velocity increase.
            Predicted_Sound("player/plyrjmp8.wav", CHAN_AUTO, CVARF(fo_jumpvolume));
        }
    }

    if (waterlevel > 0 && last_waterlevel == 0) {  // Water entry.
        string sound = "";
        switch(fluidtype) {
            case CONTENT_LAVA: sound = "player/inlava.wav"; break;
            case CONTENT_WATER: sound = "player/inh2o.wav"; break;
            case CONTENT_SLIME: sound = "player/slimbrn2.wav"; break;
        }
        Predicted_Sound(sound, CHAN_BODY, 1);
    } else if (waterlevel == 0 && last_waterlevel > 0) {  // Water exit.
        Predicted_Sound("misc/outwater.wav", CHAN_BODY, 1);
    }

    last_waterlevel = waterlevel;
}

// Some versions of FTE do not correctly update pmove_vel (although other state,
// e.g. PM_Org() is).  Until we're directly tied to pmove, we snoop on recent
// values when we think this is happening.
float recent_pmove_vel_z;

void PM_PredictJump_Engine() {
    if (!CSQC_JumpSounds_Active() || getstatf(STAT_PAUSED))
        return;

    if (PM_Enabled())  // Handled by PredictJump_Pmove
        return;

    static float last_onground, last_vel_z;

    float jumping = input_buttons & BUTTON_JUMP;
    float onground = pmove_onground;
    float landing = (onground && !last_onground);
    float vel_z = pmove_vel_z ?: recent_pmove_vel_z;

    if (!game_state.is_alive) {
        last_onground = 1;
        last_vel_z = 0;
        return;
    }

    float is_jump = last_onground && !onground && vel_z > last_vel_z + 200;

    PM_Sounds(jumping, is_jump, landing, last_vel_z);

    last_vel_z = vel_z;
    last_onground = onground;
};

////////////////////////////////////////////////////////////////////////////////
// Pmove
////////////////////////////////////////////////////////////////////////////////

enum {
    SERVER,
    PMOVE,
    ERROR_POS,
    ERROR_VEL,
    ERROR_VIEW,
    NUM_DBG_GRAPH_TYPES,
};

DEFCVAR_FLOAT(fo_smartjump, 1);

DEFCVAR_FLOAT(fopm_noerror, 0);
DEFCVAR_FLOAT(fopm_nocache, 0);
DEFCVAR_FLOAT(fopm_nostep, 0);
DEFCVAR_FLOAT(fopm_errortime, 0);
// The client half of the trace switch.  Declared with the other pm cvars in
// pmdebug.qc, which compiles first and needs it too.
float RJ_On() { return CVARF(fopm_debug); }

// The three the player actually has a reason to touch.  -1 on all of them means
// "not chosen", and everything is on unless somebody turns it off -- so the
// default is the same whether or not the cvar exists in their config.
//
// pmove defers to fo_pmove while that name is still in circulation; setting
// pmove at all wins.  The two knock switches are independent because the cases
// are: your own explosions move you the instant you fire, somebody else's move
// you when their blast reaches you, and only the first is worth losing if the
// prediction is wrong.
//
// pm_knock_other is off by default for now.  Your own explosion is yours to
// predict -- you fired it and you know when; somebody else's arrives on their
// clock and the prediction is only as good as the copy of their projectile we
// were sent.  On by default is a decision to make once it has run switched on
// for a while, not before.
DEFCVAR_FLOAT(pmove, -1);
DEFCVAR_FLOAT(pm_knock_self, -1);
DEFCVAR_FLOAT(pm_knock_other, -1);

static float TriState(float v, float dflt) { return v < 0 ? dflt : (v ? 1 : 0); }

float PM_WantPmove()  { return TriState(CVARF(pmove), CVARF(fo_pmove) ? 1 : 0); }

// pmove 2: score a rocket that hits us through the radius falloff, the way it
// was scored before KNOCK_DIRECT, for players timing against the old arc.
//
// Only the scoring.  The crossing still runs, so the blast keeps the position
// and the instant we fixed -- what changes is 92 through the falloff instead of
// a flat 102, about ten per cent short of what the server applies, corrected
// upward mid-flight.
//
// Not the whole of the old behaviour: that also had the source wrong, because
// our copy of the rocket flew past us to whatever was behind and the blast was
// measured from there, which is where the thirty per cent came from.  knock_org
// repairs the source from the server now and nothing here undoes that.  So this
// is the old formula at the right place, not the old push.
float PM_LegacySelfHit() { return CVARF(pmove) == 2; }
float PM_KnockSelf()  { return TriState(CVARF(pm_knock_self), 1); }
float PM_KnockOther() { return TriState(CVARF(pm_knock_other), 0); }

float TeamNoSlot(float slot);   // csqc/tfx.qc

// Whose explosion this is, and whether they asked to be moved by it.
//
// The null check matters: somebody else's projectile carries no owner at all
// on our side, and before prediction is up player_ent is null too, which would
// make every one of them ours.
float PM_KnockAllowed(entity ent) {
    float mine = (int)(pengine.player_ent && ent.owner == pengine.player_ent);
    return mine ? PM_KnockSelf() : PM_KnockOther();
}

DEFCVAR_FLOAT(fopmd_graph_x, -10);
DEFCVAR_FLOAT(fopmd_graph_y, 100);
DEFCVAR_FLOAT(fopmd_graph_w, 200);
DEFCVAR_FLOAT(fopmd_graph_h, 100);

DEFCVAR_FLOAT(v_viewheight, 0);

enumflags {
    PMDG_ON,              //  1 for laziness..
    PMDG_NO_ALIGN_INTERP, //  2
    PMDG_ERROR_VEL,       //  4
    PMDG_ERROR_POS,       //  8
    PMDG_ERROR_VIEW,      // 16
};
DEFCVAR_FLOAT(fopmd_graph, 0);

// ---- jump pad prediction (experiment) ----
//
// Push volumes are static and their effect is a constant, so the prediction
// can run them itself instead of being launched a round trip late.  The server
// sends the ones it can describe when we join (SendPushVolumes), each with the
// team and class it pushes, 0 for any; one gated on goal or item state is left
// to arrive as state, as all of them used to.
DEFCVAR_FLOAT(fopm_pushpred, 1);

static const float PUSHPRED_MAX = 32;
struct PM_Push { vector mins, maxs, vel; float team, pclass; };
static PM_Push pm_push[PUSHPRED_MAX];
static float pm_npush;

void PM_SetPushVolumes(float n) {
    pm_npush = n > PUSHPRED_MAX ? PUSHPRED_MAX : n;
    printf("pmd: %i push volumes for prediction\n", (int)pm_npush);
    float verbose = CVARF(fopm_debug) > 1;
    float gates = serverkeyfloat(TFL_VER_INFOKEY, 0) >= TFL_VER_PADGATES;
    for (float i = 0; i < n; i++) {
        vector mins, maxs, vel;
        float team = 0, pclass = 0;
        mins_x = readcoord(); mins_y = readcoord(); mins_z = readcoord();
        maxs_x = readcoord(); maxs_y = readcoord(); maxs_z = readcoord();
        vel_x  = readcoord(); vel_y  = readcoord(); vel_z  = readcoord();
        if (gates) {
            team = readbyte();
            pclass = readbyte();
        }
        if (i >= PUSHPRED_MAX)
            continue;
        pm_push[i].mins = mins;
        pm_push[i].maxs = maxs;
        pm_push[i].vel = vel;
        pm_push[i].team = team;
        pm_push[i].pclass = pclass;
        if (verbose)
            printf("pmd:   pad %v .. %v vel=%v team=%g class=%g\n",
                   mins, maxs, vel, team, pclass);
    }
}

// The server touches triggers where each half of the move ends (touchtriggers
// in PMQC_Touch), by overlap, edges included; its move's traces pass through
// them.  So the test is where the half ended, not a sweep along it: a pad's
// corner grazed on the way does not launch (DoorPred_Touch is the same rule).
// And only the living: trigger_push_touch wants health, and what has none --
// a classless player in noclip, a frozen corpse -- is not solid and touches
// no trigger at all.
static void PM_PushVolumes(entity ent) {
    if (!CVARF(fopm_pushpred) || !pm_npush || !game_state.is_alive)
        return;
    // The volume arrives as the absolute bounds the server keeps, which the
    // engine already grew by a unit when it linked the trigger, and the box it
    // tests against them is grown by a unit as well.  Match both.
    const vector margin = '1 1 1';
    for (float i = 0; i < pm_npush; i++) {
        // Activated()'s team and class tests, the only ones a sent pad has.
        if (pm_push[i].team && pm_push[i].team != team_no)
            continue;
        if (pm_push[i].pclass && pm_push[i].pclass != pstate_server.playerclass)
            continue;
        vector lo = pm_push[i].mins - ent.maxs - margin;
        vector hi = pm_push[i].maxs - ent.mins + margin;
        if (ent.origin.x < lo.x || ent.origin.x > hi.x ||
            ent.origin.y < lo.y || ent.origin.y > hi.y ||
            ent.origin.z < lo.z || ent.origin.z > hi.z)
            continue;
        ent.velocity = pm_push[i].vel;
        PMD_Event(PMDE_PUSH);
    }
}

// A player on a team walks, except one with no class yet, whom the server has
// in noclip (tfort.qc).  The fly and noclip movetypes are taken from the
// server's; anything else -- a freeze, a feign -- has its own handling.
static float PM_PlayerMovetype() {
    if (pstate_server.movetype == MOVETYPE_NOCLIP || pstate_server.movetype == MOVETYPE_FLY)
        return pstate_server.movetype;
    return MOVETYPE_WALK;
}

static const float NHIST = 21;
struct PM_History {
    vector org, vel;
    float seq;
};
static PM_History hist[NHIST];

void PMH_Log(float seq) {
    PM_History* pmh = &hist[seq % NHIST];
    pmh->org = PM_Org();
    pmh->vel = PM_Vel();
    pmh->seq = seq;
}

PM_History* PMH_Get(float seq) {
    PM_History* pmh = &hist[seq % NHIST];
    return pmh->seq == seq ? pmh : 0;
}

void PM_Init() {
    // The engine's default until the first movement-state block arrives.
    pstate_server.pmove.maxvelocity = 10000;
    pm.ent = spawn();
    pm.ent.solid = SOLID_NOT;
    setsize(pm.ent, '-16 -16 -24', '16 16 32');
}

static void PM_SetHull(entity ent, vector low, vector high) {
    if (ent.mins != low || ent.maxs != high)
        setsize(ent, low, high);
}

// Should be invoked immediately after RunMovement() to ensure correctness of
// `seq` versus state.  On server packets we manually set `seq` to sf + 1.
static void PM_SavePMS(PMS_Data *pmsd) {
    entity ent = pm.ent;
    pmsd->org = ent.origin;
    pmsd->vel = ent.velocity;
    pmsd->gravitydir = ent.gravitydir;
    pmsd->mins = ent.mins;
    pmsd->maxs = ent.maxs;
    pmsd->flags = ent.flags;
    pmsd->pmove_flags = ent.pmove_flags;
    pmsd->maxvelocity = pm.maxvelocity;

    pmsd->seq = pm.seq;
    pmsd->server_seq = pm.server_seq;
    pmsd->interp_t = pm.interp_t;
    pmsd->clock_skew = pm.clock_skew;
    pmsd->conc_state.next = pm.conc_state.next;
    pmsd->conc_state.mag = pm.conc_state.mag;
    pmsd->conc_state.next_push = pm.conc_state.next_push;
    pmsd->conc_state.next_flip = pm.conc_state.next_flip;
    pmsd->conc_prng = pm.conc_prng;
    pmsd->conc_tfstate = pm.conc_tfstate;
    pmsd->conc_cap_time = pm.conc_cap_time;
    pmsd->waterjump_time = pm.waterjump_time;
    pmsd->waterlevel = pm.waterlevel;
    pmsd->watertype = pm.watertype;
    pmsd->feign_tfstate = pm.feign_tfstate;
    pmsd->feign_movetype = ent.movetype;
    pmsd->race_phase = pm.race_phase;
    pmsd->race_ms = pm.race_ms;
    pmsd->race_armed_at = pm.race_armed_at;
    pmsd->race_clock = pm.race_clock;
    pmsd->race_seq = pm.race_seq;
    for (float i = 0; i < PM_NUDGES; i++)
        pmsd->nudge_fired[i] = pm.nudge_fired[i];
    pmsd->ride_ent = pm.ride_ent;
    pmsd->riding = pm.riding;
    pmsd->ride_o = pm.ride_o;
    pmsd->ride_vel = pm.ride_vel;
    pmsd->ride_wait = pm.ride_wait;
    pmsd->ride_rem = pm.ride_rem;
    pmsd->ride_t = pm.ride_t;
    pmsd->ride_hz = pm.ride_hz;
    for (float j = 0; j < DP_MAX; j++) {
        pmsd->dp_t[j] = dp_pred_t[j];
        pmsd->dp_close[j] = dp_pred_close[j];
        pmsd->dp_ready[j] = dp_pred_ready[j];
    }
}

static void PM_ActivatePMS(PMS_Data *pmsd) {
    float door_flight_changed = FALSE;
    entity ent = pm.ent;
    ent.origin = pmsd->org;
    ent.velocity = pmsd->vel;
    ent.gravitydir = pmsd->gravitydir;
    PM_SetHull(ent, pmsd->mins, pmsd->maxs);
    ent.flags = pmsd->flags;
    ent.pmove_flags = pmsd->pmove_flags;

    pm.seq = pmsd->seq;
    pm.server_seq = pmsd->server_seq;
    pm.interp_t = pmsd->interp_t;
    pm.clock_skew = pmsd->clock_skew;
    // fteqcc 2023-01-15 drops the member offset when loading a nested
    // struct through a pointer. Scalar member loads retain it correctly.
    pm.conc_state.next = pmsd->conc_state.next;
    pm.conc_state.mag = pmsd->conc_state.mag;
    pm.conc_state.next_push = pmsd->conc_state.next_push;
    pm.conc_state.next_flip = pmsd->conc_state.next_flip;
    pm.conc_prng = pmsd->conc_prng;
    pm.conc_tfstate = pmsd->conc_tfstate;
    pm.conc_cap_time = pmsd->conc_cap_time;
    pm.waterjump_time = pmsd->waterjump_time;
    pm.maxvelocity = pmsd->maxvelocity;
    pm.waterlevel = pmsd->waterlevel;
    pm.watertype = pmsd->watertype;
    pm.feign_tfstate = pmsd->feign_tfstate;
    pm.race_phase = pmsd->race_phase;
    pm.race_ms = pmsd->race_ms;
    pm.race_armed_at = pmsd->race_armed_at;
    pm.race_clock = pmsd->race_clock;
    pm.race_seq = pmsd->race_seq;
    if (pm.feign_tfstate & TFSTATE_FEIGNED)
        ent.movetype = pmsd->feign_movetype;
    else if (game_state.is_player)
        ent.movetype = PM_PlayerMovetype();
    for (float i = 0; i < PM_NUDGES; i++)
        pm.nudge_fired[i] = pmsd->nudge_fired[i];
    pm.ride_ent = pmsd->ride_ent;
    pm.riding = pmsd->riding;
    pm.ride_o = pmsd->ride_o;
    pm.ride_vel = pmsd->ride_vel;
    pm.ride_wait = pmsd->ride_wait;
    pm.ride_rem = pmsd->ride_rem;
    pm.ride_t = pmsd->ride_t;
    pm.ride_hz = pmsd->ride_hz;
    for (float j = 0; j < DP_MAX; j++) {
        if (dp_pred_t[j] != pmsd->dp_t[j] || dp_pred_close[j] != pmsd->dp_close[j])
            door_flight_changed = TRUE;
        dp_pred_t[j] = pmsd->dp_t[j];
        dp_pred_close[j] = pmsd->dp_close[j];
        dp_pred_ready[j] = pmsd->dp_ready[j];
    }
    pm.active_pmsd = pmsd;
    if (door_flight_changed)
        PM_DoorOwnFlightChanged();
};

// Riding a pusher.
//
// The server carries a player standing on a MOVETYPE_PUSH with it, in the
// physics that follows each frame's commands (WPhys_PushMove).  Our replay has
// to as well, and has one more problem: player physics collides with the
// newest snapshot's copy of the pusher, one position for every command it
// replays, while the real one moves under them command by command.  A lift
// rising past a replay a round trip long was a pusher the rider stood inside
// for the older commands and floated above for the newer, and a rider carried
// by nothing -- the view lagged the lift and snapped on every update.
//
// So the pusher stays where the snapshot has it and the rider moves instead:
// each command runs in the frame where the pusher sits there, shifted by the
// difference, and is shifted back after.  Relative to the pusher every command
// is then exact, and the rider stands on it exactly as the acknowledged state
// did, because the offset comes from the server as a float and the position
// the snapshot gives the pusher comes from the server too (PP_SendRide) --
// neither depends on a clock.  The world is out by the shift instead, which is
// along the pusher's travel: a shaft's walls do not care, and at either end
// the snapshot's copy is advanced to where the pusher stops, so the shift is
// nothing by the time anyone steps off.
//
// Between commands the rider is carried by the pusher's own motion over the
// command, which on average is what the server's per-frame carry comes to.
static struct {
    float seq;    // the command the snapshot it came with acknowledges
    float ent;
    vector at;    // where that snapshot has the pusher
} pm_ride_msg;

void PM_ParseRide() {
    pm_ride_msg.seq = readlong();
    pm_ride_msg.ent = readshort();
    vector at;
    at_x = readcoord();
    at_y = readcoord();
    at_z = readcoord();
    pm_ride_msg.at = at;
}

// Where player physics has the pusher we are riding, if we know: the newest
// snapshot's position for it, which is what every replay collides with.
// Against the state the ride came from, not pstate_server.seq: the error pass
// winds that back for its prior replay, which then lost the ride and fed a
// false error into the view on every update aboard a moving lift.
static float pm_ride_seq;
static float PM_RideFrameKnown() {
    return pm.ride_ent && pm_ride_msg.ent == pm.ride_ent &&
           pm_ride_msg.seq == pm_ride_seq;
}

// The real pusher at command-clock time t, from the acknowledged command on:
// still for the wait, if it has a move scheduled, then moving for the rest.
static vector PM_RidePos(float t) {
    return pm.ride_o + pm.ride_vel * bound(0, t - pm.ride_t - pm.ride_wait, pm.ride_rem);
}

static float cache_invalidated;

void PM_DoorHistoryChanged(int slot, float from) {
    // An unacknowledged touch has its own forecast. Its estimated world time
    // can overlap an older server hold; that history does not replace it.
    if (pm_c.dp_t[slot] && from >= pm_c.dp_t[slot])
        return;
    cache_invalidated = TRUE;
}

typedef struct {
    float seq, spawn_gen, tref;
    float onground, kind;  // 0 pending, 1 consumed, 2 retired by a sequence gap
    vector impulse, mins, maxs;
} PM_DoorPush;
static PM_DoorPush pm_door_pushes[64];

// Every companion carries the same per-viewer pending total. A consumed
// notice completes it; delayed pending snapshots cannot replace that result.
static void PM_StoreDoorPush(float seq, float gen, float tref, vector impulse,
                             float ground, vector low, vector high, float kind) {
    if (!seq)
        return;
    PM_DoorPush* p = &pm_door_pushes[(int)seq & 63];
    if (p->seq > seq || (p->seq == seq && tref < p->tref))
        return;
    if (p->seq == seq && p->spawn_gen == gen && p->kind && !kind)
        return;
    p->tref = tref;
    if (p->seq == seq && p->spawn_gen == gen && p->impulse == impulse &&
        p->onground == ground && p->mins == low && p->maxs == high &&
        (p->kind == 2) == (kind == 2)) {
        p->kind = kind;
        return;
    }
    cache_invalidated = TRUE;
    p->seq = seq;
    p->spawn_gen = gen;
    p->impulse = impulse;
    p->onground = ground;
    p->mins = low;
    p->maxs = high;
    p->kind = kind;
}

void PM_DoorPushSnapshot(entity d) {
    PM_StoreDoorPush(d.dn_push_seq, d.dn_push_gen, d.dn_tref, d.dn_push,
                     d.dn_push_onground, d.dn_push_mins, d.dn_push_maxs, 0);
}

void PM_DoorPushConsumed(float seq, float assigned, float gen, float tref,
                         vector impulse, float ground, vector low, vector high) {
    if (assigned != seq)
        PM_StoreDoorPush(assigned, gen, tref, '0 0 0', 0,
                         VEC_HULL_MIN, VEC_HULL_MAX, 2);
    PM_StoreDoorPush(seq, gen, tref, impulse, ground, low, high, 1);
}

static void PM_ApplyDoorPush(entity ent, float seq) {
    PM_DoorPush* p = &pm_door_pushes[(int)seq & 63];
    // The push already happened to this body. Removing its door cannot
    // retire it before the replay's movement seed covers that command.
    if (seq == p->seq && p->kind != 2 &&
        p->spawn_gen == getstatf(STAT_SPAWN_GEN)) {
        ent.velocity += p->impulse;
        PM_SetHull(ent, p->mins, p->maxs);
        // Pusher rollback can clear the floor flag after the preceding move.
        // The next PreThink must see that state before deciding to jump.
        ent.flags &= ~FL_ONGROUND;
        if (p->onground)
            ent.flags |= FL_ONGROUND;
    }
}
// Frame and time of the previous server update, for judging nudge expiry in
// the error pass's prior replay as it stood when that prediction was shown.
static int pm_prev_update_seq;
static float pm_prev_update_time;
static PMS_Data* SimPMSD() {
    return (cache_invalidated || CVARF(fopm_nocache)) ? &pm_s : &pm_c;
}

void PM_InputFrame();

enum {
    NT_EMPTY,
    NT_DASH,
    NT_BLAST,   // what went off is in the nudge's KnockBlast
    NT_IMPULSE, // an authoritative change between movement commands
};

enum {
    NA_NONE,
    NA_SEQ,
    NA_SEQTIME,
    NA_ITIME,
    NA_ITIME_EXPLICIT_EXPIRE,
};

static string NAT_tos(int nat) {
    switch (nat) {
        case NA_SEQ: return "SEQ";
        case NA_SEQTIME: return "SEQTIME";
        case NA_ITIME: return "ITIME";
        case NA_ITIME_EXPLICIT_EXPIRE: return "ITIME_EXPLICIT";
    }
    return sprintf("[NAT:%i]", nat);
}

struct PM_Nudge {
    float type;

    entity src;
    float src_no;

    float nat, seq, itime;
    // A provisional unstamped rocket's delay after its firing command.
    // Absolute world estimates can move across commands when a snapshot arrives.
    float fire_delay, fire_ratio, initial_radius, initial_world_time;
    vector initial_origin;
    float expire_frame, expire_time, expire_spawnseq;

    vector dash_vel;    // NT_DASH: the velocity it assigns
    vector impulse;
    float impulse_moment;
    KnockBlast blast;   // NT_BLAST: what went off, as the server holds it too
    // created_seq of the projectile this came from.  The two copies are meant
    // to agree: a predicted one takes it from the fire sequence, a networked
    // one from servercommandframe when its first update is parsed, and that
    // update normally rides the snapshot acknowledging the fire command.  It
    // only holds while that is true, so an update that arrives a frame late --
    // out of PVS, a lost packet -- leaves the predicted nudge unmatched and
    // the push lands twice.
    float src_cseq;
    float src_fseq;    // fire_seq of that projectile: the handle both copies share
    // Its type, because owner plus fire_seq is not yet one projectile: a held
    // grenade materialising and a rocket firing on the same command both carry
    // that command's number, and the first server copy to arrive retired both
    // pushes.
    float src_fpp;
    // Whose projectile, as a team: SetOnFire refuses a teammate's fire under
    // teamplay bit 16, and that decides whether a direct incendiary hit lands
    // burning.  Read at creation, since the shooter need not be in view.
    float src_team;
    float src_owner, src_birth;
    float src_trace_hit; // visibility context retained after source removal
    float src_cmd_due;  // original prime anchor, retained after queue naming
    int queued_order;
    float authority_ratio, has_authority_ratio;
    float has_held_schedule;   // ratio/order alone does not name the queued command
    float queued_after_seq;
    // The blast command anchor for our own grenade: the push is due a
    // KNOCK_LEAD past the clock of the first command to reach it, which is what
    // the server anchors on too.  Resolved during the replay, because that is
    // the only place the command clocks are.
    float cmd_due;
    float cmd_resolved;
    float was_live;   // RJ_TRACE: to catch the frame a nudge stops being live

    // Command clock of the shot we predicted, for a push we predicted
    // ourselves.  Once the server has run that command its cooldown witnesses
    // whether it fired, without us needing to see the projectile at all.
    float fire_clk;
    // The command this nudge pushed on, once it has.  While the server has not
    // acknowledged that command the push exists only here, so the nudge has to
    // outlive its own timer until it does.
    float fired_seq;
    float trace_seq;   // RJ_TRACE: last replay seq this nudge was reported at
};

const static float NUDGE_SEQ = 3;
const static float NUDGE_EPS = NUDGE_SEQ * SERVER_FRAME_DT;
static PM_Nudge nudges[PM_NUDGES];
static float num_nudges, have_active_nudges;
static float nudges_added;   // since the last error pass; its saved prior state predates them
// A command is replayed several times a frame -- rendering, the error pass,
// the graphs -- and only the last one reaching clientcommandframe is what the
// player is shown.  A trace line from any other pass describes a push that was
// recomputed and thrown away, which has read as a doubled push three times now.
// Only the surviving pass talks.
static float pm_final_pass;
// Which pushes a replay actually applied, as seq/slot pairs folded together.
// The error pass compares two replays; if they did not carry the same pushes
// the difference between them is not a correction the player ever saw.
static float nudge_sig;
static float nudge_sig_from;   // only commands past this one are in the signature
static float rj_trace_until_seq;   // RJ_TRACE: report server updates/errors until this seq

// The acknowledged state's ride: its origin less the offset is the pusher's
// origin then, and its command clock is the anchor.
static void PM_RideFromServer() {
    pm_ride_seq = pstate_server.seq;
    pm.ride_ent = pstate_server.pmove.ride_ent;
    pm.riding = pm.ride_ent != 0;
    pm.ride_o = pstate_server.pmove.origin - pstate_server.pmove.ride_h;
    pm.ride_vel = pstate_server.pmove.ride_vel;
    pm.ride_wait = pstate_server.pmove.ride_wait;
    pm.ride_rem = pstate_server.pmove.ride_rem;
    pm.ride_t = pstate_server.server_time;
    vector h = pstate_server.pmove.ride_h;
    pm.ride_hz = h_z;

    if (pm.riding && servercommandframe < rj_trace_until_seq) {
        rj_trace("C: ride scf=%.0f ent=%.0f o=%v at=%v known=%.0f",
                 servercommandframe, pm.ride_ent, pm.ride_o, pm_ride_msg.at, PM_RideFrameKnown());
        rj_trace(" vel=%v wait=%.3f rem=%.3f\n", pm.ride_vel, pm.ride_wait, pm.ride_rem);
    }
}
// RJ_TRACE: a frame's correction is only worth a line if it is big enough to
// read; the quiet ones are carried as a count so the denominator survives.
const static float RJ_ERR_NOTABLE = 0.25;
const static float RJ_ERR_EVERY = 256;
static float rj_err_n, rj_err_filt, rj_err_max, rj_err_max_scf;
static float rj_unfired_seq;   // RJ_TRACE: last shot reported as never fired
// RJ_TRACE: per-frame result of the most recent replay, i.e. what was shown for that frame.
struct RJ_Shown { float seq; vector org, vel; };
static const float RJ_NSHOWN = 64;
static RJ_Shown rj_shown[RJ_NSHOWN];

static float nudge_expired(PM_Nudge* n);

// The two replays the error pass compares judge nudge expiry against different
// moments -- the prior against the update it was shown for, the new one against
// this update -- so a nudge can be live for one and expired for the other.  The
// one that has it carries a whole push the other does not, and integrated over
// the commands since that was 76 units of a grenade jump in the last trace.
//
// The signature cannot see this: it only compares the overlap of the two
// command ranges, and the push sits below that.  Ask the nudges directly.
static float PM_NudgeLivenessDiffers(float alt_seq, float alt_time) {
    float held_seq = pstate_server.seq, held_time = pstate_server.server_time;
    float differs = FALSE;

    for (float i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->nat == NA_NONE)
            continue;

        float now_live = !nudge_expired(n);
        pstate_server.seq = alt_seq;
        pstate_server.server_time = alt_time;
        float then_live = !nudge_expired(n);
        pstate_server.seq = held_seq;
        pstate_server.server_time = held_time;

        if (now_live != then_live)
            differs = TRUE;
    }

    return differs;
}

static float nudge_expired(PM_Nudge* n) {
    // Supersession retires a push before its predicted command is acknowledged.
    if (n->nat == NA_NONE)
        return TRUE;

    if (n->expire_frame && n->expire_frame <= pstate_server.seq)
        return TRUE;

    if (n->expire_spawnseq && n->expire_spawnseq != game_state.spawn_gen)
        return TRUE;

    // A nudge that has already pushed outlives its own timer until the server
    // acknowledges the command it pushed on.  Until then the push exists only
    // here: retiring on a time margin left a frame where the nudge had let go
    // and the snapshot had not yet arrived, so the view lost the push and got
    // it back -- 78 units one frame and 93 the next on a grenade jump.  The
    // margin that was supposed to cover this was two server frames of guessed
    // time; this is the condition it was guessing at.
    //
    // No double push: a replay starts at the command after the last one
    // acknowledged, so once the server has that command this test stops
    // holding and the command is no longer replayed anyway.
    if (n->fired_seq && n->fired_seq > pstate_server.seq)
        return FALSE;

    // With a shared command clock, an acknowledged firing command carries
    // the push, so the nudge is spent whatever the clock reads.  The time
    // test below cannot settle this by itself: after a backward correction
    // the snapshot's clock sits before the due again, the nudge reads live,
    // and a fresh replay seeded from that snapshot would push a second time.
    if (n->fired_seq && n->expire_time) {
        // Without stamps, several commands can arrive at the same world time.
        // A held blast is still pending if that clock has not reached its due,
        // even when Native has acknowledged our predicted firing command.
        if (!tf_config.cmd_time && n->has_held_schedule &&
            n->src_fpp == FPP_ROCKET && (n->blast.flags & KF_SELF) &&
            pstate_server.server_time < n->itime)
            return FALSE;
        return TRUE;
    }

    // A provisional relative delay cannot expire on a changing world estimate.
    // Its fired-command acknowledgement and authoritative replacement still do.
    if (!n->fire_delay && n->expire_time && n->expire_time <= pstate_server.server_time &&
        !(n->has_held_schedule && pstate_server.seq <= n->queued_after_seq))
        return TRUE;

    // A shot of ours the server has since run.  Firing puts the weapon on
    // cooldown past the command that fired it, so if the server's cooldown has
    // not moved, the attack never happened and neither did the push.  The
    // projectile itself is no witness here: it can be out of our view, or gone
    // before it was ever sent.
    // Only where a cooldown is a witness at all.  A hand grenade does not set
    // one, so a bare "the server's attack_finished is behind this shot" retired
    // every predicted grenade blast in the trace.  Ask instead whether our own
    // prediction put the weapon on cooldown for this shot and the server's did
    // not: silence from a weapon that was never going to speak proves nothing.
    if (n->fire_clk && !n->src_no && n->src_fseq &&
        pstate_server.seq >= n->src_fseq &&
        pstate_pred.attack_finished > n->fire_clk &&
        pstate_server.attack_finished <= n->fire_clk) {
        if (pm_final_pass && rj_unfired_seq != n->src_fseq) {
            rj_unfired_seq = n->src_fseq;
            rj_trace("C: unfired fseq=%.0f fire=%.4f af=%.4f\n",
                     n->src_fseq, n->fire_clk, pstate_server.attack_finished);
        }
        return TRUE;
    }

    switch (n->nat) {
        case NA_SEQ: return n->seq + NUDGE_SEQ <= pstate_server.seq;
        case NA_SEQTIME:
            return n->seq + ceil(n->itime / SERVER_FRAME_DT) + NUDGE_SEQ <= pstate_server.seq;
        case NA_ITIME:
            return n->itime >= pstate_server.server_time + NUDGE_EPS;  // Slack
        case NA_ITIME_EXPLICIT_EXPIRE: return FALSE;  // TRUE handled above
    }

    return TRUE;
}

// A knock can be queued before our projectile simulation schedules its
// nudge. Retain the order by projectile identity for either arrival order.
struct PM_KnockOrder {
    int order;
    float source, birth, owner, fire_seq, fpp, cmd_due;
    float has_ratio, flags, ratio, spawn_gen;
};
static PM_KnockOrder knock_orders[PM_NUDGES * 4];
static int next_knock_order_slot;

static float PM_KnockOrderMatches(PM_Nudge* n, PM_KnockOrder* r) {
    if (!r->order || n->type != NT_BLAST || n->src_fpp != r->fpp ||
        n->src_owner != r->owner)
        return FALSE;
    if (n->src_no)
        return n->src_no == r->source && n->src_birth == r->birth;
    if (pengine.player_entnum <= 0 || r->owner != pengine.player_entnum)
        return FALSE;
    if (n->src_fseq && n->src_fseq == r->fire_seq)
        return TRUE;
    return n->cmd_due && n->cmd_due == r->cmd_due;
}

static void PM_UpdateKnockOrder(PM_Nudge* n) {
    for (int i = 0; i < knock_orders.length; i++) {
        PM_KnockOrder* r = &knock_orders[i];
        if (PM_KnockOrderMatches(n, r) && r->order > n->queued_order) {
            n->queued_order = r->order;
            if (r->has_ratio && r->spawn_gen == game_state.spawn_gen) {
                n->blast.flags = r->flags;
                n->has_authority_ratio = TRUE;
                n->authority_ratio = r->ratio;
            }
            cache_invalidated = TRUE;
            nudges_added = TRUE;
        }
    }
}

void PM_ParseKnockOrder() {
    PM_KnockOrder r;
    r.has_ratio = r.flags = r.ratio = r.spawn_gen = 0;
    r.order = ReadInt();
    r.source = readentitynum();
    r.birth = readfloat();
    r.owner = readentitynum();
    r.fire_seq = readfloat();
    r.fpp = readbyte();
    r.cmd_due = readfloat();
    r.has_ratio = readbyte();
    if (r.has_ratio) {
        r.flags = readshort();
        r.ratio = readfloat();
        r.spawn_gen = readfloat();
    }
    int slot = next_knock_order_slot++ % knock_orders.length;
    knock_orders[slot] = r;
    for (int i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (!nudge_expired(n))
            PM_UpdateKnockOrder(n);
    }
}

static PM_Nudge* find_nudge_slot() {
    have_active_nudges = TRUE;

    for (float i = 0; i < nudges.length; i++) {
        float slot = (num_nudges++) % nudges.length;
        PM_Nudge* n = &nudges[slot];

        if (!nudge_expired(n))
            continue;

        cache_invalidated = TRUE;
        nudges_added = TRUE;
        n->nat = NA_NONE;
        n->src_no = 0;
        n->src = 0;
        n->fire_clk = 0;
        n->fire_delay = n->fire_ratio = n->initial_radius = n->initial_world_time = 0;
        n->initial_origin = '0 0 0';
        n->fired_seq = 0;
        n->cmd_due = 0;
        n->cmd_resolved = 0;
        n->was_live = 0;
        n->expire_frame = 0;
        n->expire_time = 0;
        n->expire_spawnseq = 0;
        // Identity too: a recycled slot kept the previous blast's handles, and
        // a constructor that did not write them then matched the wrong copy.
        n->src_cseq = 0;
        n->src_fseq = 0;
        n->src_fpp = 0;
        n->src_team = 0;
        n->src_owner = n->src_birth = 0;
        n->src_cmd_due = 0;
        n->queued_order = 0;
        n->authority_ratio = n->has_authority_ratio = 0;
        n->has_held_schedule = FALSE;
        n->queued_after_seq = 0;
        n->fire_clk = 0;
        // A new push is in no state yet.  The cache is invalidated above; this
        // is the running copy, for a replay already in progress.  The ring
        // slot's marker, not the search counter's: clearing by the counter
        // took another live nudge's marker off and left this slot's stale one
        // on, so that one pushed twice and this one not at all.
        pm.nudge_fired[slot] = 0;
        return n;
    }

    if (CVARF(fopm_debug))
        printf("ERROR: no nudge slots!\n");
    return 0;
}

.PM_Nudge* nudge;

// Native supplies a creation pair for ordinary owner radius knocks too.
static float PM_OwnRadiusProjectile(entity ent) {
    return ent.entnum && pengine.player_ent && ent.owner == pengine.player_ent &&
           !ent.has_fire_clock && ent.has_cmd_base && ent.fpp.index == FPP_ROCKET;
}

// An impact or grenade expiry forecast is provisional until confirmed.
// A new door leg or projectile position can contradict it. Retire its effect
// and rebuild the flight from its anchor, including after drawing has advanced
// it into the speculative collision. Local copies keep their launch anchor;
// native copies keep the last received position/velocity pair.
void PM_ResetProjectileForecast(entity ent, float context_changed = FALSE) {
    float anchor_time = ent.s_time;
    FO_GrenExp exp;
    float grenade = (FPP_IsGrenade(ent.fpp.index) &&
                     FO_GrenGetExp(ent.fpp.gren_type, exp));
    if (ent.entnum) {
        // A source update can turn an owned flight into a remote one. It
        // still has to retract the old provisional impact and its clock.
        if ((!context_changed && !ent.has_fire_clock && !PM_OwnRadiusProjectile(ent) && !grenade) ||
            ent.forward_knock || !ent.s_time)
            return;
    } else {
        if (!ent.fire_cmd_time || !ent.first_phys_time || !ent.s_time ||
            time > ent.endtime ||
            (ent.fpp.index != FPP_ROCKET && ent.fpp.index != FPP_INCENDIARY))
            return;
        anchor_time = ent.first_phys_time;
    }

    PM_Nudge* n = ent.nudge;
    // A confirmed grenade schedule carries the exact blast point. Owned
    // rockets can receive a queue order without an authority ratio too.
    if (((!ent.entnum || grenade) ||
         (context_changed && n && (n->has_held_schedule || n->has_authority_ratio))) &&
        n && n->src == ent &&
        n->src_no == ent.entnum && n->src_cseq == ent.created_seq &&
        n->src_birth == ent.created_at &&
        (n->queued_order || n->has_held_schedule || n->has_authority_ratio))
        return;   // the server has already taken over this forecast
    if (n && n->src == ent && n->src_no == ent.entnum &&
        n->src_cseq == ent.created_seq && n->src_birth == ent.created_at &&
        !n->has_held_schedule && !n->has_authority_ratio && n->nat != NA_NONE) {
        n->nat = NA_NONE;
        ent.nudge = 0;
        cache_invalidated = nudges_added = TRUE;
    }
    ent.phys_sim_last = ent.phys_sim_voided_at = ent.phys_ended_at = ent.voided = 0;
    ent.phys_time = anchor_time;
    ent.velocity = ent.s_velocity;
    setorigin(ent, ent.s_origin);
}

void PM_ResumeResetForecast(entity ent, float target) {
    if (!target || ent.phys_sim_last || ent.phys_ended_at || ent.voided)
        return;
    // An entity removal can follow this update before another frame runs.
    // Restore the forecast through the target already requested, preserving
    // a pending blast even when its source leaves the entity stream.
    entity saved_self = self, saved_other = other;
    self = ent;
    Phys_Sim(ent, target);
    self = saved_self;
    other = saved_other;
}

void PM_FinishForecastRefresh(entity ent) {
    if (ent.phys_refresh_target)
        PM_ResumeResetForecast(ent, ent.phys_refresh_target);
}

static void PM_RefreshProjectileForecast(entity ent) {
    float target = max(ent.phys_refresh_target,
                       max(ent.phys_sim_last, ent.phys_ended_at));
    PM_ResetProjectileForecast(ent);
    // Batch door updates can reset the same projectile several times. Keep
    // one target for its next simulation, or finish it before entity removal.
    if (target && !ent.phys_sim_last && !ent.phys_ended_at && !ent.voided)
        ent.phys_refresh_target = target;
}

void PM_DoorFlightChanged() {
    // Visibility can change after the projectile has disappeared. Rebuild
    // movement from its authoritative anchor rather than reusing a cached
    // blocked/reached result for an unconfirmed blast.
    for (int i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->type == NT_BLAST && n->blast.type != KNOCK_DIRECT &&
            n->blast.type != KNOCK_BOUNCE && !n->has_authority_ratio && !nudge_expired(n)) {
            cache_invalidated = nudges_added = TRUE;
            break;
        }
    }
    for (entity e = findfloat(world, has_fire_clock, TRUE); e;
         e = findfloat(e, has_fire_clock, TRUE))
        PM_RefreshProjectileForecast(e);
    for (entity e = findfloat(world, has_cmd_base, TRUE); e;
         e = findfloat(e, has_cmd_base, TRUE))
        if (PM_OwnRadiusProjectile(e))
            PM_RefreshProjectileForecast(e);
    for (entity e = predicted_projectiles; e; e = e.pred_next)
        PM_RefreshProjectileForecast(e);
}

// A live self-knock mode change replaces provisional due times. Native
// position updates supply its new clock pair; local copies reuse their launch.
void PM_KnockModeChanged() {
    if (!PM_Enabled())
        return;
    // Native copies wait for the updated trace pair. A queued impact keeps
    // the mode it used; the local refresh already protects its authority.
    for (entity e = predicted_projectiles; e; e = e.pred_next)
        PM_RefreshProjectileForecast(e);
}

// A replay can restore its own opening after drawing forecast the projectile
// against the last Native door snapshot. Rebuild that provisional flight with
// the local schedule before caching movement that consumes its blast.
void PM_DoorOwnFlightChanged() {
    if (!PM_Enabled() || pmd_norecord)
        return;
    PM_DoorFlightChanged();
}

static void PM_RemoveSelfNudges() {
    if (!self.nudge)
        return;

    PM_Nudge* n = self.nudge;

    // Already retired, by the supersede when the server's copy of this
    // projectile exploded.  Its replacement is what fired; reporting the empty
    // slot as push@0 says a push was lost when none was, and under packet loss
    // it said so thirteen times in one trace.
    if (n->nat == NA_NONE)
        return;

    // An explicit window retires itself, so nothing here needs to retire it.
    //
    // This used to make an exception of our own predicted copies, on the
    // grounds that their removal means the server's equivalent has replaced
    // them.  It has not, not yet: a predicted rocket reaches its impact before
    // the server's copy reaches ours, so the nudge exists while the copy that
    // arrives and cleans it up is still in flight and carries no push time at
    // all.  The replacement only appears when the impact does, a round trip
    // later, by which time the command it was due on has been acknowledged and
    // is no longer replayed.  Measured: itime 15.700 against the server's due
    // of 15.700 -- the timing was exactly right -- removed push@0, and 107 u/s
    // of knock lost with the two positions agreeing to a hundredth of a unit.
    //
    // Retiring the predicted nudge is PM_SupersedePredictedNudge's job.  It is
    // keyed on the fire_seq both copies share and runs from the server copy's
    // own explosion, which is the moment the replacement exists.
    if (n->nat == NA_ITIME_EXPLICIT_EXPIRE)
        return;

    // The removal arrives before the frame with the affect included.  Normally
    // this coincides with the arrival of something else which replaces the
    // nudge.
    float push_frame = n->seq;
    if (n->nat == NA_SEQTIME)
        push_frame += floor(n->itime / SERVER_FRAME_DT);
    rj_trace("C: nudge-removed src=%.0f ent=%.0f nat=%s seq=%.0f itime=%.3f", n->src_no, self.entnum, NAT_tos(n->nat), n->seq, n->itime);
    rj_trace(" push@%.0f expire@scf=%.0f ccf=%.0f\n", push_frame, servercommandframe, clientcommandframe);
    n->expire_frame = servercommandframe;
}

static void PM_NudgeDash(PM_Nudge* nudge, entity ent) {
    ent.velocity = nudge->dash_vel;
}

void PM_AddNudgeDash(float cseq, vector command_angles) {
    PM_Nudge* n = find_nudge_slot();
    if (!n)
        return;
    n->type = NT_DASH;
    n->nat = NA_SEQ;
    n->seq = cseq;

    // CF_Scout_Dash is makevectors(self.angles), v_forward * 540: the model
    // angles the movement hook sets from the command, a third of the pitch
    // (r_meshpitch -1) and the yaw, before the post-move weapon pitch clamp.
    // The same call on the same numbers, so the dash is the server's to the
    // bit; rebuilding the pitch from the command's forward with atan2 and
    // normalize was the same vector a few ulps off.  The weapon aim basis is
    // the caller's, so it goes back as it was.
    vector held_forward = v_forward, held_right = v_right, held_up = v_up;
    makevectors([-command_angles.x / 3, command_angles.y, 0]);
    n->dash_vel = v_forward * 540;
    v_forward = held_forward; v_right = held_right; v_up = held_up;
    n->dash_vel.z = 181;
}

float nudge_i(PM_Nudge* n) {
    for (float i = 0; i < nudges.length; i++)
        if (&nudges[i] == n)
            return i;
    return -1;
}

// Does the explosion reach us?  The server casts five rays, to our origin and
// to four corners of our box, and takes any one of them as reached; a single
// ray refuses knock the server grants around a pillar or a doorframe, so cast
// the same five.
//
// Match CanDamage's brush/world trace. Predicted doors are solid CSQC brushes;
// a world-only trace skips them even though they block this blast on the server.
static float PM_ExplosionReaches(vector src, vector targ, float world_time, float trace_hit) {
    DoorPred_MoveForTrace(world_time, '0 0 0', '0 0 0', FALSE, trace_hit, TRUE);
    float reached = FALSE;
    vector corners[5] = { '0 0 0', '15 15 0', '-15 -15 0', '-15 15 0', '15 -15 0' };
    for (float i = 0; i < 5; i++) {
        traceline(src, targ + corners[i], MOVE_NOMONSTERS, pm.ent);
        if (trace_fraction == 1) {
            reached = TRUE;
            break;
        }
    }
    DoorPred_RestoreAfterTrace();
    return reached;
}

// Blast pushes use the combat path's WALK and CANT_MOVE gates. Native
// T_RadiusBounce also launches feigned TOSS/NONE players and frozen players.
static float PM_PushAllowed(float bounce = FALSE) {
    if (!bounce && (pstate_pred.tfstate & TFSTATE_CANT_MOVE))
        return FALSE;
    if (!bounce && pstate_server.movetype != MOVETYPE_WALK)
        return FALSE;
    if (game_state.is_ceasefire)
        return FALSE;
    return TRUE;
}

// Ordinary initial radius damage fixes its scaling while forwarding. Preserve
// that fire state when a door schedule makes us resimulate the initial flight.
.vector pm_fire_origin, pm_fire_mins, pm_fire_maxs;
.float pm_fire_damage_flags, pm_fire_knock_flags;
void PM_CaptureRadiusFire(entity proj) {
    if (!PM_Enabled() || proj.fpp.index != FPP_ROCKET)
        return;
    proj.pm_fire_origin = pm.ent.origin;
    proj.pm_fire_mins = pm.ent.mins;
    proj.pm_fire_maxs = pm.ent.maxs;
    if (pstate_pred.tfstate & TFSTATE_BURNING)
        proj.pm_fire_damage_flags |= DSF_BURNING;
    if (pstate_server.predict_flags & PF_SAVE_EXPLOSION)
        proj.pm_fire_damage_flags |= DSF_SAVE_EXPLOSION;
    if (pstate_server.super_damage_finished > proj.fire_cmd_time)
        proj.pm_fire_knock_flags |= KF_QUAD;
}

static entity pm_fire_damage_probe;
static float PM_InitialRadiusRatio(PM_Nudge* n, entity proj) {
    if (!pm_fire_damage_probe)
        pm_fire_damage_probe = spawn();
    entity targ = pm_fire_damage_probe;
    targ.origin = proj.pm_fire_origin;
    setsize(targ, proj.pm_fire_mins, proj.pm_fire_maxs);
    KnockBlast b;
    b.type = n->blast.type; b.src = n->blast.src; b.base = n->blast.base;
    b.flags = n->blast.flags | proj.pm_fire_knock_flags;
    b.back = 0;
    float points = Knock_Points(&b, targ);
    return points > 0 ? Damage_Scale(points, b.flags, proj.pm_fire_damage_flags) / points : 0;
}

// The world time a blast's visibility is traced at: when it was raised.
// Grenades and other players' radius pushes carry a lead; our rockets use the
// fire clock plus travel directly, and an own grenade's due has resolved to
// its source command by the time it fires.  An initial radius knock was
// decided while forwarding, at receipt.  `skew` is the command clock's lead
// on the world clock where the due falls.
static float PM_BlastWorldTime(PM_Nudge* n, float skew) {
    if (n->initial_radius)
        return n->initial_world_time;
    float t = n->itime;
    if (n->src_fpp == FPP_HANDGRENADE || !(n->blast.flags & KF_SELF))
        t -= KNOCK_LEAD;
    return t - skew;
}

// `command_end` is the firing command's clock, as the server's knock drain
// reads `time`: the chain with any correction announced for this command.
static void PM_NudgeExplosion(PM_Nudge* nudge, entity ent, float back, float command_end) {
    if (!PM_PushAllowed())
        return;

    // Copied field by field: assigning a struct through a pointer is not
    // something to take on trust here.
    KnockBlast b;
    b.type = nudge->blast.type;
    b.src = nudge->blast.src;
    b.base = nudge->blast.base;
    b.flags = nudge->blast.flags;
    b.back = back;   // measure at the due instant, not the command end
    // The server's own-projectile push is recalculated in the due command,
    // so quad can expire during flight. Use the same command clock rather
    // than the current pickup bit or a flag captured when the shot fired.
    if ((b.flags & KF_SELF) && pstate_server.super_damage_finished > command_end)
        b.flags |= KF_QUAD;

    float points = Knock_Points(&b, ent);
    if (!points)
        return;

    // A hit needs no line of sight to itself, and at contact range the trace is
    // as likely to find the surface behind us as open air.
    // A server-held push already passed its brush/world visibility test.
    // Test the door when the blast was raised, on this lineage's world clock.
    // Legacy sequence timing carries a duration, not an absolute clock.
    float blast_world_time = PM_BlastWorldTime(nudge, pm.clock_skew);
    if (!nudge->initial_radius && (nudge->nat == NA_SEQ || nudge->nat == NA_SEQTIME))
        blast_world_time = command_end - pm.clock_skew;
    // Native initial radius visibility uses the firing position. Its queued
    // knock later recomputes falloff and direction, without another trace.
    vector visibility_origin = nudge->initial_radius ? nudge->initial_origin : ent.origin;
    if (!nudge->has_authority_ratio && b.type != KNOCK_DIRECT &&
        !PM_ExplosionReaches(b.src, visibility_origin, blast_world_time, nudge->src_trace_hit))
        return;

    // The scaling chain the server runs in TF_T_Damage().  Both inputs are our
    // own state: TFSTATE_BURNING is predicted, and explosion armour arrives as
    // a predict flag because it comes from pickups rather than playerclass.
    //
    // Other attackers' expiry is unknown before impact. Once their queued
    // blast arrives, its authoritative ratio includes quad and team scaling.
    float dsf = 0;
    if (pstate_pred.tfstate & TFSTATE_BURNING)
        dsf |= DSF_BURNING;
    if (b.type == KNOCK_DIRECT) {
        // A direct hit is dealt as the projectile's own damage type, not as
        // an explosion.  A rocket's is TF_TD_OTHER, which no armour halves.
        // An incendiary's is TF_TD_FIRE: halved by fire armour, and dealt
        // after SetOnFire has lit the target, so the burn amp is already on
        // when it lands even if we were not burning a moment ago -- unless
        // SetOnFire declined, which it does for fire armour with value left
        // in it, in prematch, and for a teammate's fire under teamplay bit
        // 16.  The team is the apparent one, the only one we have, so a
        // disguised enemy spy's fire still reads as friendly here.
        if (nudge->src_fpp == FPP_INCENDIARY) {
            float fire_armour = pstate_server.predict_flags & PF_SAVE_FIRE;
            float mate = (serverkeyfloat("teamplay") & 16) && team_no > 0 &&
                         nudge->src_team == team_no;
            if (!(fire_armour && getstatf(STAT_ARMOR) > 0) && !prematch && !mate)
                dsf |= DSF_BURNING;
            if (fire_armour)
                dsf |= DSF_SAVE_FIRE;
        }
    } else if (pstate_server.predict_flags & PF_SAVE_EXPLOSION)
        dsf |= DSF_SAVE_EXPLOSION;

    float moment = Class_ScaleMoment(WP_PlayerClass(), Damage_Scale(points, b.flags, dsf));
    // Blast_Knock carries the damage scaling fixed at impact, then measures
    // falloff again at the due command. Use that same ratio when supplied.
    if (nudge->has_authority_ratio)
        moment = Class_ScaleMoment(WP_PlayerClass(), points * nudge->authority_ratio);
    else if (nudge->initial_radius)
        moment = Class_ScaleMoment(WP_PlayerClass(), points * nudge->fire_ratio);
    vector knock = Knock_Velocity(&b, ent, moment);

    // Once per seq, and not from the error pass's replays: those are thrown
    // away, so a line from one describes a push nobody saw.
    if (nudge->trace_seq != pm.seq && pm_final_pass) {
        nudge->trace_seq = pm.seq;
        Knock_Trace(&b, ent, pm.seq, command_end, nudge->itime, moment, knock, nudge->src_no, clientcommandframe);
        rj_trace_until_seq = pm.seq + 30;
    }

    pm.ent.velocity += knock;
    PMD_Knock(knock, moment);
}

// Queued blasts and concussion launches carry the server's command due.  A
// due can already be in the past when queued, so its command sequence
// distinguishes queued from acknowledged.
void PM_ParseHeldBlast() {
    int order = ReadInt();
    float source = readentitynum(), type = readbyte(), flags = readshort();
    float due = readfloat(), cmd_due = readfloat();
    float queued_seq = readfloat(), spawn_gen = readfloat();
    float base = readfloat(), ratio = readfloat();
    vector origin;
    origin.x = readfloat(); origin.y = readfloat(); origin.z = readfloat();
    float allowed = (flags & KF_SELF) ? PM_KnockSelf() : PM_KnockOther();
    if (!PM_Enabled() || !allowed || spawn_gen != getstatf(STAT_SPAWN_GEN) ||
        (!cmd_due && pstate_server.seq > queued_seq && due <= pstate_server.server_time))
        return;
    PM_Nudge* n = 0;
    for (int i = 0; i < nudges.length; i++) {
        PM_Nudge* existing = &nudges[i];
        // A retired prediction can retain the surviving copy's queue order.
        if (existing->nat == NA_NONE)
            continue;
        if (existing->queued_order != order)
            continue;
        if (existing->has_held_schedule) {
            // Accept the named schedule after a provisional one, but keep
            // identical notifications from replaying an already fired push.
            if (cmd_due || !existing->cmd_due || existing->itime == due)
                return;
        }
        n = existing;
        break;
    }
    if (!n)
        n = find_nudge_slot();
    if (!n)
        return;
    // The order packet can already have attached this order to a simulated
    // impact. Its earlier fired command is provisional: the native server
    // may only have queued the blast after that command had finished.
    cache_invalidated = nudges_added = have_active_nudges = TRUE;
    n->fired_seq = n->expire_frame = 0;
    n->fire_delay = n->initial_radius = 0;
    n->cmd_due = cmd_due;
    n->cmd_resolved = 0;
    pm.nudge_fired[(int)nudge_i(n)] = 0;
    n->type = NT_BLAST;
    n->nat = NA_ITIME_EXPLICIT_EXPIRE;
    n->itime = n->expire_time = due;
    n->expire_spawnseq = spawn_gen;
    n->queued_order = order;
    n->queued_after_seq = queued_seq;
    n->has_held_schedule = TRUE;
    n->src_no = source;
    // The order notice precedes this one in the same datagram (Knock_SendOrder
    // and Knock_SendBlast are always written together). Keep its source
    // identity so a later projectile update adopts this same nudge.
    for (int i = 0; i < knock_orders.length; i++) {
        PM_KnockOrder* r = &knock_orders[i];
        if (r->order != order)
            continue;
        n->src_birth = r->birth;
        n->src_owner = r->owner;
        n->src_fseq = r->fire_seq;
        n->src_fpp = r->fpp;
        n->src_cmd_due = r->cmd_due;
        break;
    }
    n->blast.type = type;
    n->blast.src = origin;
    n->blast.base = base;
    n->blast.flags = flags;
    n->has_authority_ratio = TRUE;
    n->authority_ratio = ratio;
}

void PM_ParseSentryHit() {
    int order = ReadInt();
    float source = readentitynum(), seq = readfloat(), spawn_gen = readfloat();
    float moment = readfloat();
    vector impulse;
    impulse.x = readfloat(); impulse.y = readfloat(); impulse.z = readfloat();
    if (!PM_Enabled() || !PM_KnockOther() || spawn_gen != getstatf(STAT_SPAWN_GEN) ||
        pstate_server.seq >= seq)
        return;
    for (int i = 0; i < nudges.length; i++)
        if (nudges[i].queued_order == order)
            return;
    PM_Nudge* n = find_nudge_slot();
    if (!n)
        return;
    n->type = NT_IMPULSE;
    n->nat = NA_SEQ;
    n->seq = n->expire_frame = seq;
    n->expire_spawnseq = spawn_gen;
    n->queued_order = order;
    n->src_no = source;
    n->impulse = impulse;
    n->impulse_moment = moment;
}

// Queue notifications can arrive before projectile simulation reaches the
// blast. Bind that source to its existing effect instead of scheduling twice.
static PM_Nudge* PM_AdoptQueuedNudge(entity ent) {
    if (!ent.entnum && (!pengine.player_ent || ent.owner != pengine.player_ent))
        return 0;
    for (int i = 0; i < nudges.length; i++) {
        PM_Nudge* held = &nudges[i];
        if (held->type != NT_BLAST || !held->has_held_schedule ||
            held->src_owner != ent.owner_entnum || held->src_fpp != ent.fpp.index ||
            nudge_expired(held))
            continue;
        if (ent.entnum) {
            if (held->src_no != ent.entnum || held->src_birth != ent.created_at)
                continue;
        } else if (!(ent.fire_seq && held->src_fseq == ent.fire_seq) &&
                   !(ent.blast_cmd_due && held->src_cmd_due &&
                     fabs(ent.blast_cmd_due - held->src_cmd_due) < 0.001)) {
            continue;
        }
        held->src = ent;
        held->src_cseq = ent.created_seq;
        ent.nudge = held;
        ent.removefunc = PM_RemoveSelfNudges;
        return held;
    }
    return 0;
}

// Can be either by {seq + itime} for predicted projectiles, or by {itime} for
// server projectiles.
static PM_Nudge* PM_AddNudgeExplosion(float nat, float seq, float itime, entity ent, float dmg,
                                      vector src = '0 0 0', float ktype = KNOCK_RADIUS) {
    if (!PM_KnockAllowed(ent))
        return 0;
    if (src == '0 0 0')
        src = ent.origin;
    if (vlen(PM_Org() - src) > dmg * 3)  // Fine tune this..
        return 0;

    PM_Nudge* held = PM_AdoptQueuedNudge(ent);
    if (held)
        return held;
    PM_Nudge* n = find_nudge_slot();
    if (!n)
        return 0;

    n->type = NT_BLAST;
    n->blast.type = ktype;
    n->blast.src = src;   // the ent's own position unless the server told us better
    n->blast.base = dmg;
    n->src_trace_hit = ent.phys_blast_hit;
    // Who fired it decides the multiplier, and an entity number classifies
    // nothing -- the server tells us.  Assuming a player was right for every
    // case anyone had looked at and wrong for a sentry gun, whose rocket we
    // predicted at eleven eighths of the push it actually lands.
    n->blast.flags = KF_TARG_PLAYER;
    if (ent.src_is_player)
        n->blast.flags |= KF_SRC_PLAYER;
    if (ent.owner == pengine.player_ent)
        n->blast.flags |= KF_SELF;
    n->nat = nat;
    n->seq = seq;
    n->itime = itime;
    if (nat == NA_ITIME_EXPLICIT_EXPIRE)
        n->expire_time = itime;

    // This is slightly imprecise, since you could throw a grenade then spawn
    // and jump on it, but it's more right than wrong; and the wrong cases lead
    // to false lerps.  Everyone's blast, not only ours: a push due after our
    // death is not owed to the next life whoever fired it.
    n->expire_spawnseq = game_state.spawn_gen;

    n->src = ent;
    n->src_no = ent.entnum;
    n->src_cseq = ent.created_seq;
    n->src_fseq = ent.fire_seq;
    n->src_fpp = ent.fpp.index;
    n->src_owner = ent.owner_entnum;
    n->src_birth = ent.created_at;
    n->src_cmd_due = ent.blast_cmd_due;
    PM_UpdateKnockOrder(n);
    n->src_team = ent.owner_entnum > 0 ? TeamNoSlot(ent.owner_entnum - 1) : 0;
    if (!ent.entnum && ent.owner == pengine.player_ent)
        n->fire_clk = ent.fire_cmd_time;

    ent.nudge = n;
    ent.removefunc = PM_RemoveSelfNudges;

    return n;
}

// Our own copy reaching a blast the server's copy of the same shot has
// already claimed.  PM_SupersedePredictedNudge retires ours when the server's
// copy forecasts second, which is the usual order; on a LAN the server's copy
// can arrive within the fire frame, anchored at the end of a catch-up that
// runs a server frame past the start (Forward_Projectile), and reach an
// impact just after that end before our copy does -- and both would push.
static float PM_ServerCopyClaimed(entity ours) {
    if (ours.entnum || !ours.fire_seq)
        return FALSE;
    for (float i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->nat != NA_NONE && n->type == NT_BLAST && n->src_no &&
            n->src_fseq == ours.fire_seq && n->src_fpp == ours.fpp.index &&
            !nudge_expired(n))
            return TRUE;
    }
    return FALSE;
}

// The server's copy of a predicted projectile has arrived with an explicit
// push time: it supersedes whatever the predicted copy scheduled.  Kill that
// outright rather than letting removal expire it at the current frame, so
// the error pass's prior replay (which judges expiry as of the previous
// update) doesn't apply both.
static void PM_SupersedePredictedNudge(entity sent) {
    // Only our own copy can claim a nudge we predicted: fire_seq is the
    // owner's command counter, so somebody else's projectile can carry the
    // same number, and both call sites run before the knock-eligibility
    // check, so this happened with pm_knock_other off too.  The null guard is
    // the one PM_KnockAllowed explains -- before prediction is up player_ent
    // is null, and a copy with no owner would match it.
    if (!pengine.player_ent || sent.owner != pengine.player_ent)
        return;

    for (float i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->nat == NA_NONE)
            continue;   // empty slot: nothing to say about it

        // Any blast of ours, not only a radius one.  The handle below -- our own
        // copy, carrying the fire_seq this one also carries -- is what
        // identifies it; which shape the push takes says nothing about whether
        // the two are the same shot.
        float ok_type = (n->type == NT_BLAST);
        float ok_pred = (n->src_no == 0);
        float ok_live = !nudge_expired(n);
        float ok_seq  = (int)(n->src_fseq && n->src_fseq == sent.fire_seq &&
                         n->src_fpp == sent.fpp.index);
        // A hand grenade of ours is known without the stamp.  Only one can be
        // primed at a time, so a live predicted hand-grenade nudge is the held
        // grenade; a held copy of ours -- one materialised a tenth before its
        // fuse -- is that grenade's whatever command it carries.  It carries
        // the wrong one whenever the think backstop claimed the blast: that
        // stamps the last command that ran, by construction before the one
        // that would have claimed the due, so the stamps never matched and the
        // predicted nudge outlived its replacement -- a 2x jump until the ack.
        // A thrown copy is told apart by its life, most of a fuse rather than
        // a tenth; one that carries the blast command names the grenade by it.
        if (!ok_seq && n->src_fpp == FPP_HANDGRENADE &&
            sent.fpp.index == FPP_HANDGRENADE) {
            if (sent.blast_cmd_due) {
                // A different grenade's due must not retire this prediction.
                if (n->cmd_due)
                    ok_seq = fabs(n->cmd_due - sent.blast_cmd_due) < 0.001;
            } else
                ok_seq = sent.fpp.expires_at - sent.created_at < 0.5;
        }

        if (ok_type && ok_pred && ok_live && ok_seq) {
            n->nat = NA_NONE;
            // The cache may carry this push; a replay resumed from it kept
            // it until the next snapshot reseeded.  The replacement's own
            // allocation invalidates too, but not when it is then refused.
            cache_invalidated = TRUE;
            nudges_added = TRUE;
            continue;
        }

        // Only the near miss speaks.  Every condition used to print for every
        // slot, which answered the question it was added for -- the four are
        // not redundant and none is dead -- and then went on costing a line per
        // slot per supersede.  A predicted blast of ours that this copy did not
        // claim is the case worth seeing: it means one of us has the wrong
        // handle, and both pushes stay live.
        if (ok_type && ok_pred && ok_live)
            rj_trace("C: supersede-miss i=%.0f ours=%.0f theirs=%.0f ent=%.0f\n",
                     i, n->src_fseq, sent.fire_seq, sent.entnum);
    }
}

// A retargeted projectile can keep the same numeric trace masks. Its current
// source still controls knockback and which clock pair measures its flight.
float PM_UpdateProjectileSource(entity ent, float owner_num, float flags, float phys_base, float cmd_base, float knock_lead = 0) {
    float changed = (ent.owner_entnum != owner_num ||
        ent.src_is_player != ((flags & PTC_PLAYER) != 0) ||
        ent.has_fire_clock != ((flags & PTC_FIRECLOCK) != 0) ||
        ent.has_cmd_base != ((flags & PTC_CMDBASE) != 0) ||
        ent.first_phys_time != phys_base || ent.fpp.cmd_base != cmd_base ||
        ent.self_knock_lead != knock_lead);
    if (ent.owner_entnum > 0 && ent.owner_entnum == pengine.player_entnum &&
        ent.owner_entnum != owner_num)
        PM_SupersedePredictedNudge(ent);
    ent.owner_entnum = owner_num;
    ent.owner = owner_num == pengine.player_entnum ? pengine.player_ent : world;
    ent.phys_owner_world = (owner_num == 0);
    ent.src_is_player = (flags & PTC_PLAYER) != 0;
    ent.has_fire_clock = (flags & PTC_FIRECLOCK) != 0;
    ent.has_cmd_base = (flags & PTC_CMDBASE) != 0;
    ent.first_phys_time = phys_base;
    ent.fpp.cmd_base = cmd_base;
    ent.self_knock_lead = knock_lead;
    return changed;
}

// The server's due and blast point for a projectile we predicted, put on the
// predicted nudge while it is still ours to move.  The copy's own nudge
// replaces it only when our sim reaches PM_AddSimExplosion for the copy, and
// on a flight longer than the forward projection that has already happened
// -- before these fields existed -- and does not happen again.  So a rocket
// the server stopped on a player, a door or a pusher, none of which our sim
// can hit, pushed from our sim's wall on our sim's clock for a round trip.
//
// Identity is the supersede's.  The point is not sanity-checked by distance as
// PM_UpdateNudgeSource's is, because disagreeing on it is the whole case.
// Run before InitProjectileEnt on an INIT, so it goes by the owner's number.
void PM_ReanchorPredictedNudge(entity sent) {
    if (pengine.player_entnum <= 0 || sent.owner_entnum != pengine.player_entnum)
        return;
    if (sent.forward_knock == -1)
        return;   // AntilagKnock declined: the server pushes through the radius path

    for (float i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->nat != NA_ITIME_EXPLICIT_EXPIRE || n->type != NT_BLAST || n->src_no)
            continue;
        if (!n->src_fseq || n->src_fseq != sent.fire_seq || n->src_fpp != sent.fpp.index)
            continue;
        if (nudge_expired(n))
            continue;

        float moved = FALSE;
        if (sent.forward_knock > 0 && n->itime != sent.forward_knock) {
            rj_trace("C: reanchor i=%.0f due %.4f -> %.4f\n", i, n->itime, sent.forward_knock);
            n->itime = n->expire_time = sent.forward_knock;
            moved = TRUE;
        }
        if (sent.knock_org && sent.knock_org != n->blast.src) {
            rj_trace("C: reanchor i=%.0f src %v -> %v\n", i, n->blast.src, sent.knock_org);
            n->blast.src = sent.knock_org;
            moved = TRUE;
        }
        if (moved) {
            cache_invalidated = TRUE;
            nudges_added = TRUE;
        }
    }
}

static void PM_AddNudgeBounce(float itime, entity ent, float dmg) {
    if (!PM_KnockAllowed(ent))
        return;
    if (vlen(PM_Org() - ent.origin) > dmg * 3)  // Fine tune this..
        return;

    if (PM_AdoptQueuedNudge(ent))
        return;

    PM_Nudge* n = find_nudge_slot();
    if (!n)
        return;

    n->type = NT_BLAST;
    n->blast.type = KNOCK_BOUNCE;
    n->blast.src = ent.origin;
    n->blast.base = dmg;
    n->blast.flags = 0;
    n->nat = NA_ITIME_EXPLICIT_EXPIRE;
    n->expire_time = itime;
    n->itime = itime;

    // The same identity block PM_AddNudgeExplosion writes.  Without it a conc
    // carried whatever handles the slot last held: supersession by its own
    // server copy missed, and PM_UpdateNudgeSource refused the authoritative
    // blast position because src_cseq was not the projectile's.
    n->src = ent;
    n->src_no = ent.entnum;
    n->src_cseq = ent.created_seq;
    n->src_fseq = ent.fire_seq;
    n->src_fpp = ent.fpp.index;
    n->src_owner = ent.owner_entnum;
    n->src_birth = ent.created_at;
    n->src_cmd_due = ent.blast_cmd_due;
    PM_UpdateKnockOrder(n);
    n->src_team = ent.owner_entnum > 0 ? TeamNoSlot(ent.owner_entnum - 1) : 0;
    if (!ent.entnum && ent.owner == pengine.player_ent)
        n->fire_clk = ent.fire_cmd_time;
    n->expire_spawnseq = game_state.spawn_gen;   // this life's, as a blast's

    ent.nudge = n;
    ent.removefunc = PM_RemoveSelfNudges;
}

static void PM_NudgeBounce(PM_Nudge* nudge, entity ent, float back, float command_end) {
    if (!PM_PushAllowed(TRUE))
        return;

    KnockBlast b;
    b.type = nudge->blast.type;
    b.src = nudge->blast.src;
    b.base = nudge->blast.base;
    b.flags = nudge->blast.flags;
    b.back = back;   // measure at the due instant, not the command end

    float points = Knock_Points(&b, ent);
    if (!points)
        return;

    vector before = ent.velocity;
    ent.velocity = Knock_Velocity(&b, ent, points);
    PMD_Knock(ent.velocity - before, points);

    if (nudge->trace_seq != pm.seq && pm_final_pass) {
        nudge->trace_seq = pm.seq;
        Knock_Trace(&b, ent, pm.seq, command_end, nudge->itime,
                    points, ent.velocity - before, nudge->src_no, clientcommandframe);
    }

    // Native Bounce_Knock runs in PostThink at the complete command's clock.
    NB_ConcCapAction(ent, pstate_pred.playerclass, &pstate_pred.tfstate,
                     command_end, &pstate_pred.conc_cap_time, kLaunch);
}


// A time the server chose on its own clock, moved onto the command clock the
// replay windows are built from.  Without this the push lands however far the
// two clocks have drifted apart, which is tens of milliseconds and reads as a
// blast going off a couple of frames early.
float PM_WorldToCmdTime(float t) {
    return t + pstate_server.pmove.cmd_clock_skew;
}

// The server's copy of where a blast we have already scheduled actually went
// off.  Our grenade came to rest wherever our own bounces put it, which in the
// last trace was 1.4 units from the server's and 25 u/s of push.
// Entity numbers are recycled, so "the nudge whose source is this entity" named
// a nudge from a previous grenade that happened to land in the same slot, and
// every new grenade dragged that stale source across the map -- two thousand
// units in the last trace, and sixty-unit corrections into the view.  Name the
// projectile, not the slot: live, ours, and the same creation.
const static float KNOCK_SRC_MAX = 64;   // past this it is not the same blast

void PM_UpdateNudgeSource(entity ent, vector src) {
    for (float i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->nat == NA_NONE || n->type != NT_BLAST)
            continue;
        if (n->src != ent || n->src_no != ent.entnum || n->src_cseq != ent.created_seq)
            continue;
        // The queue carries the exact blast point. A projectile update's
        // compressed coordinates must not replace it after handoff.
        if (n->has_held_schedule)
            continue;
        if (nudge_expired(n))
            continue;
        if (n->blast.src == src)
            continue;

        // Our copy settles a unit or two from theirs.  Anything further is not
        // the blast we scheduled, whatever the bookkeeping says, and moving a
        // push we are already showing is the expensive way to be wrong.
        float moved = vlen(src - n->blast.src);
        if (moved > KNOCK_SRC_MAX) {
            rj_trace("C: knock-src ent=%.0f rejected by=%.2f\n", (float)ent.entnum, moved);
            continue;
        }

        rj_trace("C: knock-src ent=%.0f by=%.2f %v -> %v\n", (float)ent.entnum,
                 moved, n->blast.src, src);
        n->blast.src = src;
        cache_invalidated = TRUE;
    }
}

void PM_AddGrenadeExplosion(float itime, entity ent) {
    if (!PM_Enabled())
        return;

    // Our own command clock when the grenade appeared, read on the server and
    // sent to us alone, plus what was left of the fuse.  A base we both hold
    // identically and a duration we both measure the same way, so neither
    // side converts a world time with an offset the other cannot see.  Which
    // command a fuse lands on is a discrete choice, and two samples of that
    // offset taken a round trip apart differ by a few milliseconds, which near
    // a frame edge is a whole frame of push.
    //
    // Our own grenade is better than that again.  Its blast comes off a
    // command on the server -- the first whose clock reaches last_prime +
    // GREN_FUSE, an anchor we hold too -- and the push is a lead past that
    // command, not a lead past the fuse.  Anchoring on the same command makes
    // the two numbers identical rather than merely close, so there is no
    // boundary left for a tie to sit on and no skew drift between the prime
    // and the creation to carry.  Which command that is can only be answered
    // during the replay, so the due is carried on the nudge and resolved there.
    float cmd_due = 0;
    if (ent.blast_cmd_due && ent.owner == pengine.player_ent)
        cmd_due = ent.blast_cmd_due;
    else if (ent.has_cmd_base)
        itime = ent.fpp.cmd_base + max(ent.fpp.expires_at - ent.created_at, 0);
    else
        itime = PM_WorldToCmdTime(itime);
    if (cmd_due)
        itime = cmd_due;
    itime += KNOCK_LEAD;   // the same lead the server schedules it with

    // The server's copy of a grenade we predicted: retire our own nudge here,
    // where the replacement is being created, rather than when the copy merely
    // arrived.  PM_AddSimExplosion has always done this and this path never
    // did, so with nothing else retiring the predicted one both fired -- the
    // same held grenade pushing twice, exactly 2x the server's velocity on
    // every axis with the damage matching to a tenth.
    if (ent.entnum)
        PM_SupersedePredictedNudge(ent);

    FO_GrenExp exp;
    if (!FO_GrenGetExp(ent.fpp.gren_type, exp))
        return;

    float dmg = exp.dmg;

    PM_Nudge* n;
    if (exp.type == KNOCK_RADIUS)
        PM_AddNudgeExplosion(NA_ITIME_EXPLICIT_EXPIRE, 0, itime, ent, dmg,
                             ent.knock_org);
    else
        PM_AddNudgeBounce(itime, ent, dmg);

    // No margin on top of the expiry.  It used to hold a couple of server
    // frames because the state had not caught up with the push yet, and named
    // the server's filter entry as what really retired it -- both untrue now.
    // A deferred push sends no filter entry, and a nudge that has fired
    // outlives its timer until the server acknowledges the command it fired on,
    // which is the exact condition the margin was approximating.
    if (ent.nudge && !ent.nudge->has_held_schedule) {
        ent.nudge->expire_time = itime;
        ent.nudge->cmd_due = cmd_due;
        PM_UpdateKnockOrder(ent.nudge);
    }
}

void PM_AddSimExplosion(float itime, entity ent) {
    if (!PM_Enabled())
        return;


    float dmg = 0;
    switch (ent.fpp.index) {
        case FPP_ROCKET:
        case FPP_INCENDIARY:
            dmg = 92;
            break;
        default:
            return;  // Not recognized
    }

    // A rocket that stopped on us is not a blast we are standing near.  The
    // server excludes a directly hit player from the radius pass entirely --
    // they are ignore1 to T_RadiusDamage -- and the whole push comes off the
    // direct damage instead, at a fixed 102.  Predicting the radius falloff
    // against that was thirty per cent short: mom 75 against 103, 77 against
    // 96, 76 against 112, with the source and the distance already agreeing.
    float ktype = KNOCK_RADIUS;
    if (ent.hit_self && !PM_LegacySelfHit()) {
        ktype = KNOCK_DIRECT;
        // By type: the incendiary's direct hit is about half a rocket's.
        dmg = (ent.fpp.index == FPP_INCENDIARY) ? KNOCK_DIRECT_IC_DMG
                                                : KNOCK_DIRECT_DMG;
    }

    float impact_time = itime;
    float initial_radius = !ent.entnum && ent.created_seq &&
        ent.fpp.index == FPP_ROCKET && ktype == KNOCK_RADIUS &&
        !RewindFlagEnabled(REWIND_FORWARD_PROJ_SELFKNOCK) &&
        ent.fire_cmd_time > 0 && ent.phys_forward_end &&
        impact_time <= ent.phys_forward_end;
    float seq = 0, nat = NA_ITIME, fire_delay = 0;
    if (ent.owner == pengine.player_ent)
    {
        rj_trace("C: sim t=%.3f type=%i itime=%.3f fk=%.3f stime=%.3f cseq=%.0f",
                 time, ent.fpp.index, itime, ent.forward_knock, ent.s_time, ent.created_seq);
        rj_trace(" svt=%.3f ccf=%.0f org=%v\n", pstate_server.server_time, clientcommandframe, ent.origin);
    }
    // Own copies need the explicit fire pair or the ordinary radius creation
    // pair. A position clock alone cannot date the pending knock.
    if (ent.entnum && ent.owner == pengine.player_ent && !ent.forward_knock &&
        !ent.has_fire_clock && !PM_OwnRadiusProjectile(ent))
        return;

    // A declined forward has already gone through Native radius damage.
    // Its held blast or immediate impulse supplies the authority; do not
    // forecast a new impact from the visually pulled-back endpoint.
    if (ent.forward_knock == -1 && ent.owner == pengine.player_ent)
        return;

    if (PM_ServerCopyClaimed(ent))
        return;

    // The server's copy of a projectile we predicted ourselves: retire the
    // predicted nudge whatever route this copy then takes.  This used to sit
    // inside the forward_knock branch below, so a copy that arrived before
    // that field was set left both nudges live and both pushing.
    if (ent.entnum)
        PM_SupersedePredictedNudge(ent);

    if (ent.forward_knock && ent.owner == pengine.player_ent) {
        nat = NA_ITIME_EXPLICIT_EXPIRE;  // Knock forwards are synchronized
        itime = ent.forward_knock;
    } else if (ent.entnum && ent.owner == pengine.player_ent && ent.has_fire_clock) {
        // A live Native copy has completed initial forwarding. Its future
        // physics knock uses the full duration plus a command lead; the INIT
        // pair survives position updates and needs no predicted copy.
        float flight = max(itime - ent.first_phys_time, 0);
        nat = NA_ITIME_EXPLICIT_EXPIRE;
        itime = ent.fpp.cmd_base + flight + max(KNOCK_LEAD, ent.self_knock_lead);
    } else if (PM_OwnRadiusProjectile(ent) && ent.s_time) {
        // The ordinary radius path uses its creation pair and a lead.
        nat = NA_ITIME_EXPLICIT_EXPIRE;
        itime = Proj_CmdTime(ent, itime) + KNOCK_LEAD;
    } else if (ent.entnum && ent.has_cmd_base && ent.s_time &&
               ent.owner_entnum != pengine.player_entnum) {
        // Someone else's rocket: our clock when it appeared plus its flight,
        // which both sides measure from the projectile's own start.  Its
        // physics clock cannot be compared across the wire -- the server runs
        // it on server time and we run ours on interpolation time, on purpose,
        // so that collisions line up with what we are shown -- but the time it
        // has been in the air is the same quantity on both sides.
        //
        // Plus the lead, which this branch never carried.  Knock_Defer puts one
        // on every push it schedules for somebody else's projectile, grenade
        // and rocket alike, and the grenade path here has always matched it --
        // so a third-party rocket was a whole server frame early, on top of
        // whatever the flight measurement below costs.
        //
        // RJ_TRACE: the two halves of that flight, because they are not read
        // off the same clock.  s_time arrives as the server's phys_time and
        // itime is on ours, so the subtraction is only a duration to the
        // extent the two clocks agree; measured against the server's own
        // blast_delay it ran 10-20 ms short.
        //
        // And an explicit window, the same one the grenade path uses.  Left on
        // the open-ended NA_ITIME it was removed unused every single time: the
        // server's rocket entity goes away at the instant it explodes, which is
        // before the replay has reached the command the push is due on, and
        // PM_RemoveSelfNudges only spares a nudge with an explicit window.  Now
        // that this due is built the same way the grenade's is, it earns the
        // same treatment -- six rockets, six push@0, against three grenades
        // that pushed on the right command in the same trace.
        nat = NA_ITIME_EXPLICIT_EXPIRE;
        //
        // No lead on a hit that landed on us.  The lead exists so a blast
        // discovered in physics can still reach a command; a crossing is found
        // inside the victim's own command and the server pushes from there,
        // with no defer and no schedule -- due and clk equal, edge zero.  So
        // the crossing instant lands in the command that owns it by itself.
        itime = Proj_CmdTime(ent, itime) + (ent.hit_self ? 0 : KNOCK_LEAD);
        rj_trace("C: sim-other t=%.3f itime=%.4f base=%.4f flight=%.1fms stime=%.4f pt=%.4f ccf=%.0f\n",
                 time, itime, ent.fpp.cmd_base, (itime - KNOCK_LEAD - ent.fpp.cmd_base) * 1000,
                 ent.first_phys_time, ent.phys_time, (float)clientcommandframe);
    } else if (ent.entnum) {
        // Same lead, same reason: a push the server scheduled for us.  On the
        // explicit window like every other server copy: the open-ended kind
        // read as expired while its due was still ahead and as live once it
        // had passed, and only the entity's removal ever retired it.
        nat = NA_ITIME_EXPLICIT_EXPIRE;
        itime = PM_WorldToCmdTime(itime) + KNOCK_LEAD;
    } else if (ent.created_seq && ent.entnum == 0) {
        float dtime = 0;
        if (ent.s_time)
            dtime = max(itime - ent.s_time, 0);
        if (tf_config.cmd_time && ent.fire_cmd_time > 0) {
            // Same due time the server computes for its copy: the fire
            // command's clock plus the projectile's travel, on the fire
            // command itself when within a server frame.  Matched by window
            // like the server's explicit push, so the two land on the same
            // frame rather than one counted in frames and one in time.
            nat = NA_ITIME_EXPLICIT_EXPIRE;
            if (ent.fpp.index != FPP_ROCKET || RewindFlagEnabled(REWIND_FORWARD_PROJ_SELFKNOCK)) {
                itime = ent.fire_cmd_time + (dtime > SERVER_FRAME_DT ? dtime : 0);
                if (RewindFlagEnabled(REWIND_FORWARD_PROJ_SELFKNOCK) &&
                    ent.phys_forward_end &&
                    impact_time > ent.phys_forward_end)
                    itime = ent.fire_cmd_time + dtime + max(KNOCK_LEAD, ent.self_knock_lead);
            } else {
                // An initial catch-up impact happens before first_phys_time is
                // set on Native. Later radius knocks start at the completed
                // catch-up, which is the receipt-time world clock.
                if (ent.phys_door_fire_time && itime > ent.phys_door_fire_time)
                    dtime = itime - ent.phys_door_fire_time;
                itime = ent.fire_cmd_time + dtime + KNOCK_LEAD;
            }
        } else if (ent.fpp.index == FPP_ROCKET && ktype == KNOCK_RADIUS &&
                   !RewindFlagEnabled(REWIND_FORWARD_PROJ_SELFKNOCK) &&
                   ent.fire_cmd_time > 0 && ent.phys_forward_end &&
                   impact_time <= ent.phys_forward_end) {
            // An ordinary initial radius knock carries a time lead even
            // without stamps. Anchor its provisional delay on the fire command;
            // keep the estimated world due for the blast visibility query.
            nat = NA_ITIME_EXPLICIT_EXPIRE;
            fire_delay = dtime + KNOCK_LEAD;
            seq = ent.created_seq;
            itime = ent.fire_cmd_time + fire_delay;
        } else {
            seq = ent.created_seq;
            itime = dtime;
            if (RewindFlagEnabled(REWIND_FORWARD_PROJ_SELFKNOCK) &&
                ent.phys_forward_end && impact_time > ent.phys_forward_end) {
                seq = 0;
                itime = ent.fire_cmd_time + dtime + max(KNOCK_LEAD, ent.self_knock_lead);
                nat = NA_ITIME_EXPLICIT_EXPIRE;
            } else
                nat = NA_SEQTIME;  // Same as NA_SEQ when itime == 0
        }
    }

    // Our simulation of the flight cannot hit networked entities, so a rocket
    // the server stopped against a player or a brush model flew on in our copy
    // and our blast is measured from further down the path.  Point-blank that
    // is most of the push: the last trace had the two sources eleven units
    // apart and the velocities ninety-five apart.  When the server's copy
    // reaches us it brings the point it actually went off at; take it.
    vector src = '0 0 0';
    if (ent.entnum && ent.knock_org)
        src = ent.knock_org;

    PM_Nudge* n = PM_AddNudgeExplosion(nat, seq, itime, ent, dmg, src, ktype);
    if (n && !n->has_held_schedule && !n->has_authority_ratio) {
        n->fire_delay = fire_delay;
        n->initial_radius = initial_radius;
        if (initial_radius) {
            n->fire_ratio = PM_InitialRadiusRatio(n, ent);
            n->initial_world_time = ent.phys_door_fire_time;
            n->initial_origin = ent.pm_fire_origin;
        }
    }
}

// Match real command durations after the fire boundary, without tying this
// provisional delay to a world estimate that changes on every new snapshot.
static float PM_MatchFireDelay(PM_Nudge* n, float seq) {
    if (seq <= n->seq)
        return FALSE;
    float before = 0, duration = input_timelength, valid = TRUE;
    vector held_angles = input_angles, held_movevalues = input_movevalues;
    float held_buttons = input_buttons, held_impulse = input_impulse;
    float held_servertime = input_servertime;
    for (float frame = n->seq + 1; frame < seq; frame++) {
        if (!getinputstate(frame)) {
            valid = FALSE;
            break;
        }
        before += input_timelength;
        if (before >= n->fire_delay)
            break;
    }
    // Keep the current movement and weapon command intact.
    input_angles = held_angles; input_movevalues = held_movevalues;
    input_timelength = duration; input_buttons = held_buttons;
    input_impulse = held_impulse; input_servertime = held_servertime;
    return valid && before < n->fire_delay && before + duration >= n->fire_delay;
}

float MatchNudge(PM_Nudge* n, float seq, float sitime, float eitime, float slack = 0) {
    if (nudge_expired(n))
        return FALSE;

    switch (n->nat) {
        case NA_SEQ: return seq == n->seq;
        case NA_SEQTIME: return seq == n->seq + floor(n->itime / SERVER_FRAME_DT);
        case NA_ITIME_EXPLICIT_EXPIRE:
            if (n->has_held_schedule)
                return seq > n->queued_after_seq && n->itime <= eitime;
            if (n->fire_delay)
                return PM_MatchFireDelay(n, seq);
            return n->itime > sitime && n->itime <= eitime;
        case NA_ITIME: return (n->itime > sitime - slack) && (n->itime <= eitime);
        default:
            return FALSE;
    }
}

// A rocket of somebody else's, stopping on us the way the server's copy does.
//
// Our simulation cannot hit networked entities, so a direct hit on us used to
// fly straight through: our copy went off somewhere behind us, at a different
// time, and at the range that leaves, the push direction is not slightly wrong
// but arbitrary.  knock_org repairs the source after the fact and can do
// nothing for the flight.
//
// Our own position is the one quantity we know better than anything else here:
// it agrees with the server to eight hundredths of a unit.  So this is the
// collision worth having, and the only one -- another player's position on our
// side is advanced by a frame count and is tens of units from theirs.
//
// Driven by the command chain, not by the projectile's simulation.  Hung off
// the projectile's own steps it asked where we would be up to a hundred
// milliseconds from now -- that advance is for drawing the rocket ahead of the
// last snapshot -- and the only honest answer was our newest position, so the
// sweep degenerated to a static box and reported frac=0.000 with the segment
// already inside it.  A command is an interval we have actually predicted, at
// both ends, and the rocket's position at either end follows from its own
// straight path.
void PP_ForecastOwnedKnocks(float cmd_time);
static void PM_CheckMissileHits(entity ent, vector from_org, float sitime, float eitime) {
    // Cache construction and weapon sync also cover command intervals. Find
    // their impacts before caching movement past them. Error comparisons may
    // replay an older trajectory and must not change the projectile.
    if (!PM_Enabled() || !pengine.player_ent || pmd_norecord)
        return;
    if (eitime <= sitime)
        return;

    PP_ForecastOwnedKnocks(eitime + input_timelength + SERVER_FRAME_DT);
    entity e = findradius(ent.origin, 512);
    while (e) {
        entity next = e.chain;
        // A shot acknowledged before weapon replay has no predicted copy.
        // Discover its own knock before caching this command, independently
        // of the projectile's drawing clock or whether its predraw runs.
        // Forecast through the next command: the native copy can disappear
        // between client frames, before that command discovers its impact.
        // A changed native door leg or position resets this forecast.
        if (e.entnum && e.owner == pengine.player_ent &&
            (e.has_fire_clock || PM_OwnRadiusProjectile(e)))
            Phys_Sim(e, Proj_PhysTime(e, eitime + input_timelength + SERVER_FRAME_DT));
        if (e.entnum && (!e.voided || (e.phys_ended_at && !e.hit_self)) &&
            (e.fpp.index == FPP_ROCKET || e.fpp.index == FPP_INCENDIARY) &&
            e.movetype == MOVETYPE_FLYMISSILE &&
            e.owner != pengine.player_ent && e.has_cmd_base && e.first_phys_time &&
            e.velocity != '0 0 0') {
            // Where the rocket is at this command's two ends, on its own clock.
            float p0 = Proj_PhysTime(e, sitime), p1 = Proj_PhysTime(e, eitime);
            vector a = Proj_OrgAt(e, p0), b = Proj_OrgAt(e, p1);

            float frac;
            if (p1 > e.first_phys_time &&
                Proj_Crosses(a, b, from_org, ent.origin, ent.mins, ent.maxs, &frac)) {
                float hit_at = p0 + (p1 - p0) * frac;
                // Drawing may already have advanced this copy into a wall.
                // A prior player crossing replaces that collision; a crossing
                // beyond it cannot pass through the brush that ended flight.
                if (e.phys_ended_at && hit_at > e.phys_ended_at + 0.0001) {
                    e = next;
                    continue;
                }
                vector hit = a + (b - a) * frac;
                rj_trace("C: self-hit seq=%.0f frac=%.3f span=%.4f->%.4f",
                         (float)pm.seq, frac, sitime, eitime);
                rj_trace(" rocket=%v->%v us=%v->%v hit=%v pt=%.4f\n",
                         a, b, from_org, ent.origin, hit, p0 + (p1 - p0) * frac);
                rj_trace_until_seq = pm.seq + 30;

                e.voided = TRUE;
                e.hit_self = TRUE;
                setorigin(e, hit);
                // Flight may already have scheduled this rocket's blast
                // against the wall behind us. A rocket that stopped on us
                // never reaches that wall, and nothing else
                // retired that nudge -- both fired until the server's filter
                // took them at the ack, a point-blank wall blast on top of the
                // hit for a round trip.
                PM_Nudge* wn = e.nudge;
                if (wn && wn->src == e && wn->src_no == e.entnum &&
                    wn->src_cseq == e.created_seq && !nudge_expired(wn)) {
                    rj_trace("C: self-hit retires sim nudge itime=%.4f\n", wn->itime);
                    wn->nat = NA_NONE;
                    cache_invalidated = TRUE;
                    nudges_added = TRUE;
                }
                PM_AddSimExplosion(hit_at, e);
            }
        }
        e = next;
    }
}

// TODO: This obviously wants to be smarter
static void PM_ApplySentryHits(entity ent, float seq) {
    for (int i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->type != NT_IMPULSE || pm.nudge_fired[i] || !MatchNudge(n, seq, 0, 0))
            continue;
        pm.last_nudge = n->fired_seq = pm.nudge_fired[i] = seq;
        if (seq > nudge_sig_from)
            nudge_sig += seq * nudges.length + i + 1;
        ent.velocity += n->impulse;
        PMD_Knock(n->impulse, n->impulse_moment);
    }
}

static void PM_ApplyNudges(entity ent, float seq, float sitime, float eitime, float slack = 0) {
    if (!have_active_nudges)
        return;

    int matches[PM_NUDGES];
    int count = 0;
    float have_orders = TRUE;
    for (int i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->type == NT_IMPULSE)
            continue;   // applied before movement

        // Anchor on the command the server's blast fires from: the first whose
        // clock reaches the shared due.  Both sides then hold the same number
        // to the bit, so reach is exactly KNOCK_LEAD and there is no boundary
        // for a tie to sit on.  Stable across replays because a command's own
        // clock is.
        if (n->cmd_due && !n->cmd_resolved && eitime >= n->cmd_due) {
            n->itime = eitime + KNOCK_LEAD;
            n->expire_time = n->itime;
            n->cmd_resolved = TRUE;
        }

        if (pm.nudge_fired[i])
            continue;   // already in the state this replay is running from
        if (!MatchNudge(n, seq, sitime, eitime, slack))
            continue;

        matches[count++] = i;
        if (n->type == NT_BLAST && !n->queued_order)
            have_orders = FALSE;
    }

    // Dash runs in PlayerPostThinkAlive, before the pending knocks, whatever
    // is known of them.  Among the knocks only authoritative queue positions
    // can identify server LIFO: slot indices, spawn order and arrival order
    // cannot, so until all are known they keep their provisional order
    // rather than an invented rank.
    for (int j = 1; j < count; j++) {
        int index = matches[j], at = j;
        PM_Nudge* n = &nudges[index];
        while (at > 0) {
            PM_Nudge* before = &nudges[matches[at - 1]];
            float earlier = n->type == NT_DASH && before->type != NT_DASH;
            if (have_orders && n->type == NT_BLAST && before->type == NT_BLAST)
                earlier = n->queued_order > before->queued_order;
            if (!earlier)
                break;
            matches[at] = matches[at - 1];
            at--;
        }
        matches[at] = index;
    }
    for (int j = 0; j < count; j++) {
        int i = matches[j];
        PM_Nudge* n = &nudges[i];
        pm.last_nudge = seq;
        n->fired_seq = seq;
        pm.nudge_fired[i] = seq;
        if (seq > nudge_sig_from)
            nudge_sig += seq * nudges.length + i + 1;
        switch (n->type) {
            case NT_DASH:
                PM_NudgeDash(n, ent);
                break;
            case NT_BLAST: {
                // How much of this command had already elapsed when the blast
                // was due.  Both sides step back by their own copy of it, so a
                // tie that puts them a command apart costs the timing of the
                // push and not its direction.
                float back = max(eitime - n->itime, 0);
                if (n->blast.type == KNOCK_BOUNCE)
                    PM_NudgeBounce(n, ent, back, eitime);
                else
                    PM_NudgeExplosion(n, ent, back, eitime);
                break;
            }
        }
    }
}

// movevars_t as the engine's client fills it: the stats the server publishes
// and the pm_* serverinfo keys, the same cvars the server reads for its own
// copy (PMQC_ServerVars).  Once per server frame received, from main.qc.
void PMQC_ClientVars() {
    pmqc_vars.gravity = getstatf(STAT_MOVEVARS_GRAVITY);
    pmqc_vars.stopspeed = getstatf(STAT_MOVEVARS_STOPSPEED);
    pmqc_vars.spectatormaxspeed = getstatf(STAT_MOVEVARS_SPECTATORMAXSPEED);
    pmqc_vars.accelerate = getstatf(STAT_MOVEVARS_ACCELERATE);
    pmqc_vars.wateraccelerate = getstatf(STAT_MOVEVARS_WATERACCELERATE);
    pmqc_vars.friction = getstatf(STAT_MOVEVARS_FRICTION);
    pmqc_vars.waterfriction = getstatf(STAT_MOVEVARS_WATERFRICTION);
    float step = getstatf(STAT_MOVEVARS_STEPHEIGHT);
    pmqc_vars.stepheight = step ? step : 18;
    pmqc_vars.bunnyspeedcap = serverkeyfloat("pm_bunnyspeedcap", 0);
    pmqc_vars.ktjump = serverkeyfloat("pm_ktjump", 0);
    pmqc_vars.slidefix = serverkeyfloat("pm_slidefix", 0) != 0;
    pmqc_vars.airstep = serverkeyfloat("pm_airstep", 0) != 0;
    pmqc_vars.pground = serverkeyfloat("pm_pground", 0) != 0;
    pmqc_vars.stepdown = serverkeyfloat("pm_stepdown", 0) != 0;
    pmqc_vars.walljump = serverkeyfloat("pm_walljump", 0);
    pmqc_vars.slidyslopes = serverkeyfloat("pm_slidyslopes", 0) != 0;
    pmqc_vars.autobunny = serverkeyfloat("pm_autobunny", 0) != 0;
    pmqc_vars.bunnyfriction = serverkeyfloat("pm_bunnyfriction", 0) != 0;
    string v = serverkey("pm_watersinkspeed");
    pmqc_vars.watersinkspeed = v != "" ? stof(v) : 60;
    v = serverkey("pm_flyfriction");
    pmqc_vars.flyfriction = v != "" ? stof(v) : 4;
    v = serverkey("pm_edgefriction");
    pmqc_vars.edgefriction = v != "" ? stof(v) : 2;
    pmqc_vars.qwedgebox = v == "";
}

// One command, or one half of one, through the QuakeC move the server runs
// for us (share/playermove.qc).  The caller has the doors standing where
// this command meets them (DoorPred_BeginMove); the move traces them as the
// server traces its own.
static void PM_RunQCMove(entity ent, float msec, float dead) {
    // What the server takes from the player: its maxspeed, its gravity
    // multiplier (undefined when the world has none, and then unused).
    pmqc_vars.maxspeed = getstatf(STAT_MOVEVARS_MAXSPEED);
    pmqc_vars.entgravity = pmqc_vars.gravity ? getstatf(STAT_MOVEVARS_ENTGRAVITY) : 1;
    PMQC_Begin(ent, PMQC_TypeFor(ent, dead), pm.waterjump_time);
    PMQC_RunCommand(msec, PMQC_CmdAngles(input_angles), input_movevalues, input_buttons);
    PMQC_Finish(ent);
    pm.waterjump_time = pmqc.waterjumptime;
}

// WPhys_CheckVelocity runs before the server's PreThink, once for the whole
// command. A late launch can exceed this limit until the next command starts.
static void PM_LimitVelocity() {
    PMQC_LimitVelocity(pm.ent, pm.maxvelocity);
}

// PlayerPreThink's movement-side work, once per command as the server runs
// it -- the engine's hook calls PreThink once and leaves the halving of a
// long command to the move. Its clock is world time; PostThink alone uses
// the command clock.
static void RunPlayerPreThink(float paused, float world_time) {
    entity ent = pm.ent;
    if (pstate_pred.tfstate & TFSTATE_FEIGNED) {
        Feign_WaterMove(ent, &pm.waterlevel, &pm.watertype);
    } else {
        if (!(input_buttons & BUTTON_JUMP)) {
            ent.flags |= FL_JUMPRELEASED;
        } else if (!(ent.flags & FL_WATERJUMP)) {
            if (pm.waterlevel >= 2) {
                if (pm.watertype == CONTENT_WATER)
                    ent.velocity.z = 100;
                else if (pm.watertype == CONTENT_SLIME)
                    ent.velocity.z = 80;
                else
                    ent.velocity.z = 50;
            } else if ((ent.flags & FL_ONGROUND) && (ent.flags & FL_JUMPRELEASED)) {
                ent.flags &= ~FL_JUMPRELEASED;
                NB_ConcCapAction(ent, pstate_pred.playerclass,
                                 &pstate_pred.tfstate, world_time,
                                 &pstate_pred.conc_cap_time, kLand);
                if ((pstate_pred.tfstate & TFSTATE_CONC) && pstate_pred.conc_state.mag)
                    Conc_Jump(&pstate_pred.conc_state, ent);
            }
        }
    }
    if (pstate_pred.tfstate & TFSTATE_CONC) {
        // WaterMove sees the fluid level left by the previous move.
        ent.flags &= ~FL_INWATER;
        if (pm.waterlevel)
            ent.flags |= FL_INWATER;
    }
    if (paused)
        ent.velocity = '0 0 0';
}

// Other players, buildings, solid nail grenades.  The server's move is
// blocked by each solid box its movement mask meets, and a CSQC trace meets
// none of them: the engine's network clip hands it brush models alone.  So
// the server lists those near us with the state it acknowledges our commands
// in (Predict_MoveBlockers), and each box stands where that thing was when
// our last acknowledged command ran.  Solid only for the move, so no other
// trace in this VM meets one.
static entity pb_box[MAX_BODIES];   // by place in the list
static float pb_count;
static float pb_t0;   // world time of the state the list came with
static vector pb_us0;   // where we were then
.vector pb_org, pb_vel;
.float pb_air, pb_floor;   // falling, and the floor below where it was listed
// A player's box is carried by the move itself: the player's last command
// repeated from where it was listed (PB_Extend), each step a point of the
// box's path.  Constant velocity carried a player who had let go at full
// speed, and through a wall it was running at.
const float PB_PATH = 32;
.float pb_player, pb_tag;
.vector pb_cmdang, pb_cmdmove;
.float pb_cmdbut, pb_ms;
.vector pb_path[PB_PATH];
.float pb_npath;
.vector pb_pvel;           // the path's newest point's velocity, ground and latch
.float pb_pog, pb_ppmf;
static entity pb_proxy;

// The boxes from the latest state.  A box that moves near us changes what the
// replay would have met, so the cache goes.
static void PB_Sync() {
    vector at = pm.ent.origin;
    float n = pstate_server.num_bodies;
    pb_t0 = pstate_server.server_time - pstate_server.pmove.cmd_clock_skew;
    pb_us0 = pstate_server.pmove.origin;
    for (float k = 0; k < MAX_BODIES; k++) {
        entity b = pb_box[k];
        if (!b) {
            b = spawn();
            b.classname = "pb_box";
            b.solid = SOLID_NOT;
            pb_box[k] = b;
        }
        if (k >= n) {
            if (k < pb_count && vlen(b.pb_org - at) < PB_REACH)
                cache_invalidated = TRUE;
            continue;
        }
        float tag = pstate_server.body_tag[k];
        float air = (tag & PB_AIR) != 0;
        vector org = [pstate_server.body_x[k], pstate_server.body_y[k], pstate_server.body_z[k]];
        vector vel = [pstate_server.body_vx[k], pstate_server.body_vy[k], pstate_server.body_vz[k]];
        vector lo = '-16 -16 -24', hi = '16 16 32';
        if ((tag & PB_HULL) == PB_FEIGN) {
            hi = '16 16 -16';
        } else if ((tag & PB_HULL) == PB_BOX) {
            lo = [pstate_server.body_lx[k], pstate_server.body_ly[k], pstate_server.body_lz[k]];
            hi = [pstate_server.body_hx[k], pstate_server.body_hy[k], pstate_server.body_hz[k]];
        }
        if (k < pb_count && b.pb_org == org && b.pb_vel == vel &&
            b.mins == lo && b.maxs == hi && b.pb_air == air && b.pb_tag == tag &&
            b.pb_cmdang_y == pstate_server.body_yaw[k] * (360 / 65536) &&
            b.pb_cmdmove == [pstate_server.body_fm[k], pstate_server.body_sm[k], 0] &&
            b.pb_ms == pstate_server.body_ms[k])
            continue;
        b.pb_air = air;
        b.pb_tag = tag;
        b.pb_player = (tag & PB_HULL) == PB_PLAYER;
        b.pb_cmdang = [0, pstate_server.body_yaw[k] * (360 / 65536), 0];
        b.pb_cmdmove = [pstate_server.body_fm[k], pstate_server.body_sm[k], 0];
        b.pb_cmdbut = (tag & PB_JUMP) ? BUTTON_JUMP : 0;
        b.pb_ms = pstate_server.body_ms[k];
        b.pb_path[0] = org;
        b.pb_npath = 0;
        b.pb_pvel = vel;
        b.pb_pog = !air;
        b.pb_ppmf = (tag & PB_HELD) ? PMF_JUMP_HELD : 0;
        if (air) {
            tracebox(org, lo, hi, org - '0 0 512', MOVE_NOMONSTERS, b);
            b.pb_floor = trace_endpos.z;
        }
        if ((k < pb_count && vlen(b.pb_org - at) < PB_REACH) || vlen(org - at) < PB_REACH)
            cache_invalidated = TRUE;
        b.pb_org = org;
        b.pb_vel = vel;
        setsize(b, lo, hi);
        setorigin(b, org);
    }
    pb_count = n;
}

static float PB_Overlaps(entity b, entity ent) {
    vector bl = b.origin + b.mins, bh = b.origin + b.maxs;
    vector el = ent.origin + ent.mins, eh = ent.origin + ent.maxs;
    return bl.x < eh.x && bh.x > el.x && bl.y < eh.y && bh.y > el.y &&
           bl.z < eh.z && bh.z > el.z;
}

// A box carried from its listed place into us: the server's move stopped that
// player at us (players block each other both ways), where it first met us,
// and slid it on along us.  Taking it back to where it was listed instead
// reopened the gap it had closed, and the replay walked on into it.  Stop it
// at the face it met us through, judged by the travel of each relative to the
// other since the listing (where both were clear), and keep its travel along
// that face.
static float PB_Axis(vector v, float i) {
    if (i == 0)
        return v.x;
    return i == 1 ? v.y : v.z;
}

static void PB_StopAt(entity b, entity ent) {
    vector r0 = b.pb_org - pb_us0, r1 = b.origin - ent.origin;
    float best = -1, axis = -1, at = 0;
    for (float i = 0; i < 3; i++) {
        float lo0 = PB_Axis(r0 + b.mins, i), hi0 = PB_Axis(r0 + b.maxs, i);
        float di = PB_Axis(r1 - r0, i);
        float el = PB_Axis(ent.mins, i), eh = PB_Axis(ent.maxs, i);
        float f = -1, to = 0;
        if (hi0 <= el) {
            f = di > 0 ? (el - hi0) / di : 2;
            to = el - PB_Axis(b.maxs, i) - 0.03125;
        } else if (lo0 >= eh) {
            f = di < 0 ? (eh - lo0) / di : 2;
            to = eh - PB_Axis(b.mins, i) + 0.03125;
        }
        if (f > best) {
            best = f;
            axis = i;
            at = to;
        }
    }
    if (best < 0)
        return;   // listed in us after all: the caller skips it
    if (axis == 0)
        b.origin_x = ent.origin_x + at;
    else if (axis == 1)
        b.origin_y = ent.origin_y + at;
    else
        b.origin_z = ent.origin_z + at;
}

// The length the path steps by: the player's own commands, at least 10 ms so
// the path reaches far enough; 13 for a player with no command listed.
static float PB_StepMs(entity b) {
    return b.pb_ms ? bound(10, b.pb_ms, 50) : 13;
}

// One more step of a player's path: its last command run by the move on a
// stand-in, from the path's newest point.  The move sees the world and the
// solid CSQC entities only: not the other boxes, which are not solid outside a
// move, and not us -- the carry into us is PB_StopAt's.  Stepping it against
// where the replay had us was tried: one replay's path is the next's, and the
// worst errors in a crowd grew (17 -> 20-31u at 150 ms).
static void PB_Extend(entity b) {
    if (!pb_proxy) {
        pb_proxy = spawn();
        pb_proxy.classname = "pb_proxy";
        pb_proxy.solid = SOLID_NOT;
        pb_proxy.movetype = MOVETYPE_WALK;
    }
    entity e = pb_proxy;
    setsize(e, b.mins, b.maxs);
    e.origin = b.pb_path[b.pb_npath];
    e.velocity = b.pb_pvel;
    e.flags = b.pb_pog ? FL_ONGROUND : 0;
    e.pmove_flags = b.pb_ppmf;
    float held_solid = pm.ent.solid;
    pm.ent.solid = SOLID_NOT;
    float held_max = pmqc_vars.maxspeed, held_grav = pmqc_vars.entgravity;
    // The server moves every class at the scout's (SetMaxSpeed: a class's own
    // speed is its client's input clamp); ours can be anything from 1 up.
    pmqc_vars.maxspeed = PC_SCOUT_MAXSPEED;
    pmqc_vars.entgravity = 1;
    PMQC_Begin(e, PMQC_NORMAL, 0);
    PMQC_RunCommand(PB_StepMs(b), b.pb_cmdang, b.pb_cmdmove, b.pb_cmdbut);
    PMQC_Finish(e);
    pmqc_vars.maxspeed = held_max;
    pmqc_vars.entgravity = held_grav;
    pm.ent.solid = held_solid;
    b.pb_npath++;
    b.pb_path[b.pb_npath] = e.origin;
    b.pb_pvel = e.velocity;
    b.pb_pog = (e.flags & FL_ONGROUND) != 0;
    b.pb_ppmf = e.pmove_flags;
}

// Where the box is dt after the listing.
static vector PB_At(entity b, float dt) {
    if (!b.pb_player) {
        vector o = b.pb_org + b.pb_vel * dt;
        if (b.pb_air)
            o_z = max(b.pb_floor, o_z - 0.5 * pmqc_vars.gravity * dt * dt);
        return o;
    }
    float step = PB_StepMs(b) * 0.001;
    float i = floor(dt / step);
    if (i >= PB_PATH - 1) {
        while (b.pb_npath < PB_PATH - 1)
            PB_Extend(b);
        return b.pb_path[PB_PATH - 1] + b.pb_pvel * (dt - (PB_PATH - 1) * step);
    }
    while (b.pb_npath < i + 1)
        PB_Extend(b);
    vector p0 = b.pb_path[i], p1 = b.pb_path[i + 1];
    return p0 + (p1 - p0) * ((dt - i * step) / step);
}

// Solid for one half: only those this half could reach, each where the
// command's world time t has it -- the engine's prediction moves other players
// forward too, and met a strafing player sooner than a box left where it was.
// The places first, the boxes lit after: a path stepped with one already
// solid would run into it.
static entity pb_lit[MAX_BODIES];
static float pb_nlit;
static void PB_BeginMove(entity ent, float msec, float t) {
    pb_nlit = 0;
    float reach = 128 + vlen(ent.velocity) * msec * 0.002;
    float dt = bound(0, t - pb_t0, 0.3);
    float near[MAX_BODIES];
    for (float i = 0; i < pb_count; i++) {
        entity b = pb_box[i];
        float size = vlen(b.maxs - b.mins) * 0.5;
        if (vlen(b.pb_org - ent.origin) > reach + size + (vlen(b.pb_vel) + 400) * dt)
            continue;   // cannot come near enough, whatever it does
        b.origin = PB_At(b, dt);
        near[i] = vlen(b.origin - ent.origin) <= reach + size;
    }
    for (float i = 0; i < pb_count; i++) {
        if (!near[i])
            continue;
        entity b = pb_box[i];
        // Never one we already stand in: the server cannot have had us there.
        // Listed in us, the box is out of date, and solid it would hold the
        // replay still.
        if (PB_Overlaps(b, ent)) {
            vector carried = b.origin;
            b.origin = b.pb_org;
            if (PB_Overlaps(b, ent))
                continue;
            b.origin = carried;
            PB_StopAt(b, ent);
            if (PB_Overlaps(b, ent))
                b.origin = b.pb_org;
        }
        b.solid = SOLID_BBOX;
        setorigin(b, b.origin);
        pb_lit[pb_nlit++] = b;
    }
}

static void PB_EndMove() {
    for (float i = 0; i < pb_nlit; i++) {
        entity b = pb_lit[i];
        b.solid = SOLID_NOT;
        setorigin(b, b.origin);
    }
    pb_nlit = 0;
}

// One half of a command (at most 50 ms), with the doors standing where this
// command's time has them.  They stand in world coordinates while a ride
// shifts the player into the pusher's snapshot frame; a door within reach of
// a moving lift would be met the shift's worth off, which is left.  A corpse
// (PM_DEAD: no acceleration, friction and gravity still) meets the doors and
// the boxes as anyone does and touches nothing: door_trigger_touch and
// trigger_push_touch reject the dead.
static void RunPlayerPhysicsHalf(float msec, float door_t, vector ride_shift, float dead) {
    entity ent = pm.ent;
    if (DoorPred_Active())
        DoorPred_BeginMove(ent, door_t);
    PB_BeginMove(ent, msec, door_t);
    PM_RunQCMove(ent, msec, dead);
    PB_EndMove();
    if (DoorPred_Active())
        DoorPred_EndMove();
    if (dead)
        return;
    if (DoorPred_Active()) {
        ent.origin -= ride_shift;
        DoorPred_BrushTouches(ent);
        DoorPred_Touch(ent, door_t);
        ent.origin += ride_shift;
    }
    ent.origin -= ride_shift;   // the pads stand in world coordinates
    PM_PushVolumes(ent);
    ent.origin += ride_shift;
}

// A command longer than 50 ms moves in the halves SV_RunCmd made of it, the
// odd millisecond to the second; the doors are clipped per half, as each
// half's move must see the velocity the last left.  `msec` is the command's
// length rounded to whole milliseconds, as the server's hook rounds it.
static void RunPlayerPhysicsStep(float msec, float door_t, vector ride_shift, float dead) {
    if (msec > 50) {
        float first = floor(msec / 2);
        RunPlayerPhysicsStep(first, door_t, ride_shift, dead);
        RunPlayerPhysicsStep(msec - first, door_t, ride_shift, dead);
    } else {
        RunPlayerPhysicsHalf(msec, door_t, ride_shift, dead);
    }
}

static void RunPlayerPhysics(float command_step, vector ride_shift) {
    entity ent = pm.ent;

    PM_LimitVelocity();
    pm.last_vel_z = ent.velocity_z;
    // PreThink uses world time, before PostThink warps onto the command clock;
    // it runs once per command, whatever halves the move is cut into.
    float world_time = pm.interp_t + command_step - pm.clock_skew;
    // STAT_PAUSED also carries native ceasefire, which clears velocity in
    // PreThink while commands and their late concussion launches still run.
    float paused = !game_state.is_spectator &&
        (world_time < pstate_server.pmove.pausetime ||
         game_state.is_ceasefire || getstatf(STAT_PAUSED));
    RunPlayerPreThink(paused, world_time);
    RunPlayerPhysicsStep(floor(input_timelength * 1000 + 0.5), world_time, ride_shift, FALSE);
    // The move's own reading of the fluid, for the next PreThink.
    pm.waterlevel = ent.waterlevel;
    pm.watertype = ent.watertype;
}

// Command-clock corrections change the chain, not the physics duration.
static float PM_CommandStep() {
    float fix = 0;
    if (pstate_server.pmove.cmd_clock_fix_seq &&
        pm.seq == pstate_server.pmove.cmd_clock_fix_seq)
        fix = pstate_server.pmove.cmd_clock_fix;
    // A correction changes the command clock, not elapsed world time. Carry
    // its offset in this lineage too, including cached and prior-state replays.
    pm.clock_skew += fix;
    return Predict_CommandClockEnd(pm.interp_t, input_timelength, fix) - pm.interp_t;
}

// Race: the boundary decision of this lineage's command pm.seq, once each.
// Arming is on the lineage's own chain, built exactly as the server builds
// cmd_clock, so the float comparison is the server's (share/race.qc).
static void PM_RaceBegin() {
    if (pm.race_seq >= pm.seq)
        return;
    pm.race_seq = pm.seq;
    float ph = pm.race_phase;
    if (ph != RACE_HOLD && ph != RACE_ARMED)
        return;
    float fix = 0;
    if (pstate_server.pmove.cmd_clock_fix_seq &&
        pm.seq == pstate_server.pmove.cmd_clock_fix_seq)
        fix = pstate_server.pmove.cmd_clock_fix;
    pm.race_clock = Predict_CommandClockEnd(pm.race_clock, input_timelength, fix);
    float after = Race_PhaseAt(ph, pm.race_armed_at, pm.race_clock);
    if (Race_AdvanceFlags(ph, after) & RACE_ADV_RELEASED) {
        pm.race_ms = 0;
        pm.ent.velocity = '0 0 0';   // as the server's release
    }
    pm.race_phase = after;
}

static void PM_RecordViewBase() {
    if (!pmd_viewpass || pm.seq != clientcommandframe)
        return;
    float fluid;
    PMD_ViewBase(pm.seq - 1, pm.ent.origin, pm.ent.velocity,
                 (pm.ent.flags & FL_ONGROUND) ? 1 : 0,
                 PM_GetWaterLevel(pm.ent.origin, &fluid), pm.riding);
}

// The doors' start of a command: the brush-touch set afresh, and their debug
// lines about it once, the first time it is replayed whole.
static void PM_DoorBeginCommand() {
    dp_debug_seq = 0;
    if (pm.seq > dp_debug_last && pm.seq != clientcommandframe) {
        dp_debug_seq = pm.seq;
        dp_debug_last = pm.seq;
    }
    DoorPred_BeginCommand();
}

// NONE preserves velocity and categorises position without integrating it.
// Native still runs PreThink and PostThink for each command in this state.
static void RunFrozenMovement(float endframe) {
    entity ent = pm.ent;
    vector held_angles = input_angles, held_movevalues = input_movevalues;
    float held_timelength = input_timelength, held_buttons = input_buttons;
    float held_impulse = input_impulse, held_servertime = input_servertime;

    while (pm.seq <= endframe) {
        if (!getinputstate(pm.seq))
            break;
        // A race hold releases at the top of the command, before PreThink;
        // the walking loop runs this command (measured bit-exact, P6).
        PM_RaceBegin();
        if (pm.race_phase == RACE_RUNNING)
            break;
        PM_RecordViewBase();
        float step = PM_CommandStep();
        float world_time = pm.interp_t + step - pm.clock_skew;
        PM_LimitVelocity();
        if (pstate_server.pmove.deadflag == DEAD_NO) {
            float paused = world_time < pstate_server.pmove.pausetime ||
                game_state.is_ceasefire || getstatf(STAT_PAUSED);
            RunPlayerPreThink(paused, world_time);
        } else if (pstate_server.pmove.deadflag >= DEAD_DEAD &&
                   (ent.flags & FL_ONGROUND)) {
            Corpse_Slow(ent);
        }
        // The server runs the move for a MOVETYPE_NONE player too: no
        // physics, but it categorises the position -- the ground, which a
        // door moving away takes with it, and the fluid -- and touches the
        // triggers there.  The same halves and door poses as the living move.
        float held_movetype = ent.movetype;
        ent.movetype = MOVETYPE_NONE;
        PM_DoorBeginCommand();
        RunPlayerPhysicsStep(floor(input_timelength * 1000 + 0.5), world_time, '0 0 0', FALSE);
        ent.movetype = held_movetype;
        pm.waterlevel = ent.waterlevel;
        pm.watertype = ent.watertype;
        // NONE skips physics, but native PostThink still updates living
        // concussion state and drains launches after the move. Preserve their
        // velocity until a following command's PreThink action changes it.
        // A clock correction can leave a tick due before command start;
        // Native still runs it at command end.
        if (pm.seq != clientcommandframe) {
            if (game_state.is_alive && (pstate_pred.tfstate & TFSTATE_CONC))
                Conc_Update(&pstate_pred.conc_state, ent,
                            pm.interp_t + step);
        }
        PM_CheckMissileHits(ent, ent.origin, pm.interp_t, pm.interp_t + step);
        if (pm.seq != clientcommandframe) {
            PM_ApplyNudges(ent, pm.seq, pm.interp_t, pm.interp_t + step, 0);
            PMD_Record(pm.seq, ent.origin, ent.origin, ent.velocity,
                       (ent.flags & FL_ONGROUND) ? 1 : 0, pm.waterlevel, nudge_sig);
        }
        pm.interp_t += step;
        pm.seq++;
    }
    input_angles = held_angles;
    input_movevalues = held_movevalues;
    input_timelength = held_timelength;
    input_buttons = held_buttons;
    input_impulse = held_impulse;
    input_servertime = held_servertime;
}

static void RunDeadMovement(float endframe) {
    entity ent = pm.ent;
    float held_movetype = ent.movetype;
    float held_solid = ent.solid;
    float held_buttons = input_buttons;
    vector held_movevalues = input_movevalues;
    vector held_angles = input_angles;
    float held_timelength = input_timelength;
    float held_impulse = input_impulse, held_servertime = input_servertime;

    ent.movetype = MOVETYPE_TOSS;
    ent.solid = SOLID_NOT;
    pm.waterjump_time = 0;
    input_buttons = 0;
    input_movevalues = '0 0 0';
    while (pm.seq <= endframe) {
        if (!getinputstate(pm.seq))
            break;
        PM_RecordViewBase();
        float step = PM_CommandStep();
        vector moved_from = ent.origin;
        // A lethal crush is announced for the new death generation too.
        if (pm.seq != clientcommandframe)
            PM_ApplyDoorPush(ent, pm.seq);
        PM_LimitVelocity();
        // Fetch the recorded duration while suppressing movement and jump
        // input, as the server does for the dead player.
        input_buttons = 0;
        input_movevalues = '0 0 0';
        float door_t = pm.interp_t + step - pm.clock_skew;
        // PlayerDeathThink, from PreThink once per command: a grounded corpse
        // past the dying animation slows.
        if (pstate_server.pmove.deadflag >= DEAD_DEAD && (ent.flags & FL_ONGROUND))
            Corpse_Slow(ent);
        PM_DoorBeginCommand();
        RunPlayerPhysicsStep(floor(input_timelength * 1000 + 0.5), door_t, '0 0 0', TRUE);
        if (pm.seq != clientcommandframe) {
            if (DoorPred_Active())
                DoorPred_DebugShown(pm.seq, ent.origin);
            float fluid;
            PMD_Record(pm.seq, moved_from, ent.origin, ent.velocity,
                       (ent.flags & FL_ONGROUND) ? 1 : 0,
                       PM_GetWaterLevel(ent.origin, &fluid), nudge_sig);
        }
        pm.interp_t += step;
        pm.seq++;
    }

    ent.movetype = held_movetype;
    ent.solid = held_solid;
    input_buttons = held_buttons;
    input_movevalues = held_movevalues;
    input_angles = held_angles;
    input_timelength = held_timelength;
    input_impulse = held_impulse;
    input_servertime = held_servertime;
}

// What the replay saw of the command still being built, for the exact-time eye
// (fopm_lerpmove 1): its length as the engine has it so far, and as the replay
// ran it.  And the length of each command completed, by sequence.
static float pm_pend_seen, pm_pend_ms, pm_pend_len;
static float pm_len_ms[64], pm_len_seq[64];

// End state:
//   pmsd.seq --> endframe + 1
static void PM_RunMovement(PMS_Data* pmsd, float endframe) {
    entity ent = pm.ent;
    // Error replays must not discover impacts or mutate projectile state.
    pm_final_pass = FALSE;
    if (endframe == clientcommandframe)
        if (!pmd_norecord)
            pm_final_pass = TRUE;
    nudge_sig = 0;

    // This runs several times per frame (rendering, error measurement, debug
    // graphs), so it must be idempotent.  The conc paths below now advance
    // bookkeeping -- the stumble schedule, its PRNG stream, and the conc
    // tfstate bits -- so snapshot all of it and put it back.  The velocity a
    // stumble imparts is the output and deliberately survives.
    //
    // Resume the concussion state that produced this lineage's velocity,
    // rather than replaying its remaining commands with the snapshot's state.
    ConcState saved_conc      = pstate_pred.conc_state;
    int saved_prng_conc       = pstate_pred.prng_base[PRNG_CONC];
    float saved_tfstate       = pstate_pred.tfstate;
    float saved_conc_cap_time = pstate_pred.conc_cap_time;

    // The error pass can stop at the authoritative command itself. A cache
    // beyond its target must restart from the snapshot; no input is due when
    // the chosen state already ends on that command.
    if (pmsd == &pm_c && (endframe == pmsd->server_seq || endframe < pmsd->seq - 1))
        pmsd = &pm_s;
    if (endframe == pmsd->seq - 1) {
        PM_ActivatePMS(pmsd);
        return;
    }
    // Nothing continues from a state that ran the command still being built:
    // it ran with the length that command had then, and a replay resumed past
    // it never runs it as it was sent.  PM_SyncTo's change of lineage sees to
    // that for the living; a corpse, a classless player and a client with
    // weapon prediction off have no such call.
    static float ran_ccf;   // clientcommandframe when the running state was run
    if (pm.active_pmsd != pmsd || pm.seq > endframe || pm.seq > ran_ccf) {
        ASSERTF_GE(endframe, pmsd->seq - 1);
        PM_ActivatePMS(pmsd);
    }
    ran_ccf = clientcommandframe;

    // A previous replay can have reached a brush contact or an unfeign that
    // the latest snapshot does not contain. Resume its own feign state.
    if (pm.feign_tfstate & TFSTATE_FEIGNED) {
        pstate_pred.tfstate &= ~(TFSTATE_FEIGNED | TFSTATE_CANT_MOVE);
        pstate_pred.tfstate |= pm.feign_tfstate;
    } else {
        pstate_pred.tfstate &= ~TFSTATE_FEIGNED;
        if (pstate_server.tfstate & TFSTATE_FEIGNED) {
            pstate_pred.tfstate &= ~TFSTATE_CANT_MOVE;
            pstate_pred.tfstate |= pm.feign_tfstate & TFSTATE_CANT_MOVE;
        }
    }
    float movement_tfstate = pstate_pred.tfstate;
    float frozen = !game_state.is_spectator &&
        ((pstate_server.movetype == MOVETYPE_NONE &&
          !(pstate_server.tfstate & TFSTATE_FEIGNED)) ||
         ((pm.feign_tfstate & TFSTATE_FEIGNED) && ent.movetype == MOVETYPE_NONE));

    // A lineage that already left the race hold walks, whatever the
    // acknowledged movetype still says.
    if (frozen && pm.race_phase == RACE_RUNNING)
        frozen = FALSE;
    // The server's move picks by movetype before health (PMQC_TypeFor): a
    // player with no class yet has none and is noclip, not a corpse.
    float flying = pstate_server.movetype == MOVETYPE_NOCLIP ||
                   pstate_server.movetype == MOVETYPE_FLY;
    if (!frozen && !game_state.is_spectator && !game_state.is_alive && !flying) {
        RunDeadMovement(endframe);
        if (pstate_pred.tfstate & TFSTATE_FEIGNED)
            pm.feign_tfstate = pstate_pred.tfstate & (TFSTATE_FEIGNED | TFSTATE_CANT_MOVE);
        pstate_pred.tfstate = saved_tfstate;
        return;
    }

    pstate_pred.conc_state = pm.conc_state;
    pstate_pred.prng_base[PRNG_CONC] = pm.conc_prng;
    pstate_pred.tfstate = (movement_tfstate & ~(TFSTATE_CONC | TFSTATE_CONC_CAP)) |
                         pm.conc_tfstate;
    pstate_pred.conc_cap_time = pm.conc_cap_time;

    ASSERTF_GT(pm.seq, 0);

    if (frozen) {
        RunFrozenMovement(endframe);
        if (pm.race_phase == RACE_RUNNING)
            frozen = FALSE;   // released inside: walk on from pm.seq
    }

    while (!frozen && pm.seq <= endframe) {
        if (!getinputstate(pm.seq))
            break;
        PM_RaceBegin();
        float race_msec = Race_CommandMsec();

        PM_RecordViewBase();

        // The chain is an estimate of the world clock, and the server corrects
        // it as it wanders.  A correction is announced before the command it
        // applies to, so we fold the same amount into the same place and our
        // chain stays identical to theirs.
        float step = PM_CommandStep();

        // We have to apply this on the leading edge since INPUT_FRAME
        // modifications do not occur until the frame is finalized.
        if (pm.seq == clientcommandframe) {
            PM_InputFrame();
            pm_pend_seen = TRUE;
            pm_pend_len = input_timelength;
            pm_pend_ms = floor(input_timelength * 1000 + 0.5);
        } else {
            pm_len_ms[pm.seq & 63] = floor(input_timelength * 1000 + 0.5);
            pm_len_seq[pm.seq & 63] = pm.seq;
        }

        vector pm_moved_from = ent.origin;
        if (pm.seq != clientcommandframe) {
            PM_ApplySentryHits(ent, pm.seq);
            PM_ApplyDoorPush(ent, pm.seq);
        }

        // On a pusher: run the command where the snapshot has it.  Unknown
        // (no position for this snapshot) is the old behaviour, not a guess.
        if (pm.riding && !PM_RideFrameKnown())
            pm.riding = FALSE;
        vector ride_at = pm_ride_msg.at;
        vector ride_shift = pm.riding ? ride_at - PM_RidePos(pm.interp_t) : '0 0 0';
        ent.origin += ride_shift;
        PM_DoorBeginCommand();
        RunPlayerPhysics(step, ride_shift);
        if (pm.riding && (ent.flags & FL_ONGROUND) &&
            fabs(ent.origin_z - ride_at_z - pm.ride_hz) > 1)
            pm.riding = FALSE;   // stood on something else: off it
        ent.origin -= ride_shift;

        // Each native physics step collides and touches doors at this command's
        // world instant. Save the final boundary shown for the whole command.
        if (DoorPred_Active()) {
            if (pm.seq != clientcommandframe)
                DoorPred_DebugShown(pm.seq, ent.origin);
        }

        // Alive PostThink updates concussion before dash and the knock drain.
        // A stumble transforms horizontal velocity, so these cannot commute.
        // As in Native, consume a due tick even if command start is past it.
        if (pm.seq != clientcommandframe && (pstate_pred.tfstate & TFSTATE_CONC))
            Conc_Update(&pstate_pred.conc_state, ent,
                        pm.interp_t + step);

        float feign_stop = (pstate_pred.tfstate & TFSTATE_FEIGNED) &&
                          (pstate_pred.tfstate & TFSTATE_CANT_MOVE) &&
                          !(pm.feign_tfstate & TFSTATE_CANT_MOVE);
        if (feign_stop) {
            // FO_HandleTFStateUpdate clears velocity after ConcUpdate, but
            // before the late knock/grenade drain and projectile crossings.
            ent.velocity = '0 0 0';
        }
        PM_CheckMissileHits(ent, pm_moved_from, pm.interp_t, pm.interp_t + step);

        if (pm.seq != clientcommandframe) {
            float slack = 0;
            PM_ApplyNudges(ent, pm.seq, pm.interp_t, pm.interp_t + step, slack);
        }

        if (pstate_pred.tfstate & TFSTATE_FEIGNED) {
            pm.feign_tfstate = pstate_pred.tfstate & (TFSTATE_FEIGNED | TFSTATE_CANT_MOVE);
        }
#if RJ_TRACE
        {
            RJ_Shown* sh = &rj_shown[pm.seq % RJ_NSHOWN];
            sh->seq = pm.seq;
            sh->org = ent.origin;
            sh->vel = ent.velocity;
        }
#endif
        // Not the newest frame: its nudges are deliberately deferred a frame,
        // and the cache means this pass can be the last one that touches it,
        // so recording it would journal a frame with its pushes left out.
        // The engine's player physics leaves .waterlevel alone, so take it
        // from the world rather than the entity.
        if (pm.seq != clientcommandframe && pm.race_phase == RACE_RUNNING)
            pm.race_ms += race_msec;
        if (pm.seq != clientcommandframe) {
            float wtype;
            PMD_Record(pm.seq, pm_moved_from, ent.origin, ent.velocity,
                       (ent.flags & FL_ONGROUND) ? 1 : 0,
                       PM_GetWaterLevel(ent.origin, &wtype), nudge_sig);
        }

        // The carry, after the record: the server journals the command before
        // the physics that moves its riders.  Only while standing on it -- the
        // engine carries grounded riders, and a jump leaves the pusher to
        // move under us, which the frame shift above already accounts for.
        if (pm.riding && (ent.flags & FL_ONGROUND))
            ent.origin += PM_RidePos(pm.interp_t + step) - PM_RidePos(pm.interp_t);

        pm.seq++;
        pm.interp_t += step;
    }

    // Add in anything that was applied after (for low packet rate protocols)
    if (!frozen)
        input_angles = view_angles;

    pm.conc_state = pstate_pred.conc_state;
    pm.conc_prng = pstate_pred.prng_base[PRNG_CONC];
    pm.conc_tfstate = pstate_pred.tfstate & (TFSTATE_CONC | TFSTATE_CONC_CAP);
    pm.conc_cap_time = pstate_pred.conc_cap_time;

    pstate_pred.conc_state            = saved_conc;
    pstate_pred.prng_base[PRNG_CONC]  = saved_prng_conc;
    pstate_pred.tfstate               = saved_tfstate;
    pstate_pred.conc_cap_time         = saved_conc_cap_time;

}

static void PM_LerpReset();
static void PM_LerpShift(vector d);

static void PM_SetEnabled(float enabled) {
    pengine.pm_enabled = enabled;

    PM_Refresh();

    if (!enabled)
        return;

    pm.errortime = pm.steptime = pm.errorspan = 0;
    pm.step_oldz = pm.step_prevz = pm.ent.origin_z;
    PM_LerpReset();
}

// How long to glide a correction out over, by how big it is.
//
// A flat span trades a rare yank for a constant lag: the errors that actually
// happen are a tenth of a unit and ought to snap, and stretching those leaves
// the view permanently behind where the player is.  What wants a glide is the
// rare large one -- a push landing a command apart from the server's because
// the two anchors were sampled three and a half seconds apart and the skew
// drifted a few milliseconds in between.  That residual is not further
// reducible without re-anchoring the per-viewer path, so it is a thing to
// absorb rather than chase, and one command of a 770 u/s push integrated over
// the replay is seventy units however near the miss was.
//
// So scale it: small errors keep the old snap, and the span only grows for
// something worth hiding.  The view trails the true position while it glides
// and shots come from the eye, so this is paid for in aim -- which is why it
// buys nothing for the errors that do not need it.
static float ErrorSpan(vector err) {
    static float kDefault = 25 * MSEC;
    static float kMax = 150 * MSEC;
    static float kPerUnit = 2 * MSEC;

    if (CVARF(fopm_errortime))
        return min(CVARF(fopm_errortime), kMax);

    return bound(kDefault, vlen(err) * kPerUnit, kMax);
}

static void PM_UpdateError() {
    entity ent = pm.ent;
    pmd_norecord++;

    // A life boundary, not just a dead player.  Death runs its own physics on
    // the body -- an upward kick, or a gib velocity outright -- and the frame
    // that reports it still reads as alive here, so the kick went into the
    // lerp as a nine-unit correction before the flag caught up.  Nothing
    // across a boundary is a correction to anything we showed.
    static float err_spawn_gen;
    float life_changed = (err_spawn_gen != game_state.spawn_gen);
    err_spawn_gen = game_state.spawn_gen;

    ent.owner = edict_num(player_localentnum);
    if (CVARF(fopm_noerror) || !game_state.is_alive || life_changed ||
        (clientcommandframe == pstate_server.seq + 1)) {
        pm.error = '0 0 0';
        pm.errortime = 0;
        pm.errorspan = 0;
        pmd_norecord--;
        return;
    }

    // The saved prior is a mid-prediction state from the previous update.  A
    // nudge added since then may land before it, so it can't be replayed in;
    // start from the raw previous state instead so the prior and the new
    // prediction contain the same pushes and only real mismatch remains.
    static PMS_Data last;
    if (nudges_added || last.server_seq != pm_s.server_seq - 1)
        last = pm_so;
    nudges_added = FALSE;

    // Run prior prediction to present.  Nudge expiry is judged against the
    // previous update's frame and time, as it was when this prediction was
    // shown.  This update may already have expired a nudge whose push it is
    // the first to carry -- an immediate self-knock, or the update after a
    // lost one -- and replaying without it reports the whole knock as a
    // correction that never happened on screen.
    // have_active_nudges was recomputed against this update above and may
    // already be false for the same reason, which would skip nudges entirely.
    float held_seq = pstate_server.seq, held_time = pstate_server.server_time;
    float held_active = have_active_nudges;
    if (pm_prev_update_seq) {
        pstate_server.seq = pm_prev_update_seq;
        pstate_server.server_time = pm_prev_update_time;
        have_active_nudges = TRUE;
    }
    // Commands before the prior's own start are already integrated into it, so
    // the new prediction replaying them is not a difference between the two.
    // That start is the command the prior state was saved at, not the server
    // frame it descends from; the two are several commands apart and using the
    // latter counted every push the server had not acknowledged yet.
    nudge_sig_from = last.seq - 1;
    PM_RunMovement(&last, clientcommandframe);
    float prior_sig = nudge_sig;
    pstate_server.seq = held_seq;
    pstate_server.server_time = held_time;
    have_active_nudges = held_active;
    vector err = ent.origin;

    // Repeat with updated state.
    PM_RunMovement(SimPMSD(), clientcommandframe - 2);
    float new_sig = nudge_sig;
    PM_SavePMS(&last);  // Save at -2 to replay nudges going into -1
    PM_RunMovement(SimPMSD(), clientcommandframe);
    new_sig += nudge_sig;
    nudge_sig_from = 0;

    // New nudges can result in small errors on replay due to timeshift, we
    // could backdate all the nudges and recompute the world but as a first
    // simpler pass let's just filter them out.
    //
    // The frame test only catches a push that landed on the command just gone.
    // It misses the handover, where the server's copy of a projectile arrives
    // several commands after we predicted its blast and replaces the nudge in
    // place: the two replays then straddle the swap and disagree by a whole
    // command of knock velocity, four units at a typical rocket.  Nothing moved
    // on screen, so feeding that into the lerp is pure judder.  Comparing which
    // pushes each replay applied catches it whatever the reason: if they did
    // not carry the same set, the difference between them is not a correction.
    float liveness_moved = (int)(pm_prev_update_seq &&
                            PM_NudgeLivenessDiffers(pm_prev_update_seq, pm_prev_update_time));
    // 1 a push landed on the command just gone, 2 the two replays applied
    // different pushes, 4 a nudge was live for one of them and expired for the
    // other.  Reported as a set so a trace says which rule earned its keep.
    float filtered = (pm.last_nudge == clientcommandframe - 1) |
                     ((prior_sig != new_sig) * 2) |
                     (liveness_moved * 4);
    err -= ent.origin;
    vector raw = err;
    if (filtered)
        err = '0 0 0';

    // The frames where the two replays agree are the overwhelming majority and
    // they all say the same thing, so a line each buries the handful that do
    // not.  Report a frame only when the difference is large enough to be worth
    // reading, and carry the rest as a count so the denominator is not lost.
    if (servercommandframe < rj_trace_until_seq) {
        rj_err_n++;
        rj_err_filt += !!filtered;
        if (vlen(raw) > RJ_ERR_NOTABLE) {
            rj_trace("C: err scf=%.0f ccf=%.0f err=%.2f %v filtered=%.0f/%.2f",
                     servercommandframe, clientcommandframe, vlen(err), err, filtered, vlen(raw));
            rj_trace(" sig=%.0f/%.0f lastnudge=%.0f acc=%.2f\n",
                     prior_sig, new_sig, pm.last_nudge, vlen(pm.error));
        } else if (vlen(raw) > rj_err_max) {
            rj_err_max = vlen(raw);      // the largest we did not report
            rj_err_max_scf = servercommandframe;
        }

        if (rj_err_n >= RJ_ERR_EVERY) {
            rj_trace("C: err-quiet n=%.0f filtered=%.0f max=%.2f@scf=%.0f\n",
                     rj_err_n, rj_err_filt, rj_err_max, rj_err_max_scf);
            rj_err_n = rj_err_filt = rj_err_max = rj_err_max_scf = 0;
        }
    }


    float nerr = vlen(err);
    if (nerr > 64) {  // teleport
        pm.error = '0 0 0';
        pm.errortime = 0;
        pm.errorspan = 0;
    } else { // figure out the error amount, and add it to accumulated lerp
        if (pm.errorspan > 0)
            pm.error *= max(pm.errortime - time, 0) / pm.errorspan;
        pm.error += err;
        // The eye lerps between samples of the lineage just replaced, and
        // the error already carries the view back to it: counted twice, a
        // correction threw the view its whole size the wrong way first.
        PM_LerpShift(err);
        // The step smoothing's references are heights on that lineage too:
        // left there, a correction upward reads as a step climbed and the
        // view is pulled down for it a second time.
        pm.step_oldz -= err_z;
        pm.step_prevz -= err_z;

        if (vlen(pm.error) > 1) {
            pm.errorspan = ErrorSpan(pm.error);
            pm.errortime = time + pm.errorspan;
        } else {
            pm.error = '0 0 0';
            pm.errortime = 0;
            pm.errorspan = 0;
        }
    }
    pmd_norecord--;
}

DEFCVAR_FLOAT(v_deathtilt, 1);

// ezQuake-style adaptive lerp of the eye (cl_pred.c:CL_LerpMove).
//
// Keeps three (time, origin) samples taken at *complete* input frames and
// interpolates between them using a self-tuning latency offset.  The offset is
// servoed every frame -- clamped up if we run past the newest sample, clamped
// down if we fall behind the oldest, otherwise allowed to drift down slowly --
// so the lerp fraction essentially never saturates and the camera translates at
// a constant rate regardless of how input frames land relative to video frames.
//
// Samples come from the last COMPLETE frame, never the pending one: the engine
// recomputes the pending frame's msec from realtime on every getinputstate(),
// so a sample taken through it would be timestamped against a value that keeps
// moving.
//
// View only.  pm.ent.origin stays replayed through the pending frame so weapon
// prediction, tracelines and spawn positions are unaffected.
// Measured ~10x lower roughness than the direct replay (0.1 -> 0.01) with
// catch-up falling from 3-5 to 1.0, i.e. the stall-and-spike pairs disappear.
// Costs the eye a command's latency -- see "lerp lat" in fopm_smooth_status.
//
// fopm_lerpmove 2 is this lerp.  1, the default -- and what a config saved
// with the lerp switched on holds -- is the eye at the frame's own time
// (PM_ExactEye): the direct replay with its two causes of stalls mended, no
// lerp behind it.  At cl_netfps 77, roughness over steady frames 0.05 against
// the lerp's 0.18-0.32 at 300 fps, 0.03-0.04 against 0.07-0.10 at 144, without
// the 13-15 ms the lerp holds the eye back; stair step-ups rise at the step
// smoothing's own 4u a frame under either.  0 is the direct replay.
DEFCVAR_FLOAT(fopm_lerpmove, 1);



// The servo settles around one input-frame interval (~12.5ms at 77Hz), which
// is the minimum that guarantees two samples bracketing simtime.  Two attempts
// to get below it were measured and both failed the same way -- by trading a
// steady offset for occasional large ones:
//
//   Bleeding latency off faster (x50+): bought ~1ms, took roughness 10x worse
//   and climbed catch-up.  The servo just clamps more, and a clamp is a stall.
//
//   Extrapolating past the newest sample along its velocity (5ms): bought 5.5ms
//   and held mean roughness at 0.05, but catch-up went 1.0 -> 3-8.  Overshoot
//   corrects when the real sample lands, and that correction is a large
//   single-frame displacement.
//
// catch-up is the constraint to protect: perception is dominated by the worst
// frame, not the average one, so a rare 8x spike reads worse than a uniform
// 12.5ms of latency.  The floor is honest -- lower it by raising cl_netfps
// (which shrinks the sample interval itself), not by predicting past it.
static const float kLerpMaxLat = 0.05;
static const float kLerpTeleport = 100;  // inter-sample jump treated as discontinuity

static struct {
    float t[3];
    vector o[3];
    float w[3];     // the world clock each sample was predicted to
    float last_seq, lat, newframe, valid;
    float maxlat;   // latency ceiling
} lm;

static void PM_LerpReset() {
    lm.valid = lm.lat = lm.newframe = 0;
    lm.last_seq = -1;
    lm.maxlat = kLerpMaxLat;
}

// Moves the samples onto the lineage that replaced theirs.
static void PM_LerpShift(vector d) {
    lm.o[0] -= d;
    lm.o[1] -= d;
    lm.o[2] -= d;
}

static void PM_LerpSample() {
    float seq = clientcommandframe - 1;
    if (seq == lm.last_seq || seq <= pstate_server.seq)
        return;

    PM_RunMovement(SimPMSD(), seq);
    vector o = pm.ent.origin;

    // Teleport/respawn: lerping across it would slide the camera through the
    // world, so drop the history and restart.
    if (lm.valid && vlen(o - lm.o[0]) > kLerpTeleport)
        PM_LerpReset();

    lm.t[2] = lm.t[1]; lm.t[1] = lm.t[0]; lm.t[0] = cltime;
    lm.o[2] = lm.o[1]; lm.o[1] = lm.o[0]; lm.o[0] = o;
    lm.w[2] = lm.w[1]; lm.w[1] = lm.w[0]; lm.w[0] = pm.interp_t - pm.clock_skew;

    lm.last_seq = seq;
    lm.maxlat = kLerpMaxLat;
    lm.newframe = TRUE;
    if (lm.valid < 3)
        lm.valid++;
}

// Spectating needs a different tool than the pmove path.  That servo is a
// jitter buffer: it reconstructs motion from a *stepped* signal by holding
// back and interpolating between discrete updates.  The spectator position is
// already dense -- the engine interpolates it -- but noisy, so there are no
// steps to bridge and delaying it just adds lag without removing the shake.
// Widening the buffer measurably did not help.
//
// A noisy continuous signal wants a low-pass instead: follow the target with
// a fixed time constant, so high-frequency shake is attenuated while real
// motion still comes through a beat later.
// Shortest way round, so yaw crossing 180 does not spin the camera.  Loops
// rather than a single test: one subtraction only normalises a delta already
// inside +-540, and spec_ang can be arbitrarily stale after a switch.
static float AngleDelta(float cur, float target) {
    float d = target - cur;
    while (d > 180)  d -= 360;
    while (d < -180) d += 360;
    return d;
}

// Beyond this in a single frame it is a spectate switch or a teleport, not
// someone turning -- interpolating across it swings the camera the long way.
const float kSpecAngSnap = 60;

float spec_have;
vector spec_eye;
vector spec_ang;
float spec_outlier;   // consecutive frames the incoming sample looked wrong

// The spectator view, smoothed.
//
// The engine's own camera is already interpolated per frame, so there is
// nothing to reconstruct: delaying it cannot reduce roughness (shifting a
// sequence leaves every frame-to-frame delta unchanged) and interpolating it
// only recovers detail a stepped source would have lost.  A low-pass is the
// one mechanism that actually smooths, and it pays for it in lag.
//
// Earlier versions here inferred timing they did not need -- an adaptive
// jitter buffer, a time-based delay, a whole-frame ring -- and each measured
// identical to doing nothing, because none of them filtered.
DEFCVAR_FLOAT(fopm_spec_lerp, 1);     // master switch
DEFCVAR_FLOAT(fopm_spec_filter, 0.05);  // low-pass time constant, seconds

// Turn rate, deg/sec, at which the filter runs twice as fast.
//
// A flick is a deliberate fast turn, not a discontinuity, so it never trips
// the teleport snap -- the filter simply rounds it off and the camera
// undershoots where the player actually looked.  Rather than lower tau
// globally and lose the smoothing everywhere, scale it by how fast the aim is
// moving:
//
//     tau_eff = tau / (1 + (turn/flick)^2)
//
// Continuous and monotonic, with no threshold to cross -- an earlier version
// ramped between two cutoffs and the knees at each end made the response step,
// which is the chop.  Here the filter simply gets progressively quicker the
// faster the player turns, and never fully stops filtering.
DEFCVAR_FLOAT(fopm_spec_flick, 1500);

vector spec_raw_eye, spec_raw_ang;    // last accepted sample, for outlier tests
float spec_last_t;

// Flick detection runs at server rate, not render rate.  A render frame is a
// few ms with jittery timing, so dividing a small angular delta by it
// amplifies that jitter -- which is how a steady 700 deg/sec turn read as
// 5000.  Server frames are ~13ms and regularly spaced, so the same absolute
// timing error matters far less and the larger delta carries more signal.
vector spec_sv_ang;
float spec_sv_t, spec_sv_seq, spec_turn;

// TRUE if it took over the view.
float PM_SpecView() {
    // Must actually be spectating.  !PM_Enabled() alone is not enough: it is
    // also true for a live player with pmove off, and for a dead one -- and
    // taking their view over freezes it in place.
    //
    // player_localentnum <= 32 means we are viewing from a real player, the
    // same test TrackingPlayer() makes in main.qc (which compiles later).
    if (!CVARF(fopm_spec_lerp) || !game_state.is_spectator || PM_Enabled() ||
        player_localentnum > 32) {
        spec_have = FALSE;
        return FALSE;
    }

    // Read before we write: the engine establishes the view each frame before
    // calling CSQC_UpdateView, so this is its value and not our last one.  It
    // is the eye already, so no STAT_VIEWHEIGHT is wanted.
    vector target = getviewprop(VF_ORIGIN);
    vector aim = getviewprop(VF_ANGLES);

    float first = !spec_have;

    if (servercommandframe != spec_sv_seq) {
        float sdt = cltime - spec_sv_t;
        if (spec_sv_seq && sdt > 0)
            spec_turn = (fabs(AngleDelta(spec_sv_ang.y, aim.y)) +
                         fabs(AngleDelta(spec_sv_ang.x, aim.x))) / sdt;

        spec_sv_seq = servercommandframe;
        spec_sv_ang = aim;
        spec_sv_t = cltime;
    }

    // cltime, not frametime.  frametime is the limiter's idealised output and
    // can arrive as ~0, which the old max(frametime, 0.0001) floor turned into
    // a 5000 deg/sec reading from a half-degree step -- a phantom flick that
    // opened the filter and juddered.
    float dt = cltime - spec_last_t;
    spec_last_t = cltime;
    if (dt <= 0)
        dt = frametime;
    dt = bound(0.001, dt, 0.25);

    // Against the last raw sample, not the rendered one: the rendered one
    // legitimately trails, and calling that a discontinuity would snap
    // constantly.
    float big = !first &&
                (vlen(target - spec_raw_eye) > kLerpTeleport ||
                 fabs(AngleDelta(spec_raw_ang.y, aim.y)) > kSpecAngSnap ||
                 fabs(AngleDelta(spec_raw_ang.x, aim.x)) > kSpecAngSnap);

    spec_outlier = big ? spec_outlier + 1 : 0;

    // A spectate switch persists; a single bad sample does not.  Believing the
    // first one flashed to the garbage and back, so hold instead and only
    // accept the jump once it repeats.
    if (first || spec_outlier >= 2) {
        spec_raw_eye = spec_eye = target;
        spec_raw_ang = spec_ang = aim;
        spec_have = TRUE;
        spec_outlier = 0;
    } else if (!big) {
        spec_raw_eye = target;
        spec_raw_ang = aim;

        float tau = CVARF(fopm_spec_filter);
        if (tau > 0) {
            float lo = CVARF(fopm_spec_flick);
            if (lo > 0) {
                float r = spec_turn / lo;
                tau = tau / (1 + r * r);
            }

            float k = bound(0, dt / tau, 1);

            spec_eye += (target - spec_eye) * k;
            spec_ang.x += AngleDelta(spec_ang.x, aim.x) * k;
            spec_ang.y += AngleDelta(spec_ang.y, aim.y) * k;
            spec_ang.z += AngleDelta(spec_ang.z, aim.z) * k;
        } else {
            spec_eye = target;
            spec_ang = aim;
        }
    }
    // else: outlier, hold the previous eye and aim for this frame

    setviewprop(VF_ORIGIN, spec_eye);
    setviewprop(VF_ANGLES, spec_ang);
    makevectors(spec_ang);
    SetListener(spec_eye, v_forward, v_right, v_up);
    return TRUE;
}

static vector PM_LerpEye(vector fallback) {
    if (lm.valid < 3)
        return fallback;

    float simtime = cltime - lm.lat;

    if (simtime > lm.t[0])
        lm.lat = cltime - lm.t[0];              // ran past newest: hold back more
    else if (simtime < lm.t[2])
        lm.lat = cltime - lm.t[2];              // fell behind oldest: catch up
    else if (lm.newframe)
        lm.lat -= min(frametime * 0.005, 0.001);  // healthy: bleed latency off

    lm.newframe = FALSE;
    lm.lat = min(max(lm.lat, 0), lm.maxlat > 0 ? lm.maxlat : kLerpMaxLat);

    simtime = cltime - lm.lat;

    float from = 2, to = 1;
    if (simtime > lm.t[1]) { from = 1; to = 0; }

    if (lm.t[to] == lm.t[from]) {
        dp_view_time = lm.w[to];
        return lm.o[to];
    }

    float frac = min(max((simtime - lm.t[from]) / (lm.t[to] - lm.t[from]), 0), 1);
    dp_view_time = lm.w[from] + (lm.w[to] - lm.w[from]) * frac;   // doors are drawn on the eye's clock
    return lm.o[from] + (lm.o[to] - lm.o[from]) * frac;
}

// The eye at the exact time of this frame (fopm_lerpmove 1), with no lerp
// behind it.  Drawing the replay through the command still being built
// directly stalls a frame and jumps the next at high frame rates -- why the
// lerp (2) draws between completed commands, a command's latency behind --
// for two reasons, both mended here:
//   - the replay runs that command rounded to whole milliseconds, as the server
//     will; the eye is carried on from its end along its velocity for the
//     remainder.  Not scaled: early in a command the real length is several
//     times the rounded one, and a step climbed in that first millisecond came
//     out several steps high (stairs: 55-86u in a frame, 28-36u overshoot);
//   - that length runs from when the last command was SENT, but the commands
//     sent cover whole milliseconds with the remainder carried, so at each send
//     the eye jumped by up to a frame's travel.  The engine's carry makes the
//     sent lengths an exact timeline: the last command's end on it is never
//     after its send (the carry is never negative), so a running minimum of
//     send time against the sum of lengths finds it, let rise slowly so a
//     drifting clock cannot leave it behind.
static float ex_valid, ex_seq, ex_end;
static vector PM_ExactEye(vector org, vector vel) {
    float sent = cltime - pm_pend_len;   // when the last command went
    float keep = ex_valid && clientcommandframe - ex_seq <= 32;
    for (float s = ex_seq; keep && s < clientcommandframe; s++) {
        if (pm_len_seq[s & 63] != s)
            keep = FALSE;
        else
            ex_end += pm_len_ms[s & 63] * 0.001 + 0.00002;
    }
    ex_end = keep ? min(ex_end, sent) : sent;
    ex_valid = TRUE;
    ex_seq = clientcommandframe;
    // At most a frame and the carry past what the engine counts, so a clock
    // gone wrong costs a little lead, not a leap.
    float tau = bound(pm_pend_len, cltime - ex_end, pm_pend_len + 0.01);
    return org + vel * (tau - pm_pend_ms * 0.001);   // from what the replay ran
}

static void PM_UpdateLocalMovement() {
    entity ent = pm.ent;
    PB_Sync();

    if (CVARF(fopm_lerpmove) == 2)
        PM_LerpSample();

    pm_pend_seen = FALSE;
    if (game_state.is_ceasefire || clientcommandframe > pstate_server.seq + 63) {
        PM_ActivatePMS(&pm_s);
    } else {
        // A weapon effect or held-blast packet can invalidate the lineage
        // after PM_SyncTo has advanced it. Selecting pm_s alone does not
        // rewind an already active pm_s; restart so the new schedule is run.
        if (cache_invalidated)
            PM_ActivatePMS(&pm_s);
        PM_RunMovement(SimPMSD(), clientcommandframe);
    }

    vector org = pm.ent.origin;
    dp_view_time = pm.interp_t - pm.clock_skew;  // the eye below may lerp it back
    if (CVARF(fopm_lerpmove) == 2) {
        org = PM_LerpEye(org);
    } else if (CVARF(fopm_lerpmove)) {
        if (pm_pend_seen)   // not dead, frozen or ceasefire: the replay itself
            org = PM_ExactEye(org, pm.ent.velocity);
    }

    // Smooth stair stepping.  Modelled on Quake's V_CalcRefdef: step_oldz lags
    // the true z, ramping up at STEP_RAMP units/sec and never trailing by more
    // than STEP_MAX_LAG, for *any* upward movement while on ground, and for a
    // step climbed in the air.
    //
    // The previous form only fired for a discrete 8..24 unit jump with
    // velocity_z exactly zero, and did nothing at all outside that window --
    // so an 8-unit stair (the bound was strict, and 8 is a common map step),
    // two steps taken between render frames, or any residual vertical velocity
    // failing the exact compare all stepped hard.  pm.steptime is now simply
    // the last frame's time.
    //
    // On cltime, the clock the eye is drawn on: `time` is the engine's lerp
    // between the last two packets and holds still while one is late, when
    // the air test below would take a frame of plain rising for a step.
    float step_dt = min(max(cltime - pm.steptime, 0), 0.25);
    pm.steptime = cltime;

    // A lift's own climb is not a step.  The smoothing ramps any rise on the
    // ground at STEP_RAMP, slower than a plat moves, so riding one left the
    // view a full STEP_MAX_LAG under the eye; move its reference with the lift
    // and only what the rider does on it is smoothed.  While standing on it:
    // a rider in the air is not carried, and the reference kept through a
    // jump would sink with a lift going down.
    static float ride_view_z, ride_view_ok;
    float ride_now = pm.riding && PM_RideFrameKnown();
    vector lift = ride_now ? PM_RidePos(pm.interp_t) : '0 0 0';
    if (ride_now && ride_view_ok && PM_onground())
        pm.step_oldz += lift_z - ride_view_z;
    ride_view_z = lift_z;
    ride_view_ok = ride_now;

    if (PM_onground() && org_z > pm.step_oldz) {
        pm.step_oldz += step_dt * STEP_RAMP;

        if (pm.step_oldz > org_z)
            pm.step_oldz = org_z;
        if (org_z - pm.step_oldz > STEP_MAX_LAG)
            pm.step_oldz = org_z - STEP_MAX_LAG;

        pm.step = pm.step_oldz - org_z;  // <= 0: pulls the view down
    } else if (!PM_onground() && fabs(org_z - pm.step_prevz) < 64) {
        // In the air the eye moves with its velocity; a rise past that is a
        // step the move climbed (pm_airstep), up to a whole step in one
        // command.  Resetting here, as the engine's crouch smoothing does,
        // snapped the view up on every stair hopped (12-16u a frame on 16u
        // steps), and any lag from a ground step snapped out at take-off.
        float rise = org_z - pm.step_prevz - pm.ent.velocity_z * step_dt;
        pm.step_oldz += org_z - pm.step_prevz - (rise > 1 ? rise : 0) + step_dt * STEP_RAMP;
        if (pm.step_oldz > org_z)
            pm.step_oldz = org_z;
        if (org_z - pm.step_oldz > STEP_MAX_LAG)
            pm.step_oldz = org_z - STEP_MAX_LAG;
        pm.step = pm.step_oldz - org_z;
    } else {
        pm.step_oldz = org_z;
        pm.step = 0;
    }
    pm.step_prevz = org_z;

    float viewheight = CVARF(v_viewheight);
    if (viewheight < -7)
        viewheight = -7;
    else if (viewheight > 7)
        viewheight = 7;

    pm.vieworg = org;
    pm.vieworg.z += getstatf(STAT_VIEWHEIGHT) + viewheight;

    if (!game_state.is_alive && WP_PlayerClass())
        view_angles.z = CVARF(v_deathtilt) * 80;

    // Correct view position over the span chosen for this error's size.
    if (pm.errortime - time > 0 && pm.errorspan > 0)
        pm.vieworg += (pm.errortime - time) * (1 / pm.errorspan) * pm.error;

    if (!CVARF(fopm_nostep))
        pm.vieworg.z += pm.step;
}

void PMD_UpdateImpulse(int seq);

void PM_SyncTo(float seq) {
    if (!PM_Enabled())
        return;

    if (!game_state.is_alive)
        return;

    PB_Sync();
    // Skip using the cache; bit of a hack to improve prediction quality.. some
    // issues with jumps sounds that it fixes to look into...  This isn't
    // supposed to matter.
    PM_RunMovement(&pm_s, seq);

    entity ent = pm.ent;
    // Note: ~FL_ONGROUND and jump occur in same frame, produces JUMP_HELD
    float jumping = input_buttons & BUTTON_JUMP;
    float landing = pm.last_vel_z < 0 && (ent.flags & FL_ONGROUND);
    float jump_frame = ent.pmove_flags & PMF_JUMP_HELD;

    PM_Sounds(jumping, jump_frame, landing, pm.last_vel_z);
}

// The server's way of saying it has taken an entity's effect over: stop nudging
// for it as of the command this update acknowledges.
//
// Only an immediate push sends one now.  A deferred push used to, and retired
// the nudge as of the command the blast was *found* on rather than the one the
// push lands on -- a command or two early, which showed as the client dropping
// a push and picking it up again a frame later.  A deferred nudge needs no
// telling: it carries an explicit expiry and outlives it until the server
// acknowledges the command it fired on, which is the moment this message was
// trying to name.
static void PM_HandleRemovedNudges() {
    if (!pstate_server.num_filter_ents)
        return;

    for (float i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (nudge_expired(n))
            continue;

        for (float j = 0; j < pstate_server.num_filter_ents; j++) {
            if (n->nat != NA_SEQ && n->src_no == pstate_server.filter_ents[j]) {
                rj_trace("C: nudge-replaced src=%.0f was=%s seq=%.0f itime=%.3f -> SEQ at scf=%i (expires there)\n",
                         n->src_no, NAT_tos(n->nat), n->seq, n->itime, pstate_server.seq);
                n->nat = NA_SEQ;
                n->seq = n->expire_frame = pstate_server.seq;
            }
        }
    }
    pstate_server.num_filter_ents = 0;
}

// RJ_TRACE: which rule retired a nudge that had already pushed.
//
// A nudge that fires on a command still being replayed must outlive its own
// timer, or the next replay rebuilds that command without the push and the
// whole of it comes back as a correction -- 345 u/s and 25 units in the last
// trace, with the pass stamp showing the entry written in a replay whose
// signature had gone from 9252 to nothing.
//
// Reported here rather than from nudge_expired, which the error pass calls with
// pstate_server mutated to a previous update: a trace from inside would
// describe a moment that never happened.  Expiry depends only on pstate_server,
// so a server update is the only thing that can change the answer.
static void PM_ReportNudgeDeaths() {
    for (float i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        float live = (n->nat != NA_NONE) && !nudge_expired(n);

        if (n->was_live && !live && n->fired_seq) {
            rj_trace("C: nudge-died i=%.0f nat=%s fired=%.0f svseq=%.0f",
                     i, NAT_tos(n->nat), n->fired_seq, (float)pstate_server.seq);
            rj_trace(" itime=%.4f exp_t=%.4f svt=%.4f exp_f=%.0f gen=%.0f/%.0f ccf=%.0f\n",
                     n->itime, n->expire_time, pstate_server.server_time,
                     n->expire_frame, n->expire_spawnseq,
                     (float)game_state.spawn_gen, (float)clientcommandframe);
        }

        n->was_live = live;
    }
}

void PM_ServerUpdate() {
    PM_ReportNudgeDeaths();
    float was_enabled = PM_Enabled();
    float enabled = (int)((pstate_server.predict_flags & PF_PMOVE) && game_state.is_player);

    if (isdemo())
        enabled = 0;

    if (enabled != was_enabled ||
        game_state.is_player != prev_game_state.is_player)
        PM_SetEnabled(enabled);

    if (!pstate_server.pmove.enabled)
        return;

    PB_Sync();
    PM_HandleRemovedNudges();
    if (have_active_nudges) {
        have_active_nudges = FALSE;
        for (int i = 0; i < nudges.length; i++) {
            if (!nudge_expired(&nudges[i])) {
                have_active_nudges = TRUE;
                break;
            }
        }
    }

    pm_so = pm_s;
    pm.server_seq = pstate_server.seq;
    pm.seq = pm.server_seq + 1;  // server state includes move
    pm.interp_t = pstate_server.server_time;
    pm.clock_skew = pstate_server.pmove.cmd_clock_skew;
    pm.conc_state = pstate_server.conc_state;
    pm.conc_prng = pstate_server.prng_base[PRNG_CONC];
    pm.conc_tfstate = pstate_server.tfstate & (TFSTATE_CONC | TFSTATE_CONC_CAP);
    pm.conc_cap_time = pstate_server.conc_cap_time;
    pm.waterjump_time = pstate_server.pmove.waterjump_time;
    pm.maxvelocity = pstate_server.pmove.maxvelocity;
    pm.waterlevel = pstate_server.pmove.waterlevel;
    pm.watertype = pstate_server.pmove.watertype;
    pm.feign_tfstate = pstate_server.tfstate & (TFSTATE_FEIGNED | TFSTATE_CANT_MOVE);
    // The race phase of the acknowledged command; its deadline is on the
    // command chain, which the server_time of this state ends.
    pm.race_phase = pstate_server.race_phase;
    pm.race_ms = pstate_server.race_ms;
    pm.race_armed_at = pstate_server.race_armed_at;
    pm.race_clock = pstate_server.server_time;
    pm.race_seq = pstate_server.seq;
    if (pm.feign_tfstate & TFSTATE_FEIGNED)
        pm.ent.movetype = pstate_server.movetype;
    else if (game_state.is_player)
        pm.ent.movetype = PM_PlayerMovetype();

    if (servercommandframe < rj_trace_until_seq)
        rj_trace("C: sv scf=%.0f svt=%.3f org=%v vel=%v\n",
                 servercommandframe, pstate_server.server_time, pstate_server.pmove.origin, pstate_server.pmove.velocity);
#if RJ_TRACE
    // Same-frame alignment: the last replay's result for the frame this
    // update makes authoritative (i.e. what was shown for it), against what
    // the server says it was.
    {
        RJ_Shown* sh = &rj_shown[pm.server_seq % RJ_NSHOWN];
        if (sh->seq == pm.server_seq && was_enabled && game_state.is_alive) {
            vector dp = sh->org - pstate_server.pmove.origin;
            vector dv = sh->vel - pstate_server.pmove.velocity;
            if (servercommandframe < rj_trace_until_seq || vlen(dp) > 0.5 || vlen(dv) > 5)
                rj_trace("C: pm scf=%.0f svt=%.3f dpos=%.2f %v dvel=%.1f %v\n",
                         pm.server_seq, pstate_server.server_time, vlen(dp), dp, vlen(dv), dv);
        }
    }
#endif
    pm.ent.origin = pstate_server.pmove.origin;
    pm.ent.velocity = pstate_server.pmove.velocity;
    pm.ent.gravitydir = pstate_server.pmove.gravitydir;
    PM_SetHull(pm.ent, pstate_server.pmove.mins, pstate_server.pmove.maxs);
    pm.ent.flags = pstate_server.pmove.flags;
    pm.ent.pmove_flags = pstate_server.pmove.jump_held ? PMF_JUMP_HELD : 0;
    // The server's state carries none of our predicted pushes; every replay
    // from here lands them afresh.
    for (float i = 0; i < PM_NUDGES; i++)
        pm.nudge_fired[i] = 0;
    // Likewise our door starts: the server's motion now carries every touch it
    // has run, and the commands after it fire again in every replay.
    DoorPred_ResetPredicted();
    DoorPred_DebugAck(pstate_server.seq, pstate_server.pmove.origin, pstate_server.server_time);
    PM_RideFromServer();
    PM_SavePMS(&pm_s);

    if (!CVARF(fopm_nocache)) {
        // clientcommandframe) so that we can accelerate the common case of
        // computation at clientcommandframe (which does require constant
        // re-evaluation).  In the case there's no separation (e.g. lan pings)
        // then the server frame is directly used as the cache frame.
        if (clientcommandframe > pstate_server.seq + 1)
            PM_RunMovement(&pm_s, clientcommandframe - 1);
        PM_SavePMS(&pm_c);
        cache_invalidated = FALSE;
    }

    if (enabled && was_enabled)
        PM_UpdateError();
    PMD_UpdateImpulse(pstate_server.seq);

    pm_prev_update_seq = pstate_server.seq;
    pm_prev_update_time = pstate_server.server_time;
}

void PM_Refresh() {
    if (!PM_Enabled())
        return;

    entity ent = pm.ent;
    if (game_state.is_player) {
        ent.owner = edict_num(player_localentnum);
        ent.movetype = PM_PlayerMovetype();
        ent.solid = SOLID_SLIDEBOX;
    } else {
        ent.owner = world;  // Needs more than this for spec..
        ent.movetype = MOVETYPE_NOCLIP;
        ent.solid = SOLID_NOT;
    }
}

DEFCVAR_FLOAT(cl_upspeed, 400);
void PM_InputFrame() {
    float max_speed = isdemo() ? SPEC_MAXSPEED : pstate_pred.csqc_maxspeed;

    // cl_smartjump replacement
    float type;
    if (input_buttons & BUTTON_JUMP) {
        if (game_state.is_spectator ||
            (game_state.is_player && CVARF(fo_smartjump) && game_state.is_alive &&
            PM_GetWaterLevel(PM_Org(), &type) >= 2 && vlen(input_movevalues) == 0)) {
            input_buttons &= ~BUTTON_JUMP;
            input_movevalues.z = CVARF(cl_upspeed);
        }
    }

    if (game_state.is_player) {
        // Make sure that inconsistent CVAR>max doesnt contribute to clamp.
        float class_speed = Class_MaxSpeed(WP_PlayerClass());
        input_movevalues.x = min(input_movevalues.x, class_speed);
        input_movevalues.y = min(input_movevalues.y, class_speed);
        input_movevalues.z = min(input_movevalues.z, class_speed);
    }

    // Technically the sync with pstate_pred being on the right frame is loose..
    if (pstate_pred.tfstate & TFSTATE_AIMING)
        max_speed = min(max_speed, 80);

    if (vlen(input_movevalues) > max_speed)
        input_movevalues = normalize(input_movevalues) * max_speed;
}

////////////////////////////////////////////////////////////////////////////////
// View/Render
////////////////////////////////////////////////////////////////////////////////

// The eye actually being rendered from: ours when pmove owns the view, the
// engine's otherwise.  Lets the smoothness metric measure either path.
// The eye actually being rendered from.
//
// Not pmove_org when spectating: that is a raw stat stepping at server rate,
// while the engine's camera is interpolated per frame.  Measuring pmove_org
// reported roughness ~1.9 for a camera that is in fact smooth, which is what
// sent the spectator smoothing work chasing a problem that was not there.
vector PM_ViewOrigin() {
    if (PM_Enabled())
        return pm.vieworg;
    if (spec_have)
        return spec_eye;
    if (!game_state.is_spectator)
        return pmove_org;

    vector v = getviewprop(VF_ORIGIN);
    return v;
}

void PM_UpdateView() {
    PMD_BeginView();
    PM_UpdateLocalMovement();
    PMD_EndView(pm.ent.origin, pm.ent.velocity, input_timelength * 1000);
    setviewprop(VF_ORIGIN, pm.vieworg);
    setviewprop(VF_ANGLES, view_angles);

    makevectors(view_angles);
    SetListener(pm.vieworg, v_forward, v_right, v_up);

    // Always the local player, so mode 2 suppresses it here.
    if (PowerupGlowVisible(TRUE))
        EffectToDynamicLight(pm.vieworg, pstate_server.effects);
}

////////////////////////////////////////////////////////////////////////////////
// Smoothness metric
////////////////////////////////////////////////////////////////////////////////
//
// Quantifies how evenly the eye actually translates, to replace "feels
// smoother" with a number when comparing configs or engines.
//
// Sampled from the camera trajectory rather than pixels: CSQC has no
// framebuffer readback, and pixels would fold in GPU queueing, animation lerp
// and texture detail -- none of which is the thing being chased.
//
// CRITICAL: dt comes from cltime, never frametime.  frametime is the limiter's
// *output* and is pinned to exactly 1/cl_maxfps while jitter stays under
// cl_maxfps_slop, so dividing by it would normalise away the very irregularity
// we are trying to detect and every config would score identically.  cltime is
// built from raw realtime and is honest.  Their difference is a free bonus
// metric: the pacing error the limiter is concealing.

DEFCVAR_FLOAT(fopm_smooth, 0);

// Sampling window: long enough to average out mouse input, short enough to
// read as a rolling series while you move.
static const float kSmoothPeriod = 3;

void PM_SmoothStatus();

static struct {
    float have_prev, last_t, start_t;
    vector last_eye, last_vel;

    float n;                  // frames contributing to roughness
    vector last_ang;
    float last_turn, sum_dturn, sum_turn, peak_turn;
    float sum_v, sum_dv;      // apparent speed, and its frame-to-frame change
    float peak_v;

    // Horizontal *speed* roughness.  The vector form above counts direction
    // change as roughness, so a figure-8 scores badly however smooth it is;
    // and Z is dominated by jumping.  Bunnyhopping holds horizontal speed
    // roughly constant, so variation in |v_xy| is mostly artifact.
    float sum_hv, sum_dhv;

    float moving, stalls;     // stall = camera held still while genuinely moving
    float sum_pace, peak_pace;      // frametime - dt
    float sum_lat, peak_lat;        // servo latency, i.e. what smoothness costs
} sm;

static void PM_SmoothReset() {
    sm.have_prev = sm.start_t = 0;
    sm.n = sm.sum_v = sm.sum_dv = sm.peak_v = 0;
    sm.sum_hv = sm.sum_dhv = 0;
    sm.moving = sm.stalls = 0;
    sm.sum_pace = sm.peak_pace = 0;
    sm.sum_lat = sm.peak_lat = 0;
    sm.sum_dturn = sm.sum_turn = sm.last_turn = sm.peak_turn = 0;
}

// Call once per rendered frame with whatever eye position is authoritative.
void PM_SmoothProbe(vector eye) {
    if (!CVARF(fopm_smooth)) {
        if (sm.have_prev)
            PM_SmoothReset();
        return;
    }

    float t = cltime;
    if (!sm.have_prev) {
        sm.have_prev = TRUE;
        sm.start_t = t;
        sm.last_t = t;
        sm.last_eye = eye;
        return;
    }

    float dt = t - sm.last_t;
    if (dt <= 0)
        return;

    // Raw |dp| would just track how fast you are running; per-frame apparent
    // velocity is the primitive.  A correctly smoothed camera holds this
    // near-constant even while dt jitters -- that is the property being tested.
    vector v = (eye - sm.last_eye) * (1 / dt);
    float speed = vlen(v);

    vector hv = v;  hv_z = 0;
    float hspeed = vlen(hv);
    vector last_hv = sm.last_vel;  last_hv_z = 0;

    // Only meaningful while the servo is actually running -- lm.lat is not
    // cleared when the cvar is turned off, so reading it unconditionally
    // reports a stale value from the last time lerpmove was enabled.
    float lat = CVARF(fopm_lerpmove) == 2 ? lm.lat : 0;
    sm.sum_lat += lat;
    sm.peak_lat = max(sm.peak_lat, lat);

    // Angular roughness, measured the same way: frame-to-frame turn rate, and
    // how much that rate changes.  A positional probe cannot see angle judder
    // at all, yet angle noise rotates every pixel -- which is why the eye has
    // measured smooth while spectating still looked wrong.
    vector a = getviewprop(VF_ANGLES);
    float turn = (fabs(AngleDelta(sm.last_ang.x, a.x)) +
                  fabs(AngleDelta(sm.last_ang.y, a.y))) / dt;
    if (sm.n > 0) {
        sm.sum_dturn += fabs(turn - sm.last_turn);
        sm.sum_turn += turn;
        sm.peak_turn = max(sm.peak_turn, turn);
    }
    sm.last_ang = a;
    sm.last_turn = turn;

    float pace = fabs(frametime - dt);
    sm.sum_pace += pace;
    sm.peak_pace = max(sm.peak_pace, pace);

    if (sm.n > 0 || sm.last_vel != '0 0 0') {
        sm.sum_dv += vlen(v - sm.last_vel);
        sm.sum_v += speed;

        sm.sum_dhv += fabs(hspeed - vlen(last_hv));
        sm.sum_hv += hspeed;
        sm.peak_v = max(sm.peak_v, speed);
        sm.n++;

        // Targets the clamp signature specifically: the camera holding still
        // for a frame despite real elapsed time and real velocity.  A generic
        // roughness number moves for many reasons; this moves for ~one.
        if (speed > 50) {
            sm.moving++;
            if (vlen(eye - sm.last_eye) < 0.1 * speed * dt)
                sm.stalls++;
        }
    }

    sm.last_t = t;
    sm.last_eye = eye;
    sm.last_vel = v;

    if (t - sm.start_t >= kSmoothPeriod)
        PM_SmoothStatus();
}

void PM_SmoothStatus() {
    if (sm.n < 2)
        return;

    float mean_v = sm.sum_v / sm.n;

    printf("smooth over %d frames / %0.1fs\n", sm.n, sm.last_t - sm.start_t);
    // Dimensionless, so comparable across runs and movement speeds.  Lower is
    // smoother; this is the headline figure.
    printf("  roughness   %0.4f   (mean |dv| / mean |v|)\n",
           mean_v > 0 ? sm.sum_dv / sm.sum_v : 0);
    // The figure to trust while bunnyhopping: direction change and jump Z are
    // excluded, so this is much closer to pure artifact.
    printf("  a-roughness %0.4f   (mean |d turnrate| / mean turnrate)\n",
           sm.sum_turn > 0 ? sm.sum_dturn / sm.sum_turn : 0);
    printf("  turnrate    %0.0f / %0.0f deg/s  (mean / peak)\n",
           sm.n > 0 ? sm.sum_turn / sm.n : 0, sm.peak_turn);
    printf("  h-roughness %0.4f   (mean |d|v_xy|| / mean |v_xy|)\n",
           sm.sum_hv > 0 ? sm.sum_dhv / sm.sum_hv : 0);
    printf("  stalls      %0.2f%%  (%d of %d moving frames)\n",
           sm.moving > 0 ? sm.stalls * 100 / sm.moving : 0,
           sm.stalls, sm.moving);
    // Stalls should pair with spikes: a held frame is followed by a
    // double-length step.  Stalls without a raised peak means something other
    // than a clamp is at work.
    printf("  catch-up    %0.2f    (peak |v| / mean |v|)\n",
           mean_v > 0 ? sm.peak_v / mean_v : 0);
    printf("  pacing err  %0.2fms avg, %0.2fms peak  (|frametime - dt|)\n",
           sm.sum_pace / sm.n * 1000, sm.peak_pace * 1000);
    // What the servo costs: the eye is held this far behind the newest sample.
    // Should settle just above the worst inter-frame gap and stay there; if it
    // pumps, the servo is hunting rather than converging.
    printf("  lerp lat    %0.2fms avg, %0.2fms peak  (fopm_lerpmove 2)\n",
           sm.sum_lat / sm.n * 1000, sm.peak_lat * 1000);

    PM_SmoothReset();
}

////////////////////////////////////////////////////////////////////////////////
// Debug
////////////////////////////////////////////////////////////////////////////////

static const float NIMP = 300;
struct PmoveDebug {
    float points[NIMP];
    int nimp;
};

static PmoveDebug pmd[NUM_DBG_GRAPH_TYPES];

static void PMD_AddPoint(int ptype, float val) {
    PmoveDebug* pd = &pmd[ptype];

    pd->points[pd->nimp++ % NIMP] = val;
}

static void PMD_UpdateImpulse(int seq) {
    if (!CVARF(fopmd_graph))
        return;

    static int old_seq;
    if (old_seq == seq)
        return;
    old_seq = seq;

    float cseq = clientcommandframe;
    if (PM_Enabled())
        PM_RunMovement(SimPMSD(), cseq);

    PMH_Log(cseq);

    vector sv = pm_s.vel;
    vector pv = PM_Vel();

    if (!vlen(pv) && !vlen(sv))
        return;

    PMD_AddPoint(SERVER, vlen(sv));
    PMD_AddPoint(PMOVE,  vlen(pv));

    PMD_AddPoint(ERROR_VIEW, vlen(pm.error) / 128 * 1200);

    PM_History* hist = PMH_Get(seq);
    if (!hist)
        return;

    PMD_AddPoint(ERROR_POS, hist ? vlen(pm_s.org - hist.org) : 0);
    PMD_AddPoint(ERROR_VEL, hist ? vlen(pm_s.vel - hist.vel) : 0);
}

static void PMD_Graph(int type, int offset, vector c1, vector c2, vector rgb) {
    PmoveDebug* pd = &pmd[type];
    float wx = c2.x - c1.x, wy = c2.y - c1.y;

    float maxv = pd->points[0], minv = pd->points[0];
    for (int i = 1; i < NIMP; i++) {
        maxv = max(maxv, pd->points[i]);
        minv = min(minv, pd->points[i]);
    }

    float h = max(maxv - minv, 1200);

    float px = wx / NIMP, py = (wy - 2) / h;
    vector lend = c1 + [0, wy, 0];

    vector m1 = [0, wy - maxv * py, 0];
    drawline(1, c1 + m1, c1 + m1 + [wx, 0, 0], '50 150 150', 1);

    for (int i = offset; i < NIMP; i++) {
        int idx = (pd->nimp + i) % NIMP;
        vector sx =
            [c1.x + (i - offset) * px, c2.y - (pd->points[idx]) * py + 1, 0];
        vector sy = [sx.x + px, sx.y, 0];

        drawline(1, sx, sy, rgb, 1);
        drawline(1, lend, sx, rgb, 1);
        lend = sy;
    }
}

void PMD_DrawGraphs(float width) {
    float pmove_on = pstate_server.predict_flags & PF_PMOVE;
    if (pmove_on)
        drawstring([width - 100, 20, 0], sprintf("PM err: %0.1f", vlen(pm.error)),
                   '8 8 0', '1 1 1', 1, 0);

    if (!CVARF(fopmd_graph))
        return;

    vector c1 = [CVARF(fopmd_graph_x), CVARF(fopmd_graph_y), 0];
    if (c1.x < 0)
        c1.x += width - CVARF(fopmd_graph_w);
    vector w =  [CVARF(fopmd_graph_w), CVARF(fopmd_graph_h), 0];
    vector c2 = c1 + w;

    drawfill(c1, w, '0.2 0.2 0.2', 1);
    drawfill(c2, '5 5 5', '1 0 0', 1);

    float offset = (CVARF(fopmd_graph) & PMDG_NO_ALIGN_INTERP) ? 0 :
        clientcommandframe - pstate_server.seq - 1;

    offset = max(0, offset);
    PMD_Graph(PMOVE, 0, c1, c2, '0 0 1');
    PMD_Graph(SERVER, offset, c1, c2, '0 1 0');

    if ((CVARF(fopmd_graph) & PMDG_ERROR_VIEW) &&
            (pstate_server.predict_flags & PF_PMOVE))
        PMD_Graph(ERROR_VIEW, 0, c1, c2, '1 0 1');
    if ((CVARF(fopmd_graph) & PMDG_ERROR_VEL))
        PMD_Graph(ERROR_VEL, 0, c1, c2, '1 1 0');
    if ((CVARF(fopmd_graph) & PMDG_ERROR_POS))
        PMD_Graph(ERROR_POS, 0, c1, c2, '1 0 0');

}


float PM_DoorMoveAlive(entity d, float t) {
    if (d.dp_retire_seq && d.dp_retire_gen == getstatf(STAT_SPAWN_GEN) && pm.seq)
        return pm.seq < d.dp_retire_seq;
    if (d.dp_retire_t)
        return t < d.dp_retire_t;
    // Removal can arrive before its reliable command boundary. The last
    // motion snapshot still proves that the brush existed through tref.
    return !d.dp_detached || t <= d.dn_tref;
}

static float PM_DoorProjectileNeeded(entity e, float until) {
    if (!e.fpp.index)
        return FALSE;
    float anchor = e.s_time;
    if (!e.entnum && e.first_phys_time)
        anchor = e.first_phys_time;
    // Forecast invalidation can rewind to an anchor after rendering passed it.
    if (anchor && anchor <= until)
        return TRUE;
    if (e.phys_time && e.phys_time <= until)
        return TRUE;
    return FALSE;
}

static float PM_DoorUnconfirmedVisibilityNeeded(float until) {
    if (!PM_Enabled())
        return FALSE;
    // A forecast can outlive its projectile. Protect the world interval
    // its visibility pass will query, until confirmed or expired.
    for (int i = 0; i < nudges.length; i++) {
        PM_Nudge* n = &nudges[i];
        if (n->type != NT_BLAST || n->blast.type == KNOCK_DIRECT ||
            n->blast.type == KNOCK_BOUNCE || n->has_authority_ratio || nudge_expired(n))
            continue;
        // Legacy sequence/duration anchors obtain their clock in replay.
        if (n->nat == NA_SEQ || n->nat == NA_SEQTIME)
            return TRUE;
        if (PM_BlastWorldTime(n, pstate_server.pmove.cmd_clock_skew) <= until)
            return TRUE;
    }
    return FALSE;
}

float PM_DoorHistoryNeeded(entity d) {
    // A removal may precede its reliable notice. Do not discard the brush
    // based on its older motion reference while that boundary is unknown.
    if (!d.dp_retire_t && PM_WantPmove() && PM_DoorPred())
        return TRUE;
    float until = d.dp_retire_t ? d.dp_retire_t : d.dn_tref;
    // The saved previous snapshot can still drive an error replay. Keep a
    // quarter second for announced backward clock corrections as well.
    until += .25;
    if (PM_Enabled()) {
        if (pm_s.seq && pm_s.interp_t - pm_s.clock_skew <= until)
            return TRUE;
        if (pm_so.seq && pm_so.interp_t - pm_so.clock_skew <= until)
            return TRUE;
        if (pm_c.seq && pm_c.interp_t - pm_c.clock_skew <= until)
            return TRUE;
        if (d.dp_retire_seq && d.dp_retire_gen == getstatf(STAT_SPAWN_GEN)) {
            if ((pm_s.seq && pm_s.seq < d.dp_retire_seq) ||
                (pm_so.seq && pm_so.seq < d.dp_retire_seq) ||
                (pm_c.seq && pm_c.seq < d.dp_retire_seq))
                return TRUE;
        }
    }
    int count;
    entity* missiles = find_list(predraw, PP_PredrawActive, EV_FUNCTION, count);
    for (int i = 0; i < count; i++)
        if (PM_DoorProjectileNeeded(missiles[i], until))
            return TRUE;
    for (entity e = predicted_projectiles; e; e = e.pred_next)
        if (PM_DoorProjectileNeeded(e, until))
            return TRUE;
    return PM_DoorUnconfirmedVisibilityNeeded(until);
}

float PM_DoorSequence() { return pm.seq; }

float PM_DoorCollisionBeforeNeeded(float seq, float gen, float tref) {
    float until = tref + .25;
    if (time <= until)
        return TRUE;
    if (!PM_Enabled())
        return FALSE;
    if ((pm_s.seq && pm_s.interp_t - pm_s.clock_skew <= until) ||
        (pm_so.seq && pm_so.interp_t - pm_so.clock_skew <= until) ||
        (pm_c.seq && pm_c.interp_t - pm_c.clock_skew <= until))
        return TRUE;
    if (gen == getstatf(STAT_SPAWN_GEN))
        return ((pm_s.seq && pm_s.seq < seq) || (pm_so.seq && pm_so.seq < seq) ||
                (pm_c.seq && pm_c.seq < seq));
    return FALSE;
}

// Raw mask history also serves flight and blast traces. Geometry lifetime
// has its own retirement guards; these references protect superseded masks.
float PM_DoorTraceBeforeNeeded(float tref) {
    float until = tref + .25;
    if (time <= until)
        return TRUE;
    if (PM_Enabled() &&
        ((pm_s.seq && pm_s.interp_t - pm_s.clock_skew <= until) ||
         (pm_so.seq && pm_so.interp_t - pm_so.clock_skew <= until) ||
         (pm_c.seq && pm_c.interp_t - pm_c.clock_skew <= until)))
        return TRUE;
    int count;
    entity* missiles = find_list(predraw, PP_PredrawActive, EV_FUNCTION, count);
    for (int i = 0; i < count; i++)
        if (PM_DoorProjectileNeeded(missiles[i], until))
            return TRUE;
    for (entity e = predicted_projectiles; e; e = e.pred_next)
        if (PM_DoorProjectileNeeded(e, until))
            return TRUE;
    return PM_DoorUnconfirmedVisibilityNeeded(until);
}
