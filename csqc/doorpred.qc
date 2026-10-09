// Door prediction, client side (share/doorpred.qc has the why).
//
// A door the server streams to us is ours to collide with, start and draw: the
// engine copy is not sent, so neither player physics nor the renderer has it.
//
//  - Each replayed command meets the door where the door is at that command's
//    time: the doors are moved there and made solid for the move
//    (DoorPred_BeginMove), so the shared QuakeC move traces them as the
//    server's traces its own.
//  - A movement step ending in the door's field starts it opening at that
//    command's time (DoorPred_Touch), as the server will when the command
//    arrives -- so the door starts where it does at no ping, not a round trip
//    later.  The server's motion replaces ours when it arrives.
//  - The door is drawn where the view's command meets it (DoorPred_AddToScene),
//    so what is seen is what is collided with.
//  - Projectiles meet doors at their own physics time, holding them at the
//    fire receipt time during initial catch-up. Build previews and sniper
//    sights meet the solid brushes at the view's time.

// -1 follows pmove: on whenever the movement replay runs.  0 off.
DEFCVAR_FLOAT(pm_doors, -1);
// 1: the predicted starts, and per acknowledged command near a door the
// prediction's error.  2 adds every moving door's drawn position each frame.
DEFCVAR_FLOAT(pm_doorsdebug, 0);

float PM_DoorPred() { return CVARF(pm_doors) != 0; }

const float DP_MAX = 128;
static entity dp_door[DP_MAX];
float dp_count;
.float dp_slot;     // 1 + its index in dp_door

// What this replay's own touches have done to each door.  The running copy;
// pmove.qc keeps one per saved state (PMS_Data), as it does a nudge's fired
// flag: a replay resumed from a cached state continues that state's lineage,
// and one from the snapshot starts clean because the server's motion already
// holds everything before it.
float dp_pred_t[DP_MAX];        // server time our touch started it up, 0 none
float dp_pred_close[DP_MAX];    // server time our touch at the top put its close back to
float dp_pred_ready[DP_MAX];    // server time the field fires again after our touch

float dp_view_time;             // world clock the view is drawn at (pmove.qc)

// The dimension the doors are solid in.  Every entity hits all of them by
// default (255), the replay body and the blast and sight traces included;
// DoorPred_BeginMove makes the ones a player cannot collide with non-solid
// for the move instead.  1 is what the engine's networked entities count as,
// so not that.
static const float DP_DIM = 2;

// A later leg cannot reconstruct a previous hold. Keep the spans Native
// actually confirmed, without extending a hold through an unseen release.
// Only a held pose is constant between its start and the received reference;
// motion has its own episodes below, and what neither covers is read from
// the current schedule.
const int DP_HOLDS = 64;
typedef struct {
    float epoch, start, end, state;
    vector org;
} DP_HeldSpan;
static DP_HeldSpan* dp_holds[DP_MAX];
static int dp_hold_head[DP_MAX], dp_hold_count[DP_MAX];
void PM_DoorHistoryChanged(int slot, float from);

static void DoorPred_RecordHeld(entity d) {
    if (!d.dn_held && !d.dn_resume_tref)
        return;
    int slot = (int)d.dp_slot - 1;
    float epoch = d.dn_hold_t, end = d.dn_tref, state = d.dn_state;
    vector org = d.dn_org;
    if (!d.dn_held) {
        if (d.dn_resume_tref > d.dn_tref ||
            d.dn_resume_hold_t > d.dn_resume_tref ||
            (d.dn_resume_state != STATE_UP && d.dn_resume_state != STATE_DOWN))
            return;
        epoch = d.dn_resume_hold_t;
        end = d.dn_resume_tref;
        state = d.dn_resume_state;
        org = d.dn_resume_org;
    }
    int head = dp_hold_head[slot];
    DP_HeldSpan* spans = dp_holds[slot];
    if (!spans) {
        spans = memalloc(sizeof(DP_HeldSpan) * DP_HOLDS);
        dp_holds[slot] = spans;
    }
    float start = epoch;
    if (dp_hold_count[slot]) {
        DP_HeldSpan* prev = &spans[(head - 1) & 63];
        if (prev->epoch == epoch) {
            if (prev->org == org && prev->state == state) {
                if (end > prev->end) {
                    float from = prev->end;
                    prev->end = end;
                    PM_DoorHistoryChanged(slot, from);
                }
                return;
            }
            // An external change in the same hold does not rewrite a pose
            // already observed; the new one is only known at this snapshot.
            start = end;
        }
    }
    DP_HeldSpan* h = &spans[head & 63];
    h->epoch = epoch;
    h->start = start;
    h->end = end;
    h->state = state;
    h->org = org;
    dp_hold_head[slot] = head + 1;
    dp_hold_count[slot] = min(dp_hold_count[slot] + 1, DP_HOLDS);
    PM_DoorHistoryChanged(slot, start);
}

static DP_HeldSpan* DoorPred_HeldAt(int slot, float t) {
    DP_HeldSpan* spans = dp_holds[slot];
    int head = dp_hold_head[slot];
    for (int k = 0; k < dp_hold_count[slot]; k++) {
        DP_HeldSpan* h = &spans[(head - 1 - k) & 63];
        if (t >= h->start && t <= h->end)
            return h;
    }
    return 0;
}

typedef struct {
    float start, end, end_sample;
    float stopped, stop_state;
    vector stop;
    DN_Motion motion;
} DP_MotionSpan;

static DP_MotionSpan* DoorPred_MotionAt(int slot, float t);
static vector DoorPred_ServerPos(int slot, entity d, float t, float close_at) {
    DP_HeldSpan* held = DoorPred_HeldAt(slot, t);
    if (held)
        return held->org;
    DP_MotionSpan* h = DoorPred_MotionAt(slot, t);
    if (h) {
        DN_Motion* m = &h->motion;
        vector at = DoorNet_MotionPos(d, m, t, DoorNet_MotionClose(d, m));
        if (h->stopped && (at - h->stop) * (m->dest - m->from) > 0)
            return h->stop;
        return at;
    }
    return DoorNet_ServerPos(d, t, close_at);
}

static void DoorPred_ClearHeld(int slot) {
    if (dp_hold_count[slot])
        PM_DoorHistoryChanged(slot, 0);
    if (dp_holds[slot])
        memfree(dp_holds[slot]);
    dp_holds[slot] = 0;
    dp_hold_head[slot] = dp_hold_count[slot] = 0;
}

// Keep completed motion episodes as well as confirmed holds. A later leg
// cannot describe earlier movement in the opposite direction. Repeated
// snapshots of the same episode update its reference, rather than consuming
// another history slot on every pusher frame. Initial stationary snapshots
// also describe older queries once a later motion has replaced the entity.
const int DP_MOTIONS = 64;
static DP_MotionSpan* dp_motion[DP_MAX];
static int dp_motion_head[DP_MAX], dp_motion_count[DP_MAX];

// How far two snapshots of one uninterrupted leg may disagree about its
// clock.  Their stamps are floats of map time, whose spacing passes a tenth
// of a millisecond at 17 minutes and doubles with each doubling after: a
// fixed tolerance tight enough for the first minutes reads a continuous leg
// as interrupted later on, and its earlier motion is dropped when the leg
// ends.  At least four spacings of the stamp, capped well under the frame a
// real block stalls for.
static float DoorPred_ClockSlack(float t) {
    return bound(.0001, t * 0.00000048, .005);
}

// Resumption carries the actual last held frame, even if that frame or the
// first successful move was not sent. Seed a live leg from that sample;
// RecordMotion then updates it or closes it at the incoming terminal state.
.float dp_resume_seen, dp_resume_epoch;
.int dp_resume_serial;
static void DoorPred_RecordResume(entity d) {
    float ref = d.dn_resume_tref, epoch = d.dn_resume_hold_t;
    if (!ref || ref > d.dn_tref || epoch > ref || d.dn_resume_rem <= 0 ||
        (d.dn_resume_state != STATE_UP && d.dn_resume_state != STATE_DOWN))
        return;
    // Admit only the same uninterrupted leg, or its completed endpoint.
    // A changed velocity or schedule cannot describe the missing interval.
    float slack = DoorPred_ClockSlack(d.dn_tref);
    if (d.dn_state == STATE_UP || d.dn_state == STATE_DOWN) {
        if (d.dn_from != d.dn_resume_from || d.dn_dest != d.dn_resume_dest ||
            fabs(d.dn_resume_elapsed + d.dn_tref - ref - d.dn_elapsed) > slack ||
            fabs(d.dn_resume_elapsed + d.dn_resume_rem - d.dn_elapsed - d.dn_rem) > slack)
            return;
    } else if ((d.dn_resume_state == STATE_UP && d.dn_state != STATE_TOP) ||
               (d.dn_resume_state == STATE_DOWN && d.dn_state != STATE_BOTTOM) ||
               d.dn_org != d.dn_resume_dest ||
               ref + d.dn_resume_rem > d.dn_tref + slack) {
        return;
    }
    if (d.dp_resume_seen == ref && d.dp_resume_epoch == epoch &&
        d.dp_resume_serial == d.dn_serial)
        return;
    d.dp_resume_seen = ref;
    d.dp_resume_epoch = epoch;
    d.dp_resume_serial = d.dn_serial;
    int slot = (int)d.dp_slot - 1, head = dp_motion_head[slot];
    DP_MotionSpan* spans = dp_motion[slot];
    if (!spans) {
        spans = memalloc(sizeof(DP_MotionSpan) * DP_MOTIONS);
        dp_motion[slot] = spans;
    }
    if (dp_motion_count[slot]) {
        DP_MotionSpan* prev = &spans[(head - 1) & 63];
        DN_Motion* m = &prev->motion;
        if (!m->held) {
            float continuous = (m->state == d.dn_resume_state &&
                m->from == d.dn_resume_from && m->dest == d.dn_resume_dest &&
                epoch >= m->tref &&
                fabs(m->elapsed + epoch - m->tref - d.dn_resume_elapsed) < slack &&
                fabs(m->elapsed + m->rem - d.dn_resume_elapsed - d.dn_resume_rem) < slack);
            if (continuous) {
                prev->end = max(prev->start, epoch);
                prev->end_sample = FALSE;
            } else {
                // Keep only motion already confirmed before an unseen pause.
                prev->end = m->tref;
                prev->end_sample = TRUE;
            }
        } else {
            prev->end = ref;
            prev->end_sample = FALSE;
        }
    }
    DP_MotionSpan* h = &spans[head & 63];
    h->start = ref;
    h->end = ref;
    h->end_sample = FALSE;
    h->stopped = FALSE;
    DN_Motion* resume = &h->motion;
    resume->tref = ref;
    resume->state = d.dn_resume_state;
    resume->held = resume->hold_t = resume->close = 0;
    resume->org = d.dn_resume_org;
    resume->from = d.dn_resume_from;
    resume->dest = d.dn_resume_dest;
    resume->elapsed = d.dn_resume_elapsed;
    resume->rem = d.dn_resume_rem;
    dp_motion_head[slot] = head + 1;
    dp_motion_count[slot] = min(dp_motion_count[slot] + 1, DP_MOTIONS);
    PM_DoorHistoryChanged(slot, ref);
}

static void DoorPred_RecordMotion(entity d) {
    int slot = (int)d.dp_slot - 1;
    DP_MotionSpan* spans = dp_motion[slot];
    if (!spans) {
        spans = memalloc(sizeof(DP_MotionSpan) * DP_MOTIONS);
        dp_motion[slot] = spans;
    }
    int head = dp_motion_head[slot];
    float start = d.dn_tref;
    if (d.dn_held)
        start = d.dn_hold_t;
    else if (d.dn_state == STATE_UP || d.dn_state == STATE_DOWN)
        start -= d.dn_elapsed;
    if (dp_motion_count[slot]) {
        DP_MotionSpan* prev = &spans[(head - 1) & 63];
        DN_Motion* m = &prev->motion;
        float same_leg = (m->state == d.dn_state && m->from == d.dn_from &&
                          m->dest == d.dn_dest);
        float slack = DoorPred_ClockSlack(d.dn_tref);
        float continuous = TRUE;
        if (same_leg && !m->held && (m->state == STATE_UP || m->state == STATE_DOWN)) {
            float ref = d.dn_held ? d.dn_hold_t : d.dn_tref;
            float elapsed = m->elapsed + ref - m->tref;
            continuous = (fabs(elapsed - d.dn_elapsed) < slack &&
                          elapsed <= m->elapsed + m->rem + slack);
        }
        if (same_leg && continuous && m->held == d.dn_held &&
            (!m->held || (m->hold_t == d.dn_hold_t && m->org == d.dn_org)) &&
            fabs(m->close - d.dn_close) < SERVER_FRAME_DT * .5) {
            DoorNet_LoadMotion(d, m);
            prev->end = d.dn_tref;
            return;
        }
        // Two holds can surround an unsent moving frame. Retain that gap
        // only when the local-clock advance accounts for all of its world
        // time, with the same leg and both poses agreeing with that clock.
        // The separately recorded held spans keep their observed geometry.
        if (same_leg && m->held && d.dn_held && d.dn_hold_t > m->tref &&
            (m->state == STATE_UP || m->state == STATE_DOWN)) {
            float leg = m->elapsed + m->rem;
            if (leg > 0 &&
                fabs(leg - d.dn_elapsed - d.dn_rem) < slack &&
                fabs(m->elapsed + d.dn_hold_t - m->tref - d.dn_elapsed) < slack &&
                vlen(m->org - m->from - (m->dest - m->from) * (m->elapsed / leg)) < .001 &&
                vlen(d.dn_org - m->from - (m->dest - m->from) * (d.dn_elapsed / leg)) < .001) {
                prev->start = m->tref;
                prev->end = d.dn_hold_t;
                prev->end_sample = prev->stopped = FALSE;
                m->held = m->hold_t = 0;
                PM_DoorHistoryChanged(slot, m->tref);
            }
        }
        // Resumption is only confirmed at the received reference. Neither
        // this history nor a held span invents when an unseen release ran.
        if (same_leg && m->held && !d.dn_held)
            start = d.dn_tref;
        if (same_leg && !continuous && !d.dn_held)
            start = d.dn_tref;
        if (!m->held) {
            if (same_leg && !continuous) {
                // A missing block update can also interrupt this leg. Keep
                // its last known sample; do not forecast across that gap.
                prev->end = m->tref;
                prev->end_sample = TRUE;
            } else {
                prev->end = max(prev->start, start);
                prev->end_sample = FALSE;
                // A reversal starts at the rolled-back Native pose. The old
                // leg cannot continue past it before the new leg's first move.
                if (m->state != d.dn_state &&
                    (m->state == STATE_UP || m->state == STATE_DOWN) &&
                    (d.dn_state == STATE_UP || d.dn_state == STATE_DOWN)) {
                    vector leg = m->dest - m->from, dir = normalize(leg);
                    float length = vlen(leg), distance = (d.dn_from - m->from) * dir;
                    if (length > 0 && distance >= 0 && distance <= length &&
                        vlen(d.dn_from - m->from - dir * distance) < .001) {
                        prev->stop = d.dn_from;
                        prev->stop_state = d.dn_state;
                        prev->stopped = TRUE;
                        PM_DoorHistoryChanged(slot, m->tref - m->elapsed +
                            (m->elapsed + m->rem) * distance / length);
                    }
                }
            }
        }
    }
    DP_MotionSpan* h = &spans[head & 63];
    h->start = start;
    h->end = d.dn_tref;
    h->end_sample = FALSE;
    h->stopped = FALSE;
    DoorNet_LoadMotion(d, &h->motion);
    dp_motion_head[slot] = head + 1;
    dp_motion_count[slot] = min(dp_motion_count[slot] + 1, DP_MOTIONS);
    // The first, active episode does not replace any historical query.
    // Invalidating it would discard an unacknowledged own-touch cache.
    if (dp_motion_count[slot] > 1)
        PM_DoorHistoryChanged(slot, start);
}

static DP_MotionSpan* DoorPred_MotionAt(int slot, float t) {
    DP_MotionSpan* spans = dp_motion[slot];
    int head = dp_motion_head[slot];
    // The active episode still uses the latest entity, including its local
    // close forecast. Held episodes use only the separately confirmed spans.
    for (int k = 1; k < dp_motion_count[slot]; k++) {
        DP_MotionSpan* h = &spans[(head - 1 - k) & 63];
        if (!h->motion.held && t >= h->start &&
            (t < h->end || (h->end_sample && t == h->end)))
            return h;
    }
    return 0;
}

static void DoorPred_ClearMotion(int slot) {
    if (dp_motion_count[slot])
        PM_DoorHistoryChanged(slot, 0);
    if (dp_motion[slot])
        memfree(dp_motion[slot]);
    dp_motion[slot] = 0;
    dp_motion_head[slot] = dp_motion_count[slot] = 0;
}

void PM_DoorPushSnapshot(entity d);
void PM_DoorFlightChanged();
void PM_DoorOwnFlightChanged();

.float dp_detached, dp_retire_t, dp_retire_seq, dp_retire_gen;
float PM_DoorMoveAlive(entity d, float t);
float PM_DoorHistoryNeeded(entity d);

static float DoorPred_AliveAt(entity d, float t) {
    if (d.dp_retire_t)
        return t < d.dp_retire_t;
    // Removal can arrive before its reliable command boundary. The last
    // motion snapshot still proves that the brush existed through tref.
    return !d.dp_detached || t <= d.dn_tref;
}

typedef struct DP_Collision {
    DP_Collision* next;
    int serial;
    float seq, gen, tref, collides;
} DP_Collision;
static DP_Collision* dp_collisions;
static int dp_collision_superseded; // records with a newer one for their brush: all a prune can free
.float dp_cfrom, dp_cgen, dp_clast, dp_chave;
float PM_DoorSequence();
float PM_DoorCollisionBeforeNeeded(float seq, float gen, float tref);

static DP_Collision* DoorPred_CollisionAt(int serial, float seq, float gen) {
    DP_Collision* best = 0;
    for (DP_Collision* n = dp_collisions; n; n = n->next)
        if (n->serial == serial && n->gen == gen && n->seq <= seq)
            if (!best || n->seq > best->seq)
                best = n;
    return best;
}

static float DoorPred_Collides(entity d) {
    float seq = PM_DoorSequence(), gen = getstatf(STAT_SPAWN_GEN);
    DP_Collision* n = DoorPred_CollisionAt(d.dn_serial, seq, gen);
    float from = d.dp_cfrom;
    // A snapshot describes the policy after its last command. An actual
    // command can prove an intervening policy even when snapshots missed it.
    if (n && n->collides != d.dn_collides && n->seq >= from &&
        d.dn_cseq >= n->seq)
        from = d.dn_cseq + 1;
    if (d.dp_chave && d.dn_cgen == gen && seq >= from &&
        (!n || n->seq <= d.dn_cseq))
        return d.dn_collides;
    if (n)
        return n->collides;
    return d.dn_collides;
}

void DoorPred_Collision(int serial, float seq, float gen, float tref, float collides) {
    if (!serial || seq <= 0 || tref <= 0)
        return;
    float known = FALSE;
    for (DP_Collision* previous = dp_collisions; previous; previous = previous->next) {
        if (previous->serial != serial)
            continue;
        known = TRUE;
        if (previous->seq == seq && previous->gen == gen) {
            if (tref < previous->tref || previous->collides == collides)
                return;
            previous->tref = tref;
            previous->collides = collides;
            for (int i = 0; i < DP_MAX; i++) {
                entity d = dp_door[i];
                if (d && d.dn_serial == serial)
                    PM_DoorHistoryChanged(i, 0);
            }
            return;
        }
    }
    DP_Collision* n = memalloc(sizeof(DP_Collision));
    n->serial = serial; n->seq = seq; n->gen = gen; n->tref = tref; n->collides = collides;
    n->next = dp_collisions; dp_collisions = n;
    if (known)
        dp_collision_superseded++;
    // Initial policy establishes history but does not contradict the live
    // snapshot. Changes can replace a cached replay of an older command.
    DP_Collision* previous = DoorPred_CollisionAt(serial, seq - 1, gen);
    if (previous && previous->collides == collides)
        return;
    for (int i = 0; i < DP_MAX; i++) {
        entity d = dp_door[i];
        if (d && d.dn_serial == serial &&
            (previous || d.dn_collides != collides))
            PM_DoorHistoryChanged(i, 0);
    }
}

static void DoorPred_ClearCollisions(int serial) {
    int removed = 0;
    DP_Collision* previous = 0;
    DP_Collision* n = dp_collisions;
    while (n) {
        DP_Collision* next = n->next;
        if (n->serial == serial) {
            removed++;
            if (previous) previous->next = next; else dp_collisions = next;
            memfree(n);
        } else previous = n;
        n = next;
    }
    if (removed > 1)
        dp_collision_superseded -= removed - 1;
}

// Every frame, and quadratic in the records: nothing to do while each brush
// has only its newest.
static void DoorPred_PruneCollisions() {
    if (!dp_collision_superseded)
        return;
    DP_Collision* previous = 0;
    DP_Collision* n = dp_collisions;
    while (n) {
        DP_Collision* next = n->next;
        DP_Collision* newer = 0;
        for (DP_Collision* m = dp_collisions; m; m = m->next)
            if (m->serial == n->serial && m->seq > n->seq)
                if (!newer || m->seq < newer->seq)
                    newer = m;
        if (newer && !PM_DoorCollisionBeforeNeeded(newer->seq, newer->gen, newer->tref)) {
            dp_collision_superseded--;
            if (previous) previous->next = next; else dp_collisions = next;
            memfree(n);
        } else previous = n;
        n = next;
    }
}

typedef struct {
    int serial;
    float tref, seq, gen;
} DP_Retirement;
static DP_Retirement dp_retirements[DP_MAX];
static int dp_retirement_head;

static void DoorPred_ApplyRetirement(entity d) {
    for (int k = 0; k < DP_MAX; k++) {
        DP_Retirement* n = &dp_retirements[k];
        if (!n->serial || n->serial != d.dn_serial)
            continue;
        if (d.dp_retire_t == n->tref && d.dp_retire_seq == n->seq && d.dp_retire_gen == n->gen)
            return;
        d.dp_retire_t = n->tref;
        d.dp_retire_seq = n->seq;
        d.dp_retire_gen = n->gen;
        d.solid = SOLID_NOT;
        setorigin(d, d.origin);
        PM_DoorHistoryChanged(d.dp_slot - 1, 0);
        PM_DoorFlightChanged();
        return;
    }
}

void DoorPred_Retirement(int serial, float tref, float seq, float gen) {
    if (!serial || tref <= 0 || seq <= 0)
        return;
    DP_Retirement* n = 0;
    for (int k = 0; k < DP_MAX; k++)
        if (dp_retirements[k].serial == serial) {
            n = &dp_retirements[k];
            break;
        }
    if (!n)
        n = &dp_retirements[dp_retirement_head++ % DP_MAX];
    n->serial = serial;
    n->tref = tref;
    n->seq = seq;
    n->gen = gen;
    for (int i = 0; i < DP_MAX; i++) {
        entity d = dp_door[i];
        if (d && d.dn_serial == serial)
            DoorPred_ApplyRetirement(d);
    }
}

// The dimensions each brush is solid in, as published over time.  A flight or
// blast trace is not our movement and has no per-command record: it tests
// the tracer's own mask against the brush's at the time it traces.
typedef struct DP_SolidMask {
    DP_SolidMask* next;
    int serial, mask;
    float tref;
} DP_SolidMask;
static DP_SolidMask* dp_solid_masks;
static int dp_solid_superseded;     // as dp_collision_superseded
.float dp_solid_t;                  // the newest record's time and mask
.int dp_solid_latest_mask;

static int DoorPred_SolidMaskAt(entity d, float t) {
    if (t >= d.dp_solid_t) return d.dp_solid_latest_mask;
    DP_SolidMask* best = 0;
    DP_SolidMask* oldest = 0;
    for (DP_SolidMask* n = dp_solid_masks; n; n = n->next) {
        if (n->serial != d.dn_serial) continue;
        if (!oldest || n->tref < oldest->tref) oldest = n;
        if (n->tref <= t && (!best || n->tref > best->tref)) best = n;
    }
    if (best) return best->mask;
    if (oldest) return oldest->mask;
    return d.dn_solid_mask;
}

static void DoorPred_ClearSolidMasks(int serial) {
    int removed = 0;
    DP_SolidMask* previous = 0;
    DP_SolidMask* n = dp_solid_masks;
    while (n) {
        DP_SolidMask* next = n->next;
        if (n->serial == serial) {
            removed++;
            if (previous) previous->next = next; else dp_solid_masks = next;
            memfree(n);
        } else previous = n;
        n = next;
    }
    if (removed > 1)
        dp_solid_superseded -= removed - 1;
}

static void DoorPred_RecordSolidMask(entity d) {
    DP_SolidMask* newest = 0;
    for (DP_SolidMask* n = dp_solid_masks; n; n = n->next)
        if (n->serial == d.dn_serial && (!newest || n->tref > newest->tref)) newest = n;
    // A replacement companion can reuse existing records. Initialize its
    // cache from the newest publication, even when no new record is needed.
    if (newest) {
        d.dp_solid_t = newest->tref;
        d.dp_solid_latest_mask = newest->mask;
        if (newest->mask == d.dn_solid_mask)
            return;
    }
    DP_SolidMask* n = memalloc(sizeof(DP_SolidMask));
    n->serial = d.dn_serial; n->mask = d.dn_solid_mask; n->tref = d.dn_policy_t;
    n->next = dp_solid_masks; dp_solid_masks = n;
    if (newest)
        dp_solid_superseded++;
    if (!newest || n->tref >= newest->tref) {
        d.dp_solid_t = n->tref;
        d.dp_solid_latest_mask = n->mask;
    }
    PM_DoorFlightChanged();
}

float PM_DoorTraceBeforeNeeded(float tref);
static void DoorPred_PruneSolidMasks() {
    if (!dp_solid_superseded)
        return;
    DP_SolidMask* previous = 0;
    DP_SolidMask* n = dp_solid_masks;
    while (n) {
        DP_SolidMask* next = n->next;
        DP_SolidMask* newer = 0;
        for (DP_SolidMask* m = dp_solid_masks; m; m = m->next)
            if (m->serial == n->serial && m->tref > n->tref)
                if (!newer || m->tref < newer->tref)
                    newer = m;
        if (newer && !PM_DoorTraceBeforeNeeded(newer->tref)) {
            dp_solid_superseded--;
            if (previous) previous->next = next; else dp_solid_masks = next;
            memfree(n);
        } else previous = n;
        n = next;
    }
}

static void DoorPred_FreeSlot(int slot) {
    DoorPred_ClearSolidMasks(dp_door[slot].dn_serial);
    DoorPred_ClearCollisions(dp_door[slot].dn_serial);
    DoorPred_ClearHeld(slot);
    DoorPred_ClearMotion(slot);
    dp_door[slot] = world;
    dp_count--;
    dp_pred_t[slot] = dp_pred_close[slot] = dp_pred_ready[slot] = 0;
}

void DoorPred_PruneHistory() {
    DoorPred_PruneSolidMasks();
    DoorPred_PruneCollisions();
    for (int i = 0; i < DP_MAX; i++) {
        entity d = dp_door[i];
        if (!d || !d.dp_detached || PM_DoorHistoryNeeded(d))
            continue;
        DoorPred_FreeSlot(i);
        remove(d);
    }
}

// The companion is leaving us, and the engine frees it after this.  The slot
// keeps a copy of its brush and schedule for the commands and flights that
// still have to meet the door where it was.
void DoorPred_Removed() {
    if (!self.dp_slot)
        return;
    int slot = (int)self.dp_slot - 1;
    entity retained = spawn();
    copyentity(self, retained);
    retained.dp_detached = TRUE;
    retained.classname = "door_history";
    retained.solid = SOLID_NOT;
    retained.removefunc = __NULL__;
    retained.drawmask = 0;
    setorigin(retained, retained.origin);
    dp_door[slot] = retained;
    DoorPred_ApplyRetirement(retained);
    PM_DoorHistoryChanged(slot, 0);
    PM_DoorFlightChanged();
    self.dp_slot = 0;
}

void DoorPred_Updated(entity d, float isnew, float sf) {
    if (!d.dp_slot) {
        for (int slot = 0; slot < DP_MAX; slot++) {
            entity previous = dp_door[slot];
            if (!previous || previous == d || previous.dn_serial != d.dn_serial)
                continue;
            d.dp_slot = slot + 1;
            d.dp_retire_t = previous.dp_retire_t;
            d.dp_retire_seq = previous.dp_retire_seq;
            d.dp_retire_gen = previous.dp_retire_gen;
            d.dp_cfrom = previous.dp_cfrom; d.dp_cgen = previous.dp_cgen;
            d.dp_clast = previous.dp_clast; d.dp_chave = previous.dp_chave;
            d.dp_detached = FALSE;
            d.classname = "door_pred";
            d.solid = d.dp_retire_t ? SOLID_NOT : SOLID_BSP;
            d.movetype = MOVETYPE_NONE;
            d.dimension_solid = DP_DIM;
            d.drawmask = 0;
            d.removefunc = DoorPred_Removed;
            dp_door[slot] = d;
            if (previous.dp_detached) {
                remove(previous);
            } else {
                // A replacement can arrive before the old proxy's removal.
                // Leave that engine-owned entity inert until its callback.
                previous.dp_slot = 0;
                previous.removefunc = __NULL__;
                previous.solid = SOLID_NOT;
                setorigin(previous, previous.origin);
            }
            PM_DoorHistoryChanged(slot, 0);
            break;
        }
    }
    if (sf & DN_MOTION)
        PM_DoorPushSnapshot(d);
    if (!d.dp_slot) {
        DoorPred_PruneHistory();
        float i;
        for (i = 0; i < DP_MAX; i++)
            if (!dp_door[i])
                break;
        if (i == DP_MAX) {
            // The engine copy is not coming either, so this door would be
            // missing outright.  Say so loudly; the cap is far above any map.
            PRINT_ONCE("doorpred: more than %d doors, some are missing\n", DP_MAX);
            return;
        }
        dp_door[i] = d;
        d.dp_slot = i + 1;
        dp_count++;
        dp_pred_t[i] = dp_pred_close[i] = dp_pred_ready[i] = 0;
        DoorPred_ClearHeld(i);
        DoorPred_ClearMotion(i);
        d.classname = "door_pred";
        d.solid = SOLID_BSP;
        d.movetype = MOVETYPE_NONE;    // moved by us, not by physics_mode 2
        d.dimension_solid = DP_DIM;
        d.drawmask = 0;     // drawn by DoorPred_AddToScene, after the replay
        d.removefunc = DoorPred_Removed;
        if (CVARF(pm_doorsdebug))
            printf("doorpred: door %.0f predicted (slot %.0f)\n", d.dn_doornum, i);
    }
    if (sf & DN_MOTION) {
        DoorPred_RecordHeld(d);
        DoorPred_RecordResume(d);
        DoorPred_RecordMotion(d);
    }
    if (sf & DN_STATIC)
        setmodelindex(d, d.dn_modelindex);
    if (isnew)
        setorigin(d, d.dn_org);     // solid where the server has it until first drawn
    if (sf & DN_STATIC)
        DoorPred_ApplyRetirement(d);
    if (sf & DN_FIRES) {
        DoorPred_RecordSolidMask(d);
        if (!d.dp_chave || d.dp_clast != d.dn_collides || d.dp_cgen != d.dn_cgen) {
            d.dp_cfrom = d.dn_cseq + 1;
            d.dp_cgen = d.dn_cgen;
            if (d.dp_chave)
                PM_DoorHistoryChanged(d.dp_slot - 1, 0);
        }
        d.dp_clast = d.dn_collides;
        d.dp_chave = TRUE;
    }
    if (sf & (DN_STATIC | DN_MOTION))
        PM_DoorFlightChanged();
}

void DoorPred_ResetPredicted() {
    for (float i = 0; i < DP_MAX; i++)
        dp_pred_t[i] = dp_pred_close[i] = dp_pred_ready[i] = 0;
}

static float DoorPred_CloseAt(float i, entity d) {
    float c = DoorNet_CloseAt(d);
    if (c && dp_pred_close[i] > c)
        c = dp_pred_close[i];
    return c;
}

// The leg our own touch started: where from, how long it takes, and when the
// door it opened will start back down.
static void DoorPred_Leg(float i, entity d, __out vector start, __out float travel, __out float close) {
    float pt = dp_pred_t[i];
    start = DoorNet_ServerPos(d, pt, DoorPred_CloseAt(i, d));
    travel = max(vlen(d.dn_pos2 - start) / d.dn_speed, 0.03);
    close = d.dn_wait >= 0 ? DoorNet_OnFrame(pt, travel + d.dn_wait) : 0;
    if (close && dp_pred_close[i] > close)
        close = dp_pred_close[i];
}

// Where the door is at server time t, our own touches included.
vector DoorPred_Pos(float i, entity d, float t) {
    float pt = dp_pred_t[i];
    if (!pt || t < pt)
        return DoorPred_ServerPos(i, d, t, DoorPred_CloseAt(i, d));

    vector start;
    float travel, close;
    DoorPred_Leg(i, d, start, travel, close);
    if (t < pt + travel)
        return start + (d.dn_pos2 - start) * ((t - pt) / travel);
    if (close && t > close)
        return DoorNet_Closing(d, t - close);
    return d.dn_pos2;
}

static float DoorPred_Phase(float i, entity d, float t) {
    float pt = dp_pred_t[i];
    if (!pt || t < pt) {
        DP_HeldSpan* held = DoorPred_HeldAt(i, t);
        if (held)
            return held->state;
        DP_MotionSpan* h = DoorPred_MotionAt(i, t);
        if (h) {
            DN_Motion* m = &h->motion;
            if (h->stopped) {
                vector at = DoorNet_MotionPos(d, m, t, DoorNet_MotionClose(d, m));
                if ((at - h->stop) * (m->dest - m->from) > 0)
                    return h->stop_state;
            }
            return DoorNet_MotionPhase(d, m, t, DoorNet_MotionClose(d, m));
        }
        return DoorNet_ServerPhase(d, t, DoorPred_CloseAt(i, d));
    }

    vector start;
    float travel, close;
    DoorPred_Leg(i, d, start, travel, close);
    if (t < pt + travel)
        return STATE_UP;
    if (close && t > close) {
        float down = max(vlen(d.dn_pos1 - d.dn_pos2) / d.dn_speed, 0.03);
        return t < close + down ? STATE_DOWN : STATE_BOTTOM;
    }
    return STATE_TOP;
}

// Brushes normally sit at the last rendered view's time. Temporarily link
// them at a blast's time for visibility, or at a projectile's flight time
// (receipt time during catch-up), then restore the rendered positions. These
// scopes must not nest; they change neither schedules nor replay trigger lineage.
.vector dp_trace_org;
.float dp_trace_solid, dp_trace_moved;
static float dp_move_scope;     // the scope is a movement command's (DoorPred_BeginMove)

void DoorPred_MoveForTrace(float t, vector from = '0 0 0', vector to = '0 0 0',
                           float bounded = FALSE, float trace_hit = 0, float dimension_filter = FALSE) {
    if (!dp_count) return;
    for (int i = 0; i < DP_MAX; i++) {
        entity d = dp_door[i];
        if (!d) continue;
        vector at = DoorPred_Pos(i, d, t);
        d.dp_trace_moved = FALSE;
        float live = DoorPred_AliveAt(d, t);
        if (dp_move_scope)
            live = (PM_DoorMoveAlive(d, t) && DoorPred_Collides(d));
        else if (dimension_filter && !((int)trace_hit & DoorPred_SolidMaskAt(d, t)))
            live = FALSE;
        float desired = live ? SOLID_BSP : SOLID_NOT;
        if (at == d.origin && desired == d.solid) continue;
        if (bounded && desired == d.solid && !d.dp_detached && !d.dp_retire_t) {
            float frac;
            vector lo = d.mins - '32 32 32', hi = d.maxs + '32 32 32';
            if (!SegBox(from, to, d.origin + lo, d.origin + hi, &frac))
                if (!SegBox(from, to, at + lo, at + hi, &frac)) continue;
        }
        d.dp_trace_org = d.origin;
        d.dp_trace_solid = d.solid;
        d.dp_trace_moved = TRUE;
        d.solid = desired;
        setorigin(d, at);
    }
}

void DoorPred_RestoreAfterTrace() {
    if (!dp_count) return;
    for (int i = 0; i < DP_MAX; i++) {
        entity d = dp_door[i];
        if (d && d.dp_trace_moved) {
            d.solid = d.dp_trace_solid;
            setorigin(d, d.dp_trace_org);
            d.dp_trace_moved = FALSE;
        }
    }
}

// The doors as the move's physents, for the duration of one move: at the
// command's time, solid where this player's movement collides with them (the
// movement dimensions, independent of trigger and brush-touch permission) and
// not solid otherwise.  The server's move traces the world with no candidate
// list, so there is no distance cutoff here either.  The move's own nudge and
// slide then meet them as the server's do.  Not nested with the trace scopes
// above.
void DoorPred_BeginMove(entity ent, float t) {
    dp_move_scope = TRUE;
    DoorPred_MoveForTrace(t);
}

void DoorPred_EndMove() {
    dp_move_scope = FALSE;
    DoorPred_RestoreAfterTrace();
}

float dp_debug_seq;     // the command the debug lines are about, 0 for none
float dp_debug_last;    // newest command they have been about

// SV_RunCmd shares its brush-touch set across recursive halves. Replay each
// whole command afresh; a brush callback may only run at its first impact.
// Native recovery can also share this set across commands in one packet: the
// set is cleared once per SV_PreRunCmd, and a packet that recovers lost
// commands runs several.  Not mirrored, and it cannot be: which commands
// share a packet is decided by loss the client learns of only from the
// acknowledgement, after it has already predicted them.  A feigned spy
// stopped by a door on the first of a recovered pair is stopped again on the
// second here, where native keeps the second's sideways velocity; the
// snapshot corrects it.
static int dp_touch_serial, dp_touch_stamp[DP_MAX];
void DoorPred_BeginCommand() {
    dp_touch_serial++;
}

// SV_RunCmd calls the touch of each brush the move ran into, after the move;
// door_touch is where a feigning spy's contact is noticed.  The move's own
// touch list says which doors those were.
void DoorPred_BrushTouches(entity ent) {
    if (pstate_pred.playerclass != PC_SPY)
        return;
    for (float k = 0; k < pmqc.numtouch; k++) {
        entity d = pmqc.touched[k];
        if (!d || !d.dp_slot || !d.dn_touches)
            continue;
        float i = d.dp_slot - 1;
        if (dp_touch_stamp[i] == dp_touch_serial)
            continue;
        dp_touch_stamp[i] = dp_touch_serial;
        Feign_FuncTouch(ent, &pstate_pred.tfstate, FALSE);
    }
}

// Native player physics links the final hull and touches overlapping fields
// after each movement step. Crossing a field without ending in it does not
// fire it. Mirror door_trigger_touch and the field's one-second debounce.
void DoorPred_Touch(entity ent, float t) {
    float flight_changed = FALSE;
    const vector margin = '1 1 1';  // the engine grows both boxes a unit when linking
    for (float i = 0; i < DP_MAX; i++) {
        entity d = dp_door[i];
        if (!d || !d.dn_fires || !PM_DoorMoveAlive(d, t))
            continue;
        vector lo = d.dn_fmin - ent.maxs - margin;
        vector hi = d.dn_fmax - ent.mins + margin;
        if (ent.origin.x < lo.x || ent.origin.x > hi.x ||
            ent.origin.y < lo.y || ent.origin.y > hi.y ||
            ent.origin.z < lo.z || ent.origin.z > hi.z)
            continue;
        if (t < max(d.dn_fieldready, dp_pred_ready[i]))
            continue;
        dp_pred_ready[i] = t + 1;
        float ph = DoorPred_Phase(i, d, t);
        if (ph == STATE_BOTTOM || ph == STATE_DOWN) {
            if (!dp_pred_t[i]) {
                dp_pred_t[i] = t;
                flight_changed = TRUE;
                if (CVARF(pm_doorsdebug) && dp_debug_seq)
                    printf("DPT seq=%.0f t=%.4f door=%.0f opens from %v\n",
                           dp_debug_seq, t, d.dn_doornum, DoorPred_Pos(i, d, t));
            }
        } else if (ph == STATE_TOP && d.dn_wait >= 0) {
            float later = DoorNet_OnFrame(t, d.dn_wait);
            if (later > dp_pred_close[i]) {
                dp_pred_close[i] = later;
                flight_changed = TRUE;
            }
        }
    }
    if (flight_changed)
        PM_DoorOwnFlightChanged();
}

float DoorPred_Active() {
    return dp_count > 0;
}

// Debug: what was shown for each command, to hold against the server's copy
// when it is acknowledged.  The first prediction of it, made as it was the
// newest: that is the one on screen, a round trip ahead of the server.  A later
// replay starts nearer to it and has less to get wrong.
static vector dp_shown[64];
static float dp_shown_seq[64];

void DoorPred_DebugShown(float seq, vector org) {
    if (dp_shown_seq[seq & 63] == seq)
        return;
    dp_shown[seq & 63] = org;
    dp_shown_seq[seq & 63] = seq;
}

static float DoorPred_Near(vector p, float r) {
    for (float i = 0; i < DP_MAX; i++) {
        entity d = dp_door[i];
        if (!d)
            continue;
        vector lo = d.dn_org + d.dn_bmin, hi = d.dn_org + d.dn_bmax;
        if (p_x > lo_x - r && p_x < hi_x + r && p_y > lo_y - r && p_y < hi_y + r &&
            p_z > lo_z - r && p_z < hi_z + r)
            return TRUE;
    }
    return FALSE;
}

void DoorPred_DebugAck(float seq, vector server_org, float server_t) {
    if (!CVARF(pm_doorsdebug) || !dp_count || dp_shown_seq[seq & 63] != seq)
        return;
    if (!DoorPred_Near(server_org, 160))
        return;
    vector e = dp_shown[seq & 63] - server_org;
    printf("DPE seq=%.0f st=%.4f err=%.2f %v sv=%v\n", seq, server_t, vlen(e), e, server_org);
}

void DoorPred_AddToScene() {
    DoorPred_PruneHistory();
    if (!dp_count)
        return;
    float t = time;
    if (PM_Enabled() && game_state.is_alive)
        t = dp_view_time;
    float dbg = CVARF(pm_doorsdebug) > 1;
    for (float i = 0; i < DP_MAX; i++) {
        entity d = dp_door[i];
        if (!d)
            continue;
        if (!DoorPred_AliveAt(d, t))
            continue;
        vector o = DoorPred_Pos(i, d, t);
        setorigin(d, o);
        addentity(d);
        if (dbg && (o != d.dn_pos1 || dp_pred_t[i]))
            printf("DPV t=%.4f door=%.0f z=%.2f pred=%.4f\n", t, d.dn_doornum, o_z, dp_pred_t[i]);
    }
}
