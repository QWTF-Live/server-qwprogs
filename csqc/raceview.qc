// The race view (RACE VIEW CONTRACT v1): with no connection and
// pr_csqc_formenus 1 the engine runs this CSQC on its own, and when
// raceview/list.txt is readable it loads the listed map as the world and
// plays every listed trace on one clock, with the same ghosts, projectiles,
// flag and name tags as in game (race.qc), read by the same parser
// (share/rtl.qc).  Nothing here runs while connected: race_view_possible is
// decided once at CSQC_Init, and a connection restarts the CSQC.
//
// fopen("raceview/x") reads <gamedir>/data/raceview/x (QC_FixFileName, both
// engines), so the page puts list.txt and the traces in fortress/data/raceview/.
//
// The world can be switched only while the engine lets CSQC write to it: in
// CSQC_Init (and CSQC_WorldLoaded); afterwards setmodel(world) is refused
// ("setmodel on readonly entity 0").  So the list is read at init, and when
// it only becomes readable later the CSQC restarts itself with `disconnect`,
// which with no connection only shuts the CSQC down and starts it again
// (CL_Disconnect_f: CSQC_Shutdown, then CSQC_UnconnectedInit).

const float RV_MAX = 4;
const float RV_PROJ_MAX = 64;     // live projectiles while loading a trace
const float RV_PROJ_REC = 64;     // course changes kept per projectile

float race_view_possible;
static void RaceView_Load();
static float rv_next_check, rv_failed, rv_restarting;
static float rv_n;
static string rv_map, rv_bsp;
static entity rv_ghost[RV_MAX];
static string rv_name[RV_MAX];
static float rv_slot[RV_MAX], rv_ncp[RV_MAX];
static int rv_us[RV_MAX];
static string rv_flag_model;

// The shared clock (ms), and how it runs.
var float rv_paused = TRUE;
var float rv_speed = 1;
static float rv_end_ms;
static float rv_last_real;
static float rv_follow;
var float rv_cam = 1;
static vector rv_fly_org, rv_fly_ang;
static float rv_fly_set;
static vector rv_last_eye, rv_last_ang;   // the camera last frame: free fly starts there
static float rv_keys;
static vector rv_mouse_abs;
static float rv_drag;

enumflags {
    RVK_FWD,
    RVK_BACK,
    RVK_LEFT,
    RVK_RIGHT,
    RVK_UP,
    RVK_DOWN,
    RVK_FAST,
};

void RaceView_Init() {
    race_view_possible = (serverkey("constate") == "disconnected");
    race_view_ms = -1000;
    if (!race_view_possible)
        return;
    RaceView_Load();
    if (!race_view_on && !rv_failed)
        print("raceview: not connected, waiting for raceview/list.txt\n");
}

// The goal item a ghost carries: list.txt does not name it, so the map's
// first item_tfgoal whose model is a flag.
static string RaceView_FlagModel() {
    getentitytoken("");
    string cls = "", mdl = "", found = "";
    for (string tok = getentitytoken(); tok; tok = getentitytoken()) {
        if (tok == "{") {
            cls = mdl = "";
        } else if (tok == "}") {
            if (cls == "item_tfgoal" && strstrofs(mdl, "flag") >= 0 && found == "")
                found = mdl;
        } else {
            string v = getentitytoken();
            if (tok == "classname")
                cls = v;
            else if (tok == "mdl")
                mdl = v;
        }
    }
    return found;
}

// One trace into ghost entity g: samples up to the row's time (as the
// server reads a row, 6.7), projectiles as entities of their own.
static float RaceView_LoadTrace(float run, string stem) {
    string path = strcat("raceview/", stem, ".rtl");
    filestream fh = fopen(path, FILE_READ);
    if (fh < 0) {
        print(sprintf("raceview: cannot read %s\n", path));
        return FALSE;
    }
    float count = 0;
    string l;
    while ((l = fgets(fh))) {
        string c = substring(l, 0, 2);
        if (c == "p " || c == "q ")
            count++;
    }
    fclose(fh);
    if (!count)
        return FALSE;

    entity g = spawn();
    RaceGhost_Setup(g, count);
    RaceGhost_SetSlot(g, rv_slot[run]);
    g.rcg_name = strzone(rv_name[run]);
    g.rcg_time_us = rv_us[run];
    g.rcg_cut_ms = rv_us[run] / 1000;
    g.rcg_run = run;
    rv_ghost[run] = g;

    RTL_State *rs = memalloc(sizeof(RTL_State));
    entity live[RV_PROJ_MAX];
    float live_id[RV_PROJ_MAX];
    float gravity = 800, done = FALSE;
    fh = fopen(path, FILE_READ);
    while (!done && (l = fgets(fh))) {
        float k = RTL_Parse(rs, l);
        if (k == RTL_SAMPLE) {
            float p = rs->p;
            if (p > 32768)
                p -= 65536;
            RCG_Insert(g, rs->t, RTL_Origin(rs), p, rs->yaw, rs->fl);
            done = (rv_us[run] > 0 && rs->t * 1000 >= rv_us[run]);
        } else if (k == RTL_KEY) {
            if (argv(1) == "gravity")
                gravity = stof(argv(2));
            else if (argv(1) == "class")
                g.skin = stof(argv(2));
        } else if (k == RTL_SPAWN) {
            float type = RTL_LocalType(rs, stof(argv(3)));
            float s = 0;
            while (s < RV_PROJ_MAX && live[s])
                s++;
            if (!type || s >= RV_PROJ_MAX)
                continue;
            float pct = RTL_GravityPct(rs, stof(argv(3)));
            float gren = rs->tokens >= 11 ? stof(argv(10)) : 0;
            entity e = spawn();
            RaceGhostProj_Setup(e, RV_PROJ_REC);
            e.rcq_slot = rv_slot[run];
            e.rcq_t0 = stof(argv(1));
            e.rcq_o0 = RTL_Arg3(4, 1 / 8);
            e.rcq_v0 = RTL_Arg3(7, 1);
            e.rcq_grav = gravity * (pct >= 0 ? pct : 100) / 100;
            RaceGhostProj_Init(e, type, gren);
            live[s] = e;
            live_id[s] = stof(argv(2));
        } else if (k == RTL_COURSE || k == RTL_GONE) {
            float eid = stof(argv(2));
            for (float j = 0; j < RV_PROJ_MAX; j++) {
                if (!live[j] || live_id[j] != eid)
                    continue;
                entity q = live[j];
                if (k == RTL_COURSE) {
                    RaceGhostProj_Course(q, stof(argv(1)), RTL_Arg3(3, 1 / 8), RTL_Arg3(6, 1), TRUE);
                } else {
                    q.rcq_tend = stof(argv(1));
                    q.rcq_oend = RTL_Arg3(3, 1 / 8);
                    q.rcq_how = stof(argv(6));
                    q.rcq_ended = TRUE;
                    live[j] = world;
                }
                break;
            }
        } else if (k == RTL_EVENT) {
            if (stof(argv(2)) == RTL_EV_HEALTH)
                RCG_InsertHealth(g, stof(argv(1)), stof(argv(3)), stof(argv(4)));
        } else if (k == RTL_END) {
            done = TRUE;
        }
    }
    fclose(fh);
    // Whatever was still in flight ends with the trace.
    for (float j = 0; j < RV_PROJ_MAX; j++) {
        entity q = live[j];
        if (q) {
            q.rcq_tend = rs->t;
            q.rcq_oend = RCQ_At(q, rs->t);
            q.rcq_how = 0;
            q.rcq_ended = TRUE;
        }
    }
    memfree(rs);
    return TRUE;
}

// list.txt (contract v1):
//   raceview 1
//   map <map>
//   run <stem> <slot> <class> <time_us> <name, %-encoded> <ncp> <split_us>...
static void RaceView_Load() {
    filestream fh = fopen("raceview/list.txt", FILE_READ);
    if (fh < 0)
        return;
    string l = fgets(fh);
    if (tokenize(l) < 2 || argv(0) != "raceview" || stof(argv(1)) != 1) {
        fclose(fh);
        if (!rv_failed)
            print("raceview: list.txt is not raceview 1\n");
        rv_failed = TRUE;
        return;
    }
    string stems[RV_MAX];
    float cls[RV_MAX];
    rv_n = 0;
    while ((l = fgets(fh))) {
        float n = tokenize(l);
        if (n >= 2 && argv(0) == "map") {
            rv_map = strzone(argv(1));
        } else if (n >= 7 && argv(0) == "run" && rv_n < RV_MAX) {
            float r = rv_n++;
            stems[r] = strzone(argv(1));
            rv_slot[r] = bound(0, stof(argv(2)), 3);
            cls[r] = stof(argv(3));
            rv_us[r] = stoi(argv(4));
            rv_name[r] = strzone(uri_unescape(argv(5)));
            rv_ncp[r] = min(stof(argv(6)), RACE_MAX_CP);
            for (float i = 0; i < rv_ncp[r] && 7 + i < n; i++)
                rv_split[r * RACE_MAX_CP + i] = stoi(argv(7 + i));
        }
    }
    fclose(fh);
    if (rv_map == "" || !rv_n) {
        if (!rv_failed)
            print("raceview: list.txt names no map or no run\n");
        rv_failed = TRUE;
        return;
    }
    rv_bsp = strzone(strcat("maps/", rv_map, ".bsp"));
    precache_model(rv_bsp);
    setmodel(world, rv_bsp);
    precache_model("progs/player.mdl");
    rv_flag_model = strzone(RaceView_FlagModel());
    if (rv_flag_model != "")
        precache_model(rv_flag_model);
    float loaded = 0;
    rv_end_ms = 0;
    for (float r = 0; r < rv_n; r++) {
        if (!RaceView_LoadTrace(r, stems[r]))
            continue;
        if (rv_flag_model != "")
            RaceGhost_SetFlag(rv_ghost[r], rv_flag_model, 0);
        rv_ghost[r].skin = cls[r];
        rv_end_ms = max(rv_end_ms, rv_us[r] / 1000);
        loaded++;
    }
    print(sprintf("raceview: %s, %d of %d runs, flag %s\n", rv_map, loaded, rv_n, rv_flag_model));
    // Failed, not pending: the list is readable, so the frame hook would
    // otherwise restart the CSQC to load it again, forever.
    if (!loaded) {
        rv_failed = TRUE;
        return;
    }
    rv_end_ms += 2000;
    race_view_on = TRUE;
    race_view_ms = -1000;
    rv_paused = TRUE;
    rv_follow = 0;
    rv_cam = 1;
    rv_last_real = cltime;
    vector o, ang;
    float fl;
    for (float r2 = 0; r2 < rv_n; r2++)
        if (rv_ghost[r2] && RCG_Eval(rv_ghost[r2], 0, o, ang, fl)) {
            rv_last_eye = o + '0 0 64';
            rv_last_ang = [20, ang_y, 0];
            break;
        }
}

static void RaceView_Seek(float ms) {
    race_view_ms = bound(-1000, ms, rv_end_ms);
    // No blasts for the jump itself.
    for (entity e = find(world, classname, "raceghostproj"); e; e = find(e, classname, "raceghostproj"))
        e.rcq_last_t = -1;
}

static entity RaceView_Followed() {
    if (rv_follow < 0 || rv_follow >= rv_n)
        return world;
    return rv_ghost[rv_follow];
}

static float RaceView_FreeFly() {
    return rv_cam == 0 || !RaceView_Followed();
}

// Connected, as the web viewer is to its own server (qwtf_web 3, ssqc race
// view): the server plays the runs, so the clock's commands go to it; the
// run followed and the camera are this client's, and the server is told the
// run so it keeps the spectator, and what is sent, with that ghost.
static float rv_net_listed;
static float rv_cls[RV_MAX];

static void RaceView_ListRuns() {
    if (rv_net_listed)
        return;
    rv_net_listed = TRUE;
    filestream fh = fopen("raceview/list.txt", FILE_READ);
    if (fh < 0)
        return;
    string l;
    rv_n = 0;
    while ((l = fgets(fh)))
        if (tokenize(l) >= 6 && argv(0) == "run" && rv_n < RV_MAX) {
            float r = rv_n++;
            rv_slot[r] = bound(0, stof(argv(2)), 3);
            rv_cls[r] = stof(argv(3));
            rv_us[r] = stoi(argv(4));
            rv_name[r] = strzone(uri_unescape(argv(5)));
        }
    fclose(fh);
}

// The ghost the server opened for the page's run i (list order), or world.
entity RaceView_RunGhost(float i) {
    RaceView_ListRuns();
    if (i < 0 || i >= rv_n)
        return world;
    for (entity e = find(world, classname, "raceghost"); e; e = find(e, classname, "raceghost"))
        if (e.rcg_n && e.rcg_slot == rv_slot[i] && e.rcg_class == rv_cls[i] && e.rcg_time_us == rv_us[i] &&
            e.rcg_name == rv_name[i])
            return e;
    return world;
}

static float RaceView_NetCommand(string c) {
    switch (c) {
        case "race_view_seek":
            localcmd(sprintf("cmd raceview seek %d\n", stof(argv(1))));
            return TRUE;
        case "race_view_pause":
            localcmd(sprintf("cmd raceview pause %d\n", stof(argv(1)) != 0));
            return TRUE;
        case "race_view_speed":
            localcmd(sprintf("cmd raceview speed %g\n", stof(argv(1))));
            return TRUE;
        case "race_view_restart":
            localcmd("cmd raceview restart\n");
            return TRUE;
        case "race_view_follow":
            race_web_follow = stof(argv(1));
            race_follow_free = (race_web_follow < 0 || (race_web_cam_set && !race_web_cam));
            if (race_web_follow >= 0)
                localcmd(sprintf("cmd raceview follow %d\n", race_web_follow));
            return TRUE;
        case "race_view_cam":
            race_web_cam = bound(0, stof(argv(1)), 2);
            race_web_cam_set = TRUE;
            race_follow_free = (!race_web_cam || race_web_follow < 0);
            return TRUE;
    }
    return FALSE;
}

float RaceView_Command(string c) {
    if (!race_view_possible)
        return web_race() && RaceView_NetCommand(c);
    switch (c) {
        case "race_view_seek":
            RaceView_Seek(stof(argv(1)));
            return TRUE;
        case "race_view_pause":
            rv_paused = argv(1) == "" ? !rv_paused : (stof(argv(1)) ? TRUE : FALSE);
            if (!rv_paused && race_view_ms >= rv_end_ms)
                RaceView_Seek(-1000);
            return TRUE;
        case "race_view_speed":
            rv_speed = bound(0.25, stof(argv(1)), 4);
            return TRUE;
        case "race_view_follow":
            rv_follow = stof(argv(1));
            return TRUE;
        case "race_view_cam":
            rv_cam = bound(0, stof(argv(1)), 2);
            return TRUE;
        case "race_view_restart":
            RaceView_Seek(-1000);
            rv_paused = FALSE;
            return TRUE;
    }
    return FALSE;
}

// Free fly: mouse look, WASD, space up, ctrl down, shift faster.
static float RaceView_Key(float key) {
    switch (key) {
        case 'w': return RVK_FWD;
        case 's': return RVK_BACK;
        case 'a': return RVK_LEFT;
        case 'd': return RVK_RIGHT;
        case K_SPACE: return RVK_UP;
        case K_LCTRL: case K_RCTRL: return RVK_DOWN;
        case K_LSHIFT: case K_RSHIFT: return RVK_FAST;
    }
    return 0;
}

static void RaceView_Look(float dx, float dy) {
    if (!RaceView_FreeFly())
        return;
    float sens = cvar("sensitivity") ? cvar("sensitivity") * 0.022 : 0.066;
    rv_fly_ang_y -= dx * sens;
    rv_fly_ang_x = bound(-89, rv_fly_ang_x + dy * sens, 89);
}

float RaceView_Input(float evtype, float scanx, float chary, float devid) {
    switch (evtype) {
        case IE_KEYDOWN:
        case IE_KEYUP:
            if (scanx == K_MOUSE1) {
                rv_drag = (evtype == IE_KEYDOWN);
                return TRUE;
            }
            // The engine's system menu has no place in the embedded page.
            if (scanx == K_ESCAPE)
                return TRUE;
            float b = RaceView_Key(scanx);
            if (!b)
                return FALSE;    // the console key and the rest reach the engine
            if (evtype == IE_KEYDOWN)
                rv_keys |= b;
            else
                rv_keys &= ~b;
            return TRUE;
        case IE_MOUSEDELTA:
            RaceView_Look(scanx, chary);
            return TRUE;
        case IE_MOUSEABS:
            // An ungrabbed pointer: look while dragging.
            vector m = [scanx, chary];
            if (rv_drag)
                RaceView_Look(m_x - rv_mouse_abs_x, m_y - rv_mouse_abs_y);
            rv_mouse_abs = m;
            return TRUE;
    }
    return FALSE;
}

static void RaceView_Fly(float dt) {
    if (!rv_fly_set) {
        rv_fly_org = rv_last_eye;
        rv_fly_ang = rv_last_ang;
        rv_fly_ang_z = 0;
        rv_fly_set = TRUE;
    }
    makevectors(rv_fly_ang);
    vector mv = '0 0 0';
    if (rv_keys & RVK_FWD) mv += v_forward;
    if (rv_keys & RVK_BACK) mv -= v_forward;
    if (rv_keys & RVK_RIGHT) mv += v_right;
    if (rv_keys & RVK_LEFT) mv -= v_right;
    if (rv_keys & RVK_UP) mv_z += 1;
    if (rv_keys & RVK_DOWN) mv_z -= 1;
    if (vlen(mv) > 0)
        rv_fly_org += normalize(mv) * (dt * ((rv_keys & RVK_FAST) ? 1000 : 400));
    setproperty(VF_ORIGIN, rv_fly_org);
    setproperty(VF_ANGLES, rv_fly_ang);
}

// The run's last checkpoint at the clock, and its delta to run 0's split
// there (run 0 itself: its split).
static string RaceView_SplitText(float r, float t_ms, __out vector col) {
    col = MENU_TEXT_2;
    float last = -1;
    for (float i = 0; i < rv_ncp[r]; i++)
        if (rv_split[r * RACE_MAX_CP + i] <= t_ms * 1000)
            last = i;
    if (last < 0)
        return "";
    int mine = rv_split[r * RACE_MAX_CP + last];
    string cp = sprintf("cp %d  ", last + 1);
    if (r == 0 || last >= rv_ncp[0])
        return strcat(cp, Race_FormatUs(mine));
    float d = (mine - rv_split[last]) / 1000;
    col = d < 0 ? '0.3 0.85 0.4' : (d > 0 ? '0.95 0.35 0.3' : MENU_TEXT_1);
    return strcat(cp, Race_FormatDelta(d));
}

static void RaceView_Hud(float width, float height) {
    vector sz = '8 8', big = '16 16';
    float x = 16, y = 16, lh = 12;
    drawfill([x - 6, y - 6], [300, 32 + lh * rv_n + 18], '0 0 0', 0.45, 0);
    string clock = race_view_ms < 0 ? sprintf("-%s", Race_FormatMs(-race_view_ms)) : Race_FormatMs(race_view_ms);
    drawstring([x, y], clock, big, MENU_TEXT_1, 1, 0);
    string st = sprintf("x%.2f%s", rv_speed, rv_paused ? "  paused" : "");
    drawstring([x + 160, y + 4], st, sz, MENU_TEXT_2, 1, 0);
    y += 24;
    float t = max(race_view_ms, 0);
    for (float r = 0; r < rv_n; r++) {
        if (!rv_ghost[r])
            continue;
        vector col = Race_SlotColour(rv_slot[r]);
        drawfill([x, y], '8 8', col, 1, 0);
        drawstring([x + 12, y], rv_name[r], sz, (r == rv_follow && !RaceView_FreeFly()) ? MENU_TEXT_1 : col, 1, 0);
        drawstring([x + 120, y], Race_FormatUs(rv_us[r]), sz, MENU_TEXT_2, 1, 0);
        vector dc;
        string sp = RaceView_SplitText(r, t, dc);
        drawstring([x + 196, y], sp, sz, dc, 1, 0);
        y += lh;
    }
    string cam = RaceView_FreeFly() ? "free fly" : sprintf("%s %s", rv_cam == 2 ? "eyes" : "chase", rv_name[rv_follow]);
    drawstring([x, y + 2], cam, '6 6', MENU_TEXT_2, 0.8, 0);
}

// From CSQC_UpdateView: TRUE when the view drew the frame.  Before the list
// is readable a blank frame; it is looked for every half second.
float RaceView_Frame(float width, float height) {
    if (!race_view_possible)
        return FALSE;
    if (!race_view_on) {
        if (cltime >= rv_next_check && !rv_failed && !rv_restarting) {
            rv_next_check = cltime + 0.5;
            filestream fh = fopen("raceview/list.txt", FILE_READ);
            if (fh >= 0) {
                fclose(fh);
                print("raceview: list.txt appeared, restarting the CSQC to load it\n");
                rv_restarting = TRUE;
                localcmd("disconnect\n");
            } else {
                // The engine caches the directory listing (fs_cache 1), so
                // a file written after startup is not found until the cache
                // is marked stale.  fs_flush only sets that flag.
                localcmd("fs_flush\n");
            }
        }
        if (!race_view_on) {
            drawfill('0 0', [width, height], '0 0 0', 1, 0);
            return TRUE;
        }
    }
    float dt = bound(0, cltime - rv_last_real, 0.1);
    rv_last_real = cltime;
    if (!rv_paused) {
        race_view_ms += dt * 1000 * rv_speed;
        if (race_view_ms >= rv_end_ms) {
            race_view_ms = rv_end_ms;
            rv_paused = TRUE;
        }
    }

    clearscene();
    setproperty(VF_DRAWWORLD, 1);
    setproperty(VF_MIN, '0 0');
    setproperty(VF_SIZE, [width, height]);
    setproperty(VF_AFOV, cvar("fov") ? cvar("fov") : 90);
    // Before addentities: the ghost the view is inside skips its own predraw.
    entity g = RaceView_Followed();
    race_show_eyes = (!RaceView_FreeFly() && g && rv_cam == 2);
    race_eyes_ent = g;
    addentities(MASK_ENGINE);
    if (RaceView_FreeFly() || !g) {
        RaceView_Fly(dt);
    } else {
        Race_GhostCamera(g, rv_cam, dt);
        rv_fly_set = FALSE;
    }
    vector eye = getproperty(VF_ORIGIN);
    rv_last_eye = eye;
    rv_last_ang = getproperty(VF_ANGLES);
    renderscene();
    Race_DrawTags(eye);
    RaceView_Hud(width, height);
    return TRUE;
}
