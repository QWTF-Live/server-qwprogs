// Race world reset (race-design.md 5.2): snapshot every map entity once the
// map has settled, then restore whichever of them changed, between attempts.
//
// A member's state is its generateentitydata dump.  The engine prints floats
// %f but vectors %g, so a dump does not round-trip every vector exactly; the
// first restore pass is therefore unconditional and the snapshot is taken
// again after it, making the rounded world the canonical one for every
// attempt.  Functions are saved by name and entities by edict number, which
// stay valid because members are parked by dremove, never freed.

.float race_member;

const float WS_MAXENT = 4096;
const float WS_MAXPTR = 8;

static entity ws_blank;            // never touched: copyentity source
static float ws_nptr;
static float ws_ptrf[WS_MAXPTR];   // pointer-typed fields, which parse zeroes
static float ws_n;
static entity *ws_member;
static string *ws_snap;
static float *ws_restored;         // in the last restore
// Per member, the three timers as parsed and as rebased by the last restore,
// so the digest can put the parsed values back exactly: (t + s) - s need not
// be t in floating point.
static vector *ws_t_parsed;
static vector *ws_t_rebased;
float ws_ready;
float ws_snap_time;                // world time the snapshot describes
float ws_last_reset_time;
float ws_reset_ok;                 // every restored member re-dumped as its snapshot
float ws_reset_count;
float ws_reset_restored;           // members restored by the last reset
float ws_reset_removed;            // non-members removed by the last reset
string ws_world_hash;              // strzoned SHA1 over the snapshot

// The engine writes lastruntime on every entity it runs, every frame.
static string WS_Dump(entity e) {
    float lrt = e.lastruntime;
    e.lastruntime = 0;
    string s = generateentitydata(e);
    e.lastruntime = lrt;
    return s;
}

// Network companions, per-player helpers and game-flow timers: never members,
// never swept.  Everything else spawned after the snapshot is debris of a run.
float WS_IsInternal(entity e) {
    switch (e.classname) {
        case "door_net":
        case "predghost":
        case "player":
        case "bodyqueue":
        case "pmmessage":
        case "round":
        case "spawn_guard_check":
        case "votemap_sender_timer":
        case "map_group":
        case "map_candidate":
        case "vote_timer":
        case "info_intermission":
        case "aitimer":
        case "race_ghost":
        case "race_ghost_proj":
        case "race_internal":
            return TRUE;
    }
    // Not config_update's predecessors: DecodeLevelParms spawns a new one per
    // PutClientInServer and leaves the old one spent, so each attempt's
    // respawn leaves one behind, and the sweep takes it.
    return (e == ws_blank || e == config_update);
}

static float ws_maxclients;
static float WS_IsClient(entity e) {
    if (!ws_maxclients)
        ws_maxclients = cvar("maxclients");
    float n = num_for_edict(e);
    return (n >= 1 && n <= ws_maxclients);
}

static float WS_IsCandidate(entity e) {
    if (e == world || WS_IsClient(e) || wasfreed(e))
        return FALSE;
    if (WS_IsInternal(e))
        return FALSE;
    // Per-player: P1 found these become members when players are connected
    // at the settle point.
    if (e.classname == "tdeath" || WS_IsClient(e.owner))
        return FALSE;
    // A spawn's teleport fog frees itself 0.2 s later, behind dremove's back.
    if (e.classname == "tfog")
        return FALSE;
    return TRUE;
}

static void WS_Alloc() {
    if (ws_member)
        return;
    ws_member = memalloc(sizeof(entity) * WS_MAXENT);
    ws_snap = memalloc(sizeof(string) * WS_MAXENT);
    ws_restored = memalloc(sizeof(float) * WS_MAXENT);
    ws_t_parsed = memalloc(sizeof(vector) * WS_MAXENT);
    ws_t_rebased = memalloc(sizeof(vector) * WS_MAXENT);
    float nf = numentityfields();
    for (float i = 0; i < nf; i++) {
        if (entityfieldtype(i) == EV_POINTER && ws_nptr < WS_MAXPTR) {
            ws_ptrf[ws_nptr] = i;
            ws_nptr++;
        }
    }
    // No classname: a member with none must come back with none, or it would
    // turn internal and leave the snapshot.  WS_IsInternal knows it by edict.
    ws_blank = spawn();
}

static int WS_RawGet(entity e, float i) {
    field_t fr = entityfieldref(i);
    return e.((.int)fr);
}
static void WS_RawPut(entity e, float i, int v) {
    field_t fr = entityfieldref(i);
    e.((.int)fr) = v;
}

static vector WS_Timers(entity e) { return [e.nextthink, e.attack_finished, e.pausetime]; }
static void WS_SetTimers(entity e, vector t) {
    e.nextthink = t_x;
    e.attack_finished = t_y;
    e.pausetime = t_z;
}

// A timer still pending at the snapshot.  A pusher's nextthink is on its own
// ltime, which is restored with it.
static float WS_Pending(entity e) {
    if (e.movetype == MOVETYPE_PUSH)
        return FALSE;
    return (e.nextthink > ws_snap_time || e.attack_finished > ws_snap_time || e.pausetime > ws_snap_time);
}

// Absolute times, shifted so a timer pending at the snapshot is pending by
// the same amount after every restore.
static void WS_Rebase(entity e, float shift) {
    if (e.movetype == MOVETYPE_PUSH)
        return;
    if (e.nextthink > ws_snap_time)
        e.nextthink += shift;
    if (e.attack_finished > ws_snap_time)
        e.attack_finished += shift;
    if (e.pausetime > ws_snap_time)
        e.pausetime += shift;
}

// Blank, parse the snapshot, check it, put the pointers back, rebase, relink.
static float WS_RestoreOne(float i, float shift) {
    entity e = ws_member[i];
    int saved[WS_MAXPTR];
    for (float f = 0; f < ws_nptr; f++)
        saved[f] = WS_RawGet(e, ws_ptrf[f]);
    copyentity(ws_blank, e);
    parseentitydata(e, ws_snap[i]);
    float ok = (WS_Dump(e) == ws_snap[i]);
    for (float f = 0; f < ws_nptr; f++)
        WS_RawPut(e, ws_ptrf[f], saved[f]);
    ws_t_parsed[i] = WS_Timers(e);
    if (shift)
        WS_Rebase(e, shift);
    ws_t_rebased[i] = WS_Timers(e);
    setorigin(e, e.origin);
    if (e.SendEntity)
        e.SendFlags = 16777215;
    return ok;
}

static void WS_Take() {
    ws_n = 0;
    for (entity e = nextent(world); e; e = nextent(e)) {
        if (!WS_IsCandidate(e))
            continue;
        if (ws_n >= WS_MAXENT)
            break;
        e.race_member = TRUE;
        ws_member[ws_n] = e;
        if (ws_snap[ws_n])
            strunzone(ws_snap[ws_n]);
        ws_snap[ws_n] = strzone(WS_Dump(e));
        ws_n++;
    }
}

static string WS_HashSnapshot() {
    string h = "";
    for (float i = 0; i < ws_n; i++)
        h = digest_hex("SHA1", h, ws_snap[i]);
    return h;
}

// At the settle point, before anyone can arm.
void WS_Snapshot() {
    WS_Alloc();
    float t0 = gettime(1);
    WS_Take();
    float n1 = ws_n;
    // The canonical pass: every member through the round trip, then again.
    for (float i = 0; i < ws_n; i++)
        WS_RestoreOne(i, 0);
    WS_Take();
    ws_snap_time = time;
    ws_ready = TRUE;
    if (ws_world_hash)
        strunzone(ws_world_hash);
    ws_world_hash = strzone(WS_HashSnapshot());
    race_log("race: world snapshot, %d members (%d first pass), %.1f ms, world_hash %s\n",
           ws_n, n1, (gettime(1) - t0) * 1000, ws_world_hash);
}

// A member being removed in race mode is made inert instead, so its edict and
// every reference to it survive for the restore.
float WS_Park(entity e) {
    if (!race_mode || !e.race_member || !ws_ready)
        return FALSE;
    e.solid = SOLID_NOT;
    e.takedamage = DAMAGE_NO;
    e.touch = SUB_Null;
    e.use = SUB_Null;
    e.think = SUB_Null;
    e.nextthink = 0;
    e.velocity = e.avelocity = '0 0 0';
    e.movetype = MOVETYPE_NONE;
    setmodel(e, string_null);
    setorigin(e, e.origin);
    return TRUE;
}

// Drop members that were freed after all (a raw remove), or whose edict now
// holds something else: restoring into either is a crash or a corruption.
// The world hash is then that of the members left.
static void WS_Prune() {
    float j = 0, gone = 0;
    for (float i = 0; i < ws_n; i++) {
        entity m = ws_member[i];
        if (wasfreed(m) || !m.race_member) {
            if (gone < 3)
                race_log("race: member e%d gone: %s\n", num_for_edict(m), substring(ws_snap[i], 0, 100));
            gone++;
            strunzone(ws_snap[i]);
            ws_snap[i] = string_null;
            continue;
        }
        if (j != i) {
            ws_member[j] = m;
            ws_snap[j] = ws_snap[i];
            ws_snap[i] = string_null;
            ws_restored[j] = ws_restored[i];
            ws_t_parsed[j] = ws_t_parsed[i];
            ws_t_rebased[j] = ws_t_rebased[i];
        }
        j++;
    }
    if (!gone)
        return;
    ws_n = j;
    if (ws_world_hash)
        strunzone(ws_world_hash);
    ws_world_hash = strzone(WS_HashSnapshot());
}

// Digest of the world as it stands, with this reset's time shift taken back
// out of the members it restored: equal to world_hash exactly when the
// restore reproduced the snapshot.
string WS_Digest() {
    WS_Prune();
    string h = "";
    for (float i = 0; i < ws_n; i++) {
        entity e = ws_member[i];
        vector t = WS_Timers(e);
        // Only a timer the restore shifted, and nothing has moved since.
        float back = (ws_restored[i] && t == ws_t_rebased[i]);
        if (back)
            WS_SetTimers(e, ws_t_parsed[i]);
        h = digest_hex("SHA1", h, WS_Dump(e));
        if (back)
            WS_SetTimers(e, t);
    }
    return h;
}

// Between attempts, never during one.  Returns whether every restored member
// matched its snapshot; a failure refuses to arm (the caller says so).
float WS_Restore() {
    if (!ws_ready)
        return FALSE;
    float t0 = gettime(1);
    float removed = 0;

    // 1. Debris: everything spawned since the snapshot that is not a client
    //    or one of the network/per-player helpers.
    for (entity e = nextent(world); e; ) {
        entity next = nextent(e);
        if (!e.race_member && !WS_IsClient(e) && !WS_IsInternal(e) && !wasfreed(e)) {
            DoorNet_Retire(e);
            remove(e);
            removed++;
        }
        e = next;
    }

    WS_Prune();

    // 2. Members whose dump differs, and those with a timer pending since the
    //    snapshot, so every pending timer has the same time left whichever
    //    members the attempt happened to change.
    float shift = time - ws_snap_time;
    float ok = TRUE, restored = 0, printed = 0;
    for (float i = 0; i < ws_n; i++) {
        entity m = ws_member[i];
        ws_restored[i] = FALSE;
        if (!WS_Pending(m) && WS_Dump(m) == ws_snap[i])
            continue;
        ws_restored[i] = TRUE;
        restored++;
        if (!WS_RestoreOne(i, shift)) {
            ok = FALSE;
            // Capped: many lines in one frame have crashed Log_String (P1).
            if (printed < 3) {
                printed++;
                race_log("race: reset mismatch e%d %s\n", num_for_edict(m), m.classname);
            }
        }
    }
    // A switchable light's state is its spawnflags, restored with it; the
    // style it set is the engine's.  Set again in edict order, as at spawn,
    // when any was restored, so lights sharing a style end as they began.
    float lit = FALSE, i;
    for (i = 0; i < ws_n; i++)
        if (ws_restored[i] && ws_member[i].use == light_use)
            lit = TRUE;
    for (i = 0; lit && i < ws_n; i++) {
        entity l = ws_member[i];
        if (l.use == light_use && l.style >= 32)
            lightstyle(l.style, (l.spawnflags & 1) ? "a" : "m");
    }

    ws_last_reset_time = time;
    ws_reset_ok = ok;
    ws_reset_count++;
    ws_reset_restored = restored;
    ws_reset_removed = removed;
    if (qwtf_debug)
        race_log("race: reset %d: restored %d, removed %d, ok %d, %.1f ms\n",
               ws_reset_count, restored, removed, ok, (gettime(1) - t0) * 1000);
    return ok;
}
