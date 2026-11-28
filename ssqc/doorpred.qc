// Door prediction, server side (share/doorpred.qc has the why).
//
// A door the client can run itself gets a companion that streams its motion to
// clients predicting doors (CSQC_DOOR_PRED), and stops being sent to them as an
// engine entity.  Everyone else -- engine prediction, demos -- gets the door as
// before.
//
// Which doors: ones a touch opens.  A door with a trigger field of its own, not
// toggled, keyed, shot or targeted, so the field and the state are the whole
// story.  And one nobody stands on: the client's move traces the door copy
// it draws, but a door that is also a floor would carry a rider, which is
// the engine's to do, so it stays an engine entity.

static int dn_next_serial;
float dn_ready;     // the doors have their companions (race's snapshot waits for it)
static float dn_frame_end, dn_frame_start, dn_previous_start;

.entity dn_net;         // a door: its companion
.entity dn_door;        // a companion: its door
.vector dn_legfrom;     // a door: where the leg it is on started
.float dn_stalled, dn_block_ltime; // a block holds its local clock until it moves
.float dn_block_world;  // a door: world time the hold it is in began
.float dn_pending_seq, dn_pending_gen; // a player: next command to consume the push
.float dn_pending_onground;
.vector dn_pending_push;
.int dn_fires_mask[8];  // current activation results for up to 256 player slots
.int dn_collides_mask[8], dn_touches_mask[8];

// Native pusher physics runs after PostThink's movement snapshot. Its damage
// impulse and ground state belong before the player's next command. Even a
// zero impulse can leave the floor flag cleared after pusher rollback.
// Accumulate on the player, so multiple doors do not overwrite one another.
//
// A player held in a crushing door is pushed every pusher frame, and each
// frame changes the sum the next command will consume, so every one of those
// frames is a real change the victim's client needs.  SendFlags are per
// entity, though: the other door-predicting clients get the motion block
// those frames too, with nothing new in it -- some 50 bytes a frame for as
// long as the victim lasts in there, which is seconds at most.  Carrying the
// push by a per-player message instead would spare them; not done.
void DoorNet_RecordPush(entity victim, vector impulse) {
    if (!self.dn_net || victim.classname != "player")
        return;
    float seq = victim.cmd_sequence + 1;
    float changed = impulse != '0 0 0';
    if (victim.dn_pending_seq != seq || victim.dn_pending_gen != victim.spawn_gen) {
        victim.dn_pending_push = '0 0 0';
        victim.dn_pending_seq = seq;
        victim.dn_pending_gen = victim.spawn_gen;
        changed = TRUE;
    }
    victim.dn_pending_push += impulse;
    float onground = (victim.flags & FL_ONGROUND) != 0;
    if (victim.dn_pending_onground != onground)
        changed = TRUE;
    victim.dn_pending_onground = onground;
    if (changed)
        self.dn_net.SendFlags |= DN_MOTION;
}

// Could a player stand on the door's top face with the door at `at`?
static float DoorNet_Standable(entity d, vector at) {
    vector p = at + (d.mins + d.maxs) * 0.5;
    p_z = at_z + d.maxs_z + 25;     // feet (hull mins_z -24) a unit above the top
    tracebox(p, VEC_HULL_MIN, VEC_HULL_MAX, p, MOVE_NOMONSTERS, d);
    return !trace_startsolid && !trace_allsolid;
}

static float DoorNet_Eligible(entity d) {
    entity m = d.owner;
    if (!m || !m.trigger_field)
        return FALSE;   // a button, a key, damage, or a target opens it
    if ((m.spawnflags & 32) || d.health || d.items || m.items || d.speed <= 0)
        return FALSE;
    if (DoorNet_Standable(d, d.pos1) || DoorNet_Standable(d, d.pos2))
        return FALSE;
    return TRUE;
}

// Entity references survive removal until the slot is reused. Check both
// liveness and the backlink so a companion cannot adopt a new entity there.
static float DoorNet_Valid(entity n) {
    if (!n || wasfreed(n))
        return FALSE;
    entity d = n.dn_door;
    if (!d || wasfreed(d))
        return FALSE;
    return d.dn_net == n;
}

// Asked for, and the movement replay that does the colliding is running: it
// is switched on from the same userinfo, and only for a player.
float DoorNet_Wanted(entity pl) {
    return pl.classname == "player" && ClientPred_Enabled(pl, CSQC_DOOR_PRED) &&
           (pl.predict_flags & PF_PMOVE);
}

// The engine copy, for everyone but a client drawing and colliding with its own.
// A demo is built with other == world, and keeps it.
float DoorNet_Customize() {
    // With no companion the engine copy supplies both drawing and collision.
    if (!DoorNet_Valid(self.dn_net) || self.dn_net.dn_door != self)
        return TRUE;
    return !DoorNet_Wanted(other);
}

static float DoorNet_Collides(entity d, entity viewer) {
    // SV_MoveDimensionHit falls back to dimension_hit only when move is zero.
    int mask = (int)(viewer.dimension_move ? viewer.dimension_move : viewer.dimension_hit);
    return (mask & (int)d.dimension_solid) != 0;
}

static float DoorNet_BrushTouches(entity d, entity viewer) {
    // A selected solid can block movement with its callback suppressed.
    return ((int)viewer.dimension_solid & (int)d.dimension_hit) != 0;
}

static float DoorNet_TouchAllowed(entity field, entity viewer) {
    // World_TouchLinks filters the player's solid dimension against the
    // trigger's hit dimension before invoking door_trigger_touch.
    if (!viewer.playerclass || !((int)viewer.dimension_solid & (int)field.dimension_hit))
        return FALSE;
    return Activated(field, viewer);
}

// Capture can run after the first successful frame, before Frame observes
// the release. Both paths retain the same actual last held frame boundary.
static void DoorNet_RecordResume(entity d, float last_held) {
    if (!d.dn_resume_tref && d.dn_resume_rem > 0 &&
        (d.dn_resume_state == STATE_UP || d.dn_resume_state == STATE_DOWN) &&
        last_held >= d.dn_resume_hold_t)
        d.dn_resume_tref = last_held;
}

// A snapshot can be built between physical frames, after a player command.
// The linked pose and local pusher clock still belong to the last completed
// frame, whose boundary StartFrame captured before its physics ran.
static void DoorNet_Capture(entity n, entity d, entity viewer) {
    entity f = d.owner.trigger_field;

    n.dn_modelindex = d.modelindex;
    n.dn_doornum = num_for_edict(d);
    n.dn_pos1 = d.pos1;
    n.dn_pos2 = d.pos2;
    n.dn_speed = d.speed;
    n.dn_wait = d.wait;
    // An ordinary owner can have a toggle leaf. door_fire opens the group,
    // but door_hit_top checks the leaf's flag and never schedules its close.
    if (d.spawnflags & 32)
        n.dn_wait = -1;
    n.dn_bmin = d.mins;
    n.dn_bmax = d.maxs;
    n.dn_fmin = f.absmin;
    n.dn_fmax = f.absmax;

    n.dn_tref = dn_frame_end;
    n.dn_state = d.state;
    n.dn_org = d.origin;
    n.dn_held = (d.dn_stalled && d.ltime <= d.dn_block_ltime);
    n.dn_hold_t = d.dn_block_world;
    if (d.dn_stalled && !n.dn_held)
        DoorNet_RecordResume(d, dn_frame_start);
    n.dn_resume_tref = d.dn_resume_tref;
    n.dn_resume_hold_t = d.dn_resume_hold_t;
    n.dn_resume_state = d.dn_resume_state;
    n.dn_resume_org = d.dn_resume_org;
    n.dn_resume_from = d.dn_resume_from;
    n.dn_resume_dest = d.dn_resume_dest;
    n.dn_resume_elapsed = d.dn_resume_elapsed;
    n.dn_resume_rem = d.dn_resume_rem;
    float speed = vlen(d.velocity);
    if (speed > 0 && d.think == SUB_CalcMoveDone && d.nextthink > d.ltime) {
        n.dn_from = d.dn_legfrom;
        n.dn_dest = d.finaldest;
        n.dn_rem = d.nextthink - d.ltime;
        n.dn_elapsed = vlen(d.origin - d.dn_legfrom) / speed;
    } else {
        n.dn_from = n.dn_dest = d.origin;
        n.dn_rem = n.dn_elapsed = 0;
    }
    n.dn_close = 0;
    if (d.state == STATE_TOP && d.think == door_go_down && d.nextthink > d.ltime)
        n.dn_close = n.dn_tref + d.nextthink - d.ltime;
    n.dn_fieldready = f.attack_finished;

    n.dn_push_seq = n.dn_push_gen = 0;
    n.dn_push_onground = 0;
    n.dn_push_mins = VEC_HULL_MIN;
    n.dn_push_maxs = VEC_HULL_MAX;
    n.dn_push = '0 0 0';
    if (viewer.dn_pending_seq == viewer.cmd_sequence + 1 &&
        viewer.dn_pending_gen == viewer.spawn_gen) {
        n.dn_push_seq = viewer.dn_pending_seq;
        n.dn_push_gen = viewer.dn_pending_gen;
        n.dn_push = viewer.dn_pending_push;
        n.dn_push_onground = (viewer.flags & FL_ONGROUND) != 0;
        n.dn_push_mins = viewer.mins;
        n.dn_push_maxs = viewer.maxs;
    }

    n.dn_cseq = viewer.cmd_sequence;
    n.dn_cgen = viewer.spawn_gen;
    n.dn_solid_mask = (int)d.dimension_solid;
    n.dn_policy_t = RealTime();
    n.dn_fires = DoorNet_TouchAllowed(f, viewer);
    n.dn_collides = DoorNet_Collides(d, viewer);
    n.dn_touches = DoorNet_BrushTouches(d, viewer);
}

float DoorNet_Send(entity viewer, float sf) {
    if (!DoorNet_Valid(self))
        return FALSE;
    if (!DoorNet_Wanted(viewer))
        return FALSE;   // and removed from a client that stopped asking
    viewer.dn_streamed_doors = TRUE;
    DoorNet_Capture(self, self.dn_door, viewer);
    return DoorNet_Write(sf);
}

// doors.qc, on every change of leg or schedule, with self the door.
void DoorNet_Changed() {
    if (self.dn_net)
        self.dn_net.SendFlags |= DN_MOTION;
}

// doors.qc, as a leg starts: what DoorNet_Capture measures the leg from.
void DoorNet_LegStart() {
    self.dn_stalled = FALSE;  // a blocked door that reversed has a new live leg
    self.dn_resume_tref = self.dn_resume_rem = 0;
    self.dn_legfrom = self.origin;
    DoorNet_Changed();
}

void DoorNet_Blocked() {
    if (!self.dn_stalled || self.ltime > self.dn_block_ltime) {
        self.dn_block_world = time;
        self.dn_resume_tref = 0;
        DoorNet_Changed();
    }
    self.dn_stalled = TRUE;
    self.dn_block_ltime = self.ltime;
    // Native has already restored the pusher before calling blocked. Retain
    // its actual held geometry and clock, before damage can change the leg.
    self.dn_resume_hold_t = self.dn_block_world;
    self.dn_resume_state = self.state;
    self.dn_resume_org = self.origin;
    self.dn_resume_from = self.dn_legfrom;
    self.dn_resume_dest = self.finaldest;
    float speed = vlen(self.velocity);
    self.dn_resume_elapsed = speed > 0 ? vlen(self.origin - self.dn_legfrom) / speed : 0;
    self.dn_resume_rem = max(0, self.nextthink - self.ltime);
}

// The players a policy is computed for, listed once a frame and shared by
// every door: the check used to walk every edict per door per frame, which
// on a twenty-door map was most of a million classname compares a second
// before any Activated() ran.  Slot word and bit come with them.
static entity dn_viewer[256];
static int dn_viewer_word[256], dn_viewer_bit[256];
static int dn_viewers, dn_viewers_overflow;

static void DoorNet_ListViewers() {
    int count;
    entity* players = find_list(classname, "player", EV_STRING, count);
    dn_viewers = 0;
    dn_viewers_overflow = FALSE;
    for (int i = 0; i < count; i++) {
        entity p = players[i];
        if (!DoorNet_Wanted(p))
            continue;
        int slot = (int)num_for_edict(p) - 1;
        if ((slot >> 5) >= 8 || dn_viewers >= dn_viewer.length) {
            // Keep updates flowing if a server exceeds the cached slots.
            dn_viewers_overflow = TRUE;
            continue;
        }
        dn_viewer[dn_viewers] = p;
        dn_viewer_word[dn_viewers] = slot >> 5;
        dn_viewer_bit[dn_viewers] = 1i << (slot & 31);
        dn_viewers++;
    }
}

// A short-lived item grant or class/team change can fall entirely between
// periodic refreshes. Compare activation and both native dimension predicates,
// and dirty the policy only when a viewer's result changes.
.int dn_last_solid_mask;
static void DoorNet_CheckPolicy(entity n, entity d) {
    if(n.dn_last_solid_mask != (int)d.dimension_solid) {
        n.dn_last_solid_mask = (int)d.dimension_solid;
        n.SendFlags |= DN_FIRES;
    }
    int fires[8], collides[8], touches[8];
    entity field = d.owner.trigger_field;
    if (dn_viewers_overflow)
        n.SendFlags |= DN_FIRES;
    for (int i = 0; i < dn_viewers; i++) {
        entity p = dn_viewer[i];
        int word = dn_viewer_word[i], bit = dn_viewer_bit[i];
        if (DoorNet_TouchAllowed(field, p))
            fires[word] |= bit;
        if (DoorNet_Collides(d, p))
            collides[word] |= bit;
        if (DoorNet_BrushTouches(d, p))
            touches[word] |= bit;
    }
    for (int i = 0; i < fires.length; i++) {
        if (fires[i] != n.dn_fires_mask[i] ||
            collides[i] != n.dn_collides_mask[i] || touches[i] != n.dn_touches_mask[i]) {
            n.dn_fires_mask[i] = fires[i];
            n.dn_collides_mask[i] = collides[i];
            n.dn_touches_mask[i] = touches[i];
            n.SendFlags |= DN_FIRES;
        }
    }
}

void DoorNet_Frame() {
    static float inited, next_refresh;

    if (!inited) {
        if (time < 2)
            return;     // LinkDoors runs off each door's first think
        inited = TRUE;
        float n = 0, all = 0;
        for (entity d = find(world, classname, "door"); d; d = find(d, classname, "door")) {
            all++;
            if (!DoorNet_Eligible(d))
                continue;
            entity c = spawn();
            c.classname = "door_net";
            if (!d.dn_serial)
                d.dn_serial = ++dn_next_serial;
            c.dn_serial = d.dn_serial;
            c.dn_door = d;
            c.SendEntity = DoorNet_Send;
            c.SendFlags = DN_ALL;
            c.pvsflags = PVSF_IGNOREPVS;    // few, small, and needed before they are in view
            // Seen in every dimension.  A flash takes DMN_NOFLASH out of what a
            // player sees, and a companion that went with it would take the door
            // out of their collision too, the engine copy being withheld.
            c.dimension_seen = 16777215;
            d.dn_net = c;
            // Deprecated for drawing per client, which CSQC does better; this
            // is what keeps the engine copy from a client that has the CSQC one.
#pragma warning disable F326
            d.customizeentityforclient = DoorNet_Customize;
#pragma warning enable F326
            n++;
        }
        dprint(sprintf("doorpred: %d of %d doors predicted\n", n, all));
        dn_ready = TRUE;
    }

    DoorNet_ListViewers();

    // Keep a held door current through its first successful move. A block
    // changes no leg, so release otherwise waits for the periodic refresh.
    for (entity c = find(world, classname, "door_net"); c; c = find(c, classname, "door_net")) {
        if (!DoorNet_Valid(c)) {
            dremove(c);
            continue;
        }
        entity d = c.dn_door;
        DoorNet_CheckPolicy(c, d);
        if (d.dn_stalled && d.ltime > d.dn_block_ltime) {
            DoorNet_RecordResume(d, dn_previous_start);
            c.SendFlags |= DN_MOTION;
            d.dn_stalled = FALSE;
        }
    }

    // Keep the periodic refresh as a backstop for motion and field updates.
    if (time >= next_refresh) {
        next_refresh = time + 1;
        for (entity c = find(world, classname, "door_net"); c; c = find(c, classname, "door_net"))
            c.SendFlags |= DN_MOTION | DN_FIRES;
    }
}

// From PlayerPreThink, so for the real body's commands only: a death ghost's
// command runs from PostThink and never comes here.  The total goes to the
// command that consumes it and is cleared, so that no later command recovered
// in the same packet announces it again.
void DoorNet_ConsumePush() {
    if (!self.dn_pending_seq || self.dn_pending_seq > self.cmd_sequence)
        return;
    if (self.dn_pending_gen == self.spawn_gen && DoorNet_Wanted(self)) {
        DoorNet_SendConsumedPush(self.cmd_sequence, self.dn_pending_seq,
            self.spawn_gen, time, self.dn_pending_push,
            (self.flags & FL_ONGROUND) != 0, self.mins, self.maxs);
    }
    self.dn_pending_seq = 0;
    self.dn_pending_push = '0 0 0';
}

.float dn_retiring;     // a companion: its door's removal is already queued

void DoorNet_BeginFrame() {
    // Entity thinks can warp time back within this frame. Geometry changes
    // become the world's next linked state, at its end, rather than that think.
    dn_previous_start = dn_frame_start;
    dn_frame_start = time;
    dn_frame_end = time + frametime;
}

void DoorNet_ClearRetirements(entity p) {
    DN_Retirement* n = p.dn_retirements;
    p.dn_retirements = 0;
    while (n) {
        DN_Retirement* next = n->next;
        memfree(n);
        n = next;
    }
}

void DoorNet_Retire(entity d) {
    entity c = d.dn_net;
    if (!DoorNet_Valid(c) || c.dn_door != d || c.dn_retiring)
        return;
    c.dn_retiring = TRUE;
    float tref = max(dn_frame_end, RealTime());
    int count;
    entity* viewers = find_list(classname, "player", EV_STRING, count);
    for (int i = 0; i < count; i++) {
        entity p = viewers[i];
        // Keep notifying former viewers: old projectile anchors can retain
        // these brushes even after movement prediction is switched off.
        if (!p.dn_streamed_doors)
            continue;
        DN_Retirement* n = memalloc(sizeof(DN_Retirement));
        n->serial = c.dn_serial;
        n->tref = tref;
        n->next = p.dn_retirements;
        p.dn_retirements = n;
    }
}

// From SV_RunClientCommand, which a death ghost's command does not come
// through: the command named is the real body's, the first without the brush.
void DoorNet_ConsumeRetirements() {
    DN_Retirement* n = self.dn_retirements;
    self.dn_retirements = 0;
    while (n) {
        DN_Retirement* next = n->next;
        if (self.dn_streamed_doors)
            DoorNet_SendRetirement(n->serial, n->tref, self.cmd_sequence, self.spawn_gen);
        memfree(n);
        n = next;
    }
}

void DoorNet_ClearCollisions(entity p) {
    DN_Collision* n = p.dn_collisions;
    p.dn_collisions = 0;
    while (n) {
        DN_Collision* next = n->next;
        memfree(n);
        n = next;
    }
}

// Sample the predicate actually used by this real command, after PreThink.
// Snapshots can announce a policy that changed only after an earlier move.
void DoorNet_RecordCollisions() {
    if (self.classname != "player" ||
        (!self.dn_streamed_doors && !DoorNet_Wanted(self)))
        return;
    for (entity c = find(world, classname, "door_net"); c;
         c = find(c, classname, "door_net")) {
        if (!DoorNet_Valid(c))
            continue;
        DN_Collision* n = self.dn_collisions;
        while (n && n->serial != c.dn_serial)
            n = n->next;
        if (!n) {
            n = memalloc(sizeof(DN_Collision));
            n->serial = c.dn_serial;
            n->gen = -1;
            n->next = self.dn_collisions;
            self.dn_collisions = n;
        }
        float collides = DoorNet_Collides(c.dn_door, self);
        if (n->gen == self.spawn_gen && n->collides == collides)
            continue;
        n->gen = self.spawn_gen;
        n->collides = collides;
        DoorNet_SendCollision(n->serial, self.cmd_sequence, n->gen,
                              RealTime(), collides);
    }
}
