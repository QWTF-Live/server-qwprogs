// Race ghosts (race-design.md 8.1-8.4) and the mirror reader (9.1).
//
// Up to four ghosts per viewer: the board's podium (slots 0, 1, 2, everyone
// whose mask has the bit) and the viewer's own PB (slot 3, sent to its owner
// only).  Each ghost is an entity with its own reader: file handle, sample
// window and projectiles.  The server does not interpolate: each frame it
// reads each trace up to the racer's run clock plus RG_LEAD_MS and sends each
// sample with its trace time; the client keeps them and renders at its own
// predicted run clock, so a ghost is where it was at the racer's own time,
// independent of ping.  The lines are parsed by share/rtl.qc, the same code
// the CSQC race view reads a trace with.

const float RG_LEAD_MS = 500;
// The last samples read, kept for sending.  Each slot has its own send flag,
// so a viewer is sent only the samples it is missing: the engine keeps the
// flags per viewer and raises a lost update's again.  16 slots outlast the
// lead at the densest sampling, so a lost sample is resent before it is due.
const float RG_NSEND = 16;
const float RG_READ_MAX = 4;        // samples read per frame
const float RACE_PB_GHOSTS = 6;     // personal ghosts for viewers other than the racer (8.4)
const float RG_MAX = 10;            // podium 3, the racer's PB, RACE_PB_GHOSTS others

enumflags {
    RG_INIT,
    RG_SAMPLE,                      // on the wire only: samples follow
    RG_END,
    RG_SLOT0,                       // RG_SLOT0 << slot, RG_NSEND of them
};
const float RG_SLOTS = (RG_SLOT0 << RG_NSEND) - RG_SLOT0;

.float race_see;                    // per viewer: mask over {gold, silver, bronze, personal}
// Opening a personal ghost reads its file up to the run clock in one frame, so
// a viewer's opens are at least RG_OPEN_GAP apart; one asked for sooner (by
// `cmd ghosts`, which a client may send at any rate) waits for RG_Frame.
const float RG_OPEN_GAP = 1;
.float rg_open_next;
.float rg_open_wait;
float rg_nwait;

// The course's goal item, drawn on a ghost while its samples carry it (fl
// 16): the first pickup checkpoint's model and skin, set before RG_Start.
string rg_flag_model;
float rg_flag_skin;

// ---------------------------------------------------------------- projectiles
enumflags {
    RGQ_INIT,
    RGQ_MOVE,
    RGQ_END,
};
const float RGQ_MAX = 16;           // live per ghost; the writer caps at 12
const float RGQ_NMOVE = 4;          // course changes sent per update, newest last
const float RGQ_LINGER_MS = 1000;   // past its end, beyond the lead, before removal

// One ghost's reader.  The parser's state is the newest sample read; `t`..`fl`
// the newest one applied (sent), which may be a sample behind.
typedef struct {
    float fh;
    RTL_State *rs;
    float have_next;                // rs holds a sample not yet due
    float t, x, y, z, p, yaw, fl;
    float done;                     // f line read, or past the row's time
    float clock;                    // ms the ghost has been read up to
    float seq;                      // samples applied; sample q is in slot q % RG_NSEND
    float st[RG_NSEND], sx[RG_NSEND], sy[RG_NSEND], sz[RG_NSEND];
    float sp[RG_NSEND], syaw[RG_NSEND], sfl[RG_NSEND];
    // Health and armour (e 10): as read, and as of each slot's sample.  A
    // trace without them never sets has_hp, and its samples carry none.
    float has_hp, hp, ap, sent_hp, sent_ap;
    float shp[RG_NSEND], sap[RG_NSEND];
    entity qe[RGQ_MAX];
    float qeid[RGQ_MAX];
    float qmt[RGQ_MAX * RGQ_NMOVE];
    vector qmo[RGQ_MAX * RGQ_NMOVE], qmv[RGQ_MAX * RGQ_NMOVE];
} RG_Reader;

.RG_Reader *rg_r;
.string rg_gname, rg_gtfl, rg_gstem;
.int rg_gus;
.float rg_gclass;
.entity rgq_ghost;                  // a projectile's ghost
.float rgq_slot;                    // ... and its index in that ghost's table
.float rgq_type, rgq_gren, rgq_t0, rgq_tend, rgq_how, rgq_ended, rgq_n;
.vector rgq_o0, rgq_v0, rgq_oend;

entity rg_ghost[RG_MAX];
float rg_nghost;

static string RG_Dir() { return strcat("race/in/", race_map, "/"); }

// The web viewer's own server (localinfo race_view, set by the viewer's
// config): it plays the runs the page lists, from the files the page serves
// (qwtf-logs lib/race/view.rb), in place of the mirror.
float race_view;
static string RG_TraceFile(string stem) {
    if (race_view)
        return strcat("raceview/", stem, ".rtl");
    return strcat(RG_Dir(), "g_", stem, ".rtl");
}

// A board file of the mirror, or -1.  The publisher writes the map's files for
// one BSP, that of its latest run, and names it on a first `bsp <sha1>` line;
// files for another BSP are as good as none here: no board, no PBs, and every
// run qualifies, so a faster PB from an old BSP cannot keep this one's from
// being claimed.  A file without the line is taken as it is.
static filestream RG_OpenBoardFile(string name) {
    string path = strcat(RG_Dir(), name);
    filestream fh = fopen(path, FILE_READ);
    if (fh < 0 || race_bsp == "")
        return fh;
    string l = fgets(fh);
    fclose(fh);
    if (tokenize(l) >= 2 && argv(0) == "bsp" && argv(1) != race_bsp)
        return -1;
    return fopen(path, FILE_READ);
}

// in/<map>/gen: one line, changes whenever anything for the map changed.
string RG_ReadGen() {
    filestream fh = fopen(strcat(RG_Dir(), "gen"), FILE_READ);
    if (fh < 0)
        return "";
    string g = strtrim(fgets(fh));
    fclose(fh);
    return g;
}

// ---------------------------------------------------------------- the board
// The board being raced, from index.txt:
//   row <course> <rev> <class> <rank> <tfl_id> <name> <time_us> <date> <stem> <ncp> <split_us>...
// in rank order, at most ten rows.
const float RB_MAX = 10;
float rb_n;
float rb_rank[RB_MAX], rb_ncp[RB_MAX];
string rb_name[RB_MAX], rb_tfl[RB_MAX], rb_stem[RB_MAX];
int rb_us[RB_MAX];
int rb_split[RB_MAX * RACE_MAX_CP];
float rb_have;                      // index.txt was readable

static void RB_Clear() {
    for (float i = 0; i < rb_n; i++) {
        strunzone(rb_name[i]);
        strunzone(rb_tfl[i]);
        strunzone(rb_stem[i]);
    }
    rb_n = 0;
}

float RG_ReadBoard(string slug, float rev, float cls) {
    RB_Clear();
    filestream fh = RG_OpenBoardFile("index.txt");
    rb_have = (fh >= 0);
    if (fh < 0)
        return 0;
    string l;
    while ((l = fgets(fh)) && rb_n < RB_MAX) {
        if (tokenize(l) < 10 || argv(0) != "row")
            continue;
        if (argv(1) != slug || stof(argv(2)) != rev || stof(argv(3)) != cls)
            continue;
        float k = rb_n++;
        rb_rank[k] = stof(argv(4));
        rb_tfl[k] = strzone(argv(5));
        rb_name[k] = strzone(uri_unescape(argv(6)));
        rb_us[k] = stoi(argv(7));
        rb_stem[k] = strzone(argv(9));
        rb_ncp[k] = min(stof(argv(10)), RACE_MAX_CP);
        for (float i = 0; i < rb_ncp[k]; i++)
            rb_split[k * RACE_MAX_CP + i] = stoi(argv(11 + i));
    }
    fclose(fh);
    return rb_n;
}

// The board row of rank r, or -1.
float RG_BoardRow(float rank) {
    for (float i = 0; i < rb_n; i++)
        if (rb_rank[i] == rank)
            return i;
    return -1;
}

// The gold row (rank 1) of the board being raced, for the +/- and the
// provisional verdict.
string rg_stem, rg_name;
int rg_time_us;
float rg_class;
float rg_found, rg_ncp;
int rg_split[RACE_MAX_CP];
string race_mirror_gen;

static void RG_SetGold(float row, float cls) {
    if (rg_stem) strunzone(rg_stem);
    if (rg_name) strunzone(rg_name);
    rg_stem = rg_name = string_null;
    rg_time_us = 0;
    rg_found = rg_ncp = 0;
    if (row < 0)
        return;
    rg_name = strzone(rb_name[row]);
    rg_stem = strzone(rb_stem[row]);
    rg_time_us = rb_us[row];
    rg_class = cls;
    rg_ncp = rb_ncp[row];
    for (float i = 0; i < rg_ncp; i++)
        rg_split[i] = rb_split[row * RACE_MAX_CP + i];
    rg_found = TRUE;
}

// The rank-1 row for (course, rev, class); TRUE when there is one.
float RG_FindRow(string slug, float rev, float cls) {
    RG_ReadBoard(slug, rev, cls);
    RG_SetGold(RG_BoardRow(1), cls);
    return rg_found;
}

// ---------------------------------------------------------------- PB rows
// The PB of every connected viewer on the board, from pbs.txt in one pass:
//   pb <tfl_id> <course> <rev> <class> <time_us> <stem> <ncp> <split_us>...
.int race_pb_us;                    // 0: none mirrored
.string race_pb_stem, race_pb_spl;  // its splits as tokens
.float race_pb_ncp;

static void RG_ClearPB(entity v) {
    v.race_pb_us = 0;
    v.race_pb_ncp = 0;
    if (v.race_pb_stem) strunzone(v.race_pb_stem);
    if (v.race_pb_spl) strunzone(v.race_pb_spl);
    v.race_pb_stem = v.race_pb_spl = string_null;
}

static float RG_IsViewer(entity v) {
    return (v.flags & FL_CLIENT) && v.tfl_id != "";
}

// only: one viewer, or world for every connected one.
void RG_LoadPBs(string slug, float rev, float cls, entity only) {
    entity v;
    for (v = nextent(world); v; v = nextent(v))
        if ((v.flags & FL_CLIENT) && (!only || v == only))
            RG_ClearPB(v);
    filestream fh = RG_OpenBoardFile("pbs.txt");
    if (fh < 0)
        return;
    string l;
    while ((l = fgets(fh))) {
        float n = tokenize(l);
        if (n < 8 || argv(0) != "pb")
            continue;
        if (argv(2) != slug || stof(argv(3)) != rev || stof(argv(4)) != cls)
            continue;
        string id = argv(1);
        for (v = nextent(world); v; v = nextent(v)) {
            if (!RG_IsViewer(v) || (only && v != only) || v.tfl_id != id)
                continue;
            int t = stoi(argv(5));
            if (v.race_pb_us && t >= v.race_pb_us)
                continue;
            RG_ClearPB(v);
            v.race_pb_us = t;
            v.race_pb_stem = strzone(argv(6));
            v.race_pb_ncp = min(stof(argv(7)), RACE_MAX_CP);
            string spl = "";
            for (float i = 0; i < v.race_pb_ncp && 8 + i < n; i++)
                spl = strcat(spl, i ? " " : "", argv(8 + i));
            v.race_pb_spl = strzone(spl);
        }
    }
    fclose(fh);
}

// The mirrored PB of a player on a board, or -1 (pbs.txt).
int RG_MirroredPB(string tfl_id, string slug, float rev, float cls) {
    filestream fh = RG_OpenBoardFile("pbs.txt");
    if (fh < 0)
        return -1;
    string l;
    int best = -1;
    while ((l = fgets(fh))) {
        if (tokenize(l) < 6 || argv(0) != "pb")
            continue;
        if (argv(1) != tfl_id || argv(2) != slug || stof(argv(3)) != rev || stof(argv(4)) != cls)
            continue;
        int t = stoi(argv(5));
        if (best < 0 || t < best)
            best = t;
    }
    fclose(fh);
    return best;
}

// The provisional rank a time would take among the board's PB rows (9.5):
// one more than the other players' PBs that are faster.  0 without a mirror.
float RG_ProvisionalRank(string tfl_id, string slug, float rev, float cls, int t_us) {
    filestream fh = RG_OpenBoardFile("pbs.txt");
    if (fh < 0)
        return 0;
    string l;
    float rank = 1;
    while ((l = fgets(fh))) {
        if (tokenize(l) < 6 || argv(0) != "pb")
            continue;
        if (argv(1) == tfl_id || argv(2) != slug || stof(argv(3)) != rev || stof(argv(4)) != cls)
            continue;
        if (stoi(argv(5)) <= t_us)
            rank++;
    }
    fclose(fh);
    return rank;
}

// ---------------------------------------------------------------- gold path
// The gold run's whole path, for the live +/- (race-design.md 6.6): run time
// and origin per player sample, decoded once at RG_Start.  Too long a trace
// gets no path (and so no live delta).
const float RGP_MAX = 8192;
static float *rgp_t;
static vector *rgp_o;
float rgp_n;
static float rgp_idx;           // last matched sample

// Per sample, for the off-route estimate: which leg (checkpoints taken so
// far) and the closest gold had come to that leg's checkpoint by then.
static float *rgp_leg;
static float *rgp_env;
vector rgp_target[RACE_MAX_CP];  // the course's checkpoints, set before RG_PathLegs

static void RGP_Free() {
    if (rgp_t)
        memfree(rgp_t);
    if (rgp_o)
        memfree(rgp_o);
    if (rgp_leg)
        memfree(rgp_leg);
    if (rgp_env)
        memfree(rgp_env);
    rgp_t = rgp_leg = rgp_env = __NULL__;
    rgp_o = __NULL__;
    rgp_n = rgp_idx = 0;
}

// Where a row's run ends in its trace: after the first sample at or past the
// row's time.  That is where the trace of the row's own course ends; a nested
// course's row (6.7) shares its primary's longer trace and stops there too,
// ghost, projectiles and gold path alike.
static float RG_PastTime(int time_us, float t_ms) {
    return time_us > 0 && t_ms * 1000 >= time_us;
}

// One pass over the gold trace: the path, and the splits when the index row
// carried none -- c records (7.2) for the trace's own course, C records for a
// nested one.
static void RG_LoadGold(string slug, float rev) {
    RGP_Free();
    filestream fh = fopen(RG_TraceFile(rg_stem), FILE_READ);
    if (fh < 0)
        return;
    rgp_t = memalloc(sizeof(float) * RGP_MAX);
    rgp_o = memalloc(sizeof(vector) * RGP_MAX);
    RTL_State *rs = memalloc(sizeof(RTL_State));
    float want_splits = !rg_ncp;
    float own = TRUE, over = FALSE;
    string l;
    while ((l = fgets(fh))) {
        float k = RTL_Parse(rs, l);
        if (k == RTL_KEY && argv(1) == "course") {
            own = (argv(2) == slug);
        } else if (k == RTL_SPLIT && want_splits && own) {
            float cp = stof(argv(2));
            if (cp >= 0 && cp < RACE_MAX_CP) {
                rg_split[cp] = stoi(argv(4));
                rg_ncp = max(rg_ncp, cp + 1);
            }
        } else if (k == RTL_NSPLIT && want_splits && !own && argv(2) == slug && stof(argv(3)) == rev) {
            float ncp = stof(argv(4));
            if (ncp >= 0 && ncp < RACE_MAX_CP) {
                rg_split[ncp] = stoi(argv(5));
                rg_ncp = max(rg_ncp, ncp + 1);
            }
        } else if (k == RTL_SAMPLE) {
            if (rgp_n >= RGP_MAX) {
                over = TRUE;
            } else {
                rgp_t[rgp_n] = rs->t;
                rgp_o[rgp_n] = RTL_Origin(rs);
                rgp_n++;
            }
            if (RG_PastTime(rg_time_us, rs->t))
                break;
        }
    }
    memfree(rs);
    fclose(fh);
    if (over || rgp_n < 2) {
        if (over)
            race_log("race: gold path %s over %d samples, no live delta\n", rg_stem, RGP_MAX);
        RGP_Free();
    }
}

static float rgp_gt;            // gold time matched so far: never goes back
static float rgp_ms;            // racer run time at that match
static float rgp_cur_leg, rgp_cur, rgp_mymin;

void RG_PathRestart() {
    rgp_idx = rgp_gt = rgp_ms = 0;
    rgp_cur_leg = -1;
}

// After RG_Start, with rgp_target[] holding the course's ncp checkpoints:
// split the gold path into legs at its own split times, and for each sample
// the nearest gold had yet come to its leg's checkpoint (non-increasing
// within a leg).
void RG_PathLegs(float ncp) {
    if (rgp_leg)
        memfree(rgp_leg);
    if (rgp_env)
        memfree(rgp_env);
    rgp_leg = rgp_env = __NULL__;
    if (rgp_n < 2 || ncp < 1 || rg_ncp < ncp)
        return;
    rgp_leg = memalloc(sizeof(float) * rgp_n);
    rgp_env = memalloc(sizeof(float) * rgp_n);
    float leg = 0, m = 0;
    for (float i = 0; i < rgp_n; i++) {
        while (leg < ncp - 1 && rgp_t[i] * 1000 > rg_split[leg]) {
            leg++;
            m = 0;
        }
        float d = vlen(rgp_o[i] - rgp_target[leg]);
        m = (m == 0 || d < m) ? d : m;
        rgp_leg[i] = leg;
        rgp_env[i] = m;
    }
}

// A checkpoint: gold's own split there is the exact match, so the live
// value carries on from the exact one.
void RG_PathSync(float gold_ms) {
    rgp_gt = max(rgp_gt, gold_ms);
    while (rgp_idx + 2 < rgp_n && rgp_t[rgp_idx + 1] <= rgp_gt)
        rgp_idx++;
}

// The gold run's time at the racer's progress, for the live +/- (6.6).
//
// On gold's route: the nearest point of gold's path, sought only on the
// stretch close in gold time to the progress so far, never on a far leg that
// happens to pass nearby (the cap route comes back along the way it went).
// Off it (further than `far`): the first moment gold came as close to this
// leg's checkpoint as the racer has, a route-independent measure of progress.
// Progress never goes back and runs at most RGP_RATE times the racer's clock,
// so the +/- moves continuously, and at a checkpoint it meets the exact
// split difference.  -1 with no path.
const float RGP_RATE = 4;
const float RGP_SLACK_MS = 30;
float RG_GoldTimeAt(vector org, float far, float now_ms, float leg) {
    if (rgp_n < 2)
        return -1;
    float limit = rgp_gt + max(now_ms - rgp_ms, 0) * RGP_RATE + RGP_SLACK_MS;
    rgp_ms = now_ms;

    // The off-route measure is kept up to date on and off the route.
    float est_env = -1;
    if (rgp_env && leg < RACE_MAX_CP) {
        if (leg != rgp_cur_leg) {
            rgp_cur_leg = leg;
            rgp_mymin = -1;
            rgp_cur = 0;
            while (rgp_cur < rgp_n - 1 && rgp_leg[rgp_cur] < leg)
                rgp_cur++;
        }
        float dm = vlen(org - rgp_target[leg]);
        rgp_mymin = (rgp_mymin < 0 || dm < rgp_mymin) ? dm : rgp_mymin;
        while (rgp_cur < rgp_n - 1 && rgp_leg[rgp_cur] == leg && rgp_env[rgp_cur] > rgp_mymin)
            rgp_cur++;
        est_env = rgp_t[rgp_cur];
    }

    float best = -1, best_d = 0, best_t = 0;
    for (float i = rgp_idx; i < rgp_n - 1; i++) {
        if (i > rgp_idx && rgp_t[i] > limit)
            break;
        vector a = rgp_o[i], b = rgp_o[i + 1];
        vector ab = b - a;
        float len2 = ab * ab;
        float u = len2 > 0 ? bound(0, ((org - a) * ab) / len2, 1) : 0;
        float d = vlen(org - (a + ab * u));
        if (best < 0 || d < best_d) {
            best = i;
            best_d = d;
            best_t = rgp_t[i] + (rgp_t[i + 1] - rgp_t[i]) * u;
        }
    }
    float est;
    if (best >= 0 && best_d <= far) {
        est = best_t;
        rgp_idx = best;
    } else if (est_env >= 0) {
        est = est_env;
    } else {
        return rgp_gt;
    }
    rgp_gt = max(rgp_gt, min(est, limit));
    while (rgp_idx + 2 < rgp_n && rgp_t[rgp_idx + 1] <= rgp_gt)
        rgp_idx++;
    return rgp_gt;
}

// ---------------------------------------------------------------- who sees what
// A client running this mod's CSQC, which draws ghosts and reads MSG_RACE.
// Players advertise prediction bits; a spectator's CSQC advertises nothing
// (fo_wpp_status 0), so the engine's csqcactive decides.  qwbot parses its
// CSQC entity stream exactly, knows projectiles only, and advertises the
// journal alone (CSQC_JOURNAL): never.
float RG_RunsCSQC(entity v) {
    // Any bit but the journal: a player waiting as an observer advertises
    // movement and door prediction but not weapon prediction.
    if (v.fo_wpp_status & ~CSQC_JOURNAL)
        return TRUE;
    return !v.fo_wpp_status && infokeyf(v, INFOKEY_P_CSQCACTIVE);
}

// The engine calls a send function every frame for an entity a viewer does
// not have (8.4), so a refusal is a mask test and nothing more.
static float RG_Sees(entity viewer, entity g) {
    if (!(viewer.race_see & (1 << g.cnt)))
        return FALSE;
    return !g.owner || g.owner == viewer;
}

float RGQ_Send(entity viewer, float sf) {
    entity g = self.rgq_ghost;
    if (!g || !RG_Sees(viewer, g) || !RG_RunsCSQC(viewer))
        return FALSE;
    RG_Reader *r = g.rg_r;
    // A viewer new to the entity is sent every flag: only what exists.
    sf &= RGQ_INIT | RGQ_MOVE | RGQ_END;
    if (!self.rgq_n)
        sf &= ~RGQ_MOVE;
    if (!self.rgq_ended)
        sf &= ~RGQ_END;
    WriteByte(MSG_ENTITY, ENT_RACEGHOSTPROJ);
    WriteByte(MSG_ENTITY, sf);
    if (sf & RGQ_INIT) {
        WriteByte(MSG_ENTITY, g.cnt);
        WriteByte(MSG_ENTITY, self.rgq_type);
        WriteByte(MSG_ENTITY, self.rgq_gren);
        WriteLong(MSG_ENTITY, self.rgq_t0);
        WriteCoord(MSG_ENTITY, self.rgq_o0_x);
        WriteCoord(MSG_ENTITY, self.rgq_o0_y);
        WriteCoord(MSG_ENTITY, self.rgq_o0_z);
        WriteCoord(MSG_ENTITY, self.rgq_v0_x);
        WriteCoord(MSG_ENTITY, self.rgq_v0_y);
        WriteCoord(MSG_ENTITY, self.rgq_v0_z);
    }
    if (sf & RGQ_MOVE) {
        WriteByte(MSG_ENTITY, self.rgq_n);
        for (float i = 0; i < self.rgq_n; i++) {
            float k = self.rgq_slot * RGQ_NMOVE + i;
            WriteLong(MSG_ENTITY, r->qmt[k]);
            vector mo = r->qmo[k], mv = r->qmv[k];
            WriteCoord(MSG_ENTITY, mo_x);
            WriteCoord(MSG_ENTITY, mo_y);
            WriteCoord(MSG_ENTITY, mo_z);
            WriteCoord(MSG_ENTITY, mv_x);
            WriteCoord(MSG_ENTITY, mv_y);
            WriteCoord(MSG_ENTITY, mv_z);
        }
    }
    if (sf & RGQ_END) {
        WriteLong(MSG_ENTITY, self.rgq_tend);
        WriteCoord(MSG_ENTITY, self.rgq_oend_x);
        WriteCoord(MSG_ENTITY, self.rgq_oend_y);
        WriteCoord(MSG_ENTITY, self.rgq_oend_z);
        WriteByte(MSG_ENTITY, self.rgq_how);
    }
    return TRUE;
}

static float RGQ_Find(RG_Reader *r, float eid) {
    for (float s = 0; s < RGQ_MAX; s++)
        if (r->qe[s] && r->qeid[s] == eid)
            return s;
    return -1;
}

static void RGQ_Remove(RG_Reader *r, float s) {
    entity e = r->qe[s];
    if (e)
        remove(e);
    r->qe[s] = world;
}

static void RGQ_RemoveAll(RG_Reader *r) {
    for (float s = 0; s < RGQ_MAX; s++)
        RGQ_Remove(r, s);
}

// n <t> <eid> <type> <x> <y> <z> <vx> <vy> <vz> [<gren_type>]
static void RGQ_Spawn(entity g) {
    RG_Reader *r = g.rg_r;
    float s = 0;
    while (s < RGQ_MAX && r->qe[s])
        s++;
    if (s >= RGQ_MAX)
        return;
    float type = RTL_LocalType(r->rs, stof(argv(3)));
    if (!type)
        return;
    entity e = spawn();
    e.classname = "race_ghost_proj";
    e.rgq_ghost = g;
    e.cnt = g.cnt;
    e.rgq_slot = s;
    e.rgq_t0 = stof(argv(1));
    e.rgq_type = type;
    e.rgq_o0 = RTL_Arg3(4, 1 / 8);
    e.rgq_v0 = RTL_Arg3(7, 1);
    RTL_State *rs = r->rs;
    e.rgq_gren = rs->tokens >= 11 ? stof(argv(10)) : 0;
    e.SendEntity = RGQ_Send;
    e.pvsflags = PVSF_IGNOREPVS;
    e.dimension_seen = 16777215;
    setorigin(e, e.rgq_o0);
    e.SendFlags = RGQ_INIT;
    r->qe[s] = e;
    r->qeid[s] = stof(argv(2));
}

// b <t> <eid> <x> <y> <z> <vx> <vy> <vz>
static void RGQ_Course(RG_Reader *r) {
    float s = RGQ_Find(r, stof(argv(2)));
    if (s < 0)
        return;
    entity e = r->qe[s];
    float base = s * RGQ_NMOVE;
    if (e.rgq_n == RGQ_NMOVE) {
        for (float i = 1; i < RGQ_NMOVE; i++) {
            r->qmt[base + i - 1] = r->qmt[base + i];
            r->qmo[base + i - 1] = r->qmo[base + i];
            r->qmv[base + i - 1] = r->qmv[base + i];
        }
        e.rgq_n--;
    }
    float k = base + e.rgq_n;
    r->qmt[k] = stof(argv(1));
    r->qmo[k] = RTL_Arg3(3, 1 / 8);
    r->qmv[k] = RTL_Arg3(6, 1);
    e.rgq_n++;
    setorigin(e, r->qmo[k]);
    e.SendFlags |= RGQ_MOVE;
}

static void RGQ_End(entity e, float t, vector o, float how) {
    if (e.rgq_ended)
        return;
    e.rgq_ended = TRUE;
    e.rgq_tend = t;
    e.rgq_oend = o;
    e.rgq_how = how;
    setorigin(e, o);
    e.SendFlags |= RGQ_END;
}

// d <t> <eid> <x> <y> <z> <how>
static void RGQ_Gone(RG_Reader *r) {
    float s = RGQ_Find(r, stof(argv(2)));
    if (s >= 0)
        RGQ_End(r->qe[s], stof(argv(1)), RTL_Arg3(3, 1 / 8), stof(argv(6)));
}

// The trace's end: whatever it still had in flight goes with it.
static void RGQ_EndAll(RG_Reader *r, float t) {
    for (float s = 0; s < RGQ_MAX; s++) {
        entity e = r->qe[s];
        if (e)
            RGQ_End(e, t, e.origin, 0);
    }
}

// Each frame: drop the ones whose end is well behind the ghost's clock.
static void RGQ_Frame(RG_Reader *r) {
    for (float s = 0; s < RGQ_MAX; s++) {
        entity e = r->qe[s];
        if (e && e.rgq_ended && r->clock > e.rgq_tend + RG_LEAD_MS + RGQ_LINGER_MS)
            RGQ_Remove(r, s);
    }
}

// ---------------------------------------------------------------- reading
// Parse lines until the next player sample; FALSE at the end.  A reader skips
// a letter it does not know (7.2).
static float RG_ReadNext(entity g) {
    RG_Reader *r = g.rg_r;
    if (RG_PastTime(g.rg_gus, r->t)) {
        RGQ_EndAll(r, r->t);
        r->done = TRUE;
        return FALSE;
    }
    string l;
    while (r->fh >= 0 && (l = fgets(r->fh))) {
        switch (RTL_Parse(r->rs, l)) {
            case RTL_SAMPLE:
                return TRUE;
            case RTL_SPAWN:
                RGQ_Spawn(g);
                break;
            case RTL_COURSE:
                RGQ_Course(r);
                break;
            case RTL_GONE:
                RGQ_Gone(r);
                break;
            case RTL_EVENT:
                if (stof(argv(2)) == RTL_EV_HEALTH) {
                    r->has_hp = TRUE;
                    r->hp = stof(argv(3));
                    r->ap = stof(argv(4));
                }
                break;
            case RTL_END:
                RTL_State *rs = r->rs;
                RGQ_EndAll(r, rs->tokens >= 2 ? stof(argv(1)) : r->t);
                r->done = TRUE;
                return FALSE;
        }
    }
    r->done = TRUE;
    return FALSE;
}

// The showcase's paths: the samples read so far this pass, for its bodies
// (race.qc), which have to be where the ghosts are drawn, RG_LEAD_MS behind
// the read.  The showcase has one, its gold; the race view one per run it
// lists.  Each a ring: the lead is far shorter than it.
const float RGS_N = 256;
const float RGS_PATHS = 4;      // qwtf-logs Race::View::MAX_RUNS
static float rgs_t[RGS_PATHS * RGS_N], rgs_fl[RGS_PATHS * RGS_N], rgs_yaw[RGS_PATHS * RGS_N];
static vector rgs_o[RGS_PATHS * RGS_N];
static float rgs_n[RGS_PATHS];
static entity rgs_ghost[RGS_PATHS];
float rgs_npaths;
.float rg_path;                 // 1 + the path this ghost fills; 0 for none

static float RGS_I(float p, float i) { return p * RGS_N + i % RGS_N; }

// Path p's ghost (world when there is none) and its class.
entity RG_PathGhost(float p) { return (p >= 0 && p < rgs_npaths) ? rgs_ghost[p] : world; }

// Where path p's ghost is at run time ms, between the samples around it;
// `jumped` when a discontinuity (a teleport) lies after `since`.  FALSE with
// no sample at or before ms still in the ring.
float RG_ShowAt(float p, float since, float ms, __out vector o, __out float jumped) {
    jumped = FALSE;
    float n = rgs_n[p];
    if (!n)
        return FALSE;
    float i = n - 1;
    float oldest = max(0, n - RGS_N);
    while (i > oldest && rgs_t[RGS_I(p, i)] > ms) {
        if ((rgs_fl[RGS_I(p, i)] & RTL_FL_DISCONT) && rgs_t[RGS_I(p, i)] > since)
            jumped = TRUE;
        i--;
    }
    float a = RGS_I(p, i);
    if (rgs_t[a] > ms)
        return FALSE;
    if ((rgs_fl[a] & RTL_FL_DISCONT) && rgs_t[a] > since)
        jumped = TRUE;
    o = rgs_o[a];
    if (i + 1 < n) {
        float b = RGS_I(p, i + 1);
        if (!(rgs_fl[b] & RTL_FL_DISCONT) && rgs_t[b] > rgs_t[a])
            o += (rgs_o[b] - rgs_o[a]) * ((ms - rgs_t[a]) / (rgs_t[b] - rgs_t[a]));
    }
    return TRUE;
}

// The ring index of path p's first sample after `since`.
float RG_ShowFirst(float p, float since) {
    float i = rgs_n[p], oldest = max(0, rgs_n[p] - RGS_N);
    while (i > oldest && rgs_t[RGS_I(p, i - 1)] > since)
        i--;
    return i;
}

// Sample i of path p, if it is in the ring and at or before ms; `disc` when a
// discontinuity (a teleport) leads into it.
float RG_ShowSample(float p, float i, float ms, __out vector o, __out float disc) {
    if (i >= rgs_n[p] || i < rgs_n[p] - RGS_N || rgs_t[RGS_I(p, i)] > ms)
        return FALSE;
    o = rgs_o[RGS_I(p, i)];
    disc = rgs_fl[RGS_I(p, i)] & RTL_FL_DISCONT;
    return TRUE;
}

// Sample i of path p's run time (ms); 0 when it has left the ring.
float RG_ShowTime(float p, float i) {
    if (i < 0 || i >= rgs_n[p] || i < rgs_n[p] - RGS_N)
        return 0;
    return rgs_t[RGS_I(p, i)];
}

// Sample i of path p's yaw in degrees; 0 when it has left the ring.
float RG_ShowYaw(float p, float i) {
    if (i < 0 || i >= rgs_n[p] || i < rgs_n[p] - RGS_N)
        return 0;
    return rgs_yaw[RGS_I(p, i)];
}

static void RGS_Push(float p, RG_Reader *r) {
    float k = RGS_I(p, rgs_n[p]);
    rgs_t[k] = r->t;
    rgs_fl[k] = r->fl;
    rgs_yaw[k] = r->yaw * (360 / 65536);
    rgs_o[k] = [r->x, r->y, r->z] * (1 / 8);
    rgs_n[p]++;
}

// Ghost g fills the next path, from its t = 0 pose (RG_Open applied it).
static void RGS_Add(entity g) {
    if (rgs_npaths >= RGS_PATHS)
        return;
    float p = rgs_npaths++;
    rgs_ghost[p] = g;
    rgs_n[p] = 0;
    g.rg_path = p + 1;
    RGS_Push(p, g.rg_r);
}

static void RG_Apply(entity g) {
    RG_Reader *r = g.rg_r;
    RTL_State *s = r->rs;
    r->t = s->t; r->x = s->x; r->y = s->y; r->z = s->z;
    r->p = s->p; r->yaw = s->yaw; r->fl = s->fl;
    r->have_next = FALSE;
    if (g.rg_path)
        RGS_Push(g.rg_path - 1, r);
    float k = r->seq % RG_NSEND;
    r->seq++;
    r->st[k] = r->t; r->sx[k] = r->x; r->sy[k] = r->y; r->sz[k] = r->z;
    r->sp[k] = r->p; r->syaw[k] = r->yaw; r->sfl[k] = r->fl;
    // A sample carries the health and armour when they changed, and every
    // RG_NSEND samples, so a viewer who joins mid-run has them within a ring.
    if (r->has_hp && (k == 0 || r->hp != r->sent_hp || r->ap != r->sent_ap)) {
        r->sfl[k] |= RTL_FL_WIRE_HEALTH;
        r->shp[k] = r->hp;
        r->sap[k] = r->ap;
        r->sent_hp = r->hp;
        r->sent_ap = r->ap;
    }
    g.SendFlags |= RG_SLOT0 << k;
}

// INIT carries `mine`, per viewer: a podium run that is the viewer's own PB
// is not duplicated as a personal ghost, it is tagged as theirs (8.1).
float RG_Send(entity viewer, float changed) {
    float sf = changed;
    if (!RG_Sees(viewer, self) || !RG_RunsCSQC(viewer))
        return FALSE;
    RG_Reader *r = self.rg_r;
    // The slots this viewer is missing, oldest first.  A slot raised for a
    // sample since overwritten sends its newer one, which is pending anyway.
    float first = max(r->seq - RG_NSEND, 0), n = 0;
    for (float q = first; q < r->seq; q++)
        if (sf & (RG_SLOT0 << (q % RG_NSEND)))
            n++;
    sf &= RG_INIT | RG_END;
    if (n)
        sf |= RG_SAMPLE;
    WriteByte(MSG_ENTITY, ENT_RACEGHOST);
    WriteByte(MSG_ENTITY, sf);
    if (sf & RG_INIT) {
        WriteByte(MSG_ENTITY, self.cnt);
        WriteByte(MSG_ENTITY, self.rg_gclass);
        WriteString(MSG_ENTITY, self.rg_gname);
        WriteInt(MSG_ENTITY, self.rg_gus);
        WriteByte(MSG_ENTITY, self.race_gen);
        WriteString(MSG_ENTITY, rg_flag_model);
        WriteByte(MSG_ENTITY, rg_flag_skin);
        WriteByte(MSG_ENTITY, (viewer.tfl_id != "" && viewer.tfl_id == self.rg_gtfl));
    }
    if (sf & RG_SAMPLE) {
        WriteByte(MSG_ENTITY, n);
        for (float q = first; q < r->seq; q++) {
            float i = q % RG_NSEND;
            if (!(changed & (RG_SLOT0 << i)))
                continue;
            WriteLong(MSG_ENTITY, r->st[i]);
            WriteCoord(MSG_ENTITY, r->sx[i] / 8);
            WriteCoord(MSG_ENTITY, r->sy[i] / 8);
            WriteCoord(MSG_ENTITY, r->sz[i] / 8);
            WriteShort(MSG_ENTITY, r->sp[i]);
            WriteShort(MSG_ENTITY, r->syaw[i] >= 32768 ? r->syaw[i] - 65536 : r->syaw[i]);
            WriteByte(MSG_ENTITY, r->sfl[i]);
            if (r->sfl[i] & RTL_FL_WIRE_HEALTH) {
                WriteShort(MSG_ENTITY, r->shp[i]);
                WriteShort(MSG_ENTITY, r->sap[i]);
            }
        }
    }
    if (sf & RG_END)
        WriteLong(MSG_ENTITY, r->t);
    return TRUE;
}

static void RG_Close(entity g) {
    RG_Reader *r = g.rg_r;
    if (r) {
        RGQ_RemoveAll(r);
        if (r->fh >= 0)
            fclose(r->fh);
        memfree(r->rs);
        memfree(r);
        g.rg_r = __NULL__;
    }
    if (g.rg_gname) strunzone(g.rg_gname);
    if (g.rg_gtfl) strunzone(g.rg_gtfl);
    if (g.rg_gstem) strunzone(g.rg_gstem);
    remove(g);
}

static void RG_Unlist(float i) {
    for (float j = i + 1; j < rg_nghost; j++)
        rg_ghost[j - 1] = rg_ghost[j];
    rg_nghost--;
    rg_ghost[rg_nghost] = world;
}

// A ghost from in/<map>/g_<stem>.rtl (RG_TraceFile), at its t = 0 pose.  Missing file or a
// bad header: no ghost (8.2), world.
static entity RG_Open(float slot, string stem, string name, string tfl, int time_us, float cls, float gen,
                      entity own) {
    if (rg_nghost >= RG_MAX)
        return world;
    filestream fh = fopen(RG_TraceFile(stem), FILE_READ);
    if (fh < 0) {
        race_log("race: ghost %s not mirrored\n", stem);
        return world;
    }
    if (strtrim(fgets(fh)) != "rtl 1") {
        race_log("race: ghost %s is not rtl 1\n", stem);
        fclose(fh);
        return world;
    }
    entity g = spawn();
    g.classname = "race_ghost";
    g.cnt = slot;
    g.owner = own;
    g.race_gen = gen;
    g.rg_gname = strzone(name);
    g.rg_gtfl = strzone(tfl);
    g.rg_gstem = strzone(stem);
    g.rg_gus = time_us;
    g.rg_gclass = cls;
    RG_Reader *r = memalloc(sizeof(RG_Reader));
    r->rs = memalloc(sizeof(RTL_State));
    r->fh = fh;
    for (float s = 0; s < RGQ_MAX; s++)
        r->qe[s] = world;
    g.rg_r = r;
    if (!RG_ReadNext(g)) {
        RG_Close(g);
        return world;
    }
    RG_Apply(g);   // the t = 0 pose: shown until the start
    g.SendEntity = RG_Send;
    g.pvsflags = PVSF_IGNOREPVS;
    // Without it nothing is networked in this mod (P4; DoorNet does the same).
    g.dimension_seen = 16777215;
    setorigin(g, [r->x, r->y, r->z] * (1 / 8));
    g.SendFlags = RG_INIT | RG_SLOTS;
    rg_ghost[rg_nghost++] = g;
    return g;
}

void RG_Stop() {
    RGP_Free();
    rgs_npaths = 0;
    while (rg_nghost > 0) {
        entity g = rg_ghost[rg_nghost - 1];
        RG_Unlist(rg_nghost - 1);
        RG_Close(g);
    }
}

float RG_Any() { return rg_nghost > 0; }

// The board being raced, while ghosts play: a spectator turning on their
// own ghost mid-run gets it at the run's clock.
static string rg_slug;
static float rg_rev, rg_cls, rg_gen, rg_show;
static float rg_target;         // the read clock, as of the last RG_Frame
static entity rg_racer;         // whose run the ghosts follow; world for the showcase

static entity RG_Personal(entity v) {
    for (float i = 0; i < rg_nghost; i++)
        if (rg_ghost[i].owner == v)
            return rg_ghost[i];
    return world;
}

static float RG_NumPersonal() {
    float n = 0;
    for (float i = 0; i < rg_nghost; i++)
        if (rg_ghost[i].owner)
            n++;
    return n;
}

// A viewer's PB is a podium row: that ghost is tagged as theirs instead.
static float RG_PodiumHas(string tfl) {
    for (float i = 0; i < rg_nghost; i++)
        if (!rg_ghost[i].owner && rg_ghost[i].rg_gtfl == tfl)
            return TRUE;
    return FALSE;
}

static void RG_Read(entity g, float budget);

// The personal ghost of viewer v, when they want one and have a PB.
static entity RG_OpenPersonal(entity v, float racer) {
    if (!(v.race_see & (1 << RACE_SLOT_PB)) || !v.race_pb_us || v.race_pb_stem == "")
        return world;
    if (RG_Personal(v) || RG_PodiumHas(v.tfl_id))
        return world;
    // At most RACE_PB_GHOSTS besides the racer's own.
    if (!racer && RG_NumPersonal() - (rg_racer && RG_Personal(rg_racer) ? 1 : 0) >= RACE_PB_GHOSTS)
        return world;
    return RG_Open(RACE_SLOT_PB, v.race_pb_stem, v.netname, v.tfl_id, v.race_pb_us, rg_cls, rg_gen, v);
}

static void RG_Begin(string slug, float rev, float cls, float gen, float show) {
    RG_Stop();
    if (rg_slug) strunzone(rg_slug);
    rg_slug = strzone(slug);
    rg_rev = rev;
    rg_cls = cls;
    rg_gen = gen;
    rg_show = show;
    rg_target = 0;
    rg_racer = world;
}

// At RESET: the podium of the board being raced, the gold path for the +/-,
// every viewer's PB row, and the personal ghosts (the racer's first).  TRUE
// when there is a gold ghost.
float RG_Start(string slug, float rev, float cls, float gen, entity racer) {
    RG_Begin(slug, rev, cls, gen, FALSE);
    RG_ReadBoard(slug, rev, cls);
    float gold_row = RG_BoardRow(1);
    RG_SetGold(gold_row, cls);
    if (rg_found) {
        RG_LoadGold(slug, rev);
        // Splits recovered from the trace stand in for a row without them.
        if (!rb_ncp[gold_row])
            for (float i = 0; i < rg_ncp; i++)
                rb_split[gold_row * RACE_MAX_CP + i] = rg_split[i];
        rb_ncp[gold_row] = rg_ncp;
    }
    entity gold = world;
    for (float rank = 1; rank <= 3; rank++) {
        float row = RG_BoardRow(rank);
        if (row < 0)
            continue;
        entity g = RG_Open(rank - 1, rb_stem[row], rb_name[row], rb_tfl[row], rb_us[row], cls, gen, world);
        if (rank == 1)
            gold = g;
    }
    RG_LoadPBs(slug, rev, cls, world);
    rg_racer = racer;
    if (racer)
        RG_OpenPersonal(racer, TRUE);
    for (entity v = nextent(world); v; v = nextent(v))
        if (v != racer && RG_IsViewer(v) && RG_RunsCSQC(v))
            RG_OpenPersonal(v, FALSE);
    return gold != world;
}

// The idle showcase (8.9): the course's best run in the gold slot, which the
// camera follows, with the rest of its class's podium and each viewer's PB
// for whoever has them on.
float RG_StartShow(string slug, float rev, float cls, float gen) {
    RG_Begin(slug, rev, cls, gen, TRUE);
    if (!RG_FindRow(slug, rev, cls))
        return FALSE;
    entity g = RG_Open(RACE_SLOT_GOLD, rg_stem, rg_name, rb_tfl[RG_BoardRow(1)], rg_time_us, cls, gen, world);
    if (!g)
        return FALSE;
    RGS_Add(g);
    for (float rank = 2; rank <= 3; rank++) {
        float row = RG_BoardRow(rank);
        if (row >= 0)
            RG_Open(rank - 1, rb_stem[row], rb_name[row], rb_tfl[row], rb_us[row], cls, gen, world);
    }
    RG_LoadPBs(slug, rev, cls, world);
    for (entity v = nextent(world); v; v = nextent(v))
        if (RG_IsViewer(v) && RG_RunsCSQC(v))
            RG_OpenPersonal(v, FALSE);
    return TRUE;
}

// The race view's showcase: every run raceview/list.txt lists,
//   run <stem> <slot> <class> <time_us> <name, %-encoded> ...
// (RACE VIEW CONTRACT v1), each a path in list order, so the page's run
// index is the path's.  The first is the fastest.  Its class, or 0 when none
// would open.
float RG_StartView(float gen) {
    RG_Begin("", 0, 0, gen, TRUE);
    RG_SetGold(-1, 0);
    filestream fh = fopen("raceview/list.txt", FILE_READ);
    if (fh < 0)
        return 0;
    string l;
    while ((l = fgets(fh))) {
        if (tokenize(l) < 6 || argv(0) != "run")
            continue;
        string stem = argv(1), name = uri_unescape(argv(5));
        float cls = stof(argv(3));
        int us = stoi(argv(4));
        entity g = RG_Open(stof(argv(2)), stem, name, "", us, cls, gen, world);
        if (!g)
            continue;
        RGS_Add(g);
        if (rgs_npaths == 1) {
            rg_stem = strzone(stem);
            rg_name = strzone(name);
            rg_time_us = us;
            rg_class = cls;
        }
    }
    fclose(fh);
    return rgs_npaths ? rg_class : 0;
}

// The longest run among the ghosts playing, in us: the showcase holds its
// end until the last of them is in.
int RG_SlowestUs() {
    int us = 0;
    for (float i = 0; i < rg_nghost; i++)
        us = max(us, rg_ghost[i].rg_gus);
    return us;
}

// Read one ghost up to the clock: at most `budget` samples, so none in the
// window is overwritten unsent; unbounded to catch a new ghost up.
static void RG_Read(entity g, float budget) {
    RG_Reader *r = g.rg_r;
    r->clock = max(r->clock, rg_target);
    RGQ_Frame(r);
    if (r->fh < 0)
        return;
    while (budget-- > 0) {
        if (!r->have_next) {
            if (r->done || !RG_ReadNext(g))
                break;
            r->have_next = TRUE;
        }
        RTL_State *rs = r->rs;
        if (rs->t > r->clock)
            break;
        RG_Apply(g);
    }
    if (r->done && !r->have_next && !(g.SendFlags & RG_END) && r->clock > r->t) {
        g.SendFlags |= RG_END;
        fclose(r->fh);
        r->fh = -1;
    }
    setorigin(g, [r->x, r->y, r->z] * (1 / 8));
}

// Each server frame: read every ghost up to `target` ms of its run clock.  A
// personal ghost goes with its owner.
// The viewer's personal ghost, opened and read up to the run clock, when the
// PB bit is on and there is a run to show it in (8.4).
static void RG_WantPersonal(entity v) {
    if (v.rg_open_wait) {
        v.rg_open_wait = FALSE;
        rg_nwait--;
    }
    if (!(v.race_see & (1 << RACE_SLOT_PB)) || !rg_nghost || RG_Personal(v))
        return;
    if (time < v.rg_open_next) {
        v.rg_open_wait = TRUE;
        rg_nwait++;
        return;
    }
    v.rg_open_next = time + RG_OPEN_GAP;
    RG_LoadPBs(rg_slug, rg_rev, rg_cls, v);
    entity g = RG_OpenPersonal(v, v == rg_racer);
    if (g)
        RG_Read(g, 100000);
}

void RG_Frame(float target) {
    rg_target = max(rg_target, target);
    // The race view reads to the clock whatever it costs the send window:
    // its bodies need every sample, and its frames can be long (a slow
    // browser, sv_gamespeed up to 4).  Its one client is sent every frame.
    float budget = race_view ? 100000 : RG_READ_MAX;
    if (rg_nwait) {
        // Players and spectators are the first maxclients edicts.
        float nc = cvar("maxclients");
        for (float c = 1; c <= nc; c++) {
            entity v = edict_num(c);
            if (v.rg_open_wait && time >= v.rg_open_next)
                RG_WantPersonal(v);
        }
    }
    for (float i = rg_nghost - 1; i >= 0; i--) {
        entity g = rg_ghost[i];
        if (g.owner && !(g.owner.flags & FL_CLIENT)) {
            RG_Unlist(i);
            RG_Close(g);
            continue;
        }
        RG_Read(g, budget);
    }
}

// A race view seek: every ghost read up to `target` at once.  What the client
// misses of it is behind the clock it seeks to.
void RG_CatchUp(float target) {
    rg_target = max(rg_target, target);
    for (float i = 0; i < rg_nghost; i++)
        RG_Read(rg_ghost[i], 100000);
}

// A viewer left: their personal ghost goes now, not at the next frame.
void RG_DropViewer(entity v) {
    if (v.rg_open_wait) {
        v.rg_open_wait = FALSE;
        rg_nwait--;
    }
    for (float i = rg_nghost - 1; i >= 0; i--) {
        entity g = rg_ghost[i];
        if (g.owner == v) {
            RG_Unlist(i);
            RG_Close(g);
        }
    }
}

float RG_DefaultSee(entity v) {
    if (race_view)
        return RACE_SEE_ALL;    // the page's runs, whatever their slots
    return v.is_spectator ? RACE_SEE_SPECTATOR : RACE_SEE_RACER;
}

// cmd ghosts <mask>, -1 for the default.  Hiding needs the unicast resend: an
// entity a client already has is not re-polled until its flags change (P4).
// The personal bit also opens or closes that viewer's own ghost, caught up
// to the run's clock.
void RG_SetSee(entity viewer, float mask) {
    if (mask < 0)
        mask = RG_DefaultSee(viewer);
    viewer.race_see = mask & RACE_SEE_ALL;
    for (float i = 0; i < rg_nghost; i++) {
        entity g = rg_ghost[i];
        setsendneeded(g, [RG_INIT | RG_SLOTS, 0, 0], viewer);
        RG_Reader *r = g.rg_r;
        for (float s = 0; s < RGQ_MAX; s++)
            if (r->qe[s])
                setsendneeded(r->qe[s], [RGQ_INIT | RGQ_MOVE | RGQ_END, 0, 0], viewer);
    }
    if (!(viewer.race_see & (1 << RACE_SLOT_PB)))
        RG_DropViewer(viewer);
    else
        RG_WantPersonal(viewer);
}
