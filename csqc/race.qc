// Race mode, client side: the timer panel, MSG_RACE, the ghosts and what
// is drawn of them, and the course's checkpoints.
//
// The per-command phase and run clock are predicted by the replays
// (pmove.qc and WP_UpdatePredict, through share/race.qc); this file only
// shows them.  Each ghost arrives as samples stamped with its own run clock
// up to half a second ahead (ssqc/raceghost.qc) and is drawn at the
// viewer's run clock: the racer's predicted one, so where the ghost was at
// the racer's own time whatever the ping; a spectator's from the stats.
// The race view (raceview.qc) draws the same entities from whole traces,
// on its own clock.

void Hud_CenterPrint(string msg);
int() readint = #0:readint;

float race_cl_phase;          // from RACEMSG_STATE: the racer's phase
string race_cl_racer, race_cl_course;
float race_cl_ncp;
var float race_cl_split_cp = -1;
int race_cl_split_us, race_cl_final_us;
float race_cl_final_result, race_cl_final_at;
float race_cl_reset_at;
float race_cl_role;           // 1 the viewer is the racer, else 0
float race_cl_course_idx;
float race_cl_next_at;        // world time of the next run (6.5), 0 none
// This run's splits, from RACEMSG_SPLIT: the racer's own, seen by everyone.
float race_cl_nsplit;

// The courses (RACEMSG_COURSES), asked for with raceinfo once CSQC is up.
float race_cl_ncourses, race_cl_have_courses, race_cl_info_next;
string rcc_slug[RACE_MAX_COURSES], rcc_name[RACE_MAX_COURSES];
float rcc_ncp[RACE_MAX_COURSES], rcc_flags[RACE_MAX_COURSES];

// The last top 10 (RACEMSG_TOP10); the menu opens on a reply it asked for.
string rct_course;
float rct_class, rct_n;
float rct_rank[10], rct_cls[10];
string rct_name[10];
int rct_us[10];
float race_cl_top10_asked;

// The board (RACEMSG_BOARD): the board being raced, pushed at each reset,
// or the one last asked for.  Splits for the podium and the viewer's row.
const float RCB_MAX = 10;
float rcb_why, rcb_course, rcb_class, rcb_n, rcb_at;
// Two PB rows: 0 the viewer's own, 1 the racer's (the same one for the racer).

// The reference the run is compared with (8.7): copied from the board pushed
// at the reset, so a board asked for later does not change it mid-run.
float rcr_have;
float rcr_n;
int rcr_pb_us;
float rcr_pb_ns;

// The end-of-run card (RACEMSG_CARD, RACEMSG_VERDICT).
float rcd_on, rcd_at, rcd_class, rcd_flags, rcd_rank, rcd_ns, rcd_serial;
string rcd_racer, rcd_why, rcd_reason;
int rcd_us, rcd_prev_pb, rcd_record;
float rcd_verdict, rcd_status, rcd_vpb, rcd_vrank, rcd_vrecord;
int rcd_vprev_pb, rcd_vprev_record;

// Checkpoint geometry (RACEMSG_GEOM) of one course.
var float rgm_course = -1;
float rgm_ncp, race_cl_geom_next;
vector rgm_start;

// The arrays of the above live on the heap (Race_ClientInit), not in globals:
// csprogs must stay under 65536 globals or fteqcc switches to 32-bit
// statements, which the web engine refuses.  The macros keep the names.
typedef struct {
    int race_cl_splits[RACE_MAX_CP];
    float rcb_rank[RCB_MAX], rcb_flags[RCB_MAX], rcb_ns[RCB_MAX];
    string rcb_name[RCB_MAX];
    int rcb_us[RCB_MAX];
    int rcb_split[RCB_MAX * RACE_MAX_CP];
    int rcb_pb_us[2];
    float rcb_pb_rank[2], rcb_pb_ns[2];
    int rcb_pb_split[2 * RACE_MAX_CP];
    float rcr_rank[RCB_MAX], rcr_ns[RCB_MAX];
    string rcr_name[RCB_MAX];
    int rcr_us[RCB_MAX];
    int rcr_split[RCB_MAX * RACE_MAX_CP];
    int rcr_pb_split[RACE_MAX_CP];
    int rcd_split[RACE_MAX_CP];
    float rgm_kind[RACE_MAX_CP], rgm_hw[RACE_MAX_CP], rgm_hh[RACE_MAX_CP];
    string rgm_label[RACE_MAX_CP];
    vector rgm_a[RACE_MAX_CP], rgm_b[RACE_MAX_CP];
    int rv_split[4 * RACE_MAX_CP];
} Race_ClHeap;
Race_ClHeap *race_heap;
#define race_cl_splits race_heap->race_cl_splits
#define rcb_rank race_heap->rcb_rank
#define rcb_flags race_heap->rcb_flags
#define rcb_ns race_heap->rcb_ns
#define rcb_name race_heap->rcb_name
#define rcb_us race_heap->rcb_us
#define rcb_split race_heap->rcb_split
#define rcb_pb_us race_heap->rcb_pb_us
#define rcb_pb_rank race_heap->rcb_pb_rank
#define rcb_pb_ns race_heap->rcb_pb_ns
#define rcb_pb_split race_heap->rcb_pb_split
#define rcr_rank race_heap->rcr_rank
#define rcr_ns race_heap->rcr_ns
#define rcr_name race_heap->rcr_name
#define rcr_us race_heap->rcr_us
#define rcr_split race_heap->rcr_split
#define rcr_pb_split race_heap->rcr_pb_split
#define rcd_split race_heap->rcd_split
#define rgm_kind race_heap->rgm_kind
#define rgm_hw race_heap->rgm_hw
#define rgm_hh race_heap->rgm_hh
#define rgm_label race_heap->rgm_label
#define rgm_a race_heap->rgm_a
#define rgm_b race_heap->rgm_b
#define rv_split race_heap->rv_split

// From CSQC_Init, before anything reads them; memalloc zeroes.
void Race_ClientInit() {
    if (!race_heap)
        race_heap = memalloc(sizeof(Race_ClHeap));
}

// The +/- against gold (STAT_RACE_DELTA_MS, race-design.md 6.6), smoothed
// lightly so it does not flicker sample to sample.
float race_cl_delta_shown, race_cl_delta_ms, race_cl_delta_at;

// Which ghosts: a mask over {gold, silver, bronze, personal}, sent as
// `cmd ghosts` when it changes; -1 leaves the server's default (racer gold
// and own PB, spectator the podium).
DEFCVAR_FLOAT(fo_race_ghosts, -1);
// The reference for the splits and the card: pb (the racer's PB, else
// gold), or 1, 2, 3 for that place on the board.
DEFCVAR_STRING(fo_race_ref, "pb");
// A spectator's view of the idle showcase's ghost: 0 off, 1 chase, 2 its eyes.
DEFCVAR_FLOAT(fo_race_follow, 1);
// 1: the screen-door ghost (a GLSL program); 0: plain translucency.
DEFCVAR_FLOAT(fo_race_ghost_style, 1);
// 0 hides the checkpoints.
DEFCVAR_FLOAT(fo_race_checkpoints, 1);
// 0 hides the ghosts' name tags.
DEFCVAR_FLOAT(fo_race_tags, 1);

float race_show_eyes;           // the ghost is not drawn from its own eyes
entity race_eyes_ent;           // ... which one
static string race_cl_show_name; // the newest ghost's runner
float race_view_on;             // raceview.qc is playing traces
float race_view_ms;             // ... at this clock

void TF_Menu_RaceTop10(float force);
void Race_DeltaFrame();
static void Race_GhostsFrame();

float TF_GameMode() {
    return serverkeyfloat(TFL_GAMEMODE_INFOKEY, 0);
}

float Race_Active() {
    return (TF_GameMode() & GAMEMODE_RACE) ? TRUE : FALSE;
}

// The server is playing the course's best run with nobody racing.
float Race_Showcase() {
    return Race_Active() && getstatf(STAT_RACE_SHOW) && pstate_server.race_phase == RACE_NONE;
}

// Per frame: the course list until it arrives, the course's geometry, the
// ghost mask.
void Race_ClientFrame() {
    Race_DeltaFrame();
    if (!Race_Active())
        return;
    Race_GhostsFrame();
    if (!race_cl_have_courses) {
        if (time >= race_cl_info_next) {
            race_cl_info_next = time + 2;
            localcmd("cmd raceinfo\n");
        }
        return;
    }
    if (rgm_course != race_cl_course_idx && time >= race_cl_geom_next) {
        race_cl_geom_next = time + 2;
        localcmd(sprintf("cmd racegeom %d\n", race_cl_course_idx));
    }
}

// The mask follows fo_race_ghosts; sent once racing is known to be on, and
// again on join or observe, which give the server a fresh entity with the
// default mask.
float Race_IsSpectator();
static void Race_GhostsFrame() {
    static float sent = -2, sent_spec = -1;
    float want = CVARF(fo_race_ghosts);
    float spec = Race_IsSpectator();
    if (want == sent && spec == sent_spec)
        return;
    sent = want;
    sent_spec = spec;
    localcmd(sprintf("cmd ghosts %d\n", want));
}

void Race_AskTop10(float cls) {
    race_cl_top10_asked = time;
    localcmd(sprintf("cmd top10 %d\n", cls));
}

// Per frame: follow the stat.  A jump (a checkpoint's exact value, a new
// run) is taken at once; small steps are eased over about 0.1 s.
void Race_DeltaFrame() {
    float d = getstatf(STAT_RACE_DELTA_MS);
    if (!Race_Active() || d <= RACE_DELTA_NONE + 1) {
        race_cl_delta_shown = FALSE;
        return;
    }
    if (!race_cl_delta_shown) {
        race_cl_delta_shown = TRUE;
        race_cl_delta_at = time;
        race_cl_delta_ms = d;
        return;
    }
    if (fabs(d - race_cl_delta_ms) > 250)
        race_cl_delta_ms = d;
    else
        race_cl_delta_ms += (d - race_cl_delta_ms) * min(frametime * 10, 1);
}

// +1.23 / -0.06
string Race_FormatDelta(float ms) {
    float cs = floor(fabs(ms) / 10 + 0.5);
    return sprintf("%s%d.%02d", ms < 0 ? "-" : "+", floor(cs / 100), cs % 100);
}

static string Race_Keep(string old, string s) {
    if (old)
        strunzone(old);
    return strzone(s);
}

// ---------------------------------------------------------------- colours
// 8.6: one colour per slot, the same for a ghost, its projectiles, its flag,
// its name tag and its rows in the panels.
const vector RACE_COL_GOLD = '1.00 0.82 0.20';
const vector RACE_COL_SILVER = '0.80 0.84 0.90';
const vector RACE_COL_BRONZE = '0.85 0.50 0.20';
const vector RACE_COL_PB = '0.30 0.90 1.00';

vector Race_SlotColour(float slot) {
    switch (slot) {
        case RACE_SLOT_GOLD: return RACE_COL_GOLD;
        case RACE_SLOT_SILVER: return RACE_COL_SILVER;
        case RACE_SLOT_BRONZE: return RACE_COL_BRONZE;
    }
    return RACE_COL_PB;
}

// A board rank's colour: the podium's, white below it.
vector Race_RankColour(float rank) {
    if (rank >= 1 && rank <= 3)
        return Race_SlotColour(rank - 1);
    return '1 1 1';
}

string Race_SlotMark(float slot) {
    switch (slot) {
        case RACE_SLOT_GOLD: return "1";
        case RACE_SLOT_SILVER: return "2";
        case RACE_SLOT_BRONZE: return "3";
    }
    // In the web race view slot 3 is any run off the podium, nobody's PB.
    if (serverkey("constate") == "disconnected")
        return "";
    return "PB";
}

// ---------------------------------------------------------------- messages
static void Race_ReadBoard() {
    rcb_why = readbyte();
    rcb_course = readbyte();
    rcb_class = readbyte();
    float n = readbyte();
    rcb_n = min(n, RCB_MAX);
    for (float i = 0; i < n; i++) {
        float rank = readbyte();
        string name = readstring();
        int us = readint();
        readbyte();     // class: the board's
        float fl = readbyte();
        float ns = readbyte();
        float k = min(i, RCB_MAX - 1);
        if (i < RCB_MAX) {
            rcb_rank[k] = rank;
            rcb_name[k] = Race_Keep(rcb_name[k], name);
            rcb_us[k] = us;
            rcb_flags[k] = fl;
            rcb_ns[k] = min(ns, RACE_MAX_CP);
        }
        for (float s = 0; s < ns; s++) {
            int v = readint();
            if (i < RCB_MAX && s < RACE_MAX_CP)
                rcb_split[k * RACE_MAX_CP + s] = v;
        }
    }
    for (float p = 0; p < 2; p++) {
        rcb_pb_us[p] = readint();
        rcb_pb_rank[p] = readbyte();
        float pn = readbyte();
        rcb_pb_ns[p] = min(pn, RACE_MAX_CP);
        for (float s = 0; s < pn; s++) {
            int pv = readint();
            if (s < RACE_MAX_CP)
                rcb_pb_split[p * RACE_MAX_CP + s] = pv;
        }
    }
    rcb_at = time;
}

// The reference board: the one pushed at the reset.
static void Race_KeepReference() {
    rcr_have = TRUE;
    rcr_n = rcb_n;
    for (float i = 0; i < rcb_n; i++) {
        rcr_rank[i] = rcb_rank[i];
        rcr_name[i] = Race_Keep(rcr_name[i], rcb_name[i]);
        rcr_us[i] = rcb_us[i];
        rcr_ns[i] = rcb_ns[i];
        for (float s = 0; s < rcb_ns[i]; s++)
            rcr_split[i * RACE_MAX_CP + s] = rcb_split[i * RACE_MAX_CP + s];
    }
    // The racer's PB: row 1 for everyone, the racer included.
    float p = 1;
    rcr_pb_us = rcb_pb_us[p];
    rcr_pb_ns = rcb_pb_ns[p];
    for (float s = 0; s < rcr_pb_ns; s++)
        rcr_pb_split[s] = rcb_pb_split[p * RACE_MAX_CP + s];
}

void Race_BoardShow(float seconds);

static void Race_ReadGeom() {
    rgm_course = readbyte();
    rgm_start = [readcoord(), readcoord(), readcoord()];
    float n = readbyte();
    rgm_ncp = min(n, RACE_MAX_CP);
    for (float i = 0; i < n; i++) {
        float kind = readbyte();
        string label = readstring();
        vector a = [readcoord(), readcoord(), readcoord()];
        vector b = [readcoord(), readcoord(), readcoord()];
        float hw = 0, hh = 0;
        if (kind == RCP_GATE) {
            hw = readcoord();
            hh = readcoord();
            b = b * (1 / 1024);
        }
        if (i < RACE_MAX_CP) {
            rgm_kind[i] = kind;
            rgm_label[i] = Race_Keep(rgm_label[i], label);
            rgm_a[i] = a;
            rgm_b[i] = b;
            rgm_hw[i] = hw;
            rgm_hh[i] = hh;
        }
    }
}

void Race_Parse() {
    float kind = readbyte();
    switch (kind) {
        case RACEMSG_STATE:
            float was = race_cl_phase;
            race_cl_phase = readbyte();
            race_cl_racer = Race_Keep(race_cl_racer, readstring());
            race_cl_course = Race_Keep(race_cl_course, readstring());
            race_cl_ncp = readbyte();
            race_cl_role = readbyte();
            race_cl_course_idx = readbyte();
            race_cl_next_at = readfloat();
            // The card stays until the next run is released.
            if (race_cl_phase == RACE_RUNNING && was != RACE_RUNNING)
                rcd_on = FALSE;
            break;
        case RACEMSG_SPLIT:
            race_cl_split_cp = readbyte();
            race_cl_ncp = readbyte();
            race_cl_split_us = readint();
            if (race_cl_split_cp < RACE_MAX_CP) {
                race_cl_splits[race_cl_split_cp] = race_cl_split_us;
                race_cl_nsplit = max(race_cl_nsplit, race_cl_split_cp + 1);
            }

            if (race_cl_split_cp + 1 < race_cl_ncp)
                Hud_CenterPrint(sprintf("Checkpoint %d/%d  %s", race_cl_split_cp + 1, race_cl_ncp,
                                        Race_FormatUs(race_cl_split_us)));
            break;
        case RACEMSG_SPLITS:
            race_cl_ncp = readbyte();
            float nsp = readbyte();
            for (float sp = 0; sp < nsp; sp++) {
                int spv = readint();
                if (sp < RACE_MAX_CP)
                    race_cl_splits[sp] = spv;
            }
            race_cl_nsplit = min(nsp, RACE_MAX_CP);
            if (race_cl_nsplit) {
                race_cl_split_cp = race_cl_nsplit - 1;
                race_cl_split_us = race_cl_splits[race_cl_split_cp];
            }
            break;
        case RACEMSG_END:
            race_cl_final_result = readbyte();
            readbyte();   // reason
            race_cl_final_us = readint();
            race_cl_final_at = time;
            Hud_CenterPrint(readstring());
            break;
        case RACEMSG_RESET:
            race_cl_reset_at = readfloat();
            race_cl_split_cp = -1;
            race_cl_nsplit = 0;
            race_cl_final_result = 0;
            race_cl_final_us = 0;
            break;
        case RACEMSG_COURSES:
            race_cl_ncourses = min(readbyte(), RACE_MAX_COURSES);
            for (float c = 0; c < race_cl_ncourses; c++) {
                rcc_slug[c] = Race_Keep(rcc_slug[c], readstring());
                rcc_name[c] = Race_Keep(rcc_name[c], readstring());
                rcc_ncp[c] = readbyte();
                rcc_flags[c] = readbyte();
            }
            race_cl_have_courses = TRUE;
            break;
        case RACEMSG_TOP10:
            rct_course = Race_Keep(rct_course, readstring());
            rct_class = readbyte();
            rct_n = readbyte();
            print(sprintf("Top 10: %s, %s\n", rct_course, rct_class ? ClassToString(rct_class) : "all classes"));
            for (float i = 0; i < rct_n; i++) {
                float rank = readbyte();
                string name = readstring();
                int us = readint();
                float cls = readbyte();
                if (i < 10) {
                    rct_rank[i] = rank;
                    rct_name[i] = Race_Keep(rct_name[i], name);
                    rct_us[i] = us;
                    rct_cls[i] = cls;
                }
                print(sprintf("%2d. %-16s %s  %s\n", rank, name, Race_FormatUs(us), ClassToString(cls)));
            }
            rct_n = min(rct_n, 10);
            if (!rct_n)
                print("No times yet.\n");
            if (race_cl_top10_asked && time < race_cl_top10_asked + 3) {
                race_cl_top10_asked = 0;
                TF_Menu_RaceTop10(TRUE);
            }
            break;
        case RACEMSG_BOARD:
            Race_ReadBoard();
            if (rcb_why == RACE_BOARD_RESET)
                Race_KeepReference();
            else if (!(race_cl_top10_asked && time < race_cl_top10_asked + 3))
                Race_BoardShow(8);   // top10 typed at the console, or raceboard
            break;
        case RACEMSG_CARD:
            rcd_racer = Race_Keep(rcd_racer, readstring());
            rcd_class = readbyte();
            rcd_us = readint();
            rcd_flags = readbyte();
            rcd_why = Race_Keep(rcd_why, readstring());
            rcd_rank = readbyte();
            rcd_prev_pb = readint();
            rcd_record = readint();
            float ns = readbyte();
            rcd_ns = min(ns, RACE_MAX_CP);
            for (float s = 0; s < ns; s++) {
                int sv = readint();
                if (s < RACE_MAX_CP)
                    rcd_split[s] = sv;
            }
            rcd_serial = readbyte();
            rcd_verdict = FALSE;
            rcd_on = TRUE;
            rcd_at = time;
            break;
        case RACEMSG_VERDICT:
            rcd_status = readbyte();
            rcd_reason = Race_Keep(rcd_reason, readstring());
            rcd_vpb = readbyte();
            rcd_vprev_pb = readint();
            rcd_vrank = readbyte();
            rcd_vrecord = readbyte();
            rcd_vprev_record = readint();
            // Another card's verdict (an earlier run's, late) is not this one's.
            if (readbyte() == rcd_serial)
                rcd_verdict = TRUE;
            break;
        case RACEMSG_GEOM:
            Race_ReadGeom();
            break;
        case RACEMSG_CARD_OFF:
            rcd_on = FALSE;
            break;
    }
}

// ---------------------------------------------------------------- reference
// fo_race_ref: "pb" is the racer's PB when there is one, else gold; 1-3 a
// place on the board, else gold.  Returns a reference row: 0..9 a board
// row, RCR_PB the racer's PB, -1 none.
const float RCR_PB = 100;
float Race_RefRow() {
    if (!rcr_have)
        return -1;
    string want = CVARS(fo_race_ref);
    float rank = stof(want);
    if (want == "pb" && rcr_pb_us)
        return RCR_PB;
    if (rank < 1 || rank > 3)
        rank = 1;
    float gold = -1;
    for (float i = 0; i < rcr_n; i++) {
        if (rcr_rank[i] == rank)
            return i;
        if (rcr_rank[i] == 1)
            gold = i;
    }
    return gold;
}

int Race_RowTime(float row) {
    if (row == RCR_PB)
        return rcr_pb_us;
    if (row < 0)
        return 0;
    return rcr_us[row];
}

float Race_RowSplits(float row) {
    if (row == RCR_PB)
        return rcr_pb_ns;
    if (row < 0)
        return 0;
    return rcr_ns[row];
}

int Race_RowSplit(float row, float cp) {
    // (A conditional expression here crashes the vendored fteqcc.)
    if (row == RCR_PB) {
        if (cp >= rcr_pb_ns)
            return 0;
        return rcr_pb_split[cp];
    }
    if (row < 0 || cp >= rcr_ns[row])
        return 0;
    return rcr_split[row * RACE_MAX_CP + cp];
}

string Race_RowLabel(float row) {
    if (row == RCR_PB)
        return "PB";
    if (row < 0)
        return "";
    return sprintf("#%d %s", rcr_rank[row], rcr_name[row]);
}

vector Race_RowColour(float row) {
    if (row == RCR_PB)
        return RACE_COL_PB;
    if (row < 0)
        return '1 1 1';
    return Race_RankColour(rcr_rank[row]);
}

// The board row for a podium rank, -1 when it is not on the board.
float Race_PodiumRow(float rank) {
    for (float i = 0; i < rcr_n; i++)
        if (rcr_rank[i] == rank)
            return i;
    return -1;
}

// Is the predicted state the racer's own (or a spectator's tracked racer)?
float Race_ViewPhase() {
    if (pstate_server.race_phase != RACE_NONE)
        return pstate_pred.race_phase;
    return getstatf(STAT_RACE_STATE);
}

// The viewer's run clock in ms, with the part of the command being built.
static float race_cmdframe, race_cmdframe_at;
float Race_ViewMs() {
    if (pstate_server.race_phase != RACE_NONE) {
        if (clientcommandframe != race_cmdframe) {
            race_cmdframe = clientcommandframe;
            race_cmdframe_at = time;
        }
        float ms = pstate_pred.race_ms;
        if (pstate_pred.race_phase == RACE_RUNNING)
            ms += bound(0, (time - race_cmdframe_at) * 1000, 20);
        else if (pstate_pred.race_phase != RACE_DONE)
            ms = 0;
        return ms;
    }
    return getstatf(STAT_RACE_RUN_MS);
}

// The checkpoint being run for: the predicted one for the racer, from the
// splits for everyone else.
float Race_NextCP() {
    if (pstate_server.race_phase != RACE_NONE)
        return pstate_pred.race_cp & 255;
    return race_cl_split_cp + 1;
}

// HUDP_RACETIMER, drawn by drawRaceClock (status.qc): a big main line,
// a small status line and the +/- against gold.
string Race_ClockMain() {
    float phase = Race_ViewPhase();
    switch (phase) {
        case RACE_HOLD:
            if (pstate_server.race_phase != RACE_NONE) {
                float left = pstate_pred.race_armed_at - pstate_pred.server_time;
                return left > 0 ? sprintf("%.2f", ceil(left * 100) / 100) : "GO";
            }
            return "ready";
        case RACE_ARMED:
            return Race_FormatMs(0);
        case RACE_RUNNING:
            return Race_FormatMs(Race_ViewMs());
        case RACE_DONE:
            return (race_cl_final_us && !Race_Showcase()) ? Race_FormatUs(race_cl_final_us) : Race_FormatMs(Race_ViewMs());
    }
    return "";
}

string Race_ClockSub() {
    float phase = Race_ViewPhase();
    if (Race_Showcase())
        return sprintf("best run: %s, %s", race_cl_show_name, race_cl_course);
    if (race_cl_next_at && race_cl_next_at > time && phase != RACE_RUNNING)
        return sprintf("next run in %d", ceil(race_cl_next_at - time));
    if (race_cl_split_cp >= 0 && phase >= RACE_RUNNING && race_cl_split_cp + 1 < race_cl_ncp)
        return sprintf("checkpoint %d/%d  %s", race_cl_split_cp + 1, race_cl_ncp, Race_FormatUs(race_cl_split_us));
    switch (phase) {
        case RACE_HOLD:
            return race_cl_course;
        case RACE_ARMED:
            return "GO";
        case RACE_RUNNING:
            return race_cl_course;
        case RACE_DONE:
            return race_cl_final_result == 1 ? "finished" : "run over";
    }
    return race_cl_racer != "" ? sprintf("%s racing %s", race_cl_racer, race_cl_course)
                               : sprintf("%s: nobody racing", race_cl_course);
}

// White while running, yellow through the countdown, gold for a time that
// beats gold (or when there is none), green for any other finish.
vector Race_ClockColour() {
    switch (Race_ViewPhase()) {
        case RACE_HOLD:
        case RACE_ARMED:
            return '1 0.85 0.25';
        case RACE_DONE:
            if (race_cl_final_result != 1)
                return '0.6 0.6 0.6';
            if (!race_cl_delta_shown || race_cl_delta_ms < 0)
                return '1 0.78 0.2';
            return '0.35 0.9 0.45';
    }
    return MENU_TEXT_1;
}

// ---------------------------------------------------------------- shaders
// race_ghost_v1 (8.6): a 4x4 ordered screen door, half the pixels kept, a
// quarter at 64u from the eye and none inside 16u, so a ghost run through
// (or standing on the start pad with the racer) does not fill the view; a
// rim term so the silhouette reads; flat in the entity's colourmod.  GLSL ES 1.00 for the web client: no arrays, no bit ops.  The
// name is fixed: bump it whenever the body changes (shaderforname caches
// by name).
static const string RACE_GHOST_SHADER =
    "{\n cull back\n program\n {\n"
    "!!permu FRAMEBLEND\n"
    "#include \"sys/defs.h\"\n"
    "varying vec3 qn;\n"
    "varying vec3 qe;\n"
    "#ifdef VERTEX_SHADER\n"
    "void main()\n{\n"
    " gl_Position = ftetransform();\n"
    " qn = v_normal;\n"
    " qe = e_eyepos - v_position.xyz;\n"
    "}\n"
    "#endif\n"
    "#ifdef FRAGMENT_SHADER\n"
    "float b2(vec2 q)\n{\n return mod(2.0 * q.x + 3.0 * q.y, 4.0);\n}\n"
    "void main()\n{\n"
    " vec2 p = floor(gl_FragCoord.xy);\n"
    " float th = (4.0 * b2(mod(p, 2.0)) + b2(mod(floor(p / 2.0), 2.0)) + 0.5) / 16.0;\n"
    " float d = length(qe);\n"
    " float keep = d < 64.0 ? 0.25 * clamp((d - 16.0) / 48.0, 0.0, 1.0) : mix(0.25, 0.5, clamp((d - 64.0) / 64.0, 0.0, 1.0));\n"
    " if (th > keep)\n  discard;\n"
    " float r = 1.0 - abs(dot(normalize(qn), normalize(qe)));\n"
    " vec3 c = min(e_colourident.rgb, vec3(1.0)) * (0.55 + 0.9 * r * r);\n"
    " gl_FragColor = vec4(c, 1.0);\n"
    "}\n"
    "#endif\n"
    " }\n}\n";
// Without GLSL (or fo_race_ghost_style 0): blended at the entity's alpha.
static const string RACE_GHOST_PLAIN =
    "{\n cull back\n {\n  map $whiteimage\n  rgbGen entity\n  alphaGen entity\n  blendfunc blend\n }\n}\n";
// Checkpoints: additive vertex colour, no depth write, no program.
static const string RACE_CP_SHADER =
    "{\n cull disable\n {\n  map $whiteimage\n  rgbGen vertex\n  alphaGen vertex\n  blendfunc add\n }\n}\n";

static float race_sh_ghost, race_sh_plain, race_sh_cp;
float Race_GhostShader() {
    if (!race_sh_ghost) {
        race_sh_ghost = shaderforname("race_ghost_v1", RACE_GHOST_SHADER);
        race_sh_plain = shaderforname("race_ghost_plain_v1", RACE_GHOST_PLAIN);
    }
    return CVARF(fo_race_ghost_style) ? race_sh_ghost : race_sh_plain;
}

// Colour and shader for anything drawn in a ghost's colour.
void Race_GhostLook(entity e, float slot) {
    e.forceshader = Race_GhostShader();
    e.colormod = Race_SlotColour(slot);
    e.alpha = CVARF(fo_race_ghost_style) ? 1 : 0.4;
}

// ---------------------------------------------------------------- ghost tracks
// Each ghost entity holds its own samples (no shared ring): a window of the
// newest RCG_N in game, the whole trace in the race view.  7.4's
// reconstruction over them.  The window has to reach from the drawn time,
// 50 ms back for the run/stand test, to the server's lead
// (ssqc/raceghost.qc RG_LEAD_MS, 500 ms) ahead of it: 32 samples on the
// 13 ms frame grid span 416 ms, and with the samples dense the drawn time fell
// before the oldest kept, holding the ghost on its first sample and standing.
const float RCG_N = 64;
// One declaration each: a list declares only its first as a field pointer.
.float *rcg_t;
.float *rcg_p;
.float *rcg_y;
.float *rcg_fl;
.vector *rcg_o;
.float rcg_n, rcg_cap;
.float rcg_slot, rcg_class, rcg_end_t, rcg_mine, rcg_gen, rcg_counted;
.string rcg_name;
.int rcg_time_us;
.float rcg_cut_ms;              // the view: samples past the row's time are not played
.float rcg_drawn_at;            // drawn this frame, at .origin: a name tag goes on it
.float rcg_run;                 // the view: the run's index
// Health and armour (e 10, 7.2): when they changed, in time order.  A trace
// without them leaves rcg_hn 0.
.float *rcg_ht;
.float *rcg_hh;
.float *rcg_ha;
.float rcg_hn, rcg_hcap;

void RCG_Alloc(entity e, float cap) {
    e.rcg_t = memalloc(sizeof(float) * cap);
    e.rcg_p = memalloc(sizeof(float) * cap);
    e.rcg_y = memalloc(sizeof(float) * cap);
    e.rcg_fl = memalloc(sizeof(float) * cap);
    e.rcg_o = memalloc(sizeof(vector) * cap);
    e.rcg_cap = cap;
    e.rcg_n = 0;
    // At most one change per sample, and the values the trace starts with.
    e.rcg_ht = memalloc(sizeof(float) * (cap + 1));
    e.rcg_hh = memalloc(sizeof(float) * (cap + 1));
    e.rcg_ha = memalloc(sizeof(float) * (cap + 1));
    e.rcg_hcap = cap + 1;
    e.rcg_hn = 0;
}

void RCG_Free(entity e) {
    if (!e.rcg_cap)
        return;
    memfree(e.rcg_t);
    memfree(e.rcg_p);
    memfree(e.rcg_y);
    memfree(e.rcg_fl);
    memfree(e.rcg_o);
    memfree(e.rcg_ht);
    memfree(e.rcg_hh);
    memfree(e.rcg_ha);
    e.rcg_cap = e.rcg_n = 0;
    e.rcg_hcap = e.rcg_hn = 0;
}

// Health h and armour a from run time t, in order and once (an update
// repeats samples).  A full list drops its oldest.
void RCG_InsertHealth(entity e, float t, float h, float a) {
    float *tt = e.rcg_ht;
    float *hh = e.rcg_hh;
    float *aa = e.rcg_ha;
    float n = e.rcg_hn;
    float at = n;
    while (at > 0 && tt[at - 1] >= t) {
        if (tt[at - 1] == t)
            return;
        at--;
    }
    if (n == e.rcg_hcap) {
        if (at == 0)
            return;
        for (float i = 1; i < at; i++) {
            tt[i - 1] = tt[i]; hh[i - 1] = hh[i]; aa[i - 1] = aa[i];
        }
        at--;
    } else {
        for (float j = n; j > at; j--) {
            tt[j] = tt[j - 1]; hh[j] = hh[j - 1]; aa[j] = aa[j - 1];
        }
        n++;
    }
    tt[at] = t;
    hh[at] = h;
    aa[at] = a;
    e.rcg_hn = n;
}

// Health and armour at run time t: the last change at or before it, the first
// before any.  FALSE when the ghost has none.
float RCG_HealthAt(entity e, float t, __out float h, __out float a) {
    float n = e.rcg_hn;
    h = a = 0;
    if (!n)
        return FALSE;
    float *tt = e.rcg_ht;
    float *hh = e.rcg_hh;
    float *aa = e.rcg_ha;
    float i = n - 1;
    while (i > 0 && tt[i] > t)
        i--;
    h = hh[i];
    a = aa[i];
    return TRUE;
}

// In order and once: an update repeats the last few samples.  A full window
// drops its oldest.
void RCG_Insert(entity e, float t, vector o, float p, float y, float fl) {
    float *tt = e.rcg_t;
    float *pp = e.rcg_p;
    float *yy = e.rcg_y;
    float *ff = e.rcg_fl;
    vector *oo = e.rcg_o;
    float n = e.rcg_n;
    // In time order.  A sample resent after a lost update can arrive behind
    // newer ones (the server sends 500 ms ahead, so it is usually not yet
    // due): it goes in its place, and one already held is dropped.
    float at = n;
    while (at > 0 && tt[at - 1] >= t) {
        if (tt[at - 1] == t)
            return;
        at--;
    }
    if (n == e.rcg_cap) {
        if (at == 0)
            return;   // older than everything kept
        for (float i = 1; i < at; i++) {
            tt[i - 1] = tt[i]; oo[i - 1] = oo[i];
            pp[i - 1] = pp[i]; yy[i - 1] = yy[i]; ff[i - 1] = ff[i];
        }
        at--;
    } else {
        for (float j = n; j > at; j--) {
            tt[j] = tt[j - 1]; oo[j] = oo[j - 1];
            pp[j] = pp[j - 1]; yy[j] = yy[j - 1]; ff[j] = ff[j - 1];
        }
        n++;
    }
    tt[at] = t;
    oo[at] = o;
    pp[at] = p;
    yy[at] = y;
    ff[at] = fl;
    e.rcg_n = n;
}

static vector RCG_Tangent(entity e, float i) {
    float *tt = e.rcg_t;
    float *ff = e.rcg_fl;
    vector *oo = e.rcg_o;
    float a = max(i - 1, 0), b = min(i + 1, e.rcg_n - 1);
    // One-sided at a discontinuity: nothing is fitted across a teleport.
    if (ff[i] & RTL_FL_DISCONT)
        a = i;
    if (b > i && (ff[b] & RTL_FL_DISCONT))
        b = i;
    if (tt[b] <= tt[a])
        return '0 0 0';
    return (oo[b] - oo[a]) * (1 / (tt[b] - tt[a]));
}

// The last sample at or before t (0 before the first).
static float RCG_Seek(float *tt, float n, float t) {
    if (t >= tt[n - 1])
        return n - 1;
    float lo = 0, hi = n - 1;
    while (hi - lo > 1) {
        float mid = floor((lo + hi) / 2);
        if (tt[mid] <= t)
            lo = mid;
        else
            hi = mid;
    }
    return lo;
}

// Position and view at run time t (7.4): cubic Hermite with finite-difference
// tangents; linear across a change of ground state; a jump across a
// discontinuity; yaw the short way round.  `fl` is the earlier sample's state
// flags.  Before the first sample the first pose, after the last the last.
float RCG_Eval(entity e, float t, __out vector o, __out vector ang, __out float fl) {
    float n = e.rcg_n;
    if (!n)
        return FALSE;
    float *tt = e.rcg_t;
    float *pp = e.rcg_p;
    float *yy = e.rcg_y;
    float *ff = e.rcg_fl;
    vector *oo = e.rcg_o;
    float i = RCG_Seek(tt, n, t);
    if (i + 1 >= n || t <= tt[0]) {
        float j = t <= tt[0] ? 0 : n - 1;
        o = oo[j];
        ang = [pp[j] * 360 / 65536, yy[j] * 360 / 65536, 0];
        fl = ff[j];
        return TRUE;
    }
    fl = ff[i];
    float t0 = tt[i], t1 = tt[i + 1], h = t1 - t0;
    float u = (t - t0) / h;
    if (ff[i + 1] & RTL_FL_DISCONT) {
        o = oo[i];   // across a discontinuity the ghost jumps (7.4)
    } else if ((ff[i] ^ ff[i + 1]) & RTL_FL_GROUND) {
        o = oo[i] + (oo[i + 1] - oo[i]) * u;
    } else {
        float u2 = u * u, u3 = u2 * u;
        float h00 = 2 * u3 - 3 * u2 + 1, h10 = u3 - 2 * u2 + u;
        float h01 = -2 * u3 + 3 * u2, h11 = u3 - u2;
        o = oo[i] * h00 + RCG_Tangent(e, i) * (h10 * h) + oo[i + 1] * h01 + RCG_Tangent(e, i + 1) * (h11 * h);
    }
    float dy = yy[i + 1] - yy[i];
    if (dy > 32768)
        dy -= 65536;
    else if (dy < -32768)
        dy += 65536;
    float pitch = pp[i] + (pp[i + 1] - pp[i]) * u;
    if (pitch > 32768)
        pitch -= 65536;
    ang = [pitch * 360 / 65536, (yy[i] + dy * u) * 360 / 65536, 0];
    return TRUE;
}

// The ghosts' own clock: the game time since the release, the racer's
// predicted run clock while running, then still counting after the racer
// finishes or dies, so gold carries on to its end.  At its start pose before
// the release, at its end pose after its end (RCG_Eval holds the last
// sample): always drawn.  The race view's clock in the view.
static float rcg_last_phase, rcg_done_at, rcg_done_ms;
float RCG_Time() {
    if (race_view_on)
        return max(race_view_ms, 0);
    float phase = Race_ViewPhase();
    float t = 0;
    if (phase == RACE_RUNNING) {
        t = Race_ViewMs();
    } else if (phase == RACE_DONE) {
        if (rcg_last_phase != RACE_DONE) {
            rcg_done_at = time;
            rcg_done_ms = Race_ViewMs();
        }
        t = rcg_done_ms + (time - rcg_done_at) * 1000;
    }
    rcg_last_phase = phase;
    return t;
}

// A ghost's clock: past the row's time (a nested course's row in its
// primary's trace, 6.7) the ghost holds there.
float RCG_GhostTime(entity e) {
    float t = RCG_Time();
    if (e.rcg_cut_ms > 0)
        t = min(t, e.rcg_cut_ms);
    return t;
}

// The goal item a ghost carries (RTL_FL_ITEM), drawn as the game's
// flag_follow draws a carried flag: '-25 0 10' off the body, turned with it.
.entity rcg_flag;

float RaceGhostFlag_Predraw() {
    vector o, ang;
    float fl;
    entity g = self.owner;
    if (!g || wasfreed(g) || !RCG_Eval(g, RCG_GhostTime(g), o, ang, fl) || !(fl & RTL_FL_ITEM))
        return PREDRAW_NEXT;
    if (race_show_eyes && race_eyes_ent == g)
        return PREDRAW_NEXT;
    makevectors([0, ang_y, 0]);
    setorigin(self, o + v_forward * -25 + v_up * 10);
    self.angles = [0, ang_y, 0];
    Race_GhostLook(self, g.rcg_slot);
    return PREDRAW_AUTOADD;
}

float RaceGhost_Predraw() {
    vector o, ang, o2, ang2;
    float fl, fl2;
    float t = RCG_GhostTime(self);
    if (!RCG_Eval(self, t, o, ang, fl))
        return PREDRAW_NEXT;
    setorigin(self, o);
    if (race_show_eyes && race_eyes_ent == self)
        return PREDRAW_NEXT;
    self.rcg_drawn_at = time;
    // Model pitch is a third of the view's, as the player entity's is.
    self.angles = [-ang_x / 3, ang_y, 0];
    // Running from the trace's own speed, so a paused view stands still.
    RCG_Eval(self, t - 50, o2, ang2, fl2);
    float speed = vlen([o_x - o2_x, o_y - o2_y, 0]) * 20;
    if (speed > 50 && t > 0)
        self.frame = 6 + (floor(t / 100) % 6);   // rockrun
    else
        self.frame = 12;                         // stand1
    Race_GhostLook(self, self.rcg_slot);
    return PREDRAW_AUTOADD;
}

// Ghosts of each slot present, for the panels' small deltas.
float race_cl_slots[4];

void RaceGhost_Remove() {
    if (self.rcg_flag) {
        remove(self.rcg_flag);
        self.rcg_flag = world;
    }
    if (self.rcg_counted) {
        race_cl_slots[self.rcg_counted - 1]--;
        self.rcg_counted = 0;
    }
    RCG_Free(self);
}

// A ghost entity, in game or in the view.
void RaceGhost_Setup(entity e, float cap) {
    setmodel(e, "progs/player.mdl");
    e.classname = "raceghost";
    e.drawmask = MASK_ENGINE;
    e.predraw = RaceGhost_Predraw;
    e.removefunc = RaceGhost_Remove;
    e.solid = SOLID_NOT;
    e.rcg_end_t = 0;
    RCG_Alloc(e, cap);
}

void RaceGhost_SetFlag(entity e, string fm, float fskin) {
    if (fm == "") {
        if (e.rcg_flag) {
            remove(e.rcg_flag);
            e.rcg_flag = world;
        }
        return;
    }
    precache_model(fm);
    if (!e.rcg_flag) {
        e.rcg_flag = spawn();
        e.rcg_flag.drawmask = MASK_ENGINE;
        e.rcg_flag.predraw = RaceGhostFlag_Predraw;
        e.rcg_flag.solid = SOLID_NOT;
        e.rcg_flag.owner = e;
    }
    setmodel(e.rcg_flag, fm);
    e.rcg_flag.skin = fskin;
}

void RaceGhost_SetSlot(entity e, float slot) {
    if (e.rcg_counted)
        race_cl_slots[e.rcg_counted - 1]--;
    e.rcg_slot = bound(0, slot, 3);
    e.rcg_counted = e.rcg_slot + 1;
    race_cl_slots[e.rcg_slot]++;
}

void EntUpdate_RaceGhost(float isnew) {
    float sf = readbyte();
    if (isnew)
        RaceGhost_Setup(self, RCG_N);
    if (sf & 1) {
        RaceGhost_SetSlot(self, readbyte());
        self.rcg_class = readbyte();
        self.rcg_name = Race_Keep(self.rcg_name, readstring());
        if (self.rcg_slot == RACE_SLOT_GOLD)
            race_cl_show_name = Race_Keep(race_cl_show_name, self.rcg_name);
        self.rcg_time_us = readint();
        float gen = readbyte();
        if (gen != self.rcg_gen) {
            self.rcg_gen = gen;
            self.rcg_n = 0;
            self.rcg_hn = 0;
            self.rcg_end_t = 0;
        }
        self.skin = self.rcg_class;
        string fm = readstring();
        float fskin = readbyte();
        RaceGhost_SetFlag(self, fm, fskin);
        self.rcg_mine = readbyte();
    }
    if (sf & 2) {
        float n = readbyte();
        for (float i = 0; i < n; i++) {
            float t = readlong();
            vector o = [readcoord(), readcoord(), readcoord()];
            float p = readshort();
            float y = readshort();
            if (y < 0)
                y += 65536;
            float fl = readbyte();
            if (fl & RTL_FL_WIRE_HEALTH) {
                fl -= RTL_FL_WIRE_HEALTH;
                float hp = readshort();
                RCG_InsertHealth(self, t, hp, readshort());
            }
            RCG_Insert(self, t, o, p, y, fl);
        }
    }
    if (sf & 4)
        self.rcg_end_t = readlong();
}

// ---------------------------------------------------------------- ghost projectiles
// ENT_RACEGHOSTPROJ (8.3): the ghosts' rockets and grenades, in their ghost's
// colour.  Hidden until the ghost clock reaches the spawn; flown by 7.4 from
// the latest record at or before that clock (the spawn, then each course
// change); the blast played as the clock passes the end; not drawn after it.
const float RCQ_NREC = 8;           // course changes kept per projectile in game
.float rcq_slot, rcq_type, rcq_t0, rcq_tend, rcq_how, rcq_ended, rcq_ballistic, rcq_grav, rcq_last_t;
.vector rcq_o0, rcq_v0, rcq_oend;
.float *rcq_mt;
.vector *rcq_mo;
.vector *rcq_mv;
.float rcq_n, rcq_cap;

// Position at ghost time t, from the last record at or before it.
vector RCQ_At(entity e, float t) {
    float t0 = e.rcq_t0;
    vector o0 = e.rcq_o0, v0 = e.rcq_v0;
    float *mt = e.rcq_mt;
    vector *mo = e.rcq_mo;
    vector *mv = e.rcq_mv;
    for (float i = 0; i < e.rcq_n; i++) {
        if (mt[i] > t)
            break;
        t0 = mt[i];
        o0 = mo[i];
        v0 = mv[i];
    }
    float tau = max(t - t0, 0) / 1000;
    vector o = o0 + v0 * tau;
    if (e.rcq_ballistic && v0 != '0 0 0')
        o_z -= 0.5 * e.rcq_grav * tau * tau;
    return o;
}

float RaceGhostProj_Predraw() {
    float t = RCG_Time();
    float last = self.rcq_last_t;
    self.rcq_last_t = t;
    if (self.rcq_ended && t >= self.rcq_tend) {
        // Played once, as the clock passes the end: not for one long gone
        // when it arrives, nor again on a seek back.
        if (self.rcq_how == 1 && last >= 0 && last < self.rcq_tend && t - self.rcq_tend < 250) {
            te_explosion(self.rcq_oend);
            pointsound(self.rcq_oend, "weapons/r_exp3.wav", 0.6, ATTN_NORM);
        }
        return PREDRAW_NEXT;
    }
    if (t < self.rcq_t0)
        return PREDRAW_NEXT;
    if (!self.rcq_grav)
        self.rcq_grav = cvar("sv_gravity");
    vector o = RCQ_At(self, t);
    setorigin(self, o);
    vector v = self.rcq_v0;
    if (vlen(v) > 1 && !self.rcq_ballistic)
        self.angles = vectoangles(v);
    else if (self.rcq_ballistic)
        self.angles = [t * 0.3, t * 0.3, t * 0.3];
    Race_GhostLook(self, self.rcq_slot);
    return PREDRAW_AUTOADD;
}

void RaceGhostProj_Remove() {
    if (self.rcq_cap) {
        memfree(self.rcq_mt);
        memfree(self.rcq_mo);
        memfree(self.rcq_mv);
        self.rcq_cap = 0;
    }
}

void RaceGhostProj_Setup(entity e, float cap) {
    e.classname = "raceghostproj";
    e.rcq_n = 0;
    e.rcq_ended = FALSE;
    e.rcq_last_t = -1;
    e.rcq_cap = cap;
    e.rcq_mt = memalloc(sizeof(float) * cap);
    e.rcq_mo = memalloc(sizeof(vector) * cap);
    e.rcq_mv = memalloc(sizeof(vector) * cap);
    precache_sound("weapons/r_exp3.wav");
    e.drawmask = MASK_ENGINE;
    e.predraw = RaceGhostProj_Predraw;
    e.removefunc = RaceGhostProj_Remove;
    e.solid = SOLID_NOT;
}

void RaceGhostProj_Init(entity e, float type, float gren) {
    e.rcq_type = type;
    fo_projectile *ty = FPP_Get(type);
    e.rcq_ballistic = (ty->movetype == MOVETYPE_BOUNCE);
    if (FPP_IsGrenade(type) && gren) {
        FO_GrenInfo *gd = FO_GrenDesc(gren);
        setmodel(e, gd->model);
        e.skin = gd->skin;
    } else {
        setmodel(e, ty->model);
        e.traileffectnum = ty->trailindex;
    }
    if (vlen(e.rcq_v0) > 1)
        e.angles = vectoangles(e.rcq_v0);
    setorigin(e, e.rcq_o0);
}

// A course change, kept once and in order; in game a full list drops its
// oldest, in the view the trace's later ones are dropped.
void RaceGhostProj_Course(entity e, float t, vector mo, vector mv, float keep_oldest) {
    float *mt = e.rcq_mt;
    vector *mov = e.rcq_mo;
    vector *mvv = e.rcq_mv;
    float n = e.rcq_n;
    if (n && t <= mt[n - 1])
        return;
    if (n == e.rcq_cap) {
        if (keep_oldest)
            return;
        for (float j = 1; j < n; j++) {
            mt[j - 1] = mt[j];
            mov[j - 1] = mov[j];
            mvv[j - 1] = mvv[j];
        }
        n--;
    }
    mt[n] = t;
    mov[n] = mo;
    mvv[n] = mv;
    e.rcq_n = n + 1;
}

void EntUpdate_RaceGhostProj(float isnew) {
    float sf = readbyte();
    if (isnew)
        RaceGhostProj_Setup(self, RCQ_NREC);
    if (sf & 1) {
        self.rcq_slot = readbyte();
        float type = readbyte();
        float gren = readbyte();
        self.rcq_t0 = readlong();
        self.rcq_o0 = [readcoord(), readcoord(), readcoord()];
        self.rcq_v0 = [readcoord(), readcoord(), readcoord()];
        RaceGhostProj_Init(self, type, gren);
    }
    if (sf & 2) {
        float n = readbyte();
        for (float i = 0; i < n; i++) {
            float t = readlong();
            vector mo = [readcoord(), readcoord(), readcoord()];
            vector mv = [readcoord(), readcoord(), readcoord()];
            RaceGhostProj_Course(self, t, mo, mv, FALSE);
        }
    }
    if (sf & 4) {
        self.rcq_tend = readlong();
        self.rcq_oend = [readcoord(), readcoord(), readcoord()];
        self.rcq_how = readbyte();
        self.rcq_ended = TRUE;
    }
}

// ---------------------------------------------------------------- the camera
// The gold ghost among the ones shown, for the showcase camera.
entity Race_GoldGhost() {
    for (entity e = find(world, classname, "raceghost"); e; e = find(e, classname, "raceghost"))
        if (e.rcg_slot == RACE_SLOT_GOLD && e.rcg_n)
            return e;
    return world;
}

// The ghost the view followed this frame, for the speed bar.
static entity race_cam_ghost;
static float race_cam_ghost_at;

// The speed bar's speed while the view follows a ghost: its speed over the
// ground at its clock, from the trace's own step; -1 when it follows none.
float Race_ViewSpeed() {
    entity e = race_cam_ghost;
    if (race_cam_ghost_at != time || !e || wasfreed(e))
        return -1;
    float n = e.rcg_n;
    float *tt = e.rcg_t;
    float *ff = e.rcg_fl;
    vector *oo = e.rcg_o;
    float t = RCG_GhostTime(e);
    float i = RCG_Seek(tt, n, t);
    if (n < 2 || t <= tt[0] || i + 1 >= n || (ff[i + 1] & RTL_FL_DISCONT))
        return 0;   // before the start, held at the end, or jumping
    vector d = oo[i + 1] - oo[i];
    d_z = 0;
    return vlen(d) * 1000 / (tt[i + 1] - tt[i]);
}

// The followed ghost's health and armour at its clock, for the HUD's numbers;
// FALSE when the view follows none or its trace has none.
float Race_ViewHealth(__out float h, __out float a) {
    h = a = 0;
    entity e = race_cam_ghost;
    if (race_cam_ghost_at != time || !e || wasfreed(e))
        return FALSE;
    return RCG_HealthAt(e, RCG_GhostTime(e), h, a);
}

float Race_HudHealth() {
    float h, a;
    return Race_ViewHealth(h, a) ? h : getstatf(STAT_HEALTH);
}

float Race_HudArmour() {
    float h, a;
    return Race_ViewHealth(h, a) ? a : getstatf(STAT_ARMOR);
}

// A chase camera behind ghost g, turning after its view, smoothed; or its
// eyes.  For the showcase and the race view.
void Race_GhostCamera(entity g, float mode, float dt) {
    static float cam_yaw, cam_ent;
    vector o, ang;
    float fl;
    if (!RCG_Eval(g, RCG_GhostTime(g), o, ang, fl))
        return;
    race_cam_ghost = g;
    race_cam_ghost_at = time;
    if (mode == 2) {
        race_show_eyes = TRUE;
        race_eyes_ent = g;
        setproperty(VF_ORIGIN, o + '0 0 22');
        setproperty(VF_ANGLES, ang);
        return;
    }
    float dy = ang_y - cam_yaw;
    dy -= 360 * floor((dy + 180) / 360);
    cam_yaw = (cam_ent == num_for_edict(g)) ? cam_yaw + dy * min(1, dt * 4) : ang_y;
    cam_ent = num_for_edict(g);
    vector cang = [15, cam_yaw, 0];
    makevectors(cang);
    vector head = o + '0 0 20';
    traceline(head, head - v_forward * 110, MOVE_NOMONSTERS, world);
    setproperty(VF_ORIGIN, trace_endpos + v_forward * 4);
    setproperty(VF_ANGLES, cang);
}

float race_follow_free;     // a showcase watcher broke off the ghost to fly free

// The web viewer on its own server (raceview.qc) picks the run and the camera
// from the page; everyone else follows gold as fo_race_follow says.
float race_web_follow, race_web_cam, race_web_cam_set;
entity RaceView_RunGhost(float i);

static float Race_FollowMode() {
    return race_web_cam_set ? race_web_cam : CVARF(fo_race_follow);
}

static entity Race_FollowGhost() {
    entity g = web_race() ? RaceView_RunGhost(race_web_follow) : world;
    return g ? g : Race_GoldGhost();
}

static float Race_ShowWatching() {
    return Race_FollowMode() && Race_Showcase() && game_state.is_spectator &&
           player_localentnum == player_localnum + 1;
}

// Attack toggles a showcase watcher between the ghost and flying free, as it
// does a spectator tracking a player.  The press is taken here, not sent.
void Race_FollowInput(float menu) {
    static float held;
    float down = input_buttons & BUTTON_ATTACK;
    if (!Race_ShowWatching()) {
        held = down;
        return;
    }
    if (down && !held && !menu)
        race_follow_free = !race_follow_free;
    held = down;
    input_buttons &= ~BUTTON_ATTACK;
}

// After the engine's spectator view is set: a free-flying spectator follows
// the showcase ghost, from behind (fo_race_follow 1) or its eyes (2).  One
// tracking a player, or anyone in the game, keeps their own view.
// Before the entities are added: the ghost whose eyes the view will be at is
// skipped by its own predraw, which runs inside addentities.
void Race_ShowEyesPrepare() {
    race_show_eyes = FALSE;
    if (Race_FollowMode() != 2 || race_follow_free || !Race_Showcase() || !game_state.is_spectator ||
        player_localentnum != player_localnum + 1)
        return;
    entity g = Race_FollowGhost();
    if (g) {
        race_show_eyes = TRUE;
        race_eyes_ent = g;
    }
}

void Race_ShowView() {
    static float follow_sent;
    float mode = Race_FollowMode();
    float follow = (Race_ShowWatching() && !race_follow_free);
    // The server moves a follower with the ghost, so what is around the
    // ghost (doors, flags, their sounds) is sent.
    if (follow != follow_sent) {
        follow_sent = follow;
        localcmd(sprintf("cmd racefollow %d\n", follow));
    }
    if (!follow)
        return;
    entity g = Race_FollowGhost();
    if (g)
        Race_GhostCamera(g, mode, frametime);
}

// ---------------------------------------------------------------- name tags
// 8.6: over each ghost drawn, its place, name and final time, fading with
// distance; none within 96u, where the ghost fills the view anyway.
const float RACE_TAG_NEAR = 96;
const float RACE_TAG_FAR = 3000;
void Race_DrawTags(vector eye) {
    if (!CVARF(fo_race_tags) || (!Race_Active() && !race_view_on))
        return;
    vector sz = '8 8';
    for (entity e = find(world, classname, "raceghost"); e; e = find(e, classname, "raceghost")) {
        if (e.rcg_drawn_at != time)
            continue;
        vector head = e.origin + '0 0 40';
        float d = vlen(head - eye);
        if (d < RACE_TAG_NEAR)
            continue;
        vector s = project(head);
        if (s_z <= 0)
            continue;
        float a = 1 - bound(0, (d - 400) / (RACE_TAG_FAR - 400), 0.75);
        vector col = Race_SlotColour(e.rcg_slot);
        string mark = Race_SlotMark(e.rcg_slot);
        string name = e.rcg_mine ? strcat(e.rcg_name, " (you)") : e.rcg_name;
        string tm = e.rcg_time_us ? Race_FormatUs(e.rcg_time_us) : "";
        float wm = stringwidth(mark, FALSE, sz * 1.25);
        float wn = stringwidth(name, FALSE, sz);
        float wt = stringwidth(tm, FALSE, sz * 0.875);
        float w = wm + 4 + max(wn, wt);
        vector p = [s_x - w / 2, s_y - 22];
        drawfill(p - '3 2', [w + 6, 22], '0 0 0', 0.35 * a, 0);
        drawstring(p + '0 2', mark, sz * 1.25, col, a, 0);
        drawstring(p + [wm + 4, 0], name, sz, col, a, 0);
        drawstring(p + [wm + 4, 10], tm, sz * 0.875, '0.85 0.85 0.85', a, 0);
    }
}

// ---------------------------------------------------------------- checkpoints
// 13: the course drawn in the world.  Zones as box outlines with a soft inner
// face, gates as a frame with a chevron through it, goals and buttons as a
// ring round the entity, the start pad as a ring while the run is held.  The
// next checkpoint bright and pulsing, taken ones dim, later ones faint.
// Additive polygons with a plain shader script: no program, both engines.
static vector rcp_eye;
static float rcp_ready;

static void RCP_Vert(vector o, vector col, float a) {
    R_PolygonVertex(o, '0 0', col, a);
}

static void RCP_Quad(vector a, vector b, vector c, vector d, vector col, float al) {
    RCP_Vert(a, col, al);
    RCP_Vert(b, col, al);
    RCP_Vert(c, col, al);
    RCP_Vert(d, col, al);
    R_EndPolygon();
}

static vector RCP_Cross(vector a, vector b) {
    return [a_y * b_z - a_z * b_y, a_z * b_x - a_x * b_z, a_x * b_y - a_y * b_x];
}

// A line as a thin quad facing the eye.
static void RCP_Line(vector a, vector b, float w, vector col, float al) {
    vector dir = b - a;
    vector side = RCP_Cross(dir, rcp_eye - (a + b) * 0.5);
    float l = vlen(side);
    if (l < 0.001)
        return;
    side = side * (w * 0.5 / l);
    RCP_Quad(a - side, b - side, b + side, a + side, col, al);
}

static void RCP_Box(vector lo, vector hi, float w, vector col, float al) {
    vector c0 = lo, c1 = [hi_x, lo_y, lo_z], c2 = [hi_x, hi_y, lo_z], c3 = [lo_x, hi_y, lo_z];
    vector c4 = [lo_x, lo_y, hi_z], c5 = [hi_x, lo_y, hi_z], c6 = hi, c7 = [lo_x, hi_y, hi_z];
    RCP_Line(c0, c1, w, col, al); RCP_Line(c1, c2, w, col, al);
    RCP_Line(c2, c3, w, col, al); RCP_Line(c3, c0, w, col, al);
    RCP_Line(c4, c5, w, col, al); RCP_Line(c5, c6, w, col, al);
    RCP_Line(c6, c7, w, col, al); RCP_Line(c7, c4, w, col, al);
    RCP_Line(c0, c4, w, col, al); RCP_Line(c1, c5, w, col, al);
    RCP_Line(c2, c6, w, col, al); RCP_Line(c3, c7, w, col, al);
    // The soft inner face.
    float f = al * 0.12;
    RCP_Quad(c0, c1, c2, c3, col, f);
    RCP_Quad(c4, c5, c6, c7, col, f);
    RCP_Quad(c0, c1, c5, c4, col, f);
    RCP_Quad(c1, c2, c6, c5, col, f);
    RCP_Quad(c2, c3, c7, c6, col, f);
    RCP_Quad(c3, c0, c4, c7, col, f);
}

static void RCP_Ring(vector c, float r, float w, vector col, float al) {
    const float n = 32;
    vector prev = c + [r, 0, 0];
    for (float i = 1; i <= n; i++) {
        float a = i * (2 * M_PI / n);
        vector p = c + [cos(a) * r, sin(a) * r, 0];
        // Flat on the ground: a band between two radii.
        float pa = (i - 1) * (2 * M_PI / n);
        vector pi = c + [cos(pa) * (r - w), sin(pa) * (r - w), 0];
        vector qi = c + [cos(a) * (r - w), sin(a) * (r - w), 0];
        RCP_Quad(prev, p, qi, pi, col, al);
        prev = p;
    }
}

static void RCP_Gate(vector c, vector n, float hw, float hh, float w, vector col, float al) {
    vector u, v;
    Race_GateAxes(n, u, v);
    vector a = c - u * hw - v * hh, b = c + u * hw - v * hh;
    vector d = c + u * hw + v * hh, e = c - u * hw + v * hh;
    RCP_Line(a, b, w, col, al);
    RCP_Line(b, d, w, col, al);
    RCP_Line(d, e, w, col, al);
    RCP_Line(e, a, w, col, al);
    RCP_Quad(a, b, d, e, col, al * 0.08);
    // The chevron: pointing through the gate, the way it is crossed.
    float s = min(min(hw, hh) * 0.5, 24);
    vector tip = c + n * s;
    RCP_Line(c - n * (s * 0.2) + u * s, tip, w * 1.5, col, al);
    RCP_Line(c - n * (s * 0.2) - u * s, tip, w * 1.5, col, al);
}

// The ring round a goal or button: at its foot, a little wider than it.
static void RCP_EntRing(vector lo, vector hi, float w, vector col, float al) {
    vector c = (lo + hi) * 0.5;
    float r = max(hi_x - lo_x, hi_y - lo_y) * 0.5 + 12;
    RCP_Ring([c_x, c_y, lo_z + 2], r, w, col, al);
    RCP_Ring([c_x, c_y, (lo_z + hi_z) * 0.5], r, w * 0.6, col, al * 0.5);
}

vector Race_CPCentre(float i) {
    if (rgm_kind[i] == RCP_GATE)
        return rgm_a[i];
    return (rgm_a[i] + rgm_b[i]) * 0.5;
}

// Which checkpoints to draw: the course of the run, while racing is on.
float Race_CPShown() {
    return CVARF(fo_race_checkpoints) && Race_Active() && rgm_course == race_cl_course_idx && rgm_ncp > 0;
}

void Race_DrawCheckpoints() {
    if (!Race_CPShown())
        return;
    if (!rcp_ready) {
        shaderforname("race_cp_v1", RACE_CP_SHADER);
        rcp_ready = TRUE;
    }
    rcp_eye = getproperty(VF_ORIGIN);
    float phase = Race_ViewPhase();
    float next = (phase == RACE_RUNNING || phase == RACE_DONE) ? Race_NextCP() : 0;
    if (Race_Showcase())
        next = -1;      // nobody is running for one
    float pulse = 0.75 + 0.25 * sin(time * 6);
    R_BeginPolygon("race_cp_v1");
    if (phase == RACE_HOLD || phase == RACE_ARMED)
        RCP_Ring(rgm_start + '0 0 -22', 40, 4, '1 0.85 0.3', pulse);
    for (float i = 0; i < rgm_ncp; i++) {
        vector col;
        float al, w;
        if (i == next && phase != RACE_DONE) {
            col = '1 0.85 0.3';
            al = pulse;
            w = 3;
        } else if (i < next) {
            col = '0.6 0.6 0.6';
            al = 0.18;
            w = 1.5;
        } else {
            col = '0.8 0.8 1';
            al = 0.1;
            w = 1.5;
        }
        if (rgm_kind[i] == RCP_ZONE)
            RCP_Box(rgm_a[i], rgm_b[i], w, col, al);
        else if (rgm_kind[i] == RCP_GATE)
            RCP_Gate(rgm_a[i], rgm_b[i], rgm_hw[i], rgm_hh[i], w, col, al);
        else
            RCP_EntRing(rgm_a[i], rgm_b[i], w * 1.5, col, al);
    }
}

// The next checkpoint off screen: an arrow at the edge, pointing to it, with
// its distance.
void Race_DrawCPArrow(vector eye, vector vsize) {
    if (!Race_CPShown())
        return;
    float phase = Race_ViewPhase();
    if (phase != RACE_RUNNING || Race_Showcase())
        return;
    float next = Race_NextCP();
    if (next >= rgm_ncp)
        return;
    vector c = Race_CPCentre(next);
    vector s = project(c);
    float margin = 40;
    if (s_z > 0 && s_x > margin && s_x < vsize_x - margin && s_y > margin && s_y < vsize_y - margin)
        return;
    makevectors(getproperty(VF_ANGLES));
    vector d = c - eye;
    vector dir = [d * v_right, -(d * v_up)];
    if (vlen(dir) < 0.001)
        dir = '0 1';
    dir = normalize(dir);
    vector mid = vsize * 0.5;
    float rx = mid_x - margin, ry = mid_y - margin;
    float k = min(rx / max(fabs(dir_x), 0.001), ry / max(fabs(dir_y), 0.001));
    vector p = mid + dir * k;
    vector side = [-dir_y, dir_x];
    vector col = '1 0.85 0.3';
    R_BeginPolygon("", 4);
    R_PolygonVertex(p + dir * 14, '0 0', col, 0.9);
    R_PolygonVertex(p - dir * 8 + side * 10, '0 0', col, 0.9);
    R_PolygonVertex(p - dir * 8 - side * 10, '0 0', col, 0.9);
    R_EndPolygon();
    string txt = sprintf("%d", floor(vlen(d) / 32 + 0.5));   // metres, near enough
    txt = strcat(txt, "m");
    vector tsz = '8 8';
    drawstring(p - dir * 24 - [stringwidth(txt, FALSE, tsz) / 2, 4], txt, tsz, col, 0.9, 0);
}
