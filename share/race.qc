// Race mode: the per-command state both progs advance identically.
//
// A run's clock is the sum of the racer's own command lengths, in whole
// milliseconds, from the command that left the hold; the hold itself is
// MOVETYPE_NONE, which the server's move and the client's frozen replay both
// already model.  What is shared here is the decision made at each command
// boundary -- arm, release, count -- so the client leaves the hold on the
// command it predicts and the server on the same command when it arrives.
//
// Server: the fields live on the racer (.race_*), advanced from PlayerPreThink
// and SV_RunClientCommand.  Client: the movement replay carries them in its
// lineage (pmove.qc, PMS_Data) and the weapon replay in pstate_pred.

const float RACE_NONE = 0;      // free play, or not racing
const float RACE_HOLD = 1;      // countdown: frozen, weapons locked
const float RACE_ARMED = 2;     // frozen until the first command with input
const float RACE_RUNNING = 3;   // run clock counting
const float RACE_DONE = 4;      // finished or aborted; clock stopped

// What Race_Advance did on this command.
const float RACE_ADV_ARMED = 1;      // HOLD -> ARMED: weapons unlock
const float RACE_ADV_RELEASED = 2;   // ARMED -> RUNNING: walking, clock from 0

// MSG_RACE payloads, to clients running the CSQC only (ssqc/race.qc).
enum {
    RACEMSG_STATE = 1,   // byte phase, string racer, string course, byte ncp,
                         // byte 1 if the recipient is the racer, byte course index,
                         // float world time of the next run (0 none)
    RACEMSG_SPLIT,       // byte cp, byte ncp, int t_us
    RACEMSG_END,         // byte result (1 finished), byte reason, int t_us, string text
    RACEMSG_RESET,       // float world time of the reset
    RACEMSG_COURSES,     // byte n, then n x (string slug, string name, byte ncp, byte RACE_CF_*)
    RACEMSG_TOP10,       // string course name, byte class (0 all), byte n,
                         // then n x (byte rank, string name, int time_us, byte class)
    // M3 (race-design.md 8, 13).  Each is new; the ones above are unchanged.
    RACEMSG_BOARD,       // byte why (RACE_BOARD_*), byte course index, byte class, byte n, then n x
                         //   (byte rank, string name, int time_us, byte class, byte RACE_RF_*,
                         //    byte nsplit, nsplit x int split_us): splits for the podium and the
                         //    viewer's own row only;
                         // then the viewer's PB and the racer's PB on the board, each
                         //   int time_us (0 none), byte rank (0 outside the top ten), byte nsplit,
                         //   nsplit x int split_us
    RACEMSG_CARD,        // the end-of-run card, provisional: string racer, byte class, int time_us,
                         // byte RACE_CARD_*, string why unranked ("" ranked), byte provisional rank
                         // (0 not a PB), int previous PB (0 none), int record (0 none),
                         // byte nsplit, nsplit x int split_us, byte card serial (1..255)
    RACEMSG_VERDICT,     // the web app's ack (9.5): byte status (RACE_ACK_*), string reason,
                         // byte pb, int prev_pb_us, byte rank, byte record, int prev_record_us,
                         // byte serial of the card it is for
    RACEMSG_GEOM,        // checkpoint geometry of one course: byte course index, coord x3 start,
                         // byte ncp, ncp x (byte RCP_* kind, string label, coord x3 a, coord x3 b)
                         // a/b: zone mins/maxs; gate centre / normal (x1024, as coords), then
                         // coord hw, coord hh; goal and button the entity's absmin/absmax
    RACEMSG_CARD_OFF,    // the racer typed race: the card goes
    RACEMSG_SPLITS,      // the run's splits so far, to a client that asked late (raceinfo):
                         // byte ncp, byte n, n x int t_us; no checkpoint messages are shown
};

// RACEMSG_BOARD why.
const float RACE_BOARD_RESET = 0;       // pushed at a reset: the board being raced
const float RACE_BOARD_ASKED = 1;       // a reply to raceboard / top10
// RACEMSG_BOARD row flags.
const float RACE_RF_MINE = 1;           // the viewer's own row
// RACEMSG_CARD flags.
const float RACE_CARD_FINISHED = 1, RACE_CARD_RANKED = 2, RACE_CARD_CLAIMED = 4, RACE_CARD_PB = 8,
            RACE_CARD_RECORD = 16;
// RACEMSG_VERDICT status.
const float RACE_ACK_ACCEPTED = 0, RACE_ACK_DUPLICATE = 1, RACE_ACK_REJECTED = 2;

// Ghost slots (8.1): the podium ranks and the viewer's own PB.  The mask a
// viewer sends with `ghosts` is a bit per slot; -1 asks for the default.
const float RACE_SLOT_GOLD = 0, RACE_SLOT_SILVER = 1, RACE_SLOT_BRONZE = 2, RACE_SLOT_PB = 3;
const float RACE_SEE_RACER = 9;         // gold and the PB: two are enough to race against
const float RACE_SEE_SPECTATOR = 7;     // the podium
const float RACE_SEE_ALL = 15;

// Checkpoint kinds (RACEMSG_GEOM and the server's course table).
const float RCP_PICKUP = 1, RCP_ACTIVATE = 2, RCP_BUTTON = 3, RCP_ZONE = 4, RCP_GATE = 5;

// STAT_RACE_DELTA_MS when there is nothing to compare with.
const float RACE_DELTA_NONE = -16777216;

// RACEMSG_COURSES flags.
const float RACE_CF_RANKED = 1, RACE_CF_BAD = 2;

// A course's checkpoint count is at most this (ssqc RACE_MAX_CP).
const float RACE_MAX_CP = 24;
const float RACE_MAX_COURSES = 8;

// f-line reasons (RTL v1); 0 is a finish.
enum {
    RACE_END_FINISH = 0,
    RACE_END_UNRACE,
    RACE_END_DEATH,
    RACE_END_LIMIT,
    RACE_END_DISCONNECT,
    RACE_END_RESTART,
    RACE_END_ARMED_TIMEOUT,
    RACE_END_MAPCHANGE,
};

// The builtin's own whole-millisecond rounding of the command (the move's).
float Race_CommandMsec() {
    return floor(input_timelength * 1000 + 0.5);
}

// An impulse that acts: a grenade, a detpack, a dash, a class special.  It
// starts the clock in ARMED and is refused in HOLD, where nothing can start
// it, so nothing is primed, set or launched before the run clock runs.
float Race_ActionImpulse(float imp) {
    switch (imp) {
        case TF_GRENADE_1:
        case TF_GRENADE_2:
        case TF_GRENADE_T:
        case TF_GRENADE_PT_1:
        case TF_GRENADE_PT_2:
        case TF_DASH:
        case TF_DETPACK:
        case TF_DETPACK_5:
        case TF_DETPACK_20:
        case TF_DETPACK_50:
        case TF_SPECIAL_SKILL1:
        case TF_SPECIAL_SKILL2:
            return TRUE;
    }
    return FALSE;
}

// A command that starts the clock: movement, attack, jump, a grenade button,
// or an action impulse.  Weapon selection does not, so the racer can choose a
// weapon while armed.
float Race_CommandHasInput() {
    if (input_movevalues != '0 0 0')
        return TRUE;
    if (input_buttons & (BUTTON_ATTACK | BUTTON_JUMP | BUTTON_GRENADE1 | BUTTON_GRENADE2))
        return TRUE;
    return Race_ActionImpulse(input_impulse);
}

// The phase this command runs in.  clock_end is the command clock at the end
// of the command (the server's cmd_clock after CmdClock_Update; the client's
// chain built the same way), compared against the deadline the server sent
// ahead.  Both transitions can happen on one command: a key held through the
// countdown releases on the command that arms.
float Race_PhaseAt(float phase, float armed_at, float clock_end) {
    if (phase == RACE_HOLD && armed_at > 0 && clock_end >= armed_at)
        phase = RACE_ARMED;
    if (phase == RACE_ARMED && Race_CommandHasInput())
        phase = RACE_RUNNING;
    return phase;
}

float Race_AdvanceFlags(float before, float after) {
    float adv = 0;
    if (before == RACE_HOLD && after >= RACE_ARMED)
        adv |= RACE_ADV_ARMED;
    if (before != RACE_RUNNING && after == RACE_RUNNING)
        adv |= RACE_ADV_RELEASED;
    return adv;
}

// Entry fraction of the player box swept from `from` to `to` against the box
// [bmin, bmax] grown by `grow`, in [0, 1]; -1 when the sweep misses.  Pure
// arithmetic, so the client gets the same number.  Starting inside is a hit
// at 0.  Race_TouchBox gives the box and growth an entity is touched at.
float Race_SweepFraction(vector from, vector to, vector mins, vector maxs,
                         vector bmin, vector bmax, float grow) {
    vector lo = bmin - maxs - [grow, grow, grow];
    vector hi = bmax - mins + [grow, grow, grow];
    vector d = to - from;
    float tmin = -1000000000, tmax = 1000000000;
    for (float a = 0; a < 3; a++) {
        float p = from[a], dd = d[a], l = lo[a], h = hi[a];
        if (dd == 0) {
            if (p < l || p > h)
                return -1;
            continue;
        }
        float t1 = (l - p) / dd, t2 = (h - p) / dd;
        if (t1 > t2) {
            float sw = t1;
            t1 = t2;
            t2 = sw;
        }
        tmin = max(tmin, t1);
        tmax = min(tmax, t2);
    }
    if (tmin > tmax || tmax < 0 || tmin > 1)
        return -1;
    return max(tmin, 0);
}

// Fraction of the segment `from` -> `to` at which a point crosses the gate
// plane through c with unit normal n, going the normal's way, inside the
// rectangle of half-extents hw along u and hh along w (unit, in the plane);
// -1 when it does not.  A start on the plane does not cross it (the command
// that reached the plane did); an end on it does.  Pure arithmetic, as above.
float Race_GateFraction(vector from, vector to, vector c, vector n, vector u, vector w,
                        float hw, float hh) {
    float d0 = (from - c) * n, d1 = (to - c) * n;
    if (!(d0 < 0 && d1 >= 0))
        return -1;
    float f = d0 / (d0 - d1);
    vector x = from + (to - from) * f - c;
    if (fabs(x * u) > hw || fabs(x * w) > hh)
        return -1;
    return f;
}

// A gate's in-plane axes: u horizontal, w = n x u (up, for a wall gate).  A
// floor or ceiling gate takes u along x.
void Race_GateAxes(vector n, __out vector u, __out vector w) {
    if (fabs(n_z) > 0.999)
        u = '1 0 0';
    else
        u = normalize([n_y, -n_x, 0]);
    w = [n_y * u_z - n_z * u_y, n_z * u_x - n_x * u_z, n_x * u_y - n_y * u_x];
}

// Where a player's box starts touching `e`.  A solid is touched when the move
// runs into its real faces, a unit inside absmin/absmax, and the move stops
// DIST_EPSILON short of them.  Anything else is touched as a trigger, when the
// linked boxes overlap: the engine links both a unit larger than they are (its
// absmin/absmax include that unit; the player's one more).  Not "is it a
// trigger": a goal item being picked up is already SOLID_NOT by the time its
// results run.
#ifdef SSQC
// Race diagnostics go to the server console (and so its log) only.  The
// tree's SSQC printf is a bprint to every client, which at a line per
// command overflowed a 160 ms client (MAX_BACK_BUFFERS).
#define race_log(...) print(sprintf(__VA_ARGS__))

void Race_TouchBox(entity e, __out vector bmin, __out vector bmax, __out float grow) {
    if (e.solid == SOLID_BSP || e.solid == SOLID_BBOX || e.solid == SOLID_SLIDEBOX) {
        bmin = e.absmin + '1 1 1';
        bmax = e.absmax - '1 1 1';
        grow = 0.0625;
    } else {
        bmin = e.absmin;
        bmax = e.absmax;
        grow = 1.03125;
    }
}
#endif

// An int, so int arithmetic stays int: `int * 1000` multiplies by a float
// literal, and the product is a float, exact in microseconds only to 16.7 s.
const int RACE_US_PER_MS = 1000;

// Microseconds into the run at fraction f of a command of msec that started
// at run_ms.  Integer: a float holds whole microseconds only to 16.7 s.
int Race_SplitUs(float run_ms, float f, float msec) {
    int ms = (int)run_ms;
    int sub = (int)rint(1000 * f * msec);
    return ms * RACE_US_PER_MS + sub;
}

// m:ss.mmm
string Race_FormatMs(float ms) {
    ms = max(0, floor(ms));
    float m = floor(ms / 60000);
    float s = floor((ms - m * 60000) / 1000);
    float r = ms - m * 60000 - s * 1000;
    return sprintf("%d:%02d.%03d", m, s, r);
}

// A split or a result, shown to the millisecond (truncated, as ranked).
string Race_FormatUs(int us) {
    int ms = us / 1000;
    return Race_FormatMs((float)ms);
}

#ifdef SSQC
.float race_phase, race_ms, race_armed_at, race_gen, race_cp;

void Race_Event(entity ap, float kind, entity src);
void Race_ProjSpawn(entity mis);      // FOProj_Finalize: the racer's projectile (7.2)
float Race_TeamJoin(entity pe);
float Race_ClientCommand(string cmd, string a1);
float Race_ChangeClass(float inp);
void Race_HalfBegin();                   // each half of the racer's move (ssqc/playermove.qc)
void Race_HalfEnd(float msec);
void Race_Teleported(entity pl, vector from);   // teleport_touch, before it moves pl
void Race_ClassChosen(entity p);
float Race_HoldsRespawn(entity p);
.float race_suicide;     // ClientKill: the next run starts at once
#endif
