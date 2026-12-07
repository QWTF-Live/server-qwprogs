// Race mode (race-design.md): one racer at a time on a fixed course, timed by
// the sum of their own command lengths, everyone else watching.  The racer
// keeps the slot until they leave it (unrace, spectate, disconnect).
//
//   localinfo race on              the mode; Race_Init checks its preconditions
//   localinfo race_server_id <id>  the server's name in run keys; by default
//                                  <host>-<shard>, from sv_serverip and the
//                                  shard tf-shard names (phx-race)
//
// Each map start writes race/server (the id).  The updater takes that as the
// cue to push what is left in race/out/ and pull the board mirror into
// race/in/; it pushes a run on its .key, and pulls again after a claim.
//
// Courses: a derived `cap` (first blue spawn -> red's flag -> the capture
// point that takes it) and any in race/in/<map>/courses.txt (line form below).
// The racer is always on blue.  Hooks record course events (Race_Event);
// Race_Frame, from StartFrame, acts on them outside every touch and think.
//
// courses.txt, integers in RTL units (positions 1/8 unit, yaw 1/65536 turn):
//   course <slug> <rev> <ranked 0|1> <order strict> <laps 1> <finish last> <limit_ms> <name%>
//   start <slug> <x8> <y8> <z8> <yaw>
//   start <slug> spawn                 (the first blue spawn, the derived cap's start)
//   cp <slug> <idx> goal pickup|activate <goal_no> <label%>
//   cp <slug> <idx> goal pickup|activate at <x8> <y8> <z8> <label%>  (an unnumbered goal, by its centre)
//   cp <slug> <idx> button name <targetname> <label%>
//   cp <slug> <idx> button at <x8> <y8> <z8> <label%>     (an unnamed button, by its centre)
//   cp <slug> <idx> zone <x8> <y8> <z8> <x8> <y8> <z8> <label%>   (two opposite corners)
//   cp <slug> <idx> gate <x8> <y8> <z8> <nx> <ny> <nz> <hw8> <hh8> <label%>
//       centre, normal (any length; crossed going its way), half-width along
//       the horizontal in-plane axis, half-height along the other
//
// Zones and gates are taken by the racer's swept path, per half of the move
// (6.4): a zone when the player box first overlaps it, a gate when the
// player's origin crosses its rectangle in the normal's direction.

const float RACE_SNAP_SETTLE_S = 2;
const float RACE_COUNTDOWN_S = 1.5;
const float RACE_ARMED_S = 10;
const float RACE_IDLE_RUNS = 2;     // armed timeouts in a row that free the slot
float race_idle_runs;
const float RACE_END_S = 3;          // a run's end to the next run (6.5)
const float RACE_MAX_RUN_MS = 90000;
const float RACE_MAX_RUN_HARD_MS = 600000;
const float RACE_PRNG_SEED = 4099;


enum {
    RACE_P_NONE,
    RACE_P_RESET,
    RACE_P_FINISH,
    RACE_P_ABORT,
};

.float race_read_next;      // top10/raceboard read the mirror: not before this
.float race_cmd_open;       // between Race_CommandBegin and Race_CommandEnd
.float race_dead_at;        // a dead racer's last reset attempt

entity race_racer;
float race_pending;
// A reset asked for while a finish is pending: after it, not instead of it.
float race_reset_after;
// A course chosen while a run is open, plus one (0: none): taken at the next
// reset, so the run open now ends on the course it was raced on.
float race_course_next;

static void Race_PendReset() {
    if (race_pending == RACE_P_FINISH)
        race_reset_after = TRUE;
    else
        race_pending = RACE_P_RESET;
}
float race_end_until;       // the next run (6.5); 0 when none is scheduled
float race_course;

static void Race_TakeNextCourse() {
    if (race_course_next)
        race_course = race_course_next - 1;
    race_course_next = 0;
}
string race_refused;        // why the mode did not start, "" when it did
float race_stat_state, race_stat_ms;   // STAT_RACE_STATE, STAT_RACE_RUN_MS
static vector race_org_before;
static float race_gen_counter;

// Courses.
float race_ncourses;
string rc_slug[RACE_MAX_COURSES], rc_name[RACE_MAX_COURSES];
float rc_rev[RACE_MAX_COURSES], rc_ranked[RACE_MAX_COURSES], rc_limit[RACE_MAX_COURSES];
float rc_x8[RACE_MAX_COURSES], rc_y8[RACE_MAX_COURSES], rc_z8[RACE_MAX_COURSES];
float rc_yaw16[RACE_MAX_COURSES], rc_ncp[RACE_MAX_COURSES], rc_derived[RACE_MAX_COURSES];
float rc_bad[RACE_MAX_COURSES];   // a checkpoint did not resolve: not raceable
entity rc_spot[RACE_MAX_COURSES];
float rcp_kind[RACE_MAX_COURSES * RACE_MAX_CP];
entity rcp_ent[RACE_MAX_COURSES * RACE_MAX_CP];
string rcp_label[RACE_MAX_COURSES * RACE_MAX_CP];
// Zone: mins a, maxs b.  Gate: centre a, unit normal b, in-plane axes u and w
// with half-extents hw and hh.
vector rcp_a[RACE_MAX_COURSES * RACE_MAX_CP], rcp_b[RACE_MAX_COURSES * RACE_MAX_CP];
vector rcp_u[RACE_MAX_COURSES * RACE_MAX_CP], rcp_w[RACE_MAX_COURSES * RACE_MAX_CP];
float rcp_hw[RACE_MAX_COURSES * RACE_MAX_CP], rcp_hh[RACE_MAX_COURSES * RACE_MAX_CP];

// This run.
int race_split_us[RACE_MAX_CP];
float race_nsplit;
int race_finish_us;
// Courses nested in this run (6.7): another course with the same start whose
// checkpoints the run reaches in its order is timed alongside the primary.
static float race_nest_on[RACE_MAX_COURSES];     // tracked this run
static float race_nest_cp[RACE_MAX_COURSES];     // its next checkpoint
static float race_nest_done[RACE_MAX_COURSES];   // finished: its time is race_nest_us
static int race_nest_us[RACE_MAX_COURSES];
static int race_nest_split[RACE_MAX_COURSES * RACE_MAX_CP];
// Checkpoint events seen inside the current command, resolved at its end.
const float RACE_MAX_PENDING = 16;
static float race_nevp;
static float race_evp_course[RACE_MAX_PENDING];
static float race_evp_cp[RACE_MAX_PENDING];
static vector race_evp_min[RACE_MAX_PENDING], race_evp_max[RACE_MAX_PENDING];
static float race_evp_grow[RACE_MAX_PENDING];

void TeamFortress_RemoveTimers();
void (entity eng) Engineer_RemoveBuildings;
void (entity pl) ResetAndRespawnPlayer;
void Race_NestWrite(entity p, string a_key);
float Race_NestAnyDone();
float (float tno) TeamFortress_TeamSet;

static vector Race_Start(float c) { return [rc_x8[c] / 8, rc_y8[c] / 8, rc_z8[c] / 8]; }
static float Race_StartYaw(float c) { return rc_yaw16[c] * 360 / 65536; }

// ---------------------------------------------------------------- messages
// Per recipient: qwbot parses cgame packets by id and fails on one it does
// not know, so race messages go only to clients running the CSQC.
static float race_msg_kind, race_msg_a, race_msg_b, race_msg_c;
static int race_msg_us;
static string race_msg_s;

// The gold run of the board being raced: final 0 when none.  Its splits
// give the exact +/- at a checkpoint and the finish (6.6).
int race_gold_us;
float race_gold_n;
int race_gold_split[RACE_MAX_CP];
float race_stat_delta;          // STAT_RACE_DELTA_MS; RACE_DELTA_NONE hides it
float race_stat_show;           // STAT_RACE_SHOW

// The idle showcase: with nobody racing, the course's best run
// (the fastest rank-1 row over every class) plays on a loop for spectators.
const float RACE_SHOW_PREROLL_S = 2;
const float RACE_SHOW_RETRY_S = 10;
static float race_show, race_show_t0, race_show_end_at, race_show_retry_at;
static void Race_ShowStop();

// The ghost carries course c's first pickup checkpoint's item (8.3).
static void Race_GhostFlag(float c) {
    rg_flag_model = "";
    rg_flag_skin = 0;
    for (float k = 0; k < rc_ncp[c]; k++) {
        if (rcp_kind[c * RACE_MAX_CP + k] == RCP_PICKUP) {
            entity item = rcp_ent[c * RACE_MAX_CP + k];
            rg_flag_model = item.mdl != "" ? item.mdl : item.model;
            rg_flag_skin = item.skin;
            break;
        }
    }
}
// The race view has no course: the flag blue takes, as the derived cap's.
static void Race_ViewFlag() {
    rg_flag_model = "";
    rg_flag_skin = 0;
    for (entity item = find(world, classname, "item_tfgoal"); item; item = find(item, classname, "item_tfgoal")) {
        if (item.team_no == 1 && item.goal_no) {
            rg_flag_model = item.mdl != "" ? item.mdl : item.model;
            rg_flag_skin = item.skin;
            return;
        }
    }
}
static float race_delta_hold;   // an exact split delta is shown until then

static void Race_MsgBegin(float kind) {
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_RACE);
    WriteByte(MSG_MULTICAST, kind);
}

static void Race_MsgEnd(entity to) {
    msg_entity = to;
    multicast('0 0 0', MULTICAST_ONE_R);
}

static void Race_WriteMsg(entity to) {
    Race_MsgBegin(race_msg_kind);
    switch (race_msg_kind) {
        case RACEMSG_STATE:
            WriteByte(MSG_MULTICAST, race_msg_a);
            WriteString(MSG_MULTICAST, race_racer ? race_racer.netname : "");
            WriteString(MSG_MULTICAST, race_msg_s);
            WriteByte(MSG_MULTICAST, race_msg_c);
            WriteByte(MSG_MULTICAST, to == race_racer);
            WriteByte(MSG_MULTICAST, race_course);
            WriteFloat(MSG_MULTICAST, race_end_until);
            break;
        case RACEMSG_SPLIT:
            WriteByte(MSG_MULTICAST, race_msg_a);
            WriteByte(MSG_MULTICAST, race_msg_b);
            WriteInt(MSG_MULTICAST, race_msg_us);
            break;
        case RACEMSG_END:
            WriteByte(MSG_MULTICAST, race_msg_a);
            WriteByte(MSG_MULTICAST, race_msg_b);
            WriteInt(MSG_MULTICAST, race_msg_us);
            WriteString(MSG_MULTICAST, race_msg_s);
            break;
        case RACEMSG_RESET:
            WriteFloat(MSG_MULTICAST, time);
            break;
    }
    Race_MsgEnd(to);
}

static float Race_CsqcClient(entity p) {
    return (p.flags & FL_CLIENT) && RG_RunsCSQC(p);
}

static void Race_Broadcast() {
    for (entity p = nextent(world); p; p = nextent(p))
        if (Race_CsqcClient(p))
            Race_WriteMsg(p);
}

// The menus' course list (RACEMSG_COURSES), to one client.
static void Race_WriteCourses(entity to) {
    Race_MsgBegin(RACEMSG_COURSES);
    WriteByte(MSG_MULTICAST, race_ncourses);
    for (float c = 0; c < race_ncourses; c++) {
        WriteString(MSG_MULTICAST, rc_slug[c]);
        WriteString(MSG_MULTICAST, rc_name[c]);
        WriteByte(MSG_MULTICAST, rc_ncp[c]);
        WriteByte(MSG_MULTICAST, (rc_ranked[c] ? RACE_CF_RANKED : 0) | (rc_bad[c] ? RACE_CF_BAD : 0));
    }
    Race_MsgEnd(to);
}

// RACEMSG_STATE, set up for Race_WriteMsg.
static void Race_StateMsg() {
    race_msg_kind = RACEMSG_STATE;
    race_msg_a = race_racer ? race_racer.race_phase : RACE_NONE;
    race_msg_c = race_ncourses ? rc_ncp[race_course] : 0;
    race_msg_s = race_ncourses ? rc_name[race_course] : "";
}

void Race_SendState() {
    Race_StateMsg();
    Race_Broadcast();
}

// ---------------------------------------------------------------- boards and cards
// What the client needs for the splits, board and card panels (13), sent in
// MSG_RACE messages of their own (share/race.qc RACEMSG_*).

// The class of the board a viewer asks for: the one given, else the one
// being raced, else their own.
static float Race_BoardClass(entity v, string a1) {
    float cls = a1 != "" ? stof(a1) : 0;
    if (cls < 1 || cls > 9 || cls == PC_RANDOM)
        cls = race_racer ? race_racer.playerclass : (v.playerclass ? v.playerclass : v.nextpc);
    if (cls < 1 || cls > 9 || cls == PC_RANDOM)
        cls = PC_SOLDIER;
    return cls;
}

static void Race_WriteSplitTokens(float ncp, string spl) {
    float n = tokenize(spl);
    ncp = min(ncp, n);
    WriteByte(MSG_MULTICAST, ncp);
    for (float i = 0; i < ncp; i++)
        WriteInt(MSG_MULTICAST, stoi(argv(i)));
}

// A PB on the board: its rank when it is in the top ten.
static void Race_WritePB(int us, string tfl, float ncp, string spl) {
    float rank = 0;
    for (float i = 0; i < rb_n && us; i++)
        if (rb_tfl[i] == tfl)
            rank = rb_rank[i];
    WriteInt(MSG_MULTICAST, us);
    WriteByte(MSG_MULTICAST, rank);
    Race_WriteSplitTokens(us ? ncp : 0, spl);
}

// The board for course c and class cls, with `to`'s own PB and the racer's.
// fresh: read the mirror for it; otherwise rb_* and the viewers' PB fields
// already hold this board (a reset just read them).
static void Race_WriteBoard(entity to, float why, float c, float cls, entity racer, float fresh) {
    if (c < 0 || c >= race_ncourses)
        return;
    if (fresh) {
        RG_ReadBoard(rc_slug[c], rc_rev[c], cls);
        RG_LoadPBs(rc_slug[c], rc_rev[c], cls, to);
        if (racer && racer != to)
            RG_LoadPBs(rc_slug[c], rc_rev[c], cls, racer);
    }
    Race_MsgBegin(RACEMSG_BOARD);
    WriteByte(MSG_MULTICAST, why);
    WriteByte(MSG_MULTICAST, c);
    WriteByte(MSG_MULTICAST, cls);
    WriteByte(MSG_MULTICAST, rb_n);
    for (float i = 0; i < rb_n; i++) {
        float mine = (to.tfl_id != "" && rb_tfl[i] == to.tfl_id);
        WriteByte(MSG_MULTICAST, rb_rank[i]);
        WriteString(MSG_MULTICAST, rb_name[i]);
        WriteInt(MSG_MULTICAST, rb_us[i]);
        WriteByte(MSG_MULTICAST, cls);
        WriteByte(MSG_MULTICAST, mine ? RACE_RF_MINE : 0);
        float ns = (rb_rank[i] <= 3 || mine) ? rb_ncp[i] : 0;
        WriteByte(MSG_MULTICAST, ns);
        for (float k = 0; k < ns; k++)
            WriteInt(MSG_MULTICAST, rb_split[i * RACE_MAX_CP + k]);
    }
    // The viewer's PB, then the racer's: the viewer's own again when they are
    // the racer, so the client's reference does not depend on having heard
    // its role yet (the reset board can arrive before that state).
    Race_WritePB(to.race_pb_us, to.tfl_id, to.race_pb_ncp, to.race_pb_spl);
    if (racer)
        Race_WritePB(racer.race_pb_us, racer.tfl_id, racer.race_pb_ncp, racer.race_pb_spl);
    else
        Race_WritePB(0, "", 0, "");
    Race_MsgEnd(to);
}

// At a reset: every viewer gets the board being raced (RG_Start has just read
// it and every viewer's PB on it).
static void Race_BoardAll(float c, float cls, entity racer) {
    for (entity v = nextent(world); v; v = nextent(v))
        if (Race_CsqcClient(v))
            Race_WriteBoard(v, RACE_BOARD_RESET, c, cls, racer, FALSE);
}

// Checkpoint geometry of course c (13).
static void Race_WriteGeom(entity to, float c) {
    Race_MsgBegin(RACEMSG_GEOM);
    WriteByte(MSG_MULTICAST, c);
    WriteCoord(MSG_MULTICAST, rc_x8[c] / 8);
    WriteCoord(MSG_MULTICAST, rc_y8[c] / 8);
    WriteCoord(MSG_MULTICAST, rc_z8[c] / 8);
    WriteByte(MSG_MULTICAST, rc_ncp[c]);
    for (float i = 0; i < rc_ncp[c]; i++) {
        float k = c * RACE_MAX_CP + i;
        float kind = rcp_kind[k];
        vector a, b;
        if (kind == RCP_ZONE || kind == RCP_GATE) {
            a = rcp_a[k];
            b = rcp_b[k] * (kind == RCP_GATE ? 1024 : 1);
        } else {
            entity e = rcp_ent[k];
            a = e.absmin;
            b = e.absmax;
            if (b == a) {
                a = e.origin - '16 16 16';
                b = e.origin + '16 16 16';
            }
        }
        WriteByte(MSG_MULTICAST, kind);
        WriteString(MSG_MULTICAST, rcp_label[k]);
        WriteCoord(MSG_MULTICAST, a_x);
        WriteCoord(MSG_MULTICAST, a_y);
        WriteCoord(MSG_MULTICAST, a_z);
        WriteCoord(MSG_MULTICAST, b_x);
        WriteCoord(MSG_MULTICAST, b_y);
        WriteCoord(MSG_MULTICAST, b_z);
        if (kind == RCP_GATE) {
            WriteCoord(MSG_MULTICAST, rcp_hw[k]);
            WriteCoord(MSG_MULTICAST, rcp_hh[k]);
        }
    }
    Race_MsgEnd(to);
}

static void Race_CardOff() {
    for (entity v = nextent(world); v; v = nextent(v))
        if (Race_CsqcClient(v)) {
            Race_MsgBegin(RACEMSG_CARD_OFF);
            Race_MsgEnd(v);
        }
}

// The end-of-run card, provisional (9.5): from the mirror, before the ack.
// Each card has a serial (1..255), which its verdict repeats: a verdict that
// arrives after the next card does not land on it.
float race_card_serial;
static float Race_NextCardSerial() {
    return (race_card_serial % 255) + 1;
}

static void Race_SendCard(entity p, int t_us, float flags, string why, float rank, int prev_pb, int record) {
    race_card_serial = Race_NextCardSerial();
    for (entity v = nextent(world); v; v = nextent(v)) {
        if (!Race_CsqcClient(v))
            continue;
        Race_MsgBegin(RACEMSG_CARD);
        WriteString(MSG_MULTICAST, p.netname);
        WriteByte(MSG_MULTICAST, p.playerclass);
        WriteInt(MSG_MULTICAST, t_us);
        WriteByte(MSG_MULTICAST, flags);
        WriteString(MSG_MULTICAST, why);
        WriteByte(MSG_MULTICAST, rank);
        WriteInt(MSG_MULTICAST, prev_pb);
        WriteInt(MSG_MULTICAST, record);
        WriteByte(MSG_MULTICAST, race_nsplit);
        for (float i = 0; i < race_nsplit; i++)
            WriteInt(MSG_MULTICAST, race_split_us[i]);
        WriteByte(MSG_MULTICAST, race_card_serial);
        Race_MsgEnd(v);
    }
}

// The web app's verdict (9.5), written by the updater to in/ack/<stem>.txt:
// seven key/value lines.  Looked for once a second for RACE_ACK_S after a
// ranked finish; the card says "provisional" until it arrives.
const float RACE_ACK_S = 30;
static string race_ack_stem;
static float race_ack_until, race_ack_next, race_ack_serial;

// Before the card it belongs to is sent.
static void Race_AckWatch(string stem) {
    if (race_ack_stem)
        strunzone(race_ack_stem);
    race_ack_stem = strzone(stem);
    race_ack_serial = Race_NextCardSerial();
    race_ack_until = time + RACE_ACK_S;
    race_ack_next = time + 1;
}

static void Race_AckFrame() {
    if (!race_ack_until || time < race_ack_next)
        return;
    if (time > race_ack_until) {
        race_ack_until = 0;
        return;
    }
    race_ack_next = time + 1;
    filestream fh = fopen(strcat("race/in/ack/", race_ack_stem, ".txt"), FILE_READ);
    if (fh < 0)
        return;
    race_ack_until = 0;
    float status = RACE_ACK_REJECTED, pb = 0, rank = 0, record = 0;
    int prev_pb = 0, prev_record = 0;
    string reason = "-", l;
    while ((l = fgets(fh))) {
        if (tokenize(l) < 2)
            continue;
        string k = argv(0), v = argv(1);
        if (k == "status")
            status = v == "accepted" ? RACE_ACK_ACCEPTED : (v == "duplicate" ? RACE_ACK_DUPLICATE : RACE_ACK_REJECTED);
        else if (k == "reason")
            reason = strzone(v);
        else if (k == "pb")
            pb = stof(v);
        else if (k == "prev_pb_us")
            prev_pb = stoi(v);
        else if (k == "rank")
            rank = stof(v);
        else if (k == "record")
            record = stof(v);
        else if (k == "prev_record_us")
            prev_record = stoi(v);
    }
    fclose(fh);
    race_log("race: ack %s status %d reason %s pb %d rank %d record %d\n", race_ack_stem, status, reason, pb,
             rank, record);
    for (entity e = nextent(world); e; e = nextent(e)) {
        if (!Race_CsqcClient(e))
            continue;
        Race_MsgBegin(RACEMSG_VERDICT);
        WriteByte(MSG_MULTICAST, status);
        WriteString(MSG_MULTICAST, reason);
        WriteByte(MSG_MULTICAST, pb);
        WriteInt(MSG_MULTICAST, prev_pb);
        WriteByte(MSG_MULTICAST, rank);
        WriteByte(MSG_MULTICAST, record);
        WriteInt(MSG_MULTICAST, prev_record);
        WriteByte(MSG_MULTICAST, race_ack_serial);
        Race_MsgEnd(e);
    }
    if (reason != "-")
        strunzone(reason);
}

// ---------------------------------------------------------------- courses
static float Race_NewCourse(string slug) {
    float c;
    for (c = 0; c < race_ncourses; c++)
        if (rc_slug[c] == slug)
            return c;
    if (race_ncourses >= RACE_MAX_COURSES)
        return -1;
    c = race_ncourses++;
    rc_slug[c] = strzone(slug);
    rc_name[c] = strzone(slug);
    rc_rev[c] = 1;
    rc_ranked[c] = TRUE;
    rc_limit[c] = RACE_MAX_RUN_MS;
    rc_ncp[c] = 0;
    rc_spot[c] = world;
    rc_derived[c] = FALSE;
    return c;
}

// The blue spawn a start stands on, for its side effects (items, goals); a
// start that is not on one takes the first blue spawn's, so the spawn is
// always the same entity whatever the map's spawn rotation.
static entity Race_SpotAt(vector start) {
    entity first = world;
    for (entity sp = find(world, classname, "info_player_teamspawn"); sp;
         sp = find(sp, classname, "info_player_teamspawn")) {
        if (sp.team_no != 1)
            continue;
        if (vlen(sp.origin + '0 0 1' - start) < 2)
            return sp;
        if (!first)
            first = sp;
    }
    return first;
}

static void Race_SetStart(float c, vector org, float yaw) {
    rc_x8[c] = rint(org_x * 8);
    rc_y8[c] = rint(org_y * 8);
    rc_z8[c] = rint(org_z * 8);
    float y = rint(yaw * 65536 / 360);
    rc_yaw16[c] = y - 65536 * floor(y / 65536);
    rc_spot[c] = Race_SpotAt(Race_Start(c));
}

// Every checkpoint is resolved to its entity once, at load: goals by number
// where they have one (a capture point often has none), by centre otherwise.
static float Race_AddCP(float c, float idx, float kind, entity ent, string label) {
    if (idx < 0 || idx >= RACE_MAX_CP || rc_bad[c])
        return -1;
    float k = c * RACE_MAX_CP + idx;
    rcp_kind[k] = kind;
    rcp_ent[k] = ent;
    if (rcp_label[k])
        strunzone(rcp_label[k]);
    rcp_label[k] = strzone(label);
    rc_ncp[c] = max(rc_ncp[c], idx + 1);
    return k;
}

static float Race_IsSwept(float kind) {
    return kind == RCP_ZONE || kind == RCP_GATE;
}

// Where a checkpoint is, for the +/- path and the line form.
static vector Race_CPCentre(float k) {
    if (rcp_kind[k] == RCP_ZONE)
        return (rcp_a[k] + rcp_b[k]) * 0.5;
    if (rcp_kind[k] == RCP_GATE)
        return rcp_a[k];
    entity e = rcp_ent[k];
    return (e.absmin + e.absmax) * 0.5;
}

static string RC_V8(vector v) {
    return sprintf("%d %d %d", rint(v_x * 8), rint(v_y * 8), rint(v_z * 8));
}

static string Race_LineForm(float c) {
    string s = sprintf("course %s %d %d strict 1 last %d %s\n", rc_slug[c], rc_rev[c], rc_ranked[c],
                       rc_limit[c], uri_escape(rc_name[c]));
    s = strcat(s, sprintf("start %s %d %d %d %d\n", rc_slug[c], rc_x8[c], rc_y8[c], rc_z8[c], rc_yaw16[c]));
    for (float i = 0; i < rc_ncp[c]; i++) {
        float k = c * RACE_MAX_CP + i;
        entity e = rcp_ent[k];
        string at = strcat("at ", RC_V8(Race_CPCentre(k)));
        string what;
        if (rcp_kind[k] == RCP_ZONE)
            what = strcat("zone ", RC_V8(rcp_a[k]), " ", RC_V8(rcp_b[k]));
        else if (rcp_kind[k] == RCP_GATE)
        {
            vector gn = rcp_b[k] * 1024;
            what = sprintf("gate %s %d %d %d %d %d", RC_V8(rcp_a[k]), rint(gn_x), rint(gn_y),
                           rint(gn_z), rint(rcp_hw[k] * 8), rint(rcp_hh[k] * 8));
        }
        else if (rcp_kind[k] == RCP_BUTTON)
            what = strcat("button ", e.targetname != "" ? strcat("name ", e.targetname) : at);
        else
            what = strcat("goal ", rcp_kind[k] == RCP_PICKUP ? "pickup " : "activate ",
                          e.goal_no ? ftos(e.goal_no) : at);
        s = strcat(s, sprintf("cp %s %d %s %s\n", rc_slug[c], i, what, uri_escape(rcp_label[k])));
    }
    return s;
}

// cap: the first blue spawn in edict order; red's flag (a goal item blue can
// take); the capture point that accepts it.  Resolved once, here, into the
// course definition (6.1), so a later change in how spawns are picked cannot
// move an existing board.
static entity Race_FirstBlueSpawn() {
    entity spot = find(world, classname, "info_player_teamspawn");
    while (spot && spot.team_no != 1)
        spot = find(spot, classname, "info_player_teamspawn");
    return spot;
}

static void Race_DeriveCap() {
    entity spot = Race_FirstBlueSpawn();
    if (!spot)
        return;
    for (entity flag = find(world, classname, "item_tfgoal"); flag; flag = find(flag, classname, "item_tfgoal")) {
        if (flag.team_no != 1 || !flag.goal_no)
            continue;
        for (entity cap = find(world, classname, "info_tfgoal"); cap; cap = find(cap, classname, "info_tfgoal")) {
            // No team_no is any team's (2fort5r's capture points).
            if ((cap.team_no && cap.team_no != 1) || cap.items_allowed != flag.goal_no)
                continue;
            float c = Race_NewCourse("cap");
            if (c < 0)
                return;
            rc_derived[c] = TRUE;
            if (rc_name[c]) strunzone(rc_name[c]);
            rc_name[c] = strzone("Flag run");
            Race_SetStart(c, spot.origin + '0 0 1', spot.angles_y);
            rc_spot[c] = spot;
            Race_AddCP(c, 0, RCP_PICKUP, flag, "Flag");
            Race_AddCP(c, 1, RCP_ACTIVATE, cap, "Capture");
            return;
        }
    }
}

// Spawn to the button blue presses (6.1 press), beside a derived cap with its
// start, so a cap run that presses it on the way is also a press run (6.7).
// Only where that button is unambiguous: one pressed by touch and kept to
// blue, as the security buttons are.
static void Race_DerivePress() {
    float cap = -1;
    for (float c = 0; c < race_ncourses; c++)
        if (rc_slug[c] == "cap" && rc_derived[c])
            cap = c;
    if (cap < 0)
        return;
    entity press = world;
    for (entity b = find(world, classname, "func_button"); b; b = find(b, classname, "func_button")) {
        if (b.touch != button_touch || b.team_no != 1)
            continue;
        if (press)
            return;
        press = b;
    }
    if (!press)
        return;
    float p = Race_NewCourse("press");
    if (p < 0)
        return;
    rc_derived[p] = TRUE;
    if (rc_name[p]) strunzone(rc_name[p]);
    rc_name[p] = strzone("Button run");
    rc_x8[p] = rc_x8[cap];
    rc_y8[p] = rc_y8[cap];
    rc_z8[p] = rc_z8[cap];
    rc_yaw16[p] = rc_yaw16[cap];
    rc_spot[p] = rc_spot[cap];
    Race_AddCP(p, 0, RCP_BUTTON, press, "Button");
}

static entity Race_FindGoal(float pickup, float gn, vector at) {
    for (entity g = nextent(world); g; g = nextent(g)) {
        if (g.classname != (pickup ? "item_tfgoal" : "info_tfgoal"))
            continue;
        if (gn ? g.goal_no == gn : vlen((g.absmin + g.absmax) * 0.5 - at) < 16)
            return g;
    }
    return world;
}

// A shootable button (health set) has no touch, so it cannot be a checkpoint.
static entity Race_FindButton(string by, vector at) {
    for (entity b = find(world, classname, "func_button"); b; b = find(b, classname, "func_button")) {
        if (b.touch != button_touch)
            continue;
        if (by != "" && b.targetname == by)
            return b;
        if (by == "" && vlen((b.absmin + b.absmax) * 0.5 - at) < 16)
            return b;
    }
    return world;
}

static void Race_LoadCourses() {
    filestream fh = fopen(strcat("race/in/", race_map, "/courses.txt"), FILE_READ);
    if (fh < 0)
        return;
    string l;
    while ((l = fgets(fh))) {
        float n = tokenize(l);
        if (n < 2)
            continue;
        string r = argv(0), slug = argv(1);
        float c;
        if (r == "course" && n >= 9) {
            c = Race_NewCourse(slug);
            if (c < 0)
                continue;
            // A published definition replaces a derived one of the same name.
            if (rc_derived[c]) {
                rc_derived[c] = FALSE;
                rc_ncp[c] = 0;
            }
            rc_rev[c] = stof(argv(2));
            rc_ranked[c] = stof(argv(3));
            rc_limit[c] = bound(1000, stof(argv(7)), RACE_MAX_RUN_HARD_MS);
            if (rc_name[c]) strunzone(rc_name[c]);
            rc_name[c] = strzone(uri_unescape(argv(8)));
        } else if (r == "start" && n >= 3 && argv(2) == "spawn") {
            // The same start as the derived cap, so the two nest (6.7).
            c = Race_NewCourse(slug);
            entity bs = Race_FirstBlueSpawn();
            if (c < 0 || !bs)
                continue;
            Race_SetStart(c, bs.origin + '0 0 1', bs.angles_y);
            rc_spot[c] = bs;
        } else if (r == "start" && n >= 6) {
            c = Race_NewCourse(slug);
            if (c < 0)
                continue;
            rc_x8[c] = stof(argv(2));
            rc_y8[c] = stof(argv(3));
            rc_z8[c] = stof(argv(4));
            rc_yaw16[c] = stof(argv(5));
            rc_spot[c] = Race_SpotAt(Race_Start(c));
        } else if (r == "cp" && n >= 6) {
            c = Race_NewCourse(slug);
            if (c < 0)
                continue;
            float idx = stof(argv(2));
            entity t = world;
            float kind = 0;
            string label = "";
            vector at = [stof(argv(6)) / 8, stof(argv(7)) / 8, stof(argv(8)) / 8];
            if (argv(3) == "zone" && n >= 11) {
                vector z1 = [stof(argv(4)), stof(argv(5)), stof(argv(6))] * (1 / 8);
                vector z2 = [stof(argv(7)), stof(argv(8)), stof(argv(9))] * (1 / 8);
                float kz = Race_AddCP(c, idx, RCP_ZONE, world, uri_unescape(argv(10)));
                if (kz >= 0) {
                    rcp_a[kz] = [min(z1_x, z2_x), min(z1_y, z2_y), min(z1_z, z2_z)];
                    rcp_b[kz] = [max(z1_x, z2_x), max(z1_y, z2_y), max(z1_z, z2_z)];
                }
                continue;
            }
            if (argv(3) == "gate" && n >= 13) {
                vector gn = [stof(argv(7)), stof(argv(8)), stof(argv(9))];
                float ghw = stof(argv(10)) / 8, ghh = stof(argv(11)) / 8;
                if (vlen(gn) == 0 || ghw <= 0 || ghh <= 0) {
                    race_log("race: course %s cp %d: bad gate\n", slug, idx);
                    rc_bad[c] = TRUE;
                    continue;
                }
                float kg = Race_AddCP(c, idx, RCP_GATE, world, uri_unescape(argv(12)));
                if (kg >= 0) {
                    rcp_a[kg] = [stof(argv(4)), stof(argv(5)), stof(argv(6))] * (1 / 8);
                    rcp_b[kg] = normalize(gn);
                    vector gu, gw;
                    Race_GateAxes(rcp_b[kg], gu, gw);
                    rcp_u[kg] = gu;
                    rcp_w[kg] = gw;
                    rcp_hw[kg] = ghw;
                    rcp_hh[kg] = ghh;
                }
                continue;
            }
            if (argv(3) == "goal") {
                float pickup = (argv(4) == "pickup");
                kind = pickup ? RCP_PICKUP : RCP_ACTIVATE;
                if (argv(5) == "at") {
                    t = Race_FindGoal(pickup, 0, at);
                    label = argv(9);
                } else {
                    t = Race_FindGoal(pickup, stof(argv(5)), '0 0 0');
                    label = argv(6);
                }
            } else if (argv(3) == "button") {
                kind = RCP_BUTTON;
                if (argv(4) == "name") {
                    t = Race_FindButton(argv(5), '0 0 0');
                    label = argv(6);
                } else {
                    t = Race_FindButton("", [stof(argv(5)) / 8, stof(argv(6)) / 8, stof(argv(7)) / 8]);
                    label = argv(8);
                }
            }
            if (!t) {
                // An unresolvable checkpoint drops the course rather than
                // racing a different one.
                race_log("race: course %s cp %d: no such %s\n", slug, idx, argv(3));
                rc_bad[c] = TRUE;
                continue;
            }
            Race_AddCP(c, idx, kind, t, uri_unescape(label));
        }
    }
    fclose(fh);
}

// ---------------------------------------------------------------- init
// Not racing after all: back to the server's other modes, as world.qc set them.
static void Race_Refuse() {
    race_mode = FALSE;
    login_required = (CF_GetSetting("quadmode", "quadmode", "off") || CF_GetSetting("pug", "pug", "off"));
}

// The server's name in run keys and claims: [a-z0-9-], at most 24 (the web
// app's limit).  localinfo race_server_id, else the first label of
// sv_serverip's host and the shard: phx.qwtf.live:27505 + race -> phx-race.
static string Race_ServerId() {
    string id = strtolower(CF_GetSettingRaw("race_server_id", "race_server_id", ""));
    if (id == "") {
        string host = cvar_string("sv_serverip");
        float dot = strstrofs(host, ".");
        float colon = strstrofs(host, ":");
        if (dot >= 0)
            host = substring(host, 0, dot);
        else if (colon >= 0)
            host = substring(host, 0, colon);
        string shard = infokey(world, "shard");
        if (host == "" || shard == "")
            return "";
        id = strtolower(strcat(host, "-", shard));
    }
    if (strlen(id) > 24)
        return "";
    for (float i = 0; i < strlen(id); i++) {
        float c = str2chr(id, i);
        if (!((c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 45))
            return "";
    }
    return id;
}

// race/server, rewritten each map start: the updater's cue (see the top).
static void Race_SignalUpdater() {
    filestream fh = fopen("race/server", FILE_WRITE);
    if (fh < 0) {
        race_log("race: cannot write race/server\n");
        return;
    }
    fputs(fh, strcat(race_server_id, "\n"));
    fclose(fh);
}

// From WorldSpawnPost: localinfo directly, as login_required does, because
// the mode globals in client.qc are only set when the first client connects.
void Race_Init() {
    if (!race_mode)
        return;
    race_refused = "";
    race_view = CF_GetSetting("rview", "race_view", "off");
    if (race_view) {
        // Nothing is raced, so nothing is claimed, posted or signed in for.
        race_map = strzone(strtolower(mapname));
        login_required = FALSE;
        race_log("race: view of %s\n", race_map);
        return;
    }
    if (CF_GetSetting("pmqc", "pmove_qc", "1") != 1)
        race_refused = "pmove_qc must be 1";
    else if (!cvar("sv_bigcoords"))
        race_refused = "sv_bigcoords must be 1";
    else if (!tf_config.cmd_time)
        race_refused = "the command clock (cmd_time) is off";
    else if (Race_ServerId() == "")
        race_refused = "no server id: set localinfo race_server_id, or sv_serverip and localinfo shard";
    if (race_refused != "") {
        race_log("race: not started: %s\n", race_refused);
        race_refused = strzone(race_refused);
        Race_Refuse();
        return;
    }
    race_server_id = strzone(Race_ServerId());
    Race_SignalUpdater();
    race_map = strzone(strtolower(mapname));
    race_bsp = strzone(Race_BspHash());
    Race_SessionInit();
    Race_DeriveCap();
    Race_DerivePress();
    Race_LoadCourses();
    race_course = -1;
    for (float c = 0; c < race_ncourses; c++) {
        if (!rc_ncp[c])
            rc_bad[c] = TRUE;
        // A start inside a checkpoint would take it during the hold, which
        // does not count and still changes the world.
        // (A gate is crossed, never stood in.)
        for (float i = 0; i < rc_ncp[c] && !rc_bad[c]; i++) {
            float ki = c * RACE_MAX_CP + i;
            if (!rcp_kind[ki]) {
                race_log("race: course %s has no checkpoint %d\n", rc_slug[c], i);
                rc_bad[c] = TRUE;
                break;
            }
            if (rcp_kind[ki] == RCP_GATE)
                continue;
            vector st = Race_Start(c), bmin, bmax;
            float grow = 0;
            if (rcp_kind[ki] == RCP_ZONE) {
                bmin = rcp_a[ki];
                bmax = rcp_b[ki];
            } else {
                Race_TouchBox(rcp_ent[ki], bmin, bmax, grow);
            }
            if (Race_SweepFraction(st, st, VEC_HULL_MIN, VEC_HULL_MAX, bmin, bmax, grow) >= 0) {
                race_log("race: course %s starts touching checkpoint %d\n", rc_slug[c], i);
                rc_bad[c] = TRUE;
            }
        }
        if (rc_bad[c]) {
            race_log("race: course %s is not raceable, dropped\n", rc_slug[c]);
            continue;
        }
        if (race_course < 0)
            race_course = c;
        print(Race_LineForm(c));
    }
    if (race_course < 0) {
        race_refused = strzone(sprintf("no raceable course on %s", race_map));
        race_log("race: not started: %s\n", race_refused);
        Race_Refuse();
        return;
    }
    race_log("race: on, map %s bsp %s session %s, %d courses\n", race_map, race_bsp, race_session, race_ncourses);
    race_mirror_gen = strzone(RG_ReadGen());
}

// ---------------------------------------------------------------- teams
// Whoever is racing keeps the slot until they leave it; anyone else is told
// who has it and stays a spectator.
static void Race_Occupied(entity pe) {
    sprint(pe, PRINT_HIGH, sprintf("%s is racing. You can race when they stop.\n", race_racer.netname));
}

// Every team join passes here first (TeamFortress_TeamSet_Options).  The
// racer is always blue; nobody else can join while someone races.
float Race_TeamJoin(entity pe) {
    if (race_view)
        return FALSE;
    if (pe.tfl_id == "") {
        sprint(pe, PRINT_HIGH, "Race needs a login. Get your login token at http://discord.qwtf.live\n");
        return FALSE;
    }
    if (race_racer && race_racer != pe) {
        Race_Occupied(pe);
        return FALSE;
    }
    if (race_racer == pe)
        return TRUE;
    race_racer = pe;
    race_idle_runs = 0;
    race_end_until = 0;
    pe.race_phase = RACE_NONE;
    sprint(pe, PRINT_HIGH, sprintf("You are the racer on %s. Pick a class to start.\n",
                                   rc_name[race_course]));
    return TRUE;
}

// TeamFortress_ChangeClass, first: TRUE when race mode has dealt with it.
// Boards are per class, so there is no random class.  The racer's choice
// takes effect at once between runs (the reset applies it and starts a run),
// at the next run otherwise.  The racer's first class goes the stock way;
// Race_ClassChosen follows it.  Anyone else is refused while someone races,
// and with nobody racing goes the stock way too (a team first).
float Race_ChangeClass(float inp) {
    if (!race_mode)
        return FALSE;
    if (inp == PC_RANDOM) {
        sprint(self, PRINT_HIGH, "Random class is not raced: every board is one class.\n");
        return TRUE;
    }
    if (inp < 1 || inp > 9)
        return FALSE;
    if (!IsLegalClass(inp) && !override_mapclasses) {
        sprint(self, PRINT_HIGH, "You cannot play that class on this map\n");
        return TRUE;
    }
    if (self != race_racer) {
        if (!race_racer)
            return FALSE;
        Race_Occupied(self);
        return TRUE;
    }
    if (self.playerclass == 0)
        return FALSE;
    self.nextpc = inp;
    // Not yet running (held, armed, or waiting for the next run): start again
    // as the new class now.
    float ph = self.race_phase;
    float now = (ph != RACE_RUNNING &&
                 (inp != self.playerclass || ph == RACE_NONE || ph == RACE_DONE));
    if (now)
        Race_PendReset();
    else if (inp != self.playerclass)
        sprint(self, PRINT_HIGH, sprintf("You race as %s from the next run.\n", ClassToString(inp)));
    return TRUE;
}

// PlayerDeathThink: the racer is put back by the next run, not respawned.
float Race_HoldsRespawn(entity p) {
    return race_mode && p == race_racer;
}

// After the racer's first class has spawned them: start a run.
void Race_ClassChosen(entity p) {
    if (race_mode && p == race_racer && p.race_phase == RACE_NONE)
        Race_PendReset();
}

// Out of a frozen phase, back to free play.
static void Race_Unfreeze(entity p) {
    if (p.race_phase == RACE_HOLD || p.race_phase == RACE_ARMED) {
        p.movetype = MOVETYPE_WALK;
        p.tfstate &= ~TFSTATE_NO_WEAPON;
    }
    p.race_phase = RACE_NONE;
}

// To the waiting state: team 0, no class, non-solid.  Like a fresh joiner.
static void Race_MakeWaiting(entity p) {
    entity oldself = self;
    self = p;
    TeamFortress_RemoveTimers();
    if (p.playerclass == PC_ENGINEER)
        Engineer_RemoveBuildings(p);
    self = oldself;
    p.team_no = 0;
    forceinfokey(p, "team_no", "0");
    p.playerclass = p.nextpc = 0;
    p.tfstate = 0;
    p.takedamage = DAMAGE_NO;
    p.solid = SOLID_NOT;
    p.movetype = MOVETYPE_NOCLIP;
    p.flags = FL_CLIENT;
    p.deadflag = DEAD_NO;
    p.health = 100;
    p.items = 0;
    p.weapon = 0;
    p.weaponmodel = string_null;
    setmodel(p, string_null);
    p.modelindex = modelindex_null;
    p.velocity = '0 0 0';
}

// ---------------------------------------------------------------- run end
// Every end of a run leads to the next one (6.5) after `delay`: a finish, the
// time limit, a death, a run never started.  A suicide is 0 s.  Only the
// racer leaving the slot (unrace, spectating, a disconnect) ends the runs.
static void Race_ScheduleNext(float delay) {
    race_end_until = time + delay;
    Race_SendState();
}

static void Race_SendEnd(float result, float reason, int t_us, string text) {
    race_msg_kind = RACEMSG_END;
    race_msg_a = result;
    race_msg_b = reason;
    race_msg_us = t_us;
    race_msg_s = text;
    Race_Broadcast();
}

static string Race_ReasonName(float reason) {
    switch (reason) {
        case RACE_END_UNRACE: return "abandoned";
        case RACE_END_DEATH: return "died";
        case RACE_END_LIMIT: return "time limit";
        case RACE_END_DISCONNECT: return "left";
        case RACE_END_RESTART: return "restarted";
        case RACE_END_ARMED_TIMEOUT: return "never started";
    }
    return "ended";
}

// ---------------------------------------------------------------- traced projectiles
// The racer's rockets and grenades in the trace (7.2), so a ghost carries
// them: n at the fire, b when the flight changes (a bounce, coming to rest), d
// at the blast or removal.
//
// Stamped on the projectile's own physics clock, mapped onto the run clock
// the way the game maps it: a shot's start (s_time, after its static
// projection) is the firing command, so the projectile's physics time T is
// run time
//     fire command's run time + (T - s_time)
// which is also where the owner's push falls (forward_knock is the fire
// command plus the impact's time past s_time).  Written with the run clock
// at the moment the server sees it instead, every line is late by the shot's
// credit -- the command's age, which with full credit is all of it -- so the
// ghost's rocket would run behind the racer by their ping, and a rocket that
// hits inside its own forward projection would blow up ping late.
const float RACE_MAX_PROJ = 12;
static entity rpj_e[RACE_MAX_PROJ];
static float rpj_uid[RACE_MAX_PROJ], rpj_eid[RACE_MAX_PROJ], rpj_t[RACE_MAX_PROJ];
static float rpj_base[RACE_MAX_PROJ];   // run ms at physics time 0, per projectile
static float rpj_ct[RACE_MAX_PROJ];     // the last n or b line's time
static vector rpj_o[RACE_MAX_PROJ], rpj_v[RACE_MAX_PROJ];
static float rpj_next_eid;

static float Race_RunNow(entity p) {
    return p.race_ms + (p.race_cmd_open ? Race_CommandMsec() : 0);
}

// Run time of projectile e's physics clock: where its origin is, or for a
// blast where it went off.
static float Race_ProjT(float s, entity e) {
    float pt = e.phys_time;
    if (e.impact_phys_time)
        pt = e.impact_phys_time;            // removed inside its impact's touch
    else if (e.voided && e.phys_impact_at)
        pt = e.phys_impact_at;              // went off; phys_time ran on to the target
    return rint(rpj_base[s] + pt * 1000);
}

static void Race_ProjEnd(float s, vector o, float how) {
    entity e = rpj_e[s];
    float t = rpj_t[s];
    if (e && !wasfreed(e) && e.uniquespawnid == rpj_uid[s])
        t = max(t, Race_ProjT(s, e));
    RT_EntGone(t, rpj_eid[s], o, how);
    rpj_e[s] = world;
}

void Race_ProjSpawn(entity mis) {
    entity p = race_racer;
    if (!race_mode || !p || mis.owner != p || p.race_phase != RACE_RUNNING || !RT_IsOpen())
        return;
    if (!RT_Traced((float)mis.fpp.index))
        return;
    float s = 0;
    while (s < RACE_MAX_PROJ && rpj_e[s])
        s++;
    if (s >= RACE_MAX_PROJ)
        return;
    rpj_e[s] = mis;
    rpj_uid[s] = mis.uniquespawnid;
    rpj_eid[s] = rpj_next_eid++;
    rpj_base[s] = Race_RunNow(p) - mis.s_time * 1000;
    rpj_t[s] = Race_ProjT(s, mis);
    rpj_ct[s] = rpj_t[s];
    rpj_o[s] = mis.origin;
    rpj_v[s] = mis.velocity;
    float type = mis.fpp.index;
    float gren = 0;
    if (type == FPP_GRENADE || type == FPP_HANDGRENADE)
        gren = mis.fpp.gren_type;
    RT_EntSpawn(rpj_t[s], rpj_eid[s], type, mis.origin, mis.velocity, gren);
    // Point blank: it went off inside its own forward projection.
    if (mis.voided)
        Race_ProjEnd(s, mis.origin, 1);
}

// Gone, from dremove: a blast unless it left through the sky.
void Race_ProjRemoved(entity e) {
    if (!race_mode || !race_racer || !RT_IsOpen() || !RT_Traced((float)e.fpp.index))
        return;
    for (float s = 0; s < RACE_MAX_PROJ; s++) {
        if (rpj_e[s] == e && rpj_uid[s] == e.uniquespawnid) {
            Race_ProjEnd(s, e.origin, pointcontents(e.origin) != CONTENT_SKY);
            return;
        }
    }
}

// Each frame: a blast (voided), a removal the hook missed, or a change of
// flight the record does not predict (gravity only for a bouncing type).
static void Race_ProjFrame(entity p) {
    for (float s = 0; s < RACE_MAX_PROJ; s++) {
        entity e = rpj_e[s];
        if (!e)
            continue;
        if (wasfreed(e) || e.uniquespawnid != rpj_uid[s]) {
            Race_ProjEnd(s, rpj_o[s], 1);
            continue;
        }
        if (e.voided) {
            Race_ProjEnd(s, e.origin, pointcontents(e.origin) != CONTENT_SKY);
            continue;
        }
        float now = Race_ProjT(s, e);
        vector want = rpj_v[s];
        if (e.movetype == MOVETYPE_BOUNCE && want != '0 0 0')
            want_z -= cvar("sv_gravity") * (e.gravity ? e.gravity : 1) * (now - rpj_ct[s]) / 1000;
        if (vlen(e.velocity - want) > 20) {
            RT_EntCourse(now, rpj_eid[s], e.origin, e.velocity);
            rpj_ct[s] = now;
            rpj_v[s] = e.velocity;
        }
        rpj_t[s] = now;
        rpj_o[s] = e.origin;
    }
}

// The run's end: whatever is still flying ends with the trace.
static void Race_ProjEndAll(entity p) {
    for (float s = 0; s < RACE_MAX_PROJ; s++) {
        entity e = rpj_e[s];
        if (e)
            Race_ProjEnd(s, e.origin, 0);
    }
}

static void Race_ProjReset() {
    for (float s = 0; s < RACE_MAX_PROJ; s++)
        rpj_e[s] = world;
    rpj_next_eid = 0;
}

// Abort whatever attempt the racer has open.
static void Race_Abort(entity p, float reason) {
    if (p.race_phase == RACE_NONE)
        return;
    float was = p.race_phase;
    if (RT_IsOpen()) {
        Race_ProjEndAll(p);
        // A nested course finished on the way keeps the trace (6.7).
        string ak = RT_Abort(p, p.race_ms, reason, rc_slug[race_course], rc_rev[race_course],
                             Race_NestAnyDone());
        if (ak != "")
            Race_NestWrite(p, ak);
    }
    Race_Unfreeze(p);
    if (was != RACE_DONE) {
        string text = sprintf("%s: %s", p.netname, Race_ReasonName(reason));
        race_log("race: abort %s (reason %d) at %d ms\n", p.netname, reason, p.race_ms);
        Race_SendEnd(0, reason, 0, text);
    }
    Race_SendState();
}

// The racer leaves the slot for the waiting state; it is free for the next
// player who joins.
void Race_SettleFinish();
static void Race_LeaveSlot(entity p) {
    Race_SettleFinish();
    race_end_until = 0;
    Race_Abort(p, RACE_END_UNRACE);
    Race_TakeNextCourse();
    p.race_phase = RACE_NONE;
    if (race_racer == p)
        race_racer = world;
    Race_MakeWaiting(p);
    RG_Stop();
    Race_SendState();
}

void Race_Disconnect(entity p) {
    if (!race_mode)
        return;
    RG_DropViewer(p);
    if (p != race_racer)
        return;
    Race_SettleFinish();
    race_end_until = 0;
    Race_Abort(p, RACE_END_DISCONNECT);
    Race_TakeNextCourse();
    race_racer = world;
    RG_Stop();
    Race_SendState();
}

// ---------------------------------------------------------------- splits
static void Race_TakeSplit(entity p, float idx, int t_us, float f, float how) {
    race_split_us[idx] = t_us;
    // The exact +/- here, held a moment over the live one (6.6); the last
    // checkpoint is the finish, held until the next run.
    if (race_gold_us && rgp_n && idx < race_gold_n) {
        race_stat_delta = (float)(t_us - race_gold_split[idx]) / 1000;
        race_delta_hold = time + 1.5;
        RG_PathSync((float)(race_gold_split[idx] / 1000));
    }
    race_nsplit = idx + 1;
    p.race_cp = idx + 1;
    // how: 1 swept, 0 sweep missed (f = 1)
    race_log("race: split cp %d/%d t_us %i f %.4f %s\n", idx + 1, rc_ncp[race_course], t_us, f,
           how ? "swept" : "fallback");
    RT_Split(p.race_ms, idx, 0, t_us);
    race_msg_kind = RACEMSG_SPLIT;
    race_msg_a = idx;
    race_msg_b = rc_ncp[race_course];
    race_msg_us = t_us;
    Race_Broadcast();
    if (idx + 1 >= rc_ncp[race_course]) {
        race_finish_us = t_us;
        p.race_phase = RACE_DONE;
        race_pending = RACE_P_FINISH;
    }
}

// A nested course's checkpoint (6.7): its own split, and at its last one its
// own finished run, written out when the primary run ends.
static void Race_NestSplit(entity p, float c, float idx, int t_us, float f, float how) {
    race_nest_split[c * RACE_MAX_CP + idx] = t_us;
    race_nest_cp[c] = idx + 1;
    race_log("race: nested %s cp %d/%d t_us %i f %.4f %s\n", rc_slug[c], idx + 1, rc_ncp[c], t_us, f,
           how ? "swept" : "fallback");
    RT_NestSplit(p.race_ms, rc_slug[c], rc_rev[c], idx, t_us);
    if (idx + 1 < rc_ncp[c])
        return;
    race_nest_done[c] = TRUE;
    race_nest_us[c] = t_us;
    RT_NestFinish(p.race_ms, rc_slug[c], rc_rev[c], t_us);
    int pb = RG_MirroredPB(p.tfl_id, rc_slug[c], rc_rev[c], p.playerclass);
    string text = sprintf("%s: %s in %s", p.netname, rc_name[c], Race_FormatUs(t_us));
    if (pb >= 0)
        text = strcat(text, sprintf(" (PB %s)", Race_FormatUs(pb)));
    bprint(PRINT_HIGH, text, "\n");
}

// At release: which other courses this run can also count for (6.7).
static void Race_NestBegin() {
    float a = race_course;
    for (float c = 0; c < race_ncourses; c++) {
        race_nest_on[c] = (c != a && !rc_bad[c] && rc_ncp[c] > 0 && rc_x8[c] == rc_x8[a] &&
                           rc_y8[c] == rc_y8[a] && rc_z8[c] == rc_z8[a] && rc_yaw16[c] == rc_yaw16[a]);
        race_nest_cp[c] = 0;
        race_nest_done[c] = FALSE;
        race_nest_us[c] = 0;
    }
}

// The primary run is over with its trace kept (finished, or aborted with a
// nested course done): each nested course done gets its own .key and claim,
// derived from the primary's run and pointing at its trace (9.5).
void Race_NestWrite(entity p, string a_key) {
    for (float c = 0; c < race_ncourses; c++) {
        if (!race_nest_on[c] || !race_nest_done[c])
            continue;
        race_nest_done[c] = FALSE;
        int t_us = race_nest_us[c];
        float ranked = rc_ranked[c] && ws_reset_ok && p.tfl_id != "";
        int pb = RG_MirroredPB(p.tfl_id, rc_slug[c], rc_rev[c], p.playerclass);
        float qualifies = (pb < 0 || t_us < pb);
        string key = RT_Nested(p, a_key, rc_slug[c], rc_rev[c], t_us,
                               &race_nest_split[c * RACE_MAX_CP], rc_ncp[c], ranked, qualifies);
        race_log("race: nested finish %s %s t_us %i run_key %s %s\n", p.netname, rc_slug[c], t_us, key,
               !ranked ? "unranked" : (qualifies ? "claim" : "activity"));
    }
}

float Race_NestAnyDone() {
    for (float c = 0; c < race_ncourses; c++)
        if (race_nest_on[c] && race_nest_done[c])
            return TRUE;
    return FALSE;
}

// A hook saw a course event: record it, never act on it (3.4).  It is
// resolved at the end of the racer's command with the crossing fraction.  An
// event outside the racer's command (a think, a projectile, a trigger chain)
// does not count: every checkpoint is reached by the racer's own touch.
// Record one pending event for course c's checkpoint idx.
// The goal item last given to a player, with its box from just before the
// give collapsed it (setmodel to nothing): its pickup event comes after.
static entity race_taken;
static vector race_taken_min, race_taken_max;
void Race_ItemTaken(entity item) {
    race_taken = item;
    race_taken_min = item.absmin;
    race_taken_max = item.absmax;
}

static void Race_EventPend(float c, float idx, entity src) {
    if (race_nevp >= RACE_MAX_PENDING)
        return;
    race_evp_course[race_nevp] = c;
    race_evp_cp[race_nevp] = idx;
    // The box as it is at the event: a button moves once fired, and a goal
    // item being picked up is already empty (its box from the give).
    vector bmin, bmax;
    float grow;
    if (src == race_taken) {
        bmin = race_taken_min;
        bmax = race_taken_max;
        grow = 1.03125;
    } else {
        Race_TouchBox(src, bmin, bmax, grow);
    }
    race_evp_min[race_nevp] = bmin;
    race_evp_max[race_nevp] = bmax;
    race_evp_grow[race_nevp] = grow;
    race_nevp++;
}

// Course c's next checkpoint, counting events already pending this command.
static float Race_NextCP(float c, float done) {
    float idx = done;
    for (float i = 0; i < race_nevp; i++)
        if (race_evp_course[i] == c)
            idx = max(idx, race_evp_cp[i] + 1);
    return idx;
}

void Race_Event(entity ap, float kind, entity src) {
    if (!race_mode || ap != race_racer || ap.race_phase != RACE_RUNNING || !race_ncourses)
        return;
    if (!ap.race_cmd_open) {
        if (qwtf_debug)
            race_log("race: event ignored outside the racer's command\n");
        return;
    }
    for (float c = 0; c < race_ncourses; c++) {
        float primary = (c == race_course);
        if (!primary && (!race_nest_on[c] || race_nest_done[c]))
            continue;
        float idx = Race_NextCP(c, primary ? (ap.race_cp & 255) : race_nest_cp[c]);
        // Past zones and gates still to come: this command's path may take
        // them first, which Race_CommandEnd decides in order.
        while (idx < rc_ncp[c] && Race_IsSwept(rcp_kind[c * RACE_MAX_CP + idx]))
            idx++;
        if (idx >= rc_ncp[c])
            continue;
        float k = c * RACE_MAX_CP + idx;
        if (rcp_kind[k] == kind && rcp_ent[k] == src)
            Race_EventPend(c, idx, src);
    }
}

// ---------------------------------------------------------------- commands
// PlayerPreThink, directly after CmdClock_Update: the shared transitions.
void Race_CommandBegin() {
    if (!race_mode || self != race_racer || ghost_command)
        return;
    self.race_cmd_open = TRUE;
    race_nevp = 0;
    race_taken = world;
    float before = self.race_phase;
    if (before != RACE_HOLD && before != RACE_ARMED)
        return;
    float after = Race_PhaseAt(before, self.race_armed_at, self.cmd_clock);
    float adv = Race_AdvanceFlags(before, after);
    self.race_phase = after;
    if (adv & RACE_ADV_ARMED)
        self.tfstate &= ~TFSTATE_NO_WEAPON;
    if (adv & RACE_ADV_RELEASED) {
        RG_PathRestart();
        Race_NestBegin();
        self.movetype = MOVETYPE_WALK;
        self.velocity = '0 0 0';   // from rest, whatever reached the frozen racer
        self.race_ms = 0;
        race_nsplit = 0;
        race_idle_runs = 0;
        RT_Open(self, race_course, rc_slug[race_course], rc_rev[race_course], rc_limit[race_course]);
        Race_ProjReset();
        if (qwtf_debug)
            race_log("race: release seq %d clock %.4f\n", self.cmd_sequence, self.cmd_clock);
        Race_SendState();
    }
}

// The command's path, one straight segment per half of the move (the server
// halves a command over 50 ms, linking and touching between the halves, so a
// teleporter met in the first half has moved the player before the second).
// t0/t1 are milliseconds into the command.
const float RACE_MAX_SEG = 8;
static float race_nseg, race_seg_ms, race_in_half, race_seg_cut;
static vector race_seg_from[RACE_MAX_SEG], race_seg_to[RACE_MAX_SEG];
static float race_seg_t0[RACE_MAX_SEG], race_seg_t1[RACE_MAX_SEG];
float race_teleported;   // a teleport this command: the trace sample is a discontinuity

// SV_RunClientCommand, before the move.
void Race_CommandMoveStart() {
    if (self == race_racer) {
        race_org_before = self.origin;
        race_nseg = race_seg_ms = 0;
        race_in_half = FALSE;
    }
}

void Race_HalfBegin() {
    if (self != race_racer || !self.race_cmd_open || race_nseg >= RACE_MAX_SEG)
        return;
    race_seg_from[race_nseg] = self.origin;
    race_seg_to[race_nseg] = self.origin;
    race_seg_t0[race_nseg] = race_seg_ms;
    race_in_half = TRUE;
    race_seg_cut = FALSE;
}

// After the half's move, before the touches it causes (the QuakeC move);
// the engine's move touches inside the builtin, and a teleport there has
// already ended the segment (Race_Teleported).
void Race_HalfEnd(float msec) {
    if (self != race_racer || !race_in_half)
        return;
    race_in_half = FALSE;
    if (!race_seg_cut)
        race_seg_to[race_nseg] = self.origin;
    race_seg_ms += msec;
    race_seg_t1[race_nseg] = race_seg_ms;
    race_nseg++;
}

void Race_Teleported(entity pl, vector from) {
    if (pl != race_racer || !pl.race_cmd_open)
        return;
    race_teleported = TRUE;
    // Inside the engine's half: the segment ends where the player was.
    if (race_in_half && race_nseg < RACE_MAX_SEG) {
        race_seg_to[race_nseg] = from;
        race_seg_cut = TRUE;
    }
}

// Course c's checkpoint k against the command's path, no earlier than f_from
// (fractions of the command); -1 when the path does not take it.
static float Race_PathFraction(float k, entity p, float f_from, float msec) {
    float kind = rcp_kind[k];
    float n = race_nseg;
    for (float i = 0; i < n; i++) {
        float t0 = race_seg_t0[i], t1 = race_seg_t1[i];
        if (msec > 0 && t1 < f_from * msec)
            continue;
        float fs;
        if (kind == RCP_ZONE)
            fs = Race_SweepFraction(race_seg_from[i], race_seg_to[i], p.mins, p.maxs, rcp_a[k], rcp_b[k], 0);
        else
            fs = Race_GateFraction(race_seg_from[i], race_seg_to[i], rcp_a[k], rcp_b[k], rcp_u[k],
                                   rcp_w[k], rcp_hw[k], rcp_hh[k]);
        if (fs < 0)
            continue;
        float f = msec > 0 ? (t0 + fs * (t1 - t0)) / msec : 0;
        if (kind == RCP_GATE && f < f_from)
            continue;
        return max(f, f_from);
    }
    return -1;
}

// A pending event's box against the path, as above; -1 on a miss.
static float Race_EventFraction(float i, entity p, float msec) {
    for (float j = 0; j < race_nseg; j++) {
        float fs = Race_SweepFraction(race_seg_from[j], race_seg_to[j], p.mins, p.maxs,
                                      race_evp_min[i], race_evp_max[i], race_evp_grow[i]);
        if (fs >= 0) {
            float t0 = race_seg_t0[j];
            return msec > 0 ? (t0 + fs * (race_seg_t1[j] - t0)) / msec : 0;
        }
    }
    return -1;
}

// Course c from its next checkpoint, in order: zones and gates by the path,
// goals and buttons by this command's events.  The first that is not taken
// ends it.
static void Race_ResolveCourse(entity p, float c, float msec) {
    float primary = (c == race_course);
    float idx = primary ? (p.race_cp & 255) : race_nest_cp[c];
    float f_prev = 0;
    while (idx < rc_ncp[c]) {
        if (primary && p.race_phase != RACE_RUNNING)
            return;
        float k = c * RACE_MAX_CP + idx;
        float f = -1, how = 1;
        if (Race_IsSwept(rcp_kind[k])) {
            f = Race_PathFraction(k, p, f_prev, msec);
            if (f < 0)
                return;
        } else {
            float ev = -1;
            for (float i = 0; i < race_nevp; i++)
                if (race_evp_course[i] == c && race_evp_cp[i] == idx)
                    ev = i;
            if (ev < 0)
                return;
            f = Race_EventFraction(ev, p, msec);
            if (f < 0) {
                f = 1;
                how = 0;
            }
            f = max(f, f_prev);
        }
        int t_us = Race_SplitUs(p.race_ms, f, msec);
        if (primary)
            Race_TakeSplit(p, idx, t_us, f, how);
        else
            Race_NestSplit(p, c, idx, t_us, f, how);
        f_prev = f;
        idx++;
        if (!primary && race_nest_done[c])
            return;
    }
}

// SV_RunClientCommand, after the move and the command's PostThink: what the
// command took is resolved with the crossing fraction (6.4), then the clock
// counts the command.
void Race_CommandEnd() {
    if (!race_mode || self != race_racer || ghost_command)
        return;
    float msec = Race_CommandMsec();
    if (self.race_phase == RACE_RUNNING) {
        // No halves seen (a move that bypassed both hooks): the whole
        // command as one segment.
        if (!race_nseg) {
            race_seg_from[0] = race_org_before;
            race_seg_to[0] = self.origin;
            race_seg_t0[0] = 0;
            race_seg_t1[0] = msec;
            race_nseg = 1;
        }
        // Nested courses first: the primary's last split ends the run.
        for (float c = 0; c < race_ncourses; c++)
            if (c != race_course && race_nest_on[c] && !race_nest_done[c])
                Race_ResolveCourse(self, c, msec);
        Race_ResolveCourse(self, race_course, msec);
        self.race_ms += msec;
        RT_Command(msec);
        RT_Sample(self, self.race_ms, race_teleported);
    }
    race_teleported = FALSE;
    race_nevp = 0;
    self.race_cmd_open = FALSE;
}

// ---------------------------------------------------------------- reset
// Respawn the racer at the course start: the spawn entity's side effects,
// then the stored origin and yaw, still, with the fixed PRNG seeds.
static void Race_Spawn(entity p, float c) {
    entity oldself = self;
    self = p;
    self.spawn_at_last_spawn_spot = 1;
    self.last_spawn_spot = rc_spot[c];
    ResetAndRespawnPlayer(self);
    vector start = Race_Start(c);
    float yaw = Race_StartYaw(c);
    setorigin(self, start);
    self.angles = [0, yaw, 0];
    self.v_angle = self.angles;
    self.fixangle = TRUE;
    self.velocity = '0 0 0';
    self.flags &= ~FL_ONGROUND;
    for (int i = 0; i < PRNG_NUM_STATES; i++)
        self.prng_base[i] = RACE_PRNG_SEED + 977 * i;
    // Soldier and pyro race on rocket jumps and medic on concs, not
    // grenade jumps: no first grenades, and no way to pick any up (every
    // resupply is capped at the max).  Other classes keep theirs.
    if (self.playerclass == PC_SOLDIER || self.playerclass == PC_PYRO || self.playerclass == PC_MEDIC)
        self.no_grenades_1 = self.max_grenades_1 = 0;
    self = oldself;
}

static void Race_DoReset() {
    entity p = race_racer;
    if (!p)
        return;
    if (!ws_ready) {
        sprint(p, PRINT_HIGH, "The world is not ready yet.\n");
        return;
    }
    if (p.playerclass == 0 || p.team_no != 1) {
        sprint(p, PRINT_HIGH, "Pick a class first.\n");
        return;
    }
    if (p.race_phase != RACE_NONE)
        Race_Abort(p, RACE_END_RESTART);
    Race_TakeNextCourse();
    race_end_until = 0;

    // The racer's own things first, through the code that knows them.
    entity oldself = self;
    self = p;
    TeamFortress_RemoveTimers();
    if (p.playerclass == PC_ENGINEER)
        Engineer_RemoveBuildings(p);
    self = oldself;
    // A class chosen between runs: this run is raced as it.
    if (p.nextpc && p.nextpc != PC_RANDOM && p.nextpc != p.playerclass)
        p.playerclass = p.nextpc;

    float ok = WS_Restore();
    string dig = WS_Digest();
    team1score = team2score = team3score = team4score = 0;
    race_log("race: reset %d ok %d restored %d removed %d digest %s %s\n", ws_reset_count, ok,
           ws_reset_restored, ws_reset_removed, substring(dig, 0, 16),
           dig == ws_world_hash ? "== world_hash" : "!= world_hash");

    race_msg_kind = RACEMSG_RESET;
    Race_Broadcast();

    float c = race_course;
    Race_Spawn(p, c);
    if (qwtf_debug)
        race_log("race: spawn %s at %v yaw %g\n", p.netname, p.origin, p.angles_y);
    race_nsplit = 0;
    race_nevp = 0;
    p.race_cp = 0;
    p.race_ms = 0;
    race_gen_counter = (race_gen_counter + 1) & 255;
    p.race_gen = race_gen_counter;
    if (!ok) {
        race_gold_us = 0;
        race_gold_n = 0;
        race_stat_delta = RACE_DELTA_NONE;
        sprint(p, PRINT_HIGH, "World reset failed; this attempt cannot be armed.\n");
        p.race_phase = RACE_NONE;
        Race_SendState();
        return;
    }
    // The hold: no physics, weapons locked, armed on the racer's own command
    // clock so the client arms on the same command (3.3).
    p.race_phase = RACE_HOLD;
    p.movetype = MOVETYPE_NONE;
    p.velocity = '0 0 0';
    p.tfstate |= TFSTATE_NO_WEAPON;
    p.race_armed_at = p.cmd_clock + RACE_COUNTDOWN_S;

    string gen = RG_ReadGen();
    if (gen != race_mirror_gen) {
        if (race_mirror_gen) strunzone(race_mirror_gen);
        race_mirror_gen = strzone(gen);
    }
    Race_ShowStop();
    Race_GhostFlag(c);
    float have = RG_Start(rc_slug[c], rc_rev[c], p.playerclass, p.race_gen, p);
    race_gold_us = rg_found ? rg_time_us : 0;
    race_gold_n = rg_found ? min(rg_ncp, RACE_MAX_CP) : 0;
    for (float i = 0; i < race_gold_n; i++)
        race_gold_split[i] = rg_split[i];
    for (float i = 0; i < rc_ncp[c]; i++)
        rgp_target[i] = Race_CPCentre(c * RACE_MAX_CP + i);
    RG_PathLegs(rc_ncp[c]);
    race_stat_delta = RACE_DELTA_NONE;
    if (have)
        sprint(p, PRINT_HIGH, sprintf("Ghost: %s %s\n", rg_name, Race_FormatUs(rg_time_us)));
    else
        sprint(p, PRINT_HIGH, "No ghost for this board.\n");
    // The board being raced, with each viewer's own PB on it (8.7).
    Race_BoardAll(c, p.playerclass, p);
    Race_SendState();
}

static void Race_DoFinish();
// A finish recorded this frame is written now, before a leave or a
// disconnect in the same frame could turn it into an abort.
void Race_SettleFinish() {
    race_reset_after = FALSE;
    if (race_pending != RACE_P_FINISH)
        return;
    race_pending = RACE_P_NONE;
    Race_DoFinish();
}

static void Race_DoFinish() {
    entity p = race_racer;
    if (!p)
        return;
    float c = race_course;
    int t_us = race_finish_us;
    float ranked = rc_ranked[c] && ws_reset_ok && p.tfl_id != "";
    string why = !rc_ranked[c] ? "course" : (!ws_reset_ok ? "reset" : "");
    int pb = RG_MirroredPB(p.tfl_id, rc_slug[c], rc_rev[c], p.playerclass);
    float qualifies = (pb < 0 || t_us < pb);
    Race_ProjEndAll(p);
    string key = RT_Finish(p, p.race_ms, t_us, rc_slug[c], rc_rev[c], race_split_us, race_nsplit,
                           ranked, why, qualifies);
    Race_NestWrite(p, key);
    string text = sprintf("%s finished %s in %s", p.netname, rc_name[c], Race_FormatUs(t_us));
    if (pb >= 0)
        text = strcat(text, sprintf(" (PB %s)", Race_FormatUs(pb)));
    bprint(PRINT_HIGH, text, "\n");
    race_log("race: finish %s t_us %i run_key %s %s\n", p.netname, t_us, key,
           !ranked ? "unranked" : (qualifies ? "claim" : "activity"));
    Race_SendEnd(1, RACE_END_FINISH, t_us, text);

    // The card (13), provisional until the ack: rank among the board's PB
    // rows when it is a PB, and the deltas to the previous PB and the record.
    float cflags = RACE_CARD_FINISHED;
    string cwhy = "";
    if (ranked) {
        cflags |= RACE_CARD_RANKED;
        // Only a claim (a PB) is acknowledged; an activity note is not.
        if (qualifies) {
            cflags |= RACE_CARD_CLAIMED;
            Race_AckWatch(RT_Stem());
        }
    } else if (!rc_ranked[c]) {
        cwhy = "unranked course";
    } else if (!ws_reset_ok) {
        cwhy = "world reset failed";
    } else {
        cwhy = "not logged in";
    }
    float crank = 0;
    if (ranked && qualifies) {
        cflags |= RACE_CARD_PB;
        crank = RG_ProvisionalRank(p.tfl_id, rc_slug[c], rc_rev[c], p.playerclass, t_us);
        if (crank == 1)
            cflags |= RACE_CARD_RECORD;
    }
    Race_SendCard(p, t_us, cflags, cwhy, crank, pb >= 0 ? pb : 0, race_gold_us);
    Race_ScheduleNext(RACE_END_S);
}

// ---------------------------------------------------------------- frame
// The live +/- (6.6): the racer's run time less the gold run's time at the
// nearest point of its path, so the projected finish less gold's.  Hidden
// with no gold path, off its route, and outside a run; the finish's exact
// difference stays until the next run.
const float RACE_DELTA_FAR = 256;
static void Race_UpdateDelta(entity p) {
    if (!p || !race_gold_us || !rgp_n) {
        race_stat_delta = RACE_DELTA_NONE;
        return;
    }
    if (p.race_phase == RACE_DONE)
        return;
    if (p.race_phase != RACE_RUNNING) {
        race_stat_delta = RACE_DELTA_NONE;
        return;
    }
    float gt = RG_GoldTimeAt(p.origin, RACE_DELTA_FAR, p.race_ms, p.race_cp & 255);
    if (time < race_delta_hold)
        return;
    if (gt >= 0)
        race_stat_delta = p.race_ms - gt;
}

// ---------------------------------------------------------------- idle showcase
// The showcase's body: with nobody racing, the ghost opens what its racer
// opened.  Each frame it sweeps from where it was to where the ghost is
// drawn, and every door trigger field, button, plat trigger and
// trigger_multiple/once that sweep meets is touched as the racer touched it:
// a blue player of the run's class, alive, facing the way the run faced
// (trigger_multiple's angle test).  Nothing else reacts to it -- the flag
// stays the one drawn on the ghost (8.3) -- and it is a player only for the
// length of each touch, so nothing that looks for players finds it.  The
// world restore before the next pass, or before a racer's hold, puts back
// everything it moved.
void() door_trigger_touch;
void() button_touch;
void() plat_center_touch;
void() multi_touch;
const float RACE_BODY_MAX = 128;
static entity race_body;
static entity race_body_ent[RACE_BODY_MAX];
static float race_body_n, race_body_acted;
static float race_body_ms[RGS_PATHS];    // each path's body: where it was last frame
static vector race_body_at[RGS_PATHS];

// trigger_secret counts secrets for the whole server; no other
// trigger_multiple-like touch is left out.
static void Race_BodyStart() {
    for (float p = 0; p < RGS_PATHS; p++)
        race_body_ms[p] = -1;
    race_body_n = 0;
    for (entity e = nextent(world); e && race_body_n < RACE_BODY_MAX; e = nextent(e))
        if (e.touch == door_trigger_touch || e.touch == button_touch || e.touch == plat_center_touch
            || (e.touch == multi_touch && e.classname != "trigger_secret"))
            race_body_ent[race_body_n++] = e;
}

static void Race_BodyTouch(entity e, vector o, float yaw, float cls) {
    entity b = race_body;
    if (!b) {
        b = race_body = spawn();
        b.solid = SOLID_NOT;
    }
    b.classname = "player";
    b.health = 100;
    b.playerclass = cls;
    b.team_no = 1;
    b.deadflag = DEAD_NO;
    b.angles = b.v_angle = [0, yaw, 0];
    setorigin(b, o);
    setsize(b, VEC_HULL_MIN, VEC_HULL_MAX);
    entity os = self, oo = other, oa = activator;
    self = e;
    other = b;
    e.touch();
    self = os;
    other = oo;
    activator = oa;
    b.classname = "race_internal";
    race_body_acted = TRUE;
}

// A race view seek records the bodies' touches instead of making them
// (Race_ViewReplay): each contact, a run's touches of one entity no more than
// a gap apart, and a long one again each span -- a door trigger's own
// debounce, which keeps its door open.
const float RACE_REC_MAX = 512;
const float RACE_REC_GAP_MS = 500;      // two seek steps
const float RACE_REC_SPAN_MS = 1000;
static float race_body_rec, race_rec_n;
static float race_rec_ent[RACE_REC_MAX], race_rec_ms[RACE_REC_MAX], race_rec_last[RACE_REC_MAX];
static float race_rec_path[RACE_REC_MAX], race_rec_yaw[RACE_REC_MAX];
static vector race_rec_at[RACE_REC_MAX];
static float race_rec_open[RACE_BODY_MAX * RGS_PATHS];   // 1 + each entity's contact on each path

static void Race_Record(float i, float p, float ms, vector at, float yaw) {
    float r = race_rec_open[i * RGS_PATHS + p] - 1;
    if (r >= 0 && ms - race_rec_last[r] <= RACE_REC_GAP_MS && ms - race_rec_ms[r] < RACE_REC_SPAN_MS) {
        race_rec_last[r] = ms;
        return;
    }
    if (race_rec_n >= RACE_REC_MAX)
        return;
    r = race_rec_n++;
    race_rec_ent[r] = i;
    race_rec_ms[r] = race_rec_last[r] = ms;
    race_rec_path[r] = p;
    race_rec_at[r] = at;
    race_rec_yaw[r] = yaw;
    race_rec_open[i * RGS_PATHS + p] = r + 1;
}

// A solid stops the move at its face, and what is left of the move slides
// along it, so the contact is off the line from one sample to the next: a
// button pressed with the edge of the box ends the command beside it
// (ff-schtop's, half a unit off the line).  Within a command each axis moves
// one way, so the contact lies in the box the two samples span; that box is
// what is tested.  Triggers are touched where a move ends: the line.
static float Race_SlideTouch(vector from, vector to, vector bmin, vector bmax, float grow) {
    vector lo = [min(from_x, to_x), min(from_y, to_y), min(from_z, to_z)] + VEC_HULL_MIN;
    vector hi = [max(from_x, to_x), max(from_y, to_y), max(from_z, to_z)] + VEC_HULL_MAX;
    return !(lo_x > bmax_x + grow || lo_y > bmax_y + grow || lo_z > bmax_z + grow ||
             hi_x < bmin_x - grow || hi_y < bmin_y - grow || hi_z < bmin_z - grow);
}

// The path since the last frame, through each sample between: a chord across
// frames cuts the corner where the run bounced off a button.  Samples are
// stored to 1/8 unit, so a solid is met an eighth further out than the move.
// Each segment carries the run's yaw and time at its end.  Once its run is
// over the body holds its end and opens nothing more.
const float RACE_BODY_SEGS = 32;
static void Race_BodyPath(float p, float ms) {
    entity g = RG_PathGhost(p);
    if (!g || ms * 1000 >= g.rg_gus)
        return;
    vector o;
    float jumped;
    if (!RG_ShowAt(p, race_body_ms[p], ms, o, jumped))
        return;
    vector from[RACE_BODY_SEGS], to[RACE_BODY_SEGS];
    float yaw[RACE_BODY_SEGS], at_ms[RACE_BODY_SEGS];
    float n = 0;
    if (race_body_ms[p] >= 0) {
        vector at = race_body_at[p], q;
        float disc;
        for (float k = RG_ShowFirst(p, race_body_ms[p]); RG_ShowSample(p, k, ms, q, disc); k++) {
            if (!disc && n < RACE_BODY_SEGS - 1) {
                from[n] = at;
                yaw[n] = RG_ShowYaw(p, k);
                at_ms[n] = RG_ShowTime(p, k);
                to[n++] = q;
            }
            at = q;
        }
        from[n] = at;
    } else {
        from[n] = o;
    }
    yaw[n] = RG_ShowYaw(p, RG_ShowFirst(p, ms) - 1);
    at_ms[n] = ms;
    to[n++] = o;
    race_body_ms[p] = ms;
    race_body_at[p] = o;
    // The box the whole move sweeps, to pass over what it is nowhere near.
    vector lo = from[0], hi = from[0];
    float j;
    for (j = 0; j < n; j++) {
        vector c = to[j];
        lo = [min(lo_x, c_x), min(lo_y, c_y), min(lo_z, c_z)];
        hi = [max(hi_x, c_x), max(hi_y, c_y), max(hi_z, c_z)];
    }
    lo += VEC_HULL_MIN;
    hi += VEC_HULL_MAX;
    for (float i = 0; i < race_body_n; i++) {
        entity e = race_body_ent[i];
        if (wasfreed(e) || e.solid == SOLID_NOT)
            continue;
        vector bmin, bmax;
        float grow;
        Race_TouchBox(e, bmin, bmax, grow);
        grow += 1;
        if (bmin_x - grow > hi_x || bmin_y - grow > hi_y || bmin_z - grow > hi_z ||
            bmax_x + grow < lo_x || bmax_y + grow < lo_y || bmax_z + grow < lo_z)
            continue;
        float blocks = (e.solid == SOLID_BSP || e.solid == SOLID_BBOX || e.solid == SOLID_SLIDEBOX);
        for (j = 0; j < n; j++) {
            if (blocks ?Race_SlideTouch(from[j], to[j], bmin, bmax, grow - 1 + 0.125)
                      : (Race_SweepFraction(from[j], to[j], VEC_HULL_MIN, VEC_HULL_MAX, bmin, bmax,
                                            grow - 1 + 0.125) >= 0)) {
                if (!race_body_rec) {
                    Race_BodyTouch(e, to[j], yaw[j], g.rg_gclass);
                    break;
                }
                Race_Record(i, p, at_ms[j], to[j], yaw[j]);
                break;
            }
        }
    }
}

static void Race_BodyFrame(float ms) {
    for (float p = 0; p < rgs_npaths; p++)
        Race_BodyPath(p, ms);
}

static void Race_ShowStop() {
    if (!race_show)
        return;
    race_show = race_show_end_at = 0;
    race_stat_show = 0;
    race_stat_state = RACE_NONE;
    race_stat_ms = 0;
    RG_Stop();
}

// Start a pass of the course's best run.  FALSE when it has none mirrored.
static float Race_ShowStart() {
    float c = race_course;
    float best = 0, best_us = 0;
    if (!race_view) {
        if (c < 0 || c >= race_ncourses)
            return FALSE;
        for (float cls = 1; cls <= 9; cls++) {
            if (RG_FindRow(rc_slug[c], rc_rev[c], cls) && (!best || rg_time_us < best_us)) {
                best = cls;
                best_us = rg_time_us;
            }
        }
        if (!best)
            return FALSE;
    }
    if (race_body_acted) {
        WS_Restore();
        team1score = team2score = team3score = team4score = 0;
        button_update = TRUE;   // the restore bypasses their status updates
        flag_update = time;
        race_body_acted = FALSE;
    }
    race_gen_counter = (race_gen_counter + 1) & 255;
    string slug = "view";
    if (race_view) {
        Race_ViewFlag();
        best = RG_StartView(race_gen_counter);
        if (!best)
            return FALSE;
    } else {
        Race_GhostFlag(c);
        slug = rc_slug[c];
        if (!RG_StartShow(slug, rc_rev[c], best, race_gen_counter))
            return FALSE;
    }
    race_show = TRUE;
    Race_BodyStart();
    race_show_t0 = time + RACE_SHOW_PREROLL_S;
    race_show_end_at = 0;
    // The race view starts a pass at every seek.
    static float logged;
    if (!race_view || !logged)
        race_log("race: showcase %s %s %s\n", slug, rg_name, Race_FormatUs(rg_time_us));
    logged = TRUE;
    return TRUE;
}

// Where each path's ghost is drawn, for the spectators following it.
static vector race_show_at[RGS_PATHS];
static float race_show_has_at[RGS_PATHS];
.float race_follow;     // a spectator whose view follows the showcase (cmd racefollow)
.float race_view_run;   // and which run of the race view (cmd raceview follow)

// A spectator, or a player waiting with no team (noclip, not solid): the
// client calls both a spectator and follows the showcase from either.
static float Race_Watcher(entity p) {
    return p.is_spectator || (!p.team_no && p != race_racer);
}

// Each command of a spectator following the showcase: their real position is
// the ghost's, so the server sends what is around it, sounds included, not
// what is around wherever they were.
void Race_SpectatorFollow() {
    float p = race_view ? self.race_view_run : 0;
    if (race_mode && race_show && self.race_follow && Race_Watcher(self) && p >= 0 && p < RGS_PATHS &&
        race_show_has_at[p]) {
        setorigin(self, race_show_at[p]);
        self.velocity = '0 0 0';
    }
}

// ---------------------------------------------------------------- race view
// The web viewer's own server (race_view): the page's controls arrive as
// `cmd raceview <what> <value>` (csqc/raceview.qc passes them on).  The clock
// is the run clock, from RACE_VIEW_START_MS to the longest run's end and
// RACE_VIEW_TAIL_MS, where it holds; it waits at its start until played, as
// the page expects.  Pause pauses the server, speed is sv_gamespeed, so the
// world keeps the ghosts' pace.  A seek restores the world and replays the
// runs' touches up to the new time.
const float RACE_VIEW_START_MS = -1000;
const float RACE_VIEW_TAIL_MS = 2000;     // qwtf-logs Race::View::TAIL_MS
const float RACE_VIEW_STEP_MS = 250;      // a replay step: within RACE_BODY_SEGS samples
static float race_view_ms, race_view_play, race_view_time;
static float race_view_seek_to, race_view_seeking, race_view_seek_at;

static float Race_ViewEndMs() {
    return RG_SlowestUs() / 1000 + RACE_VIEW_TAIL_MS;
}

// The pushers a replay sets moving -- doors, buttons, plats -- keep their own
// clock, ltime, which only the engine's physics advances.  Between replayed
// touches their thinks run when they fall due, `time` put back to then, so a
// door waits and closes, and a button comes back out, before a later touch:
// the next run through finds it as that run did.  A pusher already busy when
// the seek began runs on the world's own clock and is left to it.
const float RACE_PUSH_MAX = 256;
const float RACE_PUSH_EVENTS = 4096;
static entity race_push_ent[RACE_PUSH_MAX];
static float race_push_n, race_push_ms, race_push_events;

static float Race_PushPending(entity e) {
    return (e.nextthink > 0 && e.nextthink >= e.ltime && e.think);
}

static void Race_PushStart(float ms) {
    race_push_n = 0;
    race_push_ms = ms;
    race_push_events = 0;
    for (entity e = nextent(world); e && race_push_n < RACE_PUSH_MAX; e = nextent(e))
        if (e.movetype == MOVETYPE_PUSH && !Race_PushPending(e))
            race_push_ent[race_push_n++] = e;
}

// Run the replay's pushers to run time `ms`; `now` and `t` map run time to
// `time` as the replay does.
static void Race_PushTo(float ms, float now, float t) {
    float i;
    for (;;) {
        entity next = world;
        float due = 0;
        for (i = 0; i < race_push_n; i++) {
            entity e = race_push_ent[i];
            if (!wasfreed(e) && Race_PushPending(e) && (!next || e.nextthink - e.ltime < due)) {
                next = e;
                due = e.nextthink - e.ltime;
            }
        }
        float step = min(ms - race_push_ms, next ? due * 1000 : ms - race_push_ms);
        if (next && race_push_events >= RACE_PUSH_EVENTS)
            step = ms - race_push_ms;
        for (i = 0; i < race_push_n; i++)
            if (Race_PushPending(race_push_ent[i]))
                race_push_ent[i].nextthink -= step / 1000;
        race_push_ms += step;
        if (!next || race_push_ms >= ms || race_push_events >= RACE_PUSH_EVENTS)
            return;
        race_push_events++;
        entity os = self, oo = other, oa = activator;
        self = next;
        other = world;
        time = now - (t - race_push_ms) / 1000;
        self.nextthink = 0;
        self.think();
        self = os;
        other = oo;
        activator = oa;
        time = now;
    }
}

// A move still under way at the seek is put where it has got to.
void() SUB_CalcMoveDone;
static void Race_PushPlace() {
    for (float i = 0; i < race_push_n; i++) {
        entity e = race_push_ent[i];
        if (!wasfreed(e) && Race_PushPending(e) && e.think == SUB_CalcMoveDone && e.velocity)
            setorigin(e, e.finaldest - e.velocity * (e.nextthink - e.ltime));
    }
}

// A timer a replayed touch started ends at `time` put back plus its delay,
// which on a server younger than the seek can be zero or less: no think at
// all, to the engine.  It is due, so it is made due now.
.float race_seek_nt;
static void Race_ReplayTimers(float mark) {
    for (entity e = nextent(world); e; e = nextent(e)) {
        if (mark)
            e.race_seek_nt = e.nextthink;
        else if (e.movetype != MOVETYPE_PUSH && e.think && e.nextthink != e.race_seek_nt &&
                 e.nextthink < 0 && e.nextthink != -1)
            e.nextthink = 0.001;
    }
}

// Each contact the runs made before t, touched again in the order they were,
// at the time they were: `time` is put back that far for the touch, so a
// timer it starts (a goal's wait, a delayed target) ends when it would have,
// and the pushers between run as above.  Quietly (race_view_quiet, subs.qc):
// the sounds are past.
static void Race_ViewReplay(float t) {
    float i;
    for (i = 0; i < race_body_n * RGS_PATHS; i++)
        race_rec_open[i] = 0;
    race_rec_n = 0;
    race_body_rec = TRUE;
    for (float v = 0; ; v = min(v + RACE_VIEW_STEP_MS, t)) {
        RG_CatchUp(v);
        Race_BodyFrame(v);
        if (v >= t)
            break;
    }
    race_body_rec = FALSE;

    // In time order: insertion, as they were recorded nearly so.
    float order[RACE_REC_MAX];
    for (i = 0; i < race_rec_n; i++) {
        float k = i;
        for (; k > 0 && race_rec_ms[order[k - 1]] > race_rec_ms[i]; k--)
            order[k] = order[k - 1];
        order[k] = i;
    }

    float now = time;
    // A debounce that has run out stays out at a `time` put back past it --
    // below zero, on a server younger than the seek.
    for (i = 0; i < race_body_n; i++) {
        entity d = race_body_ent[i];
        if (d.attack_finished <= now)
            d.attack_finished = -1000000;
        if (d.nextthink <= now && d.movetype != MOVETYPE_PUSH)
            d.nextthink = -1000000;
    }
    race_view_quiet = TRUE;
    Race_ReplayTimers(TRUE);
    Race_PushStart(race_rec_n ? race_rec_ms[order[0]] : t);
    for (i = 0; i < race_rec_n; i++) {
        float r = order[i];
        entity e = race_body_ent[race_rec_ent[r]];
        Race_PushTo(race_rec_ms[r], now, t);
        if (wasfreed(e) || e.solid == SOLID_NOT)
            continue;
        time = now - (t - race_rec_ms[r]) / 1000;
        Race_BodyTouch(e, race_rec_at[r], race_rec_yaw[r], RG_PathGhost(race_rec_path[r]).rg_gclass);
        time = now;
    }
    Race_PushTo(t, now, t);
    Race_PushPlace();
    Race_ReplayTimers(FALSE);
    race_view_quiet = FALSE;
    time = now;
}

static float Race_ShowStart();
static void Race_ViewClock(float ms);

// The world as it was at t: restored, the runs reopened and read to t, their
// touches replayed.  FALSE when the runs would not open.
static float Race_ViewSeek(float t) {
    race_show = FALSE;
    if (!Race_ShowStart())
        return FALSE;
    t = bound(RACE_VIEW_START_MS, t, Race_ViewEndMs());
    race_view_ms = t;
    race_view_time = time;
    if (t > 0)
        Race_ViewReplay(t);
    Race_ViewClock(t);
    return TRUE;
}

// Where a pending seek lands.  One asked for before the world snapshot waits
// for it, while the page's clock, playing, runs on from the moment it asked:
// the time since then is added, so the game keeps to the page.
static float Race_ViewSeekTarget() {
    float t = race_view_seek_to;
    if (race_view_play)
        t += (time - race_view_seek_at) * 1000;
    return t;
}

// While paused StartFrame does not run: a seek made then is done here.
void Race_PausedTic() {
    if (race_view && race_view_seeking && ws_ready) {
        race_view_seeking = FALSE;
        Race_ViewSeek(Race_ViewSeekTarget());
    }
}

static void Race_ViewCommand(string what, float v) {
    switch (what) {
        case "pause":
            setpause(v);
            if (!v)
                race_view_play = TRUE;
            break;
        case "seek":
            race_view_seek_to = v;
            race_view_seek_at = time;
            race_view_seeking = TRUE;
            break;
        case "restart":
            race_view_seek_to = RACE_VIEW_START_MS;
            race_view_seek_at = time;
            race_view_seeking = TRUE;
            race_view_play = TRUE;
            setpause(FALSE);
            break;
        case "speed":
            cvar_set("sv_gamespeed", ftos(bound(0.25, v, 4)));
            break;
        case "follow":
            self.race_view_run = v;
            break;
    }
}

// The stats and positions for view clock ms, which the ghosts are drawn at
// (csqc/race.qc RCG_Time: the run clock while RUNNING).  The view stays
// RUNNING to its end, so the clients' ghosts keep to this clock.
static void Race_ViewClock(float ms) {
    float jumped;
    RG_Frame(max(0, ms) + RG_LEAD_MS);
    for (float p = 0; p < RGS_PATHS; p++)
        race_show_has_at[p] = (p < rgs_npaths) && RG_ShowAt(p, -1, max(0, ms), race_show_at[p], jumped);
    race_stat_show = 1;
    race_stat_delta = RACE_DELTA_NONE;
    race_stat_state = (ms < 0) ? RACE_ARMED : RACE_RUNNING;
    race_stat_ms = max(0, ms);
}

static void Race_ViewFrame() {
    if (race_view_seeking) {
        race_view_seeking = FALSE;
        if (!Race_ViewSeek(Race_ViewSeekTarget())) {
            race_show_retry_at = time + RACE_SHOW_RETRY_S;
            return;
        }
        return;
    }
    if (!race_show) {
        if (time < race_show_retry_at || !Race_ShowStart()) {
            race_show_retry_at = max(race_show_retry_at, time + RACE_SHOW_RETRY_S);
            return;
        }
        race_view_ms = RACE_VIEW_START_MS;
        race_view_time = time;
    }
    // `time`, not frametime, which sv_maxtic caps when frames run long.
    // At the end it stops, as the page's clock does: a seek from there stays
    // stopped until the page plays.
    if (race_view_play)
        race_view_ms = min(race_view_ms + (time - race_view_time) * 1000, Race_ViewEndMs());
    if (race_view_ms >= Race_ViewEndMs())
        race_view_play = FALSE;
    race_view_time = time;
    Race_ViewClock(race_view_ms);
    if (race_view_ms >= 0)
        Race_BodyFrame(race_view_ms);
}

// The showcase runs the ghost on its own clock from the pre-roll, holds the
// end pose for RACE_END_S, then starts again (picking up a new record).
static void Race_ShowFrame() {
    if (race_view) {
        Race_ViewFrame();
        return;
    }
    if (!race_show) {
        if (time < race_show_retry_at)
            return;
        if (!Race_ShowStart()) {
            race_show_retry_at = time + RACE_SHOW_RETRY_S;
            return;
        }
    }
    float ms = (time - race_show_t0) * 1000;
    float gold_in = (ms * 1000 >= rg_time_us);
    if (!race_show_end_at && ms * 1000 >= RG_SlowestUs())
        race_show_end_at = time + RACE_END_S;
    if (race_show_end_at && time >= race_show_end_at) {
        race_show = race_show_end_at = 0;
        race_show_retry_at = 0;
        return;     // the next pass starts next frame
    }
    RG_Frame(max(0, ms) + RG_LEAD_MS);
    float jumped;
    race_show_has_at[0] = RG_ShowAt(0, -1, max(0, ms), race_show_at[0], jumped);
    if (ms >= 0)
        Race_BodyFrame(ms);
    race_stat_show = 1;
    race_stat_delta = RACE_DELTA_NONE;
    if (gold_in) {
        race_stat_state = RACE_DONE;
        race_stat_ms = rg_time_us / 1000;
    } else if (ms < 0) {
        race_stat_state = RACE_ARMED;
        race_stat_ms = 0;
    } else {
        race_stat_state = RACE_RUNNING;
        race_stat_ms = ms;
    }
}

// A map change (a vote, break, an admin's forcebreak) waits for the run in
// progress, and its finish, to end (13: votes between runs, never during one).
float race_level_wait;
static float Race_RunInProgress() {
    return race_racer && (race_racer.race_phase == RACE_RUNNING || race_pending != RACE_P_NONE);
}

float Race_HoldsLevelChange() {
    if (!race_mode || !Race_RunInProgress())
        return FALSE;
    if (!race_level_wait)
        bprint(PRINT_HIGH, "The map changes when this run ends.\n");
    race_level_wait = TRUE;
    return TRUE;
}

void Race_Frame() {
    if (!race_mode)
        return;
    Race_AckFrame();
    if (race_level_wait && !Race_RunInProgress()) {
        race_level_wait = FALSE;
        execute_changelevel();
        return;
    }
    // After DoorNet has given the doors their companions: the snapshot then
    // holds each door's dn_net, dn_serial and customizer, and every restore
    // puts them back, instead of wiping them and losing door prediction.
    if (!ws_ready && time >= RACE_SNAP_SETTLE_S && dn_ready)
        WS_Snapshot();

    entity p = race_racer;
    if (p && (!(p.flags & FL_CLIENT) || p.has_disconnected)) {
        race_racer = p = world;
        RG_Stop();
    }

    if (p) {
        if (p.race_phase == RACE_RUNNING && RT_IsOpen())
            Race_ProjFrame(p);
        float dead = (p.deadflag || p.health <= 0);
        if (p.race_phase == RACE_RUNNING) {
            if (dead) {
                Race_Abort(p, RACE_END_DEATH);
            } else if (p.race_ms >= rc_limit[race_course]) {
                Race_Abort(p, RACE_END_LIMIT);
                Race_ScheduleNext(RACE_END_S);
            }
        } else if (p.race_phase == RACE_ARMED && p.cmd_clock >= p.race_armed_at + RACE_ARMED_S) {
            Race_Abort(p, RACE_END_ARMED_TIMEOUT);
            race_idle_runs += 1;
            if (race_idle_runs < RACE_IDLE_RUNS) {
                Race_ScheduleNext(RACE_END_S);
            } else {
                // An idle racer does not hold the course: out to waiting,
                // the attempt already ended above.
                p.race_phase = RACE_NONE;
                Race_LeaveSlot(p);
                sprint(p, PRINT_HIGH, "You were idle, so the course is free. Type race to race again.\n");
                bprint(PRINT_HIGH, sprintf("%s was idle; the course is free.\n", p.netname));
                race_log("race: idle %s\n", p.netname);
            }
        }
        // A dead racer is not respawned the stock way (Race_HoldsRespawn): the
        // next run puts them at the start, at once for a suicide, after the
        // usual wait otherwise.  Once per death; again a second later if the
        // reset could not happen.
        if (dead && p.playerclass && time >= p.race_dead_at + 1) {
            p.race_dead_at = time;
            float suicide = p.race_suicide;
            p.race_suicide = FALSE;
            if (suicide)
                Race_ScheduleNext(0);
            else if (!race_end_until)
                Race_ScheduleNext(RACE_END_S);
        }
    }

    float pend = race_pending;
    race_pending = RACE_P_NONE;
    if (pend == RACE_P_RESET) {
        Race_DoReset();
    } else if (pend == RACE_P_FINISH) {
        Race_DoFinish();
        if (race_reset_after) {
            race_reset_after = FALSE;
            Race_DoReset();
        }
    }

    p = race_racer;
    if (p && race_end_until && time >= race_end_until) {
        // The next run, for as long as the racer stays.
        race_end_until = 0;
        p.race_phase = RACE_NONE;
        Race_PendReset();
        Race_SendState();
    }

    // The ghost runs on the racer's own run clock, a lead ahead.
    // After the run it keeps the game clock, so gold carries on to its end.
    p = race_racer;
    static float ghost_last_phase, ghost_done_at;
    if (p && p.race_phase == RACE_DONE && ghost_last_phase != RACE_DONE)
        ghost_done_at = time;
    ghost_last_phase = p ? p.race_phase : RACE_NONE;
    if (RG_Any() && p) {
        if (p.race_phase == RACE_RUNNING)
            RG_Frame(p.race_ms + RG_LEAD_MS);
        else if (p.race_phase == RACE_DONE)
            RG_Frame(p.race_ms + RG_LEAD_MS + (time - ghost_done_at) * 1000);
        else
            RG_Frame(RG_LEAD_MS);
    }

    race_stat_state = p ? p.race_phase : RACE_NONE;
    race_stat_ms = p ? p.race_ms : 0;
    Race_UpdateDelta(p);

    if (!p && ws_ready)
        Race_ShowFrame();
    else
        Race_ShowStop();
}

// ---------------------------------------------------------------- client commands
// top10 [class]: a board's first ten, from the mirrored index.  The class is
// the player's own unless given; 0 is every class together, by time.  Clients
// running the CSQC get RACEMSG_TOP10 for the menu, the rest text.
static void Race_Top10(entity to, string a1) {
    float c = race_course;
    float cls = a1 != "" ? stof(a1) : (to.playerclass ? to.playerclass : to.nextpc);
    if (cls < 0 || cls > 9 || cls == PC_RANDOM)
        cls = 0;
    string rn[10];
    int rt[10];
    float rr[10], rcl[10];
    float n = 0;
    filestream fh = fopen(strcat("race/in/", race_map, "/index.txt"), FILE_READ);
    if (fh >= 0) {
        string l;
        while ((l = fgets(fh))) {
            if (tokenize(l) < 10 || argv(0) != "row" || argv(1) != rc_slug[c] || stof(argv(2)) != rc_rev[c])
                continue;
            float rcls = stof(argv(3));
            if (cls && rcls != cls)
                continue;
            int t = stoi(argv(7));
            // Insert by time; the index lists each board by rank already.
            float k = n;
            while (k > 0 && rt[k - 1] > t)
                k--;
            if (k >= 10)
                continue;
            if (n == 10)
                strunzone(rn[9]);
            for (float m = min(n, 9); m > k; m--) {
                rn[m] = rn[m - 1]; rt[m] = rt[m - 1]; rr[m] = rr[m - 1]; rcl[m] = rcl[m - 1];
            }
            rn[k] = strzone(uri_unescape(argv(6)));
            rt[k] = t;
            rr[k] = cls ? stof(argv(4)) : 0;
            rcl[k] = rcls;
            n = min(n + 1, 10);
        }
        fclose(fh);
    }
    for (float m = 0; m < n; m++)
        if (!rr[m])
            rr[m] = m + 1;

    if (Race_CsqcClient(to)) {
        // The board panel as well; the menu opens on TOP10 when it asked.
        if (cls)
            Race_WriteBoard(to, RACE_BOARD_ASKED, c, cls, race_racer, TRUE);
        Race_MsgBegin(RACEMSG_TOP10);
        WriteString(MSG_MULTICAST, rc_name[c]);
        WriteByte(MSG_MULTICAST, cls);
        WriteByte(MSG_MULTICAST, n);
        for (float m = 0; m < n; m++) {
            WriteByte(MSG_MULTICAST, rr[m]);
            WriteString(MSG_MULTICAST, rn[m]);
            WriteInt(MSG_MULTICAST, rt[m]);
            WriteByte(MSG_MULTICAST, rcl[m]);
        }
        Race_MsgEnd(to);
    } else {
        if (fh < 0) {
            sprint(to, PRINT_HIGH, "Leaderboard unavailable.\n");
        } else {
            sprint(to, PRINT_HIGH, sprintf("%s (%s r%d), %s:\n", rc_name[c], rc_slug[c], rc_rev[c],
                                           cls ? ClassToString(cls) : "all classes"));
            for (float m = 0; m < n; m++)
                sprint(to, PRINT_HIGH, sprintf("%2d. %-16s %s  %s\n", rr[m], rn[m],
                                               Race_FormatUs(rt[m]), ClassToString(rcl[m])));
            if (!n)
                sprint(to, PRINT_HIGH, "No times yet.\n");
        }
    }
    for (float m = 0; m < n; m++)
        strunzone(rn[m]);
}

// top10 and raceboard read mirror files, and a client may send them at any
// rate: one a quarter second per player.  The client's own asks are a menu
// open or a key press apart.
const float RACE_READ_GAP = 0.25;
static float Race_ReadThrottled() {
    if (time < self.race_read_next)
        return TRUE;
    self.race_read_next = time + RACE_READ_GAP;
    return FALSE;
}

float Race_ClientCommand(string cmd, string a1) {
    if (!race_mode)
        return FALSE;
    switch (cmd) {
        case "race":
            if (self != race_racer) {
                if (race_racer) {
                    Race_Occupied(self);
                    return TRUE;
                }
                // From spectator, as Select Team does: a player first.
                if (self.classname == "observer") {
                    clientcommand(self, "join");
                    if (self.classname != "player")
                        return TRUE;    // refused; the engine said why
                }
                TeamFortress_TeamSet(1);
                return TRUE;
            }
            Race_PendReset();
            Race_CardOff();
            return TRUE;
        case "racefollow":
            self.race_follow = (stof(a1) != 0);
            return TRUE;
        case "raceview":
            if (race_view)
                Race_ViewCommand(a1, stof(argv(2)));
            return TRUE;
        case "unrace":
            if (self == race_racer)
                Race_LeaveSlot(self);
            return TRUE;
        case "top10":
            if (!Race_ReadThrottled())
                Race_Top10(self, a1);
            return TRUE;
        case "raceinfo":
            // The menus ask once CSQC is up: a message at connect can arrive
            // before the client takes them.
            if (Race_CsqcClient(self)) {
                Race_WriteCourses(self);
                if (race_course >= 0)
                    Race_WriteGeom(self, race_course);
                Race_StateMsg();
                Race_WriteMsg(self);
                // The run so far, for a viewer that came in during it.
                if (race_racer && race_nsplit &&
                    (race_racer.race_phase == RACE_RUNNING || race_racer.race_phase == RACE_DONE)) {
                    Race_MsgBegin(RACEMSG_SPLITS);
                    WriteByte(MSG_MULTICAST, rc_ncp[race_course]);
                    WriteByte(MSG_MULTICAST, race_nsplit);
                    for (float i = 0; i < race_nsplit; i++)
                        WriteInt(MSG_MULTICAST, race_split_us[i]);
                    Race_MsgEnd(self);
                }
            }
            return TRUE;
        case "course":
            if (a1 == "") {
                for (float c = 0; c < race_ncourses; c++)
                    sprint(self, PRINT_HIGH, sprintf("%s %s (r%d, %d checkpoints)%s\n", c == race_course ? "*" : " ",
                                                     rc_slug[c], rc_rev[c], rc_ncp[c], rc_ranked[c] ? "" : " unranked"));
                return TRUE;
            }
            if (self != race_racer) {
                sprint(self, PRINT_HIGH, "Only the racer can choose the course.\n");
                return TRUE;
            }
            for (float c = 0; c < race_ncourses; c++) {
                if (rc_slug[c] == a1 && !rc_bad[c]) {
                    // A run open on the old course ends on it, at the reset.
                    if (self.race_phase == RACE_NONE && race_pending == RACE_P_NONE)
                        race_course = c;
                    else
                        race_course_next = c + 1;
                    sprint(self, PRINT_HIGH, sprintf("Course: %s\n", rc_name[c]));
                    // Runs follow each other (6.5), so there is no "between runs" to
                    // wait for: straight onto the new course, as a restart -- unless
                    // there is no class yet.
                    if (self.playerclass)
                        Race_PendReset();
                    Race_SendState();
                    return TRUE;
                }
            }
            sprint(self, PRINT_HIGH, "No such course.\n");
            return TRUE;
        case "ghosts":
            RG_SetSee(self, a1 != "" ? stof(a1) : -1);
            return TRUE;
        case "raceboard":
            // The board panel (13): this course, the class given or the one
            // being raced.
            if (Race_CsqcClient(self) && !Race_ReadThrottled())
                Race_WriteBoard(self, RACE_BOARD_ASKED, race_course, Race_BoardClass(self, a1), race_racer, TRUE);
            return TRUE;
        case "racegeom":
            // The checkpoints of a course, for drawing (13).
            if (Race_CsqcClient(self)) {
                float gc = a1 != "" ? stof(a1) : race_course;
                if (gc >= 0 && gc < race_ncourses)
                    Race_WriteGeom(self, gc);
            }
            return TRUE;
    }
    return FALSE;
}

// race on but refused: say why in game, not only on the server console.
static void Race_TellRefused() {
    if (race_refused != "")
        sprint(self, PRINT_HIGH, sprintf("Race mode did not start: %s\n", race_refused));
}

// Spectators see the gold ghost, a racer's or the showcase's (8.4).
void Race_SpectatorConnect() {
    Race_TellRefused();
    if (race_mode)
        self.race_see = RG_DefaultSee(self);
}

void Race_ClientConnect() {
    Race_TellRefused();
    if (!race_mode)
        return;
    self.race_see = race_view ? RACE_SEE_ALL : RACE_SEE_RACER;   // gold and personal (8.4)
    self.race_phase = RACE_NONE;
    stuffcmd(self, "alias race \"cmd race\"\n");
    stuffcmd(self, "alias unrace \"cmd unrace\"\n");
    stuffcmd(self, "alias top10 \"cmd top10\"\n");
    stuffcmd(self, "alias course \"cmd course\"\n");
    stuffcmd(self, "alias ghosts \"cmd ghosts\"\n");
    Race_SendState();
}

void Race_Shutdown() {
    if (race_mode)
        RT_Shutdown();
}
