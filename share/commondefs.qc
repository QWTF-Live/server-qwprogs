const string kLoginHash = "CRC16";
const string kLoginKey = "_qwtfl_login";
const string kLoginNonce = "_qwtfl_nonce";
const string kFoToken = "_fo_token";

const string kQWTF = "#QWTF.live: ";

struct FPPState {
    int index;
    float expires_at;
    float cmd_base;      // our command clock when this projectile appeared

#ifdef SSQC
    int flags;
    float dynamic_dt;
#endif

    union {
        int aux;
        int gren_type;
        int ammo_index;
    };
};

.FPPState fpp;

struct ConcState {
    float next, mag;
    float next_push, next_flip;
};
.ConcState conc_state;


enumflags {
    FPF_NO_REWIND,
};

#define TMPL_CONFIG_DATA(_OP) \
    _OP(1, Byte, float, min_ping_ms) \
    _OP(2, Short, float, tfx_flags) \
    _OP(2, Short, float, predict_flags) \
    _OP(2, Short, float, rewind_flags) \
    _OP(3, Byte,  float, static_newmis_ms) \
    _OP(3, Byte,  float, dynamic_newmis_ms) \
    _OP(3, Byte,  float, max_rewind_ms) \
    _OP(3, Byte,  float, max_rewind_slow_projectile_ms) \
    _OP(3, Byte,  float, max_rewind_fast_projectile_ms) \
    _OP(3, Short, float, rewind_fast_projectile_thresh) \
    _OP(4, Short, float, clown_flags) \
    _OP(4, Short, float, clown_grav) \
    _OP(5, Byte,  float, old_ng_rof) \
    _OP(5, Byte,  float, gren_beta_disable) \
    _OP(5, Byte,  float, fo_concuss) \
    _OP(6, Float, float, rj) \
    _OP(6, Float, float, pipe_cooldown) \
    _OP(7, Short, float, new_balance_flags) \
    _OP(7, Byte,  float, cmd_time)


// Suffix appended to the shader and particle effect names a client could
// otherwise redefine by name.  PHASH is a hash of the client sources, set in
// the Makefile and passed to both progs by the same make invocation, so the
// server derives the same particle names the client defines -- and the client
// downloads csprogs.dat from the server, so a mismatched pair never meets.
//
// Not a secret: any name is readable from the local progs.  The point is that
// it moves whenever the client code does, so an override has to be redone.
#define FO_NAME_SUFFIX PHASH

var struct {
#define DECLOP(_ig1, _ig2, _type, _field) \
    _type _field;
  TMPL_CONFIG_DATA(DECLOP)
#undef DECLOP
} tf_config;

enumflags {
    REWIND_PROJ_FIRE,
    REWIND_PROJ_TRAVEL,
    REWIND_FORWARD_PROJ_SELFKNOCK,
    REWIND_FORWARD_DOORS,
    REWIND_PROJ_CROSSING,
    REWIND_FULL_CREDIT,
};

string REWIND_DESC[] = {
    "rewind projectile on firing",
    "rewind on projectile travel",
    "forward projectile self-knockback",
    "open doors earlier for hpbs [requires rfd=1]",
    "catch a player and a projectile crossing paths within a frame",
    "full projectile credit for the command's age, every type [race mode]",
};

const float REWIND_DEFAULT_FLAGS = REWIND_PROJ_FIRE |
                                   REWIND_PROJ_TRAVEL |
                                   REWIND_FORWARD_PROJ_SELFKNOCK |
                                   REWIND_PROJ_CROSSING;


float RewindFlagEnabled(float flag) {
    return tf_config.rewind_flags & flag;
}

enumflags {
    TFX_DEFENSE_GRENTIMER,
    TFX_OFFENSE_GRENTIMER,
    TFX_SPEC_GRENTIMER,
    TFX_PREMATCH_EVERYTHING,
    TFX_SCOUT_SEE_ENEMIES,
    TFX_SPEC_OUTLINE,
    TFX_SPEC_SEEFLAG,
    TFX_OFFENSE_SEEFLAG,
    TFX_DEFENSE_SEEFLAG,
    TFX_OFFENSE_OUTLINE,
    TFX_DEFENSE_OUTLINE,
};

string TFX_DESC[] = {
    "Defense sees grenade timers (spies see enemies too)",
    "Offense sees grenade timers (spies see enemies too)",
    "Spectators see grenade timers",
    "Prematch see everything",
    "Scout sees enemies",
    "Spectators see outlines",
    "Spectators see flags",
    "Offense sees flag (always)",
    "Defense sees flag, when not carried",
    "Offense sees outlines",
    "Defense sees outlines",
};

float TFxEnabled(float flag) {
    return tf_config.tfx_flags & flag;
}

// Every route by which a grenade timer can reach someone's screen.  The server
// tests this before sending the prime/throw messages at all -- with none of
// these set nothing can render them, so the traffic is pure waste.
#define TFX_GRENTIMER_ANY \
    (TFX_OFFENSE_GRENTIMER | TFX_DEFENSE_GRENTIMER | TFX_SPEC_GRENTIMER | \
     TFX_PREMATCH_EVERYTHING)

const float TFX_DEFAULT_FLAGS = TFX_OFFENSE_GRENTIMER | TFX_SPEC_GRENTIMER;

enumflags {
    FOC_ON_DEF,  // apply foc_defaults
    FOC_ON_NODEF,
    FOC_AFF_MED,
    FOC_EASY_AIR,
    FOC_EASY_GROUND,
    FOC_DISTANCE,
    FOC_RED_MED,
};

const float foc_defaults = FOC_AFF_MED | FOC_EASY_AIR;

string FO_CONC[] = {
    "on (w/ defaults)",
    "on (no defaults)",
    "affects medic",
    "easy air control",
    "easy ground control",
    "distance based",
    "reduce medic effect",
};

enumflags {
    CLOWN_FAST_PROJECTILES,
    CLOWN_RUBBERGREN,
    CLOWN_PROJ_GRAVITY,
    CLOWN_LETHAL_TRANQ,
    CLOWN_CONC,
    CLOWN_STICKY_GRENS,
    CLOWN_STICKY_PIPES,
    CLOWN_SPAM_GRENADES,
};

string CLOWN_DESC[] = {
    "fast projectiles",
    "rubber grenades",
    "projectile gravity",
    "elephant tranq",
    "perma conc",
    "sticky grenades",
    "sticky pipes",
    "no grenade prime-time",
};

inline float IsClownMode(int flag) {
    return tf_config.clown_flags & flag;
}

const float SERVER_FPS = 77;
const float SERVER_FRAME_DT = 1/SERVER_FPS;
const float SERVER_FRAME_MS = SERVER_FRAME_DT * 1000.0;

#ifdef CSQC
// The one switch for every message this work prints: 1 reports divergences and
// the per-command traces, 2 adds every matched frame.  Declared here, with the
// macro that reads it, because it is wanted before any of the prediction files
// are compiled.
DEFCVAR_FLOAT(fopm_debug, 0);
#endif

// Prediction trace.  Server lines are prefixed "S:" and printed so they land in
// the log next to the client's own "C:" lines.
//
// Off unless asked for, at runtime as well as at compile time: these are
// per-command messages and a busy moment writes hundreds of lines a second.
// fopm_debug is the switch, and the only one: the client advertises it and the
// server prints while any client is asking.  Flip RJ_TRACE to 0 to strip the
// calls from the build entirely.
float RJ_On();
#define RJ_TRACE 1
#if RJ_TRACE
#define rj_trace(...) if (RJ_On()) printf(__VA_ARGS__)
#else
#define rj_trace(...)
#endif

.vector s_origin;

#define MAX_FLAGINFO_LINES  10
#define ENG_BUILDING_DISMANTLE_DISTANCE 100
#define ENG_BUILDING_MAINT_DISTANCE 80
#define ENG_DISPENSER_COST 100
#define ENG_SENTRY_COST 130

#define TFL_GAMEMODE_INFOKEY "tfl_gamemode"
#define GAMEMODE_CLAN       1
#define GAMEMODE_QUAD       2
#define GAMEMODE_DUEL       4
#define GAMEMODE_VOTE       8
#define GAMEMODE_PUG        16
#define GAMEMODE_RACE       32

#define MSG_FLAGINFOINIT    1
#define MSG_FLAGINFO        2
#define MSG_PREDICTSTATE    3

#define MSG_SBAR            4
#define MSG_GRENPRIMED      5
#define MSG_CLIENT_MENU     6
#define MSG_TEAMS_UPDATE    7
#define MSG_CLASSES_UPDATE  8
#define MSG_SENTRY_POS      9
#define MSG_DISPENSER_POS   10
#define MSG_SERVER_ADMIN_INFO   11
#define MSG_CAPTAINS        12
#define MSG_MOTD            13
#define MSG_PREMATCH        14
#define MSG_GRENTHROWN      15
#define MSG_ID              16
#define MSG_TEAM_SCORES     17
#define MSG_VOTE_MAPS       18
#define MSG_VOTE_UPDATE     19
#define MSG_VOTE_MAP_ADD    20
#define MSG_VOTE_MAP_DELETE 21
#define MSG_PAUSE           22
#define MSG_UNPAUSE         23
#define MSG_TFX_GRENTIMER   24
#define MSG_QUAD_ROUND_BEGIN 25
#define MSG_HITFLAG         26
// unused 27
#define MSG_CACHE_LOGIN     28
#define MSG_TFL_CONFIG      29
#define MSG_SOUND           30
#define MSG_NEXT_END_TIME   31
#define MSG_MENU_CANCEL     32
#define MSG_MIGRATE_LOGIN   33
#define MSG_SPAWN_DEBUG     34
#define MSG_PMDEBUG         35
#define MSG_PUSHVOLS        36
// The bot's silent journal: same body as MSG_PMDEBUG, gated on
// CSQC_JOURNAL instead. 37 is the bot-line route echo.
#define MSG_JOURNAL         38
// Where the pusher a player rides sits in the snapshot that message arrives
// with, for their movement replay (PP_SendRide, PM_ParseRide).
#define MSG_PM_RIDE         39
#define MSG_PM_KNOCK_ORDER  40
#define MSG_PM_HELD_BLAST   41
#define MSG_PM_SENTRY_HIT   42
#define MSG_PM_DOOR_PUSH    43
#define MSG_PM_DOOR_RETIRE  44
#define MSG_PM_DOOR_COLLIDE 45
// Race mode events, reliable, to everyone (share/race.qc, RACEMSG_*).
#define MSG_RACE            46
// Whether you have to sign in before joining a team (ssqc/login.qc).
#define MSG_NEED_LOGIN      47

// What happened to a player during one command, as each side saw it.  The
// client records its own while predicting; the server records its own and
// ships them to whoever asked, and the client lines the two up by input
// sequence to see which of them accounts for a divergence.  See pmdebug.qc.
enumflags {
    PMDE_JUMP,        // left the ground
    PMDE_LAND,        // arrived on the ground
    PMDE_WATER,       // waterlevel changed
    PMDE_KNOCK,       // an explosion push was applied
    PMDE_DAMAGE,      // damage moved them, explosion or otherwise
    PMDE_TELEPORT,    // put somewhere else outright
    PMDE_CONC,        // conc state changed
    PMDE_SPEED,       // the movement was clamped to maxspeed
    PMDE_PUSH,        // a trigger set the velocity outright (jump pad)
};

#define FLAGINFO_HOME       1
#define FLAGINFO_CARRIED    2
#define FLAGINFO_DROPPED    3
#define FLAGINFO_RETURNING  4
#define FLAGINFO_LOCATION   5
#define FLAGINFO_NOLOCATION 6

#define FLAGINFO_ICON_FLAG  0
#define FLAGINFO_ICON_BUTTON 1

#define MSG_MENU_SPY_FLAG_IVIS_ONLY     1
#define MSG_MENU_SPY_FLAG_UNDERCOVER    2
#define MSG_MENU_SPY_FLAG_FEIGNING      4

#define CLIENT_MENU_TEAM      1
#define CLIENT_MENU_CLASS     2
#define CLIENT_MENU_DROPAMMO  3
#define CLIENT_MENU_SCOUT     4
#define CLIENT_MENU_SPY       5
#define CLIENT_MENU_SPY_SKIN  6
#define CLIENT_MENU_SPY_TEAM  7
#define CLIENT_MENU_DETPACK   8
#define CLIENT_MENU_BUILD     9
#define CLIENT_MENU_ROTATE_SENTRY  10
#define CLIENT_MENU_FIX_DISPENSER  11
#define CLIENT_MENU_USE_DISPENSER  12
#define CLIENT_MENU_ADMIN  13
#define CLIENT_MENU_ADMIN_KICK  14
#define CLIENT_MENU_ADMIN_BAN  15
#define CLIENT_MENU_ADMIN_FORCE_SPEC  16
#define CLIENT_MENU_ADMIN_QUAD_TIMELIMIT  17
#define CLIENT_MENU_ADMIN_TIMELIMIT  18
#define CLIENT_MENU_ADMIN_FRAGLIMIT  19
#define CLIENT_MENU_VOTE    20
#define CLIENT_MENU_CAPTAIN_1    21
#define CLIENT_MENU_CAPTAIN_2    22
#define CLIENT_MENU_CAPTAIN_PICK   23
#define CLIENT_MENU_MAPS           24

#define BUTTON0 1
/* BUTTON1 not supported */
#define BUTTON2 2
#define BUTTON3 4
#define BUTTON4 8
#define BUTTON5 16
#define BUTTON6 32
#define BUTTON7 64
#define BUTTON8 128
// #define BUTTON9 2048
// #define BUTTON10 4096
// #define BUTTON11 8192
// #define BUTTON12 16384
// #define BUTTON13 32768
// #define BUTTON14 65536
// #define BUTTON15 131072
// #define BUTTON16 262144
//

#define BUTTON_ATTACK   BUTTON0
#define BUTTON_JUMP     BUTTON2
#define BUTTON_SPECIAL1 BUTTON3
#define BUTTON_SPECIAL2 BUTTON4
#define BUTTON_GRENADE1 BUTTON5
#define BUTTON_GRENADE2 BUTTON6
#define BUTTON_DROPFLAG BUTTON7

enumflags {
    HITFLAG_NOARMOUR,
    HITFLAG_KILLINGBLOW,
    HITFLAG_MEATSHOT,
    HITFLAG_HEADSHOT,
    HITFLAG_SELF,
    HITFLAG_FRIENDLY,
    HITFLAG_CUSS,
    HITFLAG_FEIGNEDENEMY,
    HITFLAG_NOAUDIO,
    HITFLAG_NOTEXT,
    HITFLAG_IMFLASHED,
    HITFLAG_KILLEDUNDERCOVERSPY,
};

enumflags {
    CSQC_WEAP_PRED,
    CSQC_PROJ_PRED,
    CSQC_PMOVE,
    CSQC_FORCE_POS,
    CSQC_SNIPER_SIGHT,
    // The client is reading the prediction journal, so send it one.  It is a
    // per-command message and nobody who is not looking at it should be paying
    // for it -- and the client is the only side that knows whether anybody is.
    CSQC_PMDEBUG,
    // Which pushes the movement replay applies, so the server can tell a
    // victim who has already felt a late push from one who will only see it
    // arrive (Knock_CatchUp).
    CSQC_KNOCK_SELF,
    CSQC_KNOCK_OTHER,
    // The bot reads the same per-command record as PMDEBUG, but asking for
    // it must stay silent: no rj_trace console spam, no join-time prints
    // for anyone else.  So it rides its own bit, which sets no global.
    CSQC_JOURNAL,
    // The client draws and collides with doors from their schedule
    // (share/doorpred.qc), so it is sent that instead of the engine copy.
    CSQC_DOOR_PRED,
};

enumflags {
    NBF_CONC_NEW_CAP,
    NBF_NO_CAP,
    // The server's scoutdash rule is off (scout.qc): the client predicted the
    // dash it then refused, again on every press.
    NBF_NO_SCOUT_DASH,
    // localinfo reload_interrupt: a weapon reloads whenever it is idle, and
    // firing stops the reload to shoot what it has loaded (share/weapons.qc).
    NBF_RELOAD_INTERRUPT,
};

string NBF_DESC[] = {
    "Reworked conc speed cap",
    "No conc speed cap",
    "No scout dash",
    "Interruptible reloads",
};

enumflags {
    PMF_JUMP_HELD,
};

enum {
    Eng_NotBuilding = 0,  // Must be 0
    Eng_BuildingDisp,
    Eng_BuildingSentry,
};

#define STATIC_INIT_ONCE() \
    static float _init = FALSE; \
    if (_init) return; \
    _init = TRUE

#define PERIODIC(_p) \
    static float _next; \
    if (time > _next && (_next = time + _p))

// Scoreboard stats, published as player userinfo by UpdateScoreboardInfo and
// read back by the scoreboard in status.qc.  Named here so the two sides
// cannot drift.
//
// Three characters each, and an s prefix to stay clear of the client settings
// that share this namespace (ad, cfpi, hg, owi, zf and friends).  The name is
// most of the message: a change is sent as svc_setinfo with the key and the
// value in full, to every client and into the mvd, so "teamafflicted" cost
// thirteen bytes per recipient per change where "sta" costs three.
// tfl_ver: one number for everything that changes how a demo has to be read.
//
// Serverinfo is recorded, so a demo carries the tfl_ver of the server that
// wrote it, and a reader -- our own scoreboard, or anything else parsing an
// mvd -- compares against the version a given change landed in rather than
// guessing.  Absent means older than 1.
//
// Bump TFL_VER for any change that alters what a reader has to do, and add a
// TFL_VER_* naming the version it landed in, so the comparison reads as what
// it is.  Never renumber one that has shipped.
// Private NOSPECS prediction packets and player-only door companions are not
// recorded; changes to their paired SSQC/CSQC readers do not version demos.
#define TFL_VER_INFOKEY "tfl_ver"
#define TFL_VER 5

// Separate from the above, and do not conflate them.  tfl_ver rides serverinfo
// and answers "how do I interpret this game", for a client or an mvd.  This one
// rides the opening event of the stats log and answers "how do I read this
// document", for the log parser -- which has read the key "version" since
// before tfl_ver existed.  The two version different things and move
// independently.
#define TFL_LOG_VERSION "v1"

// Why a changeClass record was written.  The record's real job is the
// timePlayed interval, and what closed it changes how a reader should treat
// that: a stint ended by a round or map boundary ran to exactly that boundary,
// where one ended by a disconnect ran to whenever they went.  Without this a
// reader has to approximate the boundary cases from the last event it saw.
// Control points (ssqc/controlpoint.qc): a point's state, its sendflags, and
// the round state's sendflags.
enum {
    CPS_IDLE,
    CPS_CAPPING,
    CPS_HELD,       // on it, fewer than team_numcap
    CPS_BLOCKED,    // another team is on it too
    CPS_REVERTING,  // the owner, or another capper, taking progress back
    CPS_DECAYING,   // nobody on it
};

enumflags {
    CPN_INFO,
    CPN_OWNER,
    CPN_CAP,
};
#define CPN_ALL (CPN_INFO | CPN_OWNER | CPN_CAP)

enumflags {
    CPG_MODE,
    CPG_KOTH,
    CPG_STOPWATCH,
};
#define CPG_ALL (CPG_MODE | CPG_KOTH | CPG_STOPWATCH)

#define CC_CHANGE     "change"      // picked a different class
#define CC_DISCONNECT "disconnect"  // left the game
#define CC_MAP_END    "mapEnd"      // map ending, everyone closed out
#define CC_MATCH_END  "matchEnd"    // match ending, everyone closed out

#define TFL_VER_SHORTSCOREKEYS 1   // scoreboard stats moved to the short names
#define TFL_VER_PADGATES       2   // each push volume ends with its team and class
#define TFL_VER_PROJGROUND     3   // projectile position updates carry grounded state
#define TFL_VER_RACE           4   // race: FOWP_RACE predict block, MSG_RACE, ENT_RACEGHOST, stats 44/45
#define TFL_VER_CONTROLPOINTS  5   // ENT_CONTROLPOINT and ENT_CPSTATE

// v1 name, then the name it replaced.
#define SBK_TEAM_APPARENT "stn"   // team as others see it; a spy's disguise
#define SBK_AFFLICTED     "saf"
#define SBK_TEAMAFFLICTED "sta"
#define SBK_DAMAGEGIVEN   "sdg"
#define SBK_DAMAGETAKEN   "sdt"
#define SBK_KILLS         "skl"
#define SBK_TEAMKILLS     "stk"
#define SBK_DEATHS        "sde"
#define SBK_CAPS          "scp"
#define SBK_TOUCHES       "sto"
#define SBK_TEAM          "stm"
#define SBK_CLASS         "spc"
#define SBK_READY         "srd"

#define SBK0_TEAM_APPARENT "tno"
#define SBK0_AFFLICTED     "afflicted"
#define SBK0_TEAMAFFLICTED "teamafflicted"
#define SBK0_DAMAGEGIVEN   "damagegiven"
#define SBK0_DAMAGETAKEN   "damagetaken"
#define SBK0_KILLS         "kills"
#define SBK0_TEAMKILLS     "teamkills"
#define SBK0_DEATHS        "deaths"
#define SBK0_CAPS          "caps"
#define SBK0_TOUCHES       "touches"
#define SBK0_TEAM          "team_no"
#define SBK0_CLASS         "playerclass"
#define SBK0_READY         "ready"

#ifndef SSQC
// Reading side: pick by the tfl_ver the server or the demo reports.  Refreshed
// per frame in main.qc.
float sb_keys_legacy;
#define SBKEY(_n) (sb_keys_legacy ? SBK0_##_n : SBK_##_n)
#endif
