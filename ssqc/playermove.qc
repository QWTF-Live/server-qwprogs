// Player movement on the server: SV_RunClientCommand, the engine hook that
// hands each command's move to QuakeC (share/playermove.qc has the move).
//
// With this function defined the engine runs PlayerPreThink once per command
// and then calls here, and runs none of its own movement -- not even the
// halving of a command longer than 50 ms, which is now the move's to do.
// The hook finishes each whole command through PlayerPostThinkCommand.
// Fire weapons and drain knocks before recovery moves the next command. The
// engine's final PostThink call publishes their final state and clears the
// packet's touch set.
//
// Who gets which move:
//   - A player predicting movement (PF_PMOVE) runs the QuakeC move, the same
//     code their client replays, so the two cannot differ on the integrator.
//   - Everyone else -- engine spectators, players without pmove -- runs the
//     engine's own move through runstandardplayerphysics, halved as
//     SV_RunCmd halved it, so for them nothing changes.
//
// localinfo pmove_qc (short pmqc) picks the mode, read once a frame:
//   0  the engine's move for everyone (the hook does only the bookkeeping)
//   1  the QuakeC move for predicting players
//   2  dual: the QuakeC move runs first as a shadow, with no side effects,
//      then the engine's move as the truth, and the two results are compared
//      per command -- the measure of how far the port is from the engine.
//      `cmd pmqc_status` prints what has accumulated.
// Measured with 2 against the real client harness: with float coordinates
// (sv_bigcoords, production) the two moves agree to the bit over every case
// run -- walking, dashing, bunny jumps at 77 and 17 fps, swimming, corpses,
// doors -- so 1 is the default and 2 is kept for measuring.

static float pmqc_mode;
static float pmqc_minpitch, pmqc_maxpitch;
static float pmqc_sv_maxspeed;   // sv_maxspeed, for a player with no maxspeed of its own

.entity pmqc_touched[PMQC_TOUCH_MAX];   // solid entities touched this packet, each once
.vector pmqc_angles;   // the body's angles after the last command

// Dual-mode tallies, per player.
.float pmqc_n, pmqc_nbad, pmqc_maxpos, pmqc_maxvel, pmqc_sumpos;
.float pmqc_nground, pmqc_nwater, pmqc_njump, pmqc_nwj;

// movevars_t as SV_SetMoveVars and SV_RunCmd read it from the cvars.  The
// empty-string defaults are the engine's.
void PMQC_ServerVars() {
    pmqc_vars.gravity = cvar("sv_gravity");
    pmqc_vars.stopspeed = cvar("sv_stopspeed");
    pmqc_sv_maxspeed = cvar("sv_maxspeed");
    pmqc_vars.spectatormaxspeed = cvar("sv_spectatormaxspeed");
    pmqc_vars.accelerate = cvar("sv_accelerate");
    pmqc_vars.wateraccelerate = cvar("sv_wateraccelerate");
    pmqc_vars.friction = cvar("sv_friction");
    pmqc_vars.waterfriction = cvar("sv_waterfriction");
    pmqc_vars.stepheight = cvar_string("sv_stepheight") != "" ? cvar("sv_stepheight") : 18;
    pmqc_vars.bunnyspeedcap = cvar("pm_bunnyspeedcap");
    pmqc_vars.ktjump = cvar("pm_ktjump");
    pmqc_vars.slidefix = cvar("pm_slidefix") != 0;
    pmqc_vars.airstep = cvar("pm_airstep") != 0;
    pmqc_vars.pground = cvar("pm_pground") != 0;
    pmqc_vars.stepdown = cvar("pm_stepdown") != 0;
    pmqc_vars.walljump = cvar("pm_walljump");
    pmqc_vars.slidyslopes = cvar("pm_slidyslopes") != 0;
    pmqc_vars.autobunny = cvar("pm_autobunny") != 0;
    pmqc_vars.bunnyfriction = cvar("pm_bunnyfriction") != 0;
    pmqc_vars.watersinkspeed = cvar_string("pm_watersinkspeed") != "" ? cvar("pm_watersinkspeed") : 60;
    pmqc_vars.flyfriction = cvar_string("pm_flyfriction") != "" ? cvar("pm_flyfriction") : 4;
    string edge = cvar_string("pm_edgefriction");
    pmqc_vars.edgefriction = edge != "" ? cvar("pm_edgefriction") : 2;
    pmqc_vars.qwedgebox = edge == "";
    pmqc_maxvelocity = cvar("sv_maxvelocity");
    pmqc_minpitch = cvar_string("sv_minpitch") != "" ? cvar("sv_minpitch") : -70;
    pmqc_maxpitch = cvar_string("sv_maxpitch") != "" ? cvar("sv_maxpitch") : 80;
    pmqc_mode = CF_GetSetting("pmqc", "pmove_qc", "1");
    // The move does not carry PM_NudgePosition's 1/8 rounding of the origin,
    // which the engine applies when a client's coordinates are 16-bit.  With
    // sv_bigcoords (production, and the engine's default) every client has
    // float coordinates and the two moves agree to the bit; without it they
    // would not, so the engine keeps the move.
    static float warned;
    if (pmqc_mode && !cvar("sv_bigcoords")) {
        pmqc_mode = 0;
        if (!warned) {
            warned = TRUE;
            print("pmove_qc: sv_bigcoords is off; the engine's move stays\n");
        }
    }
}

// Per player: maxspeed and the gravity multiplier, as the engine's path takes
// them from the client record it refreshes from these fields each frame.
static void PMQC_PlayerVars(entity e) {
    pmqc_vars.maxspeed = e.maxspeed ? e.maxspeed : pmqc_sv_maxspeed;
    pmqc_vars.entgravity = e.gravity ? e.gravity : 1;
}

// SV_RunCmd halves a command longer than 50 ms, the odd millisecond to the
// second half, and each half is a move of its own: it links and touches
// between them, so a teleporter or a pusher met in the first half has moved
// the player before the second starts.  Both moves here keep that.
static void PMQC_EachHalf(float msec, void(float msec) half) {
    if (msec > 50) {
        float first = floor(msec / 2);
        PMQC_EachHalf(first, half);
        PMQC_EachHalf(msec - first, half);
        return;
    }
    half(msec);
}

// The engine's own move: the builtin would take 50 ms chunks instead, and
// the engine's client prediction (what a player without pmove runs) halves.
static void PMQC_EngineHalf(float msec) {
    input_timelength = msec * 0.001;
    Race_HalfBegin();
    runstandardplayerphysics(self);
    Race_HalfEnd(msec);
    // SV_RunCmd's path did this after each half and the builtin does not:
    // with auto-bunny the QC is told the button was released, so the next
    // jump sounds and counts.
    if ((self.pmove_flags & PMF_JUMP_HELD) && pmqc_vars.autobunny)
        self.flags |= FL_JUMPRELEASED;
}

// SV_RunCmd's clamp of the view pitch after the move, for a walking player
// under the world's gravity: a client that sends more is not let benefit
// from it.  The hook returns before that code, so both moves clamp here.
static void PMQC_ClampPitch() {
    if (self.fixangle || self.movetype != MOVETYPE_WALK || self.gravitydir != '0 0 0')
        return;
    self.v_angle_x = bound(pmqc_minpitch, self.v_angle_x, pmqc_maxpitch);
}

static void PMQC_EngineMove(float msec) {
    float held = input_timelength;
    PMQC_EachHalf(msec, PMQC_EngineHalf);
    input_timelength = held;
    PMQC_ClampPitch();
}

// SV_PreRunCmd clears the engine's touched set before a packet's commands;
// The engine's final PlayerPostThink call, after them, clears ours. The
// engine's move here keeps the packet's set too: the fork's builtin leaves
// it alone under the hook rather than clearing it per call.
void PMQC_PacketEnd(entity pl) {
    for (float i = 0; i < PMQC_TOUCH_MAX; i++)
        pl.pmqc_touched[i] = world;
    // The pitch each command restored (SV_RunClientCommand) stands clamped
    // between packets, as SV_RunCmd left it.
    entity held = self;
    self = pl;
    PMQC_ClampPitch();
    self = held;
    pl.pmqc_angles = pl.angles;
}

// What the engine does after each half's move: link, touch the triggers the
// position overlaps, and touch each solid entity the move ran into -- once
// per entity per packet (its playertouch bitmask).  SV_RunCmd went on to call
// the player's own touch with each of them; the builtin never has, and
// player_touch's one live test (a spy's disguise) is of both parties, so
// neither move here does.
static void PMQC_Touch(entity pl) {
    setorigin(pl, pl.origin);
    if (ghost_command)
        return;   // replay only moves against the map and touches nothing
    // The engine's touch sets time to the physics frame's and leaves it: the
    // command after a trigger then published its clock against a different
    // reference from one that touched none, up to a frame apart.
    float held_time = time;
    touchtriggers(pl);
    time = held_time;

    entity held_self = self, held_other = other;
    for (float i = 0; i < pmqc.numtouch; i++) {
        entity t = pmqc.touched[i];
        if (!t || !t.touch)
            continue;
        if (!(pl.dimension_solid & t.dimension_hit))
            continue;   // notouch: the engine lists it, solid, and does not call it
        float seen = FALSE, slot = -1;
        for (float j = 0; j < PMQC_TOUCH_MAX; j++) {
            if (pl.pmqc_touched[j] == t)
                seen = TRUE;
            else if (slot < 0 && !pl.pmqc_touched[j])
                slot = j;
        }
        if (seen)
            continue;
        if (slot >= 0)
            pl.pmqc_touched[slot] = t;
        self = t;
        other = pl;
        t.touch();
    }
    self = held_self;
    other = held_other;
}

// The QuakeC move for one half, read from and written back to the entity
// as the engine's is, so the touches between halves act on the player.
static void PMQC_QCHalf(float msec) {
    PMQC_PlayerVars(self);
    PMQC_Begin(self, PMQC_TypeFor(self, self.health <= 0), self.teleport_time);
    Race_HalfBegin();
    PMQC_RunCommand(msec, input_angles, input_movevalues, input_buttons);
    PMQC_Finish(self);
    Race_HalfEnd(msec);
    self.teleport_time = pmqc.waterjumptime;
    PMQC_Touch(self);
}

static void PMQC_QCMove(float msec) {
    PMQC_EachHalf(msec, PMQC_QCHalf);
    PMQC_ClampPitch();
}

// Dual mode: the QuakeC move as a shadow.  It reads the entity and writes
// nothing back -- not even the trace mask it borrows is left changed -- so the
// engine's move that follows starts from the same state the shadow did.  The
// whole command runs as one, halved inside the move, with no touches between
// the halves: a teleporter met mid-command counts as a mismatch.
static vector pmqc_shadow_org, pmqc_shadow_vel;
static float pmqc_shadow_onground, pmqc_shadow_water, pmqc_shadow_jump, pmqc_shadow_wj;

static void PMQC_ShadowMove(float msec) {
    PMQC_PlayerVars(self);
    PMQC_Begin(self, PMQC_TypeFor(self, self.health <= 0), self.teleport_time);
    PMQC_RunCommand(msec, input_angles, input_movevalues, input_buttons);
    PMQC_Abandon(self);
    pmqc_shadow_org = pmqc.origin;
    pmqc_shadow_vel = pmqc.velocity;
    pmqc_shadow_onground = pmqc.onground;
    pmqc_shadow_water = pmqc.waterlevel;
    pmqc_shadow_jump = pmqc.jump_held;
    pmqc_shadow_wj = pmqc.waterjumptime;
}

static void PMQC_Compare(float msec) {
    float dpos = vlen(self.origin - pmqc_shadow_org);
    float dvel = vlen(self.velocity - pmqc_shadow_vel);
    float ground = ((self.flags & FL_ONGROUND) != 0) != pmqc_shadow_onground;
    float water = self.waterlevel != pmqc_shadow_water;
    float jump = ((self.pmove_flags & PMF_JUMP_HELD) != 0) != pmqc_shadow_jump;
    float wj = self.teleport_time != pmqc_shadow_wj;

    self.pmqc_n++;
    self.pmqc_sumpos += dpos;
    if (dpos > self.pmqc_maxpos) self.pmqc_maxpos = dpos;
    if (dvel > self.pmqc_maxvel) self.pmqc_maxvel = dvel;
    self.pmqc_nground += ground;
    self.pmqc_nwater += water;
    self.pmqc_njump += jump;
    self.pmqc_nwj += wj;
    if (dpos > 0.01 || dvel > 0.1 || ground || water || jump || wj) {
        self.pmqc_nbad++;
        if (pm_debug)
            sprint(self, PRINT_HIGH, strcat(
                sprintf("pmqc: seq=%.0f msec=%.0f dpos=%.4f %v dvel=%.3f og=%.0f", self.cmd_sequence, msec,
                        dpos, self.origin - pmqc_shadow_org, dvel, (float)!!(self.flags & FL_ONGROUND)),
                sprintf("%s%s%s%s\n", ground ? " ground" : "", water ? " water" : "",
                        jump ? " jump" : "", wj ? " waterjump" : "")));
    }
}

// cmd pmqc_status: the dual-mode tallies.
void PMQC_Status(entity to) {
    sprint(to, PRINT_HIGH, sprintf("pmove_qc %.0f (0 engine, 1 qc, 2 dual)\n", pmqc_mode));
    if (pmqc_mode != 2)
        return;
    sprint(to, PRINT_HIGH, strcat(
        sprintf("%-16s %7s %6s %8s %8s %8s", "name", "cmds", "bad", "maxpos", "meanpos", "maxvel"),
        sprintf(" %5s %5s %5s %5s\n", "grnd", "water", "jump", "wjump")));
    for (entity p = find(world, classname, "player"); p; p = find(p, classname, "player")) {
        if (!p.pmqc_n)
            continue;
        sprint(to, PRINT_HIGH, strcat(
            sprintf("%-16s %7.0f %6.0f %8.4f %8.5f %8.3f", substring(p.netname, 0, 15),
                    p.pmqc_n, p.pmqc_nbad, p.pmqc_maxpos, p.pmqc_sumpos / p.pmqc_n, p.pmqc_maxvel),
            sprintf(" %5.0f %5.0f %5.0f %5.0f\n", p.pmqc_nground, p.pmqc_nwater, p.pmqc_njump, p.pmqc_nwj)));
    }
}

// Movement only: the live hook and the death ghost finish their own actions.
void PMQC_MoveCommand() {
    // The builtin's own rounding of the command length to whole milliseconds.
    float msec = floor(input_timelength * 1000 + 0.5);

    if (self.is_spectator || self.classname != "player" || pmqc_mode == 0 ||
        !(self.predict_flags & PF_PMOVE)) {
        PMQC_EngineMove(msec);
    } else if (pmqc_mode == 2 && !ghost_command) {
        // A death ghost's commands would pollute the tallies: measure the living.
        PMQC_ShadowMove(msec);
        PMQC_EngineMove(msec);
        PMQC_Compare(msec);
    } else {
        PMQC_QCMove(msec);
    }
}

void DoorNet_ConsumeRetirements();
void DoorNet_RecordCollisions();
void Race_CommandMoveStart();
void Race_CommandEnd();
void Race_SpectatorFollow();
void SV_RunClientCommand() {
    // After PreThink: even a brush removed there is absent from this move.
    DoorNet_ConsumeRetirements();
    DoorNet_RecordCollisions();
    float raw_pitch = self.v_angle_x;
    Race_CommandMoveStart();
    PMQC_MoveCommand();
    Race_SpectatorFollow();
    float clamped = self.v_angle_x;
    if (!self.is_spectator && self.classname == "player")
        PlayerPostThinkCommand();
    // After the weapon frame too, so what the command fires is resolved with
    // the command (share/race.qc); before the raw pitch goes back, so the
    // trace holds the pitch the move used.
    Race_CommandEnd();
    // The engine sends a reliable angle change for any difference between
    // v_angle now and as the command set it; SV_RunCmd clamped after making
    // that test.  Clamped here, every over-limit command (concussion's input
    // can carry one) pulled the view back by its overshoot, each in flight.
    // The move and the command's fire used the clamped pitch; hand the
    // command's own back, unless something since has set it.
    if (!self.fixangle && self.v_angle_x == clamped)
        self.v_angle_x = raw_pitch;
    self.pmqc_angles = self.angles;
}

// SV_RunCmd turned the body to the view only for a player with a movetype;
// the hook's path does it for any player alive, before PlayerPreThink, so a
// settled feign (MOVETYPE_NONE) turned with the mouse.  Put back what the
// last command left.
void PMQC_HoldAngles() {
    if (self.movetype == MOVETYPE_NONE && self.health > 0)
        self.angles = self.pmqc_angles;
}
