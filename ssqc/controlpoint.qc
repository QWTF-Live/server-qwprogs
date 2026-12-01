// Control points: TF2's team_control_point family, on top of the goal system.
//
// The point only tracks who is standing on it and how far a capture has got.
// What a capture *does* -- score, messages, sounds, walls, spawns -- is left
// to ordinary goals: each point names a goal per team (cap_goal_team<N>) that
// is activated with one of the capturers as the activating player.  Teams are
// ours (1 blue, 2 red, 3 yellow, 4 green), not TF2's 2 RED / 3 BLU.
//
// team_control_point  (point)
//   targetname, point_index (HUD order), point_printname,
//   point_default_owner (0 neutral), point_start_locked,
//   team_previouspoint_<t>_<0..2>: points team t must own to capture this one,
//   cap_goal_team<t>: goal_no activated when team t captures,
//   model: optional, skin follows the owner.
// trigger_capture_area  (brush, or a point entity with mins/maxs)
//   area_cap_point (the point's targetname), area_time_to_cap (5 s for one
//   player), area_decay_time (unset: same as area_time_to_cap; -1: never),
//   team_cancap_<t> (1), team_numcap_<t> (1: players needed to make progress).
// team_control_point_round  (stages of a multi-stage map)
//   cpr_cp_names (space separated targetnames), cpr_priority (higher first),
//   cpr_restrict_team_cap_win, cpr_start_goal, win_goal_team<t>.
// team_control_point_master
//   cpm_restrict_team_cap_win (a team that cannot win by owning every point),
//   win_goal_team<t>.
// tf_logic_koth
//   timer_length (180), unlock_point (30).
// info_player_teamspawn
//   controlpoint: the spawn is used only while its team owns that point.
//
// Capture rules.  A disguised spy does not count.  n players capture at
// 1 + 1/2 + ... + 1/n times the one-player rate, once there are team_numcap.
// Any other team on the area stops progress.  A lone other team that owns the
// point, or could capture it, takes the progress back at its own rate; with
// nobody on it the progress decays linearly over area_decay_time.  A team that
// starts on another team's progress first has to take it back to zero.
//
// Modes, chosen once when the map loads:
//   KOTH       (tf_logic_koth)  each team's clock runs while it owns the point;
//              the first to run out wins.  At zero it holds in overtime while
//              another team is on the point or has progress on it.
//   stopwatch  (pug, with a master or rounds)  round 1's attackers set a mark,
//              round 2's must capture more points, or as many in less time.
//              Each point the attackers take scores 1; a tie on points broken
//              by time gives the faster side 1 more, so the score always
//              names the winner.  A round whose clock runs out while the
//              attackers have progress on a point runs on in overtime.
//   own-all    (pub, with a master or rounds)  owning every point wins: 1 to
//              the team score and the points reset 10 s later.
// KOTH round wins score 1, in pubs and pugs; a pug tied on rounds goes to the
// side that held the point longest, by 1 more.

#define CP_MAX 8
#define CP_MAX_STAGES 8
#define CP_PREV 3

enum { CPM_NONE, CPM_KOTH, CPM_STOPWATCH, CPM_OWNALL };

// Also the client's: share/commondefs.qc has the CPS_* and CPN_* values.

typedef struct {
    entity ent;
    entity net;
    entity area;
    string name;
    string printname;
    float index;
    float default_owner;
    float start_locked;
    string prev_name[4 * CP_PREV];
    float prev[4 * CP_PREV];        // slot + 1, 0 for none
    float cap_goal[4];
    float stage;                    // -1: not in any stage, always in play

    float time_to_cap;
    float decay_time;
    float cancap[4];
    float numcap[4];
    vector amin, amax;

    float owner;
    float locked;
    float unlock_at;
    float active;
    float cap_team;
    float progress;
    float progress_at;              // time progress was last sent from
    float state;
    float rate;                     // progress per second
    float shown_team;               // whose count `cappers` is
    float cappers;
    float present;                  // bit t-1: team t is on the area
    float lockmask;                 // bit t-1: locked for team t
    entity capper;
} CP_Point;

typedef struct {
    entity ent;
    float priority;
    string names;
    float restrict_team;
    float start_goal;
    float win_goal[4];
    float done;
} CP_Stage;

CP_Point cp_pts[CP_MAX];
float cp_npoints;
CP_Stage cp_stages[CP_MAX_STAGES];
float cp_nstages;

typedef struct {
    entity ent;
    string point;
    float time_to_cap;
    float decay_time;
    float cancap[4];
    float numcap[4];
    vector amin, amax;
} CP_Area;

static CP_Area cp_areas[CP_MAX];
static float cp_nareas;

// Scratch for the per-frame count, global rather than passed: CLAUDE.md has
// a local's address handed to a callee losing writes.
static float cp_count[4];
static entity cp_first[4];
static const float cp_bit[4] = {1, 2, 4, 8};

.string controlpoint;

static struct {
    float inited;
    float mode;
    entity master;
    float master_restrict;
    float master_win_goal[4];
    float stage;                    // current stage, -1 with none
    float decided;                  // won: frozen until reset or round end
    float reset_at;
    float elapsed;                  // live round seconds, pauses excluded
    entity net;

    float koth;
    float koth_length;
    float koth_unlock;
    float koth_rem[4];
    float koth_running;
    float koth_stamp;
    float koth_wins[4];
    float koth_held[4];

    float overtime;
    float overtime_said;

    // Stopwatch.  Indexed by pug round - 1.
    float sw_round;
    float sw_attacker;
    float sw_total;
    float sw_count[2];
    float sw_time[2];
} cp;

float Pug_CPRoundOver();
void (entity Goal, entity AP, entity ActivatingGoal) AttemptToActivate;
entity(float gno) Findgoal;
string(float tno) GetTeamName;
void (float tno, float scoretoadd) TeamFortress_TeamIncreaseScore;
float Pug_Frozen();

// ---------------------------------------------------------------------------
// Spawning
// ---------------------------------------------------------------------------

// The map's own value for a key, "" when the map does not set it.  Read from
// the spawn data rather than declared as fields: most of these are per-team
// families, and an unset team_cancap has to mean 1, not 0.
static string CP_Key(string key) {
    float n = tokenize(__fullspawndata) - 1;
    for (float i = 1; i < n; i += 2)
        if (argv(i) == key)
            return argv(i + 1);
    return "";
}

static float CP_KeyF(string key, float dflt) {
    string s = CP_Key(key);
    return s == "" ? dflt : stof(s);
}

static float CP_SlotOf(string name) {
    if (name == "")
        return -1;
    for (float i = 0; i < cp_npoints; i++)
        if (cp_pts[i].name == name)
            return i;
    return -1;
}

static float CP_NetSend(entity to, float sf);
static float CP_StateSend(entity to, float sf);
static void CP_Init();

// StartFrame runs once before the map's entities spawn, so the points are
// tied together from a think the first of them schedules: thinks run only
// once every spawn function has.
static void CP_InitThink() {
    if (!cp.inited)
        CP_Init();
    remove(self);
}

static void CP_ScheduleInit() {
    static float scheduled;
    if (scheduled)
        return;
    scheduled = TRUE;
    entity t = spawn();
    t.classname = "cp_init";
    t.think = CP_InitThink;
    t.nextthink = time + 0.1;
}

void team_control_point() {
    CP_ScheduleInit();
    if (cp_npoints >= CP_MAX) {
        dprint("team_control_point: more than ", ftos(CP_MAX), " points\n");
        remove(self);
        return;
    }

    float s = cp_npoints++;
    CP_Point* p = &cp_pts[s];
    p->ent = self;
    p->name = self.targetname;
    p->index = CP_KeyF("point_index", s);
    p->printname = CP_Key("point_printname");
    if (p->printname == "")
        p->printname = p->name != "" ? p->name : strcat("point ", ftos(s + 1));
    p->default_owner = CP_KeyF("point_default_owner", 0);
    p->start_locked = CP_KeyF("point_start_locked", 0);
    p->stage = -1;

    for (float t = 0; t < 4; t++) {
        for (float i = 0; i < CP_PREV; i++)
            p->prev_name[t * CP_PREV + i] = CP_Key(strcat("team_previouspoint_",
                ftos(t + 1), "_", ftos(i)));
        p->cap_goal[t] = CP_KeyF(strcat("cap_goal_team", ftos(t + 1)), 0);
    }

    // Until an area claims it: a point with no area cannot be captured.
    p->time_to_cap = 5;
    p->decay_time = 5;

    if (self.model != "") {
        precache_model(self.model);
        setmodel(self, self.model);
    }
    self.solid = SOLID_NOT;
}

void trigger_capture_area() {
    CP_ScheduleInit();
    if (cp_nareas >= CP_MAX) {
        remove(self);
        return;
    }
    CP_Area* a = &cp_areas[cp_nareas++];
    a->ent = self;
    a->point = CP_Key("area_cap_point");
    a->time_to_cap = max(0.1, CP_KeyF("area_time_to_cap", 5));
    a->decay_time = CP_KeyF("area_decay_time", a->time_to_cap);
    for (float t = 0; t < 4; t++) {
        a->cancap[t] = CP_KeyF(strcat("team_cancap_", ftos(t + 1)), 1);
        a->numcap[t] = max(1, CP_KeyF(strcat("team_numcap_", ftos(t + 1)), 1));
    }

    // A brush gives its own bounds; a point entity takes mins/maxs, which is
    // what lets an .ent override add an area to a map that was built without.
    if (substring(self.model, 0, 1) == "*") {
        setmodel(self, self.model);
        a->amin = self.origin + self.mins;
        a->amax = self.origin + self.maxs;
        self.model = string_null;
        self.modelindex = 0;
    } else {
        a->amin = self.origin + stov(CP_Key("mins"));
        a->amax = self.origin + stov(CP_Key("maxs"));
    }
    self.solid = SOLID_NOT;
}

void team_control_point_round() {
    CP_ScheduleInit();
    if (cp_nstages >= CP_MAX_STAGES) {
        remove(self);
        return;
    }
    CP_Stage* r = &cp_stages[cp_nstages++];
    r->ent = self;
    r->names = CP_Key("cpr_cp_names");
    r->priority = CP_KeyF("cpr_priority", 0);
    r->restrict_team = CP_KeyF("cpr_restrict_team_cap_win", 0);
    r->start_goal = CP_KeyF("cpr_start_goal", 0);
    for (float t = 0; t < 4; t++)
        r->win_goal[t] = CP_KeyF(strcat("win_goal_team", ftos(t + 1)), 0);
}

void team_control_point_master() {
    CP_ScheduleInit();
    cp.master = self;
    cp.master_restrict = CP_KeyF("cpm_restrict_team_cap_win", 0);
    for (float t = 0; t < 4; t++)
        cp.master_win_goal[t] = CP_KeyF(strcat("win_goal_team", ftos(t + 1)), 0);
}

void tf_logic_koth() {
    CP_ScheduleInit();
    cp.koth = TRUE;
    cp.koth_length = CP_KeyF("timer_length", 180);
    cp.koth_unlock = CP_KeyF("unlock_point", 30);
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

static void CP_DirtyAll(float sf) {
    for (float i = 0; i < cp_npoints; i++)
        cp_pts[i].net.SendFlags |= sf;
}

static float CP_InPlay(CP_Point* p) {
    return p->area && (p->stage < 0 || p->stage == cp.stage);
}

// Locked for team t: not in play, locked by the map, still waiting on a KOTH
// unlock, or t does not yet own every point the map says comes first.
static float CP_LockedFor(CP_Point* p, float t) {
    if (!p->active || p->locked || p->unlock_at)
        return TRUE;
    for (float i = 0; i < CP_PREV; i++) {
        float prev = p->prev[(t - 1) * CP_PREV + i];
        if (prev && cp_pts[prev - 1].owner != t)
            return TRUE;
    }
    return FALSE;
}

static float CP_CanCap(CP_Point* p, float t) {
    return t != p->owner && p->cancap[t - 1] && !CP_LockedFor(p, t);
}

static void CP_SetOwner(CP_Point* p, float t) {
    p->owner = t;
    p->ent.skin = t;
    p->net.SendFlags |= CPN_OWNER;
}

static void CP_FireGoal(float gno, entity ap) {
    if (!gno)
        return;
    entity g = Findgoal(gno);
    if (g)
        AttemptToActivate(g, ap, world);
}

static float CP_PickStage() {
    float best = -1;
    for (float i = 0; i < cp_nstages; i++) {
        if (cp_stages[i].done)
            continue;
        if (best < 0 || cp_stages[i].priority > cp_stages[best].priority)
            best = i;
    }
    return best;
}

static void CP_StartStage(float s) {
    cp.stage = s;
    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        float was = p->active;
        p->active = CP_InPlay(p);
        if (!p->active) {
            p->cap_team = 0;
            p->progress = 0;
        }
        if (was != p->active)
            p->net.SendFlags |= CPN_INFO | CPN_CAP;
    }
    if (s >= 0)
        CP_FireGoal(cp_stages[s].start_goal, world);
}

// Attackers' points for the stopwatch: everything in play over the whole
// round that they do not start with and are allowed to take.
static float CP_AttackerTotal(float att) {
    float n = 0;
    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        if (p->area && p->default_owner != att && p->cancap[att - 1])
            n++;
    }
    return n;
}

static float CP_AttackerOwned(float att) {
    float n = 0;
    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        if (p->area && p->default_owner != att && p->owner == att)
            n++;
    }
    return n;
}

// Decided at each reset rather than once: pugmode is not yet known when the
// points are tied together.
static void CP_ChooseMode() {
    if (cp.koth)
        cp.mode = CPM_KOTH;
    else if (cp.master || cp_nstages)
        cp.mode = pugmode ? CPM_STOPWATCH : CPM_OWNALL;
    else
        cp.mode = CPM_NONE;
}

void CP_ResetAll() {
    CP_ChooseMode();
    cp.decided = FALSE;
    cp.reset_at = 0;
    cp.elapsed = 0;
    cp.overtime = FALSE;
    cp.overtime_said = FALSE;

    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        CP_SetOwner(p, p->default_owner);
        p->locked = p->start_locked;
        p->unlock_at = (cp.koth && cp.koth_unlock > 0) ? time + cp.koth_unlock : 0;
        p->cap_team = 0;
        p->progress = 0;
        p->rate = 0;
        p->state = CPS_IDLE;
        p->cappers = 0;
    }

    for (float s = 0; s < cp_nstages; s++)
        cp_stages[s].done = FALSE;
    CP_StartStage(CP_PickStage());

    for (float t = 0; t < 4; t++)
        cp.koth_rem[t] = cp.koth_length;
    cp.koth_running = 0;
    cp.koth_stamp = time;

    CP_DirtyAll(CPN_ALL);
    if (cp.net)
        cp.net.SendFlags |= CPG_ALL;
}

static void CP_Init() {
    cp.inited = TRUE;
    cp.stage = -1;

    for (float ai = 0; ai < cp_nareas; ai++) {
        CP_Area* a = &cp_areas[ai];
        float s = CP_SlotOf(a->point);
        if (s < 0) {
            dprint("trigger_capture_area: no point \"", a->point, "\"\n");
            continue;
        }
        CP_Point* p = &cp_pts[s];
        p->area = a->ent;
        p->time_to_cap = a->time_to_cap;
        p->decay_time = a->decay_time;
        p->amin = a->amin;
        p->amax = a->amax;
        for (float t = 0; t < 4; t++) {
            p->cancap[t] = a->cancap[t];
            p->numcap[t] = a->numcap[t];
        }
    }

    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        for (float k = 0; k < 4 * CP_PREV; k++)
            p->prev[k] = CP_SlotOf(p->prev_name[k]) + 1;
    }

    for (float r = 0; r < cp_nstages; r++) {
        float n = tokenize(cp_stages[r].names);
        for (float k = 0; k < n; k++) {
            float s = CP_SlotOf(argv(k));
            if (s >= 0)
                cp_pts[s].stage = r;
        }
    }

    if (!cp_npoints)
        return;

    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        entity n = spawn();
        n.classname = "cp_net";
        n.cnt = i;
        n.SendEntity = CP_NetSend;
        n.pvsflags = PVSF_IGNOREPVS;
        n.dimension_seen = 16777215;
        setorigin(n, (p->amin + p->amax) * 0.5);
        p->net = n;
    }

    entity g = spawn();
    g.classname = "cp_state";
    g.SendEntity = CP_StateSend;
    g.pvsflags = PVSF_IGNOREPVS;
    g.dimension_seen = 16777215;
    cp.net = g;

    CP_ResetAll();
}

// TF2's team_control_point key on a team spawn: in use only while its team
// owns the point.
float CP_SpawnUsable(entity spot) {
    if (spot.controlpoint == "")
        return TRUE;
    float s = CP_SlotOf(spot.controlpoint);
    return s < 0 || cp_pts[s].owner == spot.team_no;
}

// Pug's second round flips a fo_roundchange switch group's teams over, and a
// control point entity in that group goes with it: owners, requirements,
// goals and who may capture, blue for red and yellow for green.
static float CP_OtherTeam(float t) {
    switch (t) {
        case 1: return 2;
        case 2: return 1;
        case 3: return 4;
        case 4: return 3;
    }
    return t;
}

// Pointers into global arrays only, never to a local (see CLAUDE.md).
static void CP_Swap(float* a, float i, float j) {
    float tmp = a[i];
    a[i] = a[j];
    a[j] = tmp;
}

void CP_SwapTeams(entity e) {
    float i, k;

    for (i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        if (p->ent == e) {
            p->default_owner = CP_OtherTeam(p->default_owner);
            for (k = 0; k < CP_PREV; k++) {
                CP_Swap(&p->prev[0], k, CP_PREV + k);
                CP_Swap(&p->prev[0], 2 * CP_PREV + k, 3 * CP_PREV + k);
            }
            CP_Swap(&p->cap_goal[0], 0, 1);
            CP_Swap(&p->cap_goal[0], 2, 3);
        }
        if (p->area == e) {
            CP_Swap(&p->cancap[0], 0, 1);
            CP_Swap(&p->cancap[0], 2, 3);
            CP_Swap(&p->numcap[0], 0, 1);
            CP_Swap(&p->numcap[0], 2, 3);
        }
    }

    for (i = 0; i < cp_nstages; i++) {
        CP_Stage* r = &cp_stages[i];
        if (r->ent != e)
            continue;
        r->restrict_team = CP_OtherTeam(r->restrict_team);
        CP_Swap(&r->win_goal[0], 0, 1);
        CP_Swap(&r->win_goal[0], 2, 3);
    }

    if (cp.master == e) {
        cp.master_restrict = CP_OtherTeam(cp.master_restrict);
        CP_Swap(&cp.master_win_goal[0], 0, 1);
        CP_Swap(&cp.master_win_goal[0], 2, 3);
    }
}

// ---------------------------------------------------------------------------
// Winning
// ---------------------------------------------------------------------------

static string CP_TeamTitle(float t) {
    return strtoupper(GetTeamName(t));
}

static string CP_Clock(float secs) {
    float m = floor(secs / 60);
    float s = floor(secs - m * 60);
    return strcat(ftos(m), s < 10 ? ":0" : ":", ftos(s));
}

// A team other than the owner -- only_team, if given -- is on an in-play
// point it could capture, or has progress on it: what holds a round, or a
// KOTH clock at zero, in overtime.
static float CP_Contested(float only_team) {
    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        if (!p->active)
            continue;
        if (p->cap_team && p->progress > 0 &&
            (!only_team || p->cap_team == only_team))
            return TRUE;
        for (float t = 1; t <= 4; t++) {
            if (only_team && t != only_team)
                continue;
            if ((p->present & cp_bit[t - 1]) && CP_CanCap(p, t))
                return TRUE;
        }
    }
    return FALSE;
}

static void CP_RoundWon(float t) {
    cp.decided = TRUE;
    cp.overtime = FALSE;
    cp.net.SendFlags |= CPG_MODE | CPG_KOTH;
    if (cp.master && t)
        CP_FireGoal(cp.master_win_goal[t - 1], world);

    switch (cp.mode) {
        case CPM_STOPWATCH:
            break;
        case CPM_KOTH:
            if (t) {
                cp.koth_wins[t - 1]++;
                TeamFortress_TeamIncreaseScore(t, 1);
            }
            break;
        default:
            if (t)
                TeamFortress_TeamIncreaseScore(t, 1);
            break;
    }

    if (cp.mode == CPM_STOPWATCH && cp.sw_round == 0)
        bprint(PRINT_HIGH, CP_TeamTitle(t), " took every point in ",
               CP_Clock(cp.sw_time[0]), "\n");
    else if (t)
        bprint(PRINT_HIGH, CP_TeamTitle(t), " TEAM WINS THE ROUND\n");

    if (Pug_CPRoundOver())
        return;

    bprint(PRINT_HIGH, "Points reset in 10 seconds\n");
    cp.reset_at = time + 10;
}

// Round 2 of a stopwatch is over as soon as its attackers cannot lose (more
// points than round 1's), and as soon as they cannot win -- which needs the
// round clock, so that half is the clock's.
static void CP_StopwatchCheck() {
    float r = cp.sw_round;
    float c = cp.sw_count[r];

    if (r == 0) {
        if (c >= cp.sw_total)
            CP_RoundWon(cp.sw_attacker);
        return;
    }
    if (c > cp.sw_count[0] || c >= cp.sw_total)
        CP_RoundWon(cp.sw_attacker);
}

// Ownership after a capture by t: the stage, if any, is t's once it owns all
// of it; the last stage, or with no stages every point, is the round's.  The
// stopwatch counts instead, and only its attackers move the stages on.
static void CP_CheckStage(float t) {
    if (cp.mode == CPM_STOPWATCH && t != cp.sw_attacker)
        return;

    if (cp.stage >= 0) {
        CP_Stage* r = &cp_stages[cp.stage];
        if (r->restrict_team == t)
            return;
        for (float i = 0; i < cp_npoints; i++)
            if (cp_pts[i].stage == cp.stage && cp_pts[i].area &&
                cp_pts[i].owner != t)
                return;

        r->done = TRUE;
        CP_FireGoal(r->win_goal[t - 1], world);
        float next = CP_PickStage();
        if (next >= 0) {
            bprint(PRINT_HIGH, CP_TeamTitle(t), " takes the stage\n");
            CP_StartStage(next);
            return;
        }
        if (cp.mode == CPM_OWNALL)
            CP_RoundWon(t);
        return;
    }

    if (cp.mode != CPM_OWNALL || cp.master_restrict == t)
        return;
    for (float i = 0; i < cp_npoints; i++)
        if (cp_pts[i].area && cp_pts[i].owner != t)
            return;
    CP_RoundWon(t);
}

static void CP_Captured(CP_Point* p, float t) {
    CP_SetOwner(p, t);
    p->cap_team = 0;
    p->progress = 0;
    p->rate = 0;
    p->state = CPS_IDLE;
    p->shown_team = 0;
    p->cappers = 0;
    p->net.SendFlags |= CPN_CAP;

    bprint(PRINT_HIGH, CP_TeamTitle(t), " captured ", p->printname, "\n");
    CP_FireGoal(p->cap_goal[t - 1], p->capper);

    if (cp.mode == CPM_STOPWATCH && t == cp.sw_attacker) {
        float owned = CP_AttackerOwned(t);
        if (owned > cp.sw_count[cp.sw_round]) {
            cp.sw_count[cp.sw_round] = owned;
            cp.sw_time[cp.sw_round] = cp.elapsed;
            TeamFortress_TeamIncreaseScore(t, 1);
            cp.net.SendFlags |= CPG_STOPWATCH;
        }
    }

    CP_CheckStage(t);
    if (cp.mode == CPM_STOPWATCH && !cp.decided)
        CP_StopwatchCheck();
}

// ---------------------------------------------------------------------------
// Per frame
// ---------------------------------------------------------------------------

static float CP_Mult(float n) {
    float m = 0;
    for (float i = 1; i <= n; i++)
        m += 1 / i;
    return m;
}

static float CP_Eligible(entity pl) {
    return pl.team_no >= 1 && pl.team_no <= 4 && pl.playerclass &&
           pl.health > 0 && pl.deadflag == DEAD_NO && !pl.is_undercover;
}

static void CP_UpdatePoint(CP_Point* p, float dt) {
    float nteams = 0, only = 0;
    float t;

    float present = 0, lockmask = 0;
    for (t = 1; t <= 4; t++) {
        if (cp_count[t - 1]) {
            nteams++;
            only = t;
            present |= cp_bit[t - 1];
        }
        if (CP_LockedFor(p, t))
            lockmask |= cp_bit[t - 1];
    }
    p->present = present;

    float state = CPS_IDLE, rate = 0, shown = 0;
    float c = p->cap_team;

    if (!p->active) {
        c = 0;
    } else if (c) {
        float others = nteams - (cp_count[c - 1] ? 1 : 0);
        if (cp_count[c - 1]) {
            shown = c;
            if (others) {
                state = CPS_BLOCKED;
            } else if (!CP_CanCap(p, c)) {
                state = CPS_BLOCKED;
            } else if (cp_count[c - 1] < p->numcap[c - 1]) {
                state = CPS_HELD;
            } else {
                state = CPS_CAPPING;
                rate = CP_Mult(cp_count[c - 1]) / p->time_to_cap;
                p->capper = cp_first[c - 1];
            }
        } else if (others == 1 && (only == p->owner || CP_CanCap(p, only))) {
            state = CPS_REVERTING;
            shown = only;
            rate = -CP_Mult(cp_count[only - 1]) / p->time_to_cap;
        } else if (others > 1) {
            state = CPS_BLOCKED;
        } else if (p->decay_time > 0) {
            state = CPS_DECAYING;
            rate = -1 / p->decay_time;
        } else if (p->decay_time == 0) {
            p->progress = 0;
            c = 0;
        }
    } else if (nteams == 1) {
        if (CP_CanCap(p, only)) {
            shown = only;
            if (cp_count[only - 1] < p->numcap[only - 1]) {
                state = CPS_HELD;
            } else {
                c = only;
                state = CPS_CAPPING;
                rate = CP_Mult(cp_count[only - 1]) / p->time_to_cap;
                p->capper = cp_first[only - 1];
            }
        }
    } else if (nteams > 1) {
        for (t = 1; t <= 4; t++) {
            if (cp_count[t - 1] && CP_CanCap(p, t)) {
                state = CPS_BLOCKED;
                break;
            }
        }
    }

    float cappers = shown ? cp_count[shown - 1] : 0;
    if (state != p->state || rate != p->rate || c != p->cap_team ||
        shown != p->shown_team || cappers != p->cappers ||
        lockmask != p->lockmask) {
        p->net.SendFlags |= CPN_CAP;
        p->progress_at = time;
    }
    p->state = state;
    p->rate = rate;
    p->cap_team = c;
    p->shown_team = shown;
    p->cappers = cappers;
    p->lockmask = lockmask;

    if (!c) {
        if (p->progress) {
            p->progress = 0;
            p->net.SendFlags |= CPN_CAP;
        }
        return;
    }

    p->progress += rate * dt;
    if (p->progress >= 1) {
        CP_Captured(p, c);
    } else if (p->progress <= 0) {
        p->progress = 0;
        p->cap_team = 0;
        p->rate = 0;
        p->state = CPS_IDLE;
        p->net.SendFlags |= CPN_CAP;
    }
}

static float CP_Live() {
    return !cb_prematch && !cease_fire && !cs_paused && !intermission_running &&
           !Pug_Frozen() && !cp.decided;
}

static void CP_KothFrame(float dt) {
    // The hill: whoever owns every point in play.  One point in practice.
    float holder = -1;
    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        if (!p->active)
            continue;
        if (holder < 0)
            holder = p->owner;
        else if (holder != p->owner)
            holder = 0;
    }
    if (holder < 0)
        holder = 0;

    if (holder != cp.koth_running) {
        cp.koth_running = holder;
        cp.koth_stamp = time;
        cp.net.SendFlags |= CPG_KOTH;
    }
    if (!holder)
        return;

    float h = holder - 1;
    float run = min(dt, cp.koth_rem[h]);
    cp.koth_rem[h] -= run;
    cp.koth_held[h] += run;
    if (cp.koth_rem[h] > 0) {
        // Taken in overtime: the new holder's clock has time on it.
        if (cp.overtime) {
            cp.overtime = FALSE;
            cp.net.SendFlags |= CPG_KOTH;
        }
        return;
    }

    float ot = CP_Contested(0);
    if (ot != cp.overtime) {
        cp.overtime = ot;
        cp.net.SendFlags |= CPG_KOTH;
        if (ot && !cp.overtime_said) {
            cp.overtime_said = TRUE;
            bprint(PRINT_HIGH, "OVERTIME\n");
        }
    }
    if (!ot)
        CP_RoundWon(holder);
}

void CP_Frame() {
    if (!cp.inited || !cp_npoints)
        return;

    if (cp.reset_at && time >= cp.reset_at)
        CP_ResetAll();

    if (!CP_Live()) {
        if (cp.koth_running) {
            cp.koth_running = 0;
            cp.koth_stamp = time;
            cp.net.SendFlags |= CPG_KOTH;
        }
        return;
    }

    float dt = frametime;
    cp.elapsed += dt;

    for (float i = 0; i < cp_npoints; i++) {
        CP_Point* p = &cp_pts[i];
        if (p->unlock_at && time >= p->unlock_at) {
            p->unlock_at = 0;
            bprint(PRINT_HIGH, p->printname, " is unlocked\n");
        }
    }

    int count;
    entity* players = find_list(classname, "player", EV_STRING, count);

    for (float i = 0; i < cp_npoints && !cp.decided; i++) {
        CP_Point* p = &cp_pts[i];
        if (!p->area)
            continue;

        for (float k = 0; k < 4; k++) {
            cp_count[k] = 0;
            cp_first[k] = world;
        }

        if (p->active) {
            for (int j = 0; j < count; j++) {
                entity pl = players[j];
                if (!CP_Eligible(pl))
                    continue;
                if (pl.absmin_x > p->amax.x || pl.absmax_x < p->amin.x ||
                    pl.absmin_y > p->amax.y || pl.absmax_y < p->amin.y ||
                    pl.absmin_z > p->amax.z || pl.absmax_z < p->amin.z)
                    continue;
                float t = pl.team_no - 1;
                if (!cp_count[t])
                    cp_first[t] = pl;
                cp_count[t]++;
            }
        }
        CP_UpdatePoint(p, dt);
    }

    if (cp.mode == CPM_KOTH && !cp.decided)
        CP_KothFrame(dt);
}

// ---------------------------------------------------------------------------
// Pug
// ---------------------------------------------------------------------------

// Round start, after the round change has flipped teams over.
void CP_RoundStart(float round_no) {
    if (!cp.inited)
        CP_Init();
    if (!cp_npoints)
        return;

    CP_ChooseMode();
    if (cp.mode == CPM_STOPWATCH) {
        cp.sw_round = round_no - 1;
        cp.sw_attacker = team_no_attack;
        cp.sw_total = CP_AttackerTotal(team_no_attack);
        cp.sw_count[cp.sw_round] = 0;
        cp.sw_time[cp.sw_round] = 0;
        cp.net.SendFlags |= CPG_STOPWATCH;
    }
    CP_ResetAll();
}

// A cap on the round's length, 0 for none: the second stopwatch round has
// only as long as the first took to take every point.
float CP_RoundSeconds(float round_no) {
    if (cp.mode != CPM_STOPWATCH || round_no != 2)
        return 0;
    if (cp.sw_count[0] < cp.sw_total || cp.sw_count[0] == 0)
        return 0;
    return max(1, cp.sw_time[0]);
}

// The round clock has run out.  TRUE holds it open in overtime: the side
// that could still change the result has progress on, or is on, a point.
float CP_HoldRound() {
    if (!cp_npoints || cp.decided)
        return FALSE;

    float hold = FALSE;
    if (cp.mode == CPM_STOPWATCH) {
        // Only while one more point would change the result: always in
        // round 1, and in round 2 if it would beat round 1's count or match
        // it sooner.
        float useful = TRUE;
        if (cp.sw_round == 1) {
            float next = cp.sw_count[1] + 1;
            useful = (next > cp.sw_count[0] ||
                      (next == cp.sw_count[0] && cp.elapsed < cp.sw_time[0]));
        }
        hold = (useful && CP_Contested(cp.sw_attacker));
    } else if (cp.mode != CPM_NONE) {
        hold = CP_Contested(0);
    }

    if (hold != cp.overtime) {
        cp.overtime = hold;
        cp.net.SendFlags |= CPG_KOTH;
        if (hold && !cp.overtime_said) {
            cp.overtime_said = TRUE;
            bprint(PRINT_HIGH, "OVERTIME\n");
        }
    }
    return hold;
}

// The round clock ran out with nothing held.  KOTH goes to the team with the
// least time left on its clock, the one that held the point longest.
void CP_RoundTimeUp() {
    if (!cp_npoints || cp.decided)
        return;
    cp.decided = TRUE;
    cp.overtime = FALSE;
    cp.net.SendFlags |= CPG_KOTH;

    if (cp.mode != CPM_KOTH)
        return;

    float best = -1, winner = 0;
    for (float t = 0; t < number_of_teams && t < 4; t++) {
        if (best < 0 || cp.koth_rem[t] < best) {
            best = cp.koth_rem[t];
            winner = t + 1;
        } else if (cp.koth_rem[t] == best) {
            winner = 0;
        }
    }
    if (winner) {
        cp.koth_wins[winner - 1]++;
        TeamFortress_TeamIncreaseScore(winner, 1);
        bprint(PRINT_HIGH, CP_TeamTitle(winner), " TEAM WINS THE ROUND\n");
    }
}

// Before the match result is read off the scores: a tie the mode can break
// gets 1 more for the side that broke it.
void CP_FinishMatch() {
    if (!cp_npoints)
        return;

    float winner = 0;
    if (cp.mode == CPM_STOPWATCH) {
        // Round 1's attackers are team 1, round 2's team 2.
        if (cp.sw_count[0] == cp.sw_count[1] && cp.sw_count[0] > 0) {
            if (cp.sw_time[0] < cp.sw_time[1])
                winner = 1;
            else if (cp.sw_time[1] < cp.sw_time[0])
                winner = 2;
        }
        if (winner)
            bprint(PRINT_HIGH, CP_TeamTitle(winner), " took ",
                   ftos(cp.sw_count[0]), " points faster\n");
    } else if (cp.mode == CPM_KOTH) {
        // Within a tenth of a second is a draw: two clocks run out in full
        // differ only by how the frames fell.
        if (cp.koth_wins[0] == cp.koth_wins[1]) {
            if (cp.koth_held[0] > cp.koth_held[1] + 0.1)
                winner = 1;
            else if (cp.koth_held[1] > cp.koth_held[0] + 0.1)
                winner = 2;
        }
        if (winner)
            bprint(PRINT_HIGH, CP_TeamTitle(winner),
                   " held the point longer\n");
    }
    if (winner)
        TeamFortress_TeamIncreaseScore(winner, 1);
}

// ---------------------------------------------------------------------------
// Network
// ---------------------------------------------------------------------------

static float CP_NetSend(entity to, float sf) {
    CP_Point* p = &cp_pts[self.cnt];

    WriteByte(MSG_ENTITY, ENT_CONTROLPOINT);
    WriteByte(MSG_ENTITY, sf & CPN_ALL);
    if (sf & CPN_INFO) {
        WriteByte(MSG_ENTITY, self.cnt);
        WriteByte(MSG_ENTITY, p->index);
        WriteByte(MSG_ENTITY, p->active);
        WriteString(MSG_ENTITY, p->printname);
        WriteCoord(MSG_ENTITY, self.origin_x);
        WriteCoord(MSG_ENTITY, self.origin_y);
        WriteCoord(MSG_ENTITY, self.origin_z);
    }
    if (sf & CPN_OWNER)
        WriteByte(MSG_ENTITY, p->owner);
    if (sf & CPN_CAP) {
        WriteByte(MSG_ENTITY, p->cap_team);
        WriteByte(MSG_ENTITY, p->state);
        WriteByte(MSG_ENTITY, p->shown_team);
        WriteByte(MSG_ENTITY, p->cappers);
        WriteByte(MSG_ENTITY, p->lockmask);
        WriteFloat(MSG_ENTITY, p->progress);
        WriteFloat(MSG_ENTITY, p->rate);
        WriteFloat(MSG_ENTITY, time);
        WriteFloat(MSG_ENTITY, p->unlock_at);
    }
    return TRUE;
}

static float CP_StateSend(entity to, float sf) {
    WriteByte(MSG_ENTITY, ENT_CPSTATE);
    WriteByte(MSG_ENTITY, sf & CPG_ALL);
    if (sf & CPG_MODE) {
        WriteByte(MSG_ENTITY, cp.mode);
        WriteByte(MSG_ENTITY, cp.decided);
    }
    if (sf & CPG_KOTH) {
        WriteByte(MSG_ENTITY, cp.koth_running);
        WriteByte(MSG_ENTITY, cp.overtime);
        WriteFloat(MSG_ENTITY, time);
        for (float t = 0; t < 4; t++)
            WriteFloat(MSG_ENTITY, cp.koth_rem[t]);
    }
    if (sf & CPG_STOPWATCH) {
        WriteByte(MSG_ENTITY, cp.sw_round);
        WriteByte(MSG_ENTITY, cp.sw_attacker);
        WriteByte(MSG_ENTITY, cp.sw_total);
        WriteByte(MSG_ENTITY, cp.sw_count[0]);
        WriteByte(MSG_ENTITY, cp.sw_count[1]);
        WriteFloat(MSG_ENTITY, cp.sw_time[0]);
        WriteFloat(MSG_ENTITY, cp.sw_time[1]);
    }
    return TRUE;
}
