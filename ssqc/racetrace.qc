// Race run trace, RTL v1 (race-design.md 7.2), and the outbox files the
// updater consumes (9.1, 9.5).
//
// One file per run, opened at the release and closed at the finish or abort;
// FTE holds a written file in memory and writes it whole at fclose (P3), so
// nothing ever sees a partial trace.  Player samples are chosen by the
// adaptive sampler of 7.3 (RT_Sample).
//
// Units (7.1): position 1/8 unit, pitch 1/65536 turn signed, yaw 1/65536 turn
// unsigned, time ms on the run clock.

// The adaptive sampler (7.3).  Constants in the integer units of 7.1.
const float RT_BASE_MS = 33;        // base cadence
const float RT_IDLE_MS = 500;       // idle floor
const float RT_RING = 40;           // raw samples held since the last written one
const float RT_POS_EPS = 8;         // 1 unit, per axis
const float RT_ANG_EPS = 127;       // 0.7 degrees, pitch or wrapped yaw

// Traced entity types (7.2): rockets, grenades and incendiary rockets.
float RT_Traced(float type) {
    return (type == FPP_ROCKET || type == FPP_GRENADE || type == FPP_HANDGRENADE ||
            type == FPP_INCENDIARY);
}

const float RT_FL_GROUND = 1, RT_FL_WATER = 2, RT_FL_DEAD = 4, RT_FL_DISCONT = 8, RT_FL_ITEM = 16;

string race_session;            // 8 hex, per map load (P7: hashed, not random() alone)
float race_run_no;              // run counter within the session
string race_server_id;
string race_map;
string race_bsp;                // SHA1 of the BSP, or "" when it cannot be read

static var float rt_fh = -1;
static string rt_stem;          // <session>-<run>
// E, the last sample written, and the newest raw sample.
static float rt_have;
static float rt_et, rt_ex, rt_ey, rt_ez, rt_ep, rt_eyaw, rt_efl;
// c1..ck: the raw samples since E, oldest first.
static float rr_n;
static float rr_t[RT_RING], rr_x[RT_RING], rr_y[RT_RING], rr_z[RT_RING];
static float rr_p[RT_RING], rr_yaw[RT_RING], rr_fl[RT_RING];
static float rt_force;              // a line was written: keep the sample after it
static float rt_hp, rt_ap;          // the health and armour last written (e 10)
float rt_lines, rt_bytes, rt_raw, rt_written;
// Why samples were written: cadence, idle/full, bound, state.
float rt_why_base, rt_why_idle, rt_why_bound, rt_why_state;

// Command-length statistics for the finish keys (msec is one byte).
static float rt_cmd_n, rt_cmd_min, rt_cmd_max;
static float rt_cmd_hist[256];

void Race_SessionInit() {
    if (race_session)
        return;
    // random() is 15 bits seeded from time(0) at process start, so two
    // starts in one second repeat it; hash it with the wall clock, the port,
    // the hostname and the real-time clock.
    string h = digest_hex("SHA1", strftime(FALSE, "%Y%m%dT%H%M%SZ"),
                          cvar_string("sv_port"), cvar_string("hostname"),
                          sprintf("%.6f %.0f %.0f", gettime(1), random() * 32768, random() * 32768),
                          sprintf("%.0f %.0f", random() * 32768, random() * 32768));
    race_session = strzone(substring(h, 0, 8));
}

// The BSP's own bytes, so boards are keyed on the exact map (9.3).
string Race_BspHash() {
    filestream fh = fopen(strcat("maps/", mapname, ".bsp"), FILE_MMAP_READ);
    if (fh < 0)
        return "";
    int len = fsize(fh);
    void *data = (void *)fgets(fh);
    string h = "";
    if (data && len > 0)
        h = digest_ptr("SHA1", data, len);
    fclose(fh);
    return h;
}

static float RT_Q(float v) { return rint(v * 8); }
static float RT_Pitch(float a) { return bound(-16384, rint(a * 65536 / 360), 16383); }
static float RT_Yaw(float a) {
    float y = rint(a * 65536 / 360);
    return y - 65536 * floor(y / 65536);
}

static float RT_Flags(entity p) {
    float fl = 0;
    if (p.flags & FL_ONGROUND)
        fl |= RT_FL_GROUND;
    if (p.waterlevel >= 2)
        fl |= RT_FL_WATER;
    if (p.deadflag)
        fl |= RT_FL_DEAD;
    if (p.items & (IT_KEY1 | IT_KEY2) || p.effects & (EF_RED | EF_BLUE))
        fl |= RT_FL_ITEM;
    return fl;
}

static void RT_Put(string s) {
    if (rt_fh < 0)
        return;
    fputs(rt_fh, s);
    rt_lines++;
    rt_bytes += strlen(s);
}

static void RT_Key(string k, string v) {
    RT_Put(strcat("k ", k, " ", v, "\n"));
}

float RT_IsOpen() { return rt_fh >= 0; }
string RT_Stem() { return rt_stem; }

static void RT_WriteSample(float t, float x, float y, float z, float p, float yaw, float fl, float key) {
    if (key || !rt_have) {
        RT_Put(sprintf("p %d %d %d %d %d %d %d\n", t, x, y, z, p, yaw, fl));
    } else {
        float dyaw = yaw - rt_eyaw;
        if (dyaw > 32767)
            dyaw -= 65536;
        else if (dyaw < -32768)
            dyaw += 65536;
        string q = sprintf("q %d %d %d %d %d %d", t - rt_et, x - rt_ex, y - rt_ey, z - rt_ez,
                           p - rt_ep, dyaw);
        if (fl != rt_efl)
            q = strcat(q, sprintf(" %d", fl));
        RT_Put(strcat(q, "\n"));
    }
    rt_have = TRUE;
    rt_et = t; rt_ex = x; rt_ey = y; rt_ez = z; rt_ep = p; rt_eyaw = yaw; rt_efl = fl;
    rt_written++;
}

// Health and armour as the HUD shows them: whole points, health not below 0.
static float RT_Health(entity p) { return max(0, floor(p.health)); }
static float RT_Armour(entity p) { return max(0, floor(p.armorvalue)); }

// The start keys (7.2).  The trace never carries the login token.
void RT_Open(entity p, float course, string slug, float rev, float limit_ms) {
    if (rt_fh >= 0)
        fclose(rt_fh);
    race_run_no++;
    if (rt_stem)
        strunzone(rt_stem);
    rt_stem = strzone(sprintf("%s-%d", race_session, race_run_no));
    rt_fh = fopen(strcat("race/out/", rt_stem, ".rtl"), FILE_WRITE);
    if (rt_fh < 0) {
        race_log("race: cannot open race/out/%s.rtl\n", rt_stem);
        return;
    }
    rt_lines = rt_bytes = rt_raw = rt_written = 0;
    rt_have = rr_n = rt_force = 0;
    rt_why_base = rt_why_idle = rt_why_bound = rt_why_state = 0;
    rt_cmd_n = rt_cmd_max = 0;
    rt_cmd_min = 256;
    for (float i = 0; i < 256; i++)
        rt_cmd_hist[i] = 0;

    RT_Put("rtl 1\n");
    RT_Key("map", race_map);
    RT_Key("bsp", race_bsp);
    RT_Key("course", slug);
    RT_Key("rev", ftos(rev));
    RT_Key("class", ftos(p.playerclass));
    RT_Key("tfl_id", p.tfl_id);
    RT_Key("name", uri_escape(p.tfl_username != "" ? p.tfl_username : p.netname));
    RT_Key("server", race_server_id);
    RT_Key("session", race_session);
    RT_Key("run", ftos(race_run_no));
    RT_Key("started", strftime(FALSE, "%Y%m%dT%H%M%SZ"));
    RT_Key("gravity", ftos(cvar("sv_gravity")));
    RT_Key("modrev", REV);
    RT_Key("tflver", ftos(TFL_VER));
    RT_Key("world_hash", ws_world_hash);
    RT_Key("reset_ok", ws_reset_ok ? "1" : "0");
    RT_Key("limit_ms", ftos(limit_ms));
    // The entity type table (7.2): the projectiles a ghost carries.
    for (float ty = FPP_FIRST; ty < FPP_FIRST + 16; ty++) {
        if (!RT_Traced(ty))
            continue;
        float ballistic = (FPP_Get(ty)->movetype == MOVETYPE_BOUNCE);
        RT_Put(sprintf("y %d %s %d %d\n", ty, FPP_Name(ty), ballistic, ballistic ? 100 : 0));
    }
    // Before the first sample, so a reader has them with it.
    rt_hp = RT_Health(p);
    rt_ap = RT_Armour(p);
    RT_Put(sprintf("e 0 %d %d %d\n", RTL_EV_HEALTH, rt_hp, rt_ap));
    RT_WriteSample(0, RT_Q(p.origin_x), RT_Q(p.origin_y), RT_Q(p.origin_z),
                   RT_Pitch(p.v_angle_x), RT_Yaw(p.v_angle_y), RT_Flags(p) | RT_FL_DISCONT, TRUE);
}

// One command's length into the statistics.
void RT_Command(float msec) {
    rt_cmd_n++;
    rt_cmd_min = min(rt_cmd_min, msec);
    rt_cmd_max = max(rt_cmd_max, msec);
    rt_cmd_hist[bound(0, msec, 255)] += 1;
}

static float RT_CmdMedian() {
    float half = ceil(rt_cmd_n / 2), acc = 0;
    for (float i = 0; i < 256; i++) {
        acc += rt_cmd_hist[i];
        if (acc >= half)
            return i;
    }
    return 0;
}

static float RT_WrapDiff(float a, float b) {
    float d = a - b;
    d -= 65536 * floor((d + 32768) / 65536);
    return d;
}

// Would dropping c1..c(k-1) and interpolating linearly from E to the sample
// (t,x,y,z,pp,yaw) stay within the bounds at every one of them?
static float RT_LinearOK(float t, float x, float y, float z, float pp, float yaw) {
    float dt = t - rt_et;
    if (dt <= 0)
        return TRUE;
    float dyaw = RT_WrapDiff(yaw, rt_eyaw);
    for (float j = 0; j < rr_n; j++) {
        float u = (rr_t[j] - rt_et) / dt;
        if (fabs(rt_ex + (x - rt_ex) * u - rr_x[j]) > RT_POS_EPS ||
            fabs(rt_ey + (y - rt_ey) * u - rr_y[j]) > RT_POS_EPS ||
            fabs(rt_ez + (z - rt_ez) * u - rr_z[j]) > RT_POS_EPS)
            return FALSE;
        if (fabs(rt_ep + (pp - rt_ep) * u - rr_p[j]) > RT_ANG_EPS ||
            fabs(RT_WrapDiff(rt_eyaw + dyaw * u, rr_yaw[j])) > RT_ANG_EPS)
            return FALSE;
    }
    return TRUE;
}

// Write c(k-1), the newest held sample, as the new E.
static void RT_WriteHeld() {
    if (!rr_n)
        return;
    float j = rr_n - 1;
    if (rr_t[j] > rt_et)
        RT_WriteSample(rr_t[j], rr_x[j], rr_y[j], rr_z[j], rr_p[j], rr_yaw[j], rr_fl[j], FALSE);
    rr_n = 0;
}

// One raw sample per racer command, at its end, stamped with the run clock:
// exact physics at exact times.  `discont`: the command teleported.
static void RT_FlushPending();

void RT_Sample(entity p, float t, float discont) {
    if (rt_fh < 0)
        return;
    rt_raw++;
    // A change of health or armour (e 10), at this command's end: the sample
    // before it is kept, and this one after it (the state rule).
    float hp = RT_Health(p), ap = RT_Armour(p);
    if (hp != rt_hp || ap != rt_ap) {
        RT_FlushPending();
        RT_Put(sprintf("e %d %d %d %d\n", t, RTL_EV_HEALTH, hp, ap));
        rt_hp = hp;
        rt_ap = ap;
    }
    float x = RT_Q(p.origin_x), y = RT_Q(p.origin_y), z = RT_Q(p.origin_z);
    float pp = RT_Pitch(p.v_angle_x), yaw = RT_Yaw(p.v_angle_y), fl = RT_Flags(p);
    if (discont)
        fl |= RT_FL_DISCONT;
    if (t <= rt_et)
        return;   // a zero-length command: nothing new on the run clock

    // State: a change of flags, a teleport, or a line since c(k-1): keep the
    // samples either side of it.
    float prev_fl = rr_n ? rr_fl[rr_n - 1] : rt_efl;
    if (rt_force || discont || (fl & ~RT_FL_DISCONT) != (prev_fl & ~RT_FL_DISCONT)) {
        RT_WriteHeld();
        RT_WriteSample(t, x, y, z, pp, yaw, fl, FALSE);
        rt_why_state++;
        rt_force = FALSE;
        return;
    }
    // Bounds: dropping the held samples would misplace one of them.
    if (rr_n && !RT_LinearOK(t, x, y, z, pp, yaw)) {
        RT_WriteHeld();
        rt_why_bound++;
    }
    float moved = (x != rt_ex || y != rt_ey || z != rt_ez || pp != rt_ep || yaw != rt_eyaw);
    float dt = t - rt_et;
    if (dt >= RT_BASE_MS && moved) {
        RT_WriteSample(t, x, y, z, pp, yaw, fl, FALSE);
        rr_n = 0;
        rt_why_base++;
        return;
    }
    if (dt >= RT_IDLE_MS || rr_n >= RT_RING - 1) {
        RT_WriteSample(t, x, y, z, pp, yaw, fl, FALSE);
        rr_n = 0;
        rt_why_idle++;
        return;
    }
    rr_t[rr_n] = t; rr_x[rr_n] = x; rr_y[rr_n] = y; rr_z[rr_n] = z;
    rr_p[rr_n] = pp; rr_yaw[rr_n] = yaw; rr_fl[rr_n] = fl;
    rr_n++;
}

// Before a split or entity line: the sample before it is kept, and so is the
// one after (the state rule).
static void RT_FlushPending() {
    RT_WriteHeld();
    rt_force = TRUE;
}

void RT_Split(float t_ms, float cp, float lap, int t_us) {
    RT_FlushPending();
    RT_Put(sprintf("c %d %d %d %i\n", t_ms, cp, lap, t_us));
}

// A nested course's split, and its finish at its last one (6.7): the primary's
// trace is the nested run's trace, so its claim is checked against these.
void RT_NestSplit(float t_ms, string slug, float rev, float cp, int t_us) {
    RT_FlushPending();
    RT_Put(sprintf("C %d %s %d %d %i\n", t_ms, slug, rev, cp, t_us));
}

void RT_NestFinish(float t_ms, string slug, float rev, int t_us) {
    RT_Put(sprintf("F %d %s %d %i\n", t_ms, slug, rev, t_us));
}

// ---------------------------------------------------------------- entities
// Projectile life cycle lines (7.2), from the tracker in race.qc.  Each one
// first writes the pending player sample, so the samples either side of a
// shot or a blast are kept (7.3, the state rule).
static string RT_V(vector v, float scale) {
    return sprintf(" %d %d %d", rint(v_x * scale), rint(v_y * scale), rint(v_z * scale));
}

// n <t> <eid> <type> <x> <y> <z> <vx> <vy> <vz> [<gren_type>]
void RT_EntSpawn(float t, float eid, float type, vector o, vector v, float gren_type) {
    if (rt_fh < 0)
        return;
    RT_FlushPending();
    string s = strcat(sprintf("n %d %d %d", t, eid, type), RT_V(o, 8), RT_V(v, 1));
    if (gren_type)
        s = strcat(s, sprintf(" %d", gren_type));
    RT_Put(strcat(s, "\n"));
}

// b <t> <eid> <x> <y> <z> <vx> <vy> <vz>
void RT_EntCourse(float t, float eid, vector o, vector v) {
    if (rt_fh < 0)
        return;
    RT_FlushPending();
    RT_Put(strcat(sprintf("b %d %d", t, eid), RT_V(o, 8), RT_V(v, 1), "\n"));
}

// d <t> <eid> <x> <y> <z> <how>
void RT_EntGone(float t, float eid, vector o, float how) {
    if (rt_fh < 0)
        return;
    RT_FlushPending();
    RT_Put(strcat(sprintf("d %d %d", t, eid), RT_V(o, 8), sprintf(" %d\n", how)));
}

static void RT_WriteFile(string name, string body) {
    filestream fh = fopen(strcat("race/out/", name), FILE_WRITE);
    if (fh < 0) {
        race_log("race: cannot write race/out/%s\n", name);
        return;
    }
    fputs(fh, body);
    fclose(fh);
}

static string RT_JStr(string s) { return strcat("\"", JSON_Escape(s), "\""); }

// The run's end, read once: the primary run's key and claim and every
// nested run's derived from it carry the same second.
static string rt_end_ts, rt_end_iso;
static void RT_StampEnd() {
    if (rt_end_ts) strunzone(rt_end_ts);
    if (rt_end_iso) strunzone(rt_end_iso);
    rt_end_ts = strzone(strftime(FALSE, "%Y%m%dT%H%M%SZ"));
    rt_end_iso = strzone(strftime(FALSE, "%Y-%m-%dT%H:%M:%SZ"));
}

// The claim body (9.5): one document, written whole by QC, posted unchanged
// by the updater.
// A nested run (6.7) names the run it was timed in (derived_from), whose trace
// it shares (s3 key from trace_key), and where in that trace it ends.
// A login id is a JSON number (the web app requires an integer); anything
// else stays a string, which the web app refuses.
static string RT_JId(string id) {
    float n = strlen(id);
    for (float i = 0; i < n; i++)
        if (str2chr(id, i) < 48 || str2chr(id, i) > 57)   // '0'..'9'
            return RT_JStr(id);
    return n ? id : RT_JStr(id);
}

static string RT_ClaimBody(entity p, float trace, string run_key, string slug, float rev,
                           int t_us, int *splits, float nsplit, float ranked,
                           string trace_key = "", string derived = "", int end_us = 0) {
    if (trace_key == "")
        trace_key = run_key;
    string sp = "";
    for (float i = 0; i < nsplit; i++)
        sp = strcat(sp, i ? "," : "", sprintf("%i", splits[i]));
    string b = strcat("{\"v\":1,\"trace\":", trace ? "true" : "false",
                      ",\"run_key\":", RT_JStr(run_key));
    b = strcat(b, ",\"s3_key\":", RT_JStr(strcat("runs/v1/", trace_key, ".rtl")),
               ",\"map\":", RT_JStr(race_map), ",\"bsp_sha1\":", RT_JStr(race_bsp));
    b = strcat(b, ",\"course\":", RT_JStr(slug), sprintf(",\"rev\":%d,\"class\":%d", rev, p.playerclass),
               ",\"tfl_id\":", RT_JId(p.tfl_id));
    b = strcat(b, ",\"name\":", RT_JStr(p.tfl_username != "" ? p.tfl_username : p.netname),
               sprintf(",\"time_us\":%i", t_us), ",\"splits_us\":[", sp, "]");
    b = strcat(b, ",\"finished_at\":", RT_JStr(rt_end_iso),
               ",\"world_hash\":", RT_JStr(ws_world_hash),
               ",\"reset_ok\":", ws_reset_ok ? "true" : "false");
    b = strcat(b, ",\"mod_rev\":", RT_JStr(REV), sprintf(",\"tfl_ver\":%d", TFL_VER),
               sprintf(",\"cmd\":{\"count\":%d,\"msec_min\":%d,\"msec_med\":%d,\"msec_max\":%d}",
                       rt_cmd_n, rt_cmd_n ? rt_cmd_min : 0, RT_CmdMedian(), rt_cmd_max));
    // Connection measurements (4.2) are M2.
    if (derived != "")
        b = strcat(b, ",\"derived_from\":", RT_JStr(derived), sprintf(",\"end_us\":%i", end_us));
    b = strcat(b, ",\"ranked\":", ranked ? "true" : "false", "}\n");
    return b;
}

// The run key (9.3), without the runs/v1/ prefix and .rtl suffix.
static string RT_RunKey(entity p, string slug, float rev, int t_us) {
    string id = p.tfl_id;
    string k = strcat(race_server_id, "/", race_map, "/", sprintf("%s.r%d/c%d/", slug, rev, p.playerclass));
    int ms = t_us / RACE_US_PER_MS;
    return strcat(k, rt_end_ts, "_", rt_stem, sprintf("_p%s_%i", id, ms));
}

// Finish: f line, finish keys, close; then .key, and .claim when the run
// qualifies, .activity otherwise.  Returns the run key.
string RT_Finish(entity p, float t_ms, int t_us, string slug, float rev, int *splits, float nsplit,
                 float ranked, string unranked_reason, float qualifies) {
    if (rt_fh < 0)
        return "";
    RT_FlushPending();
    RT_StampEnd();
    string run_key = RT_RunKey(p, slug, rev, t_us);
    RT_Put(sprintf("f %d 1 %d %i\n", t_ms, RACE_END_FINISH, t_us));
    RT_Key("run_key", run_key);
    RT_Key("finished", rt_end_ts);
    RT_Key("time_us", sprintf("%i", t_us));
    RT_Key("cmd_count", ftos(rt_cmd_n));
    RT_Key("cmd_msec_min", ftos(rt_cmd_n ? rt_cmd_min : 0));
    RT_Key("cmd_msec_med", ftos(RT_CmdMedian()));
    RT_Key("cmd_msec_max", ftos(rt_cmd_max));
    RT_Key("ranked", ranked ? "1" : "0");
    RT_Key("unranked_reason", unranked_reason != "" ? unranked_reason : "-");
    float lines = rt_lines, bytes = rt_bytes;
    fclose(rt_fh);
    rt_fh = -1;
    race_log("race: trace %s.rtl: %d lines, %d bytes, %d of %d raw samples", rt_stem, lines, bytes,
           rt_written, rt_raw);
    race_log(" (base %d idle %d bound %d state %d)\n", rt_why_base, rt_why_idle, rt_why_bound, rt_why_state);

    RT_WriteFile(strcat(rt_stem, ".key"), strcat(run_key, "\n"));
    if (ranked) {
        string body = RT_ClaimBody(p, qualifies, run_key, slug, rev, t_us, splits, nsplit, ranked);
        RT_WriteFile(strcat(rt_stem, qualifies ? ".claim" : ".activity"), body);
    }
    return run_key;
}

// Abort: an .abort note, and the trace is deleted -- unless `keep` (a nested
// course finished in it, 6.7): then it gets a .key like a finished run and the
// run key is returned for the nested claims to point at.
string RT_Abort(entity p, float t_ms, float reason, string slug, float rev, float keep) {
    if (rt_fh < 0)
        return "";
    RT_FlushPending();
    RT_StampEnd();
    RT_Put(sprintf("f %d 0 %d 0\n", t_ms, reason));
    string run_key = "";
    if (keep) {
        run_key = RT_RunKey(p, slug, rev, (int)t_ms * RACE_US_PER_MS);
        RT_Key("run_key", run_key);
        RT_Key("aborted", ftos(reason));
    }
    fclose(rt_fh);
    rt_fh = -1;
    if (keep)
        RT_WriteFile(strcat(rt_stem, ".key"), strcat(run_key, "\n"));
    else
        fremove(strcat("race/out/", rt_stem, ".rtl"));
    string ab = strcat("{\"v\":1,\"session\":", RT_JStr(race_session), sprintf(",\"run\":%d", race_run_no),
                       ",\"map\":", RT_JStr(race_map), ",\"course\":", RT_JStr(slug));
    ab = strcat(ab, sprintf(",\"rev\":%d,\"class\":%d,\"tfl_id\":", rev, p.playerclass),
                RT_JStr(p.tfl_id), sprintf(",\"t_ms\":%d,\"reason\":%d}\n", t_ms, reason));
    RT_WriteFile(strcat(rt_stem, ".abort"), ab);
    return run_key;
}

// A nested run (6.7): <stem>-<course>.key and .claim (or .activity), no trace
// of its own: it points at the run it was timed in, cut at end_us.
string RT_Nested(entity p, string a_key, string slug, float rev, int t_us, int *splits, float nsplit,
                 float ranked, float qualifies) {
    string run_key = RT_RunKey(p, slug, rev, t_us);
    string stem = strcat(rt_stem, "-", slug);
    RT_WriteFile(strcat(stem, ".key"), strcat(run_key, "\n"));
    if (ranked) {
        string body = RT_ClaimBody(p, qualifies, run_key, slug, rev, t_us, splits, nsplit, ranked,
                                   a_key, a_key, t_us);
        RT_WriteFile(strcat(stem, qualifies ? ".claim" : ".activity"), body);
    }
    return run_key;
}

// Map change with a run open: the engine flushes it as an orphan with no key
// (P3), which the updater ages out.
void RT_Shutdown() {
    if (rt_fh >= 0) {
        RT_Put(sprintf("f %d 0 %d 0\n", rt_et, RACE_END_MAPCHANGE));
        fclose(rt_fh);
        rt_fh = -1;
    }
}
