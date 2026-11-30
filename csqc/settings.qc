DEFCVAR_FLOAT(fo_grentimer, 2);  // Sound, ending on the server's fuse
DEFCVAR_STRING(fo_grentimersound, "grentimer.wav");
DEFCVAR_FLOAT(fo_grentimervolume, 1);

// When set (not -1) and spectating, supercedes fo_grentimervolume.
DEFCVAR_FLOAT(fo_spec_grentimervolume, -1);

DEFCVAR_FLOAT(cg_draw_grentimer, 1);
DEFCVAR_FLOAT(tfx_grentimer_style, 2);

// Registers deltalisten on the player model, which everything player-related
// in tfx.qc depends on (grenade timers, team colours).  Bisect switch: it must
// be set before connecting, since deltalisten can only be established then.
DEFCVAR_FLOAT(cg_player_listener, 1);

// Team-coloured silhouette around other players.  Occluded by geometry, unlike
// the TFX_*_OUTLINE x-ray highlight, which is a separate thing.
//
//   0  off
//   1  auto -- picks an implementation; currently the shader script one
//   2  force the shader script: thickness is world-space, so distant players
//      get a thinner outline
//   3  force inline GLSL: constant thickness on screen at any range
// Off by default for now, while this is being tested.
DEFCVAR_FLOAT(cg_player_outline, 0);
// Outline thickness.  Clamped to 2, so raising it past that has no effect.
DEFCVAR_FLOAT(cg_player_outline_width, 1.5);
// Exponent on view depth, 0..1, controlling how the outline scales with
// range.  1 holds it a constant size on screen; below that it shrinks with
// distance, gently, so a far-off player is not overwhelmed by their own
// outline.  0 is a full world-space offset, shrinking as fast as the model.
DEFCVAR_FLOAT(cg_player_outline_dist, 0.9);

// Outline colours as "r g b".  Empty (the default) means follow the team
// colour, so blue players get a blue outline and red players a red one.
DEFCVAR_STRING(cg_player_outline_friendly, "");
DEFCVAR_STRING(cg_player_outline_enemy, "");


DEFCVAR_FLOAT(tf_oldscoreboard, 0);
DEFCVAR_FLOAT(fo_default_weapon, 0);
DEFCVAR_FLOAT(fo_team_color_crosshair, 0);

DEFCVAR_FLOAT(fo_hitaudio_enabled, 1);
DEFCVAR_FLOAT(fo_hitaudio_hurtself, 1);
DEFCVAR_FLOAT(fo_hitaudio_hurtteam, 1);
DEFCVAR_FLOAT(fo_hitaudio_hurtenemy, 1);
DEFCVAR_FLOAT(fo_hitaudio_killself, 1);
DEFCVAR_FLOAT(fo_hitaudio_killteam, 1);
DEFCVAR_FLOAT(fo_hitaudio_killenemy, 1);
DEFCVAR_FLOAT(fo_hitaudio_noarmour, 1);

DEFCVAR_FLOAT(fo_hittext_enabled, 1);
DEFCVAR_FLOAT(fo_hittext_size, 16);
DEFCVAR_FLOAT(fo_hittext_speed, 96);
DEFCVAR_FLOAT(fo_hittext_duration, 2);
DEFCVAR_FLOAT(fo_hittext_alpha, 1);
DEFCVAR_FLOAT(fo_hittext_rawdamage, 1);
DEFCVAR_FLOAT(fo_hittext_noarmour, 1);
DEFCVAR_FLOAT(fo_hittext_offset, 32);
DEFCVAR_FLOAT(fo_hittext_friendly, 0);
DEFCVAR_STRING(fo_hittext_colour, "");
DEFCVAR_STRING(fo_hittext_colour2, "");
DEFCVAR_STRING(fo_hittext_colour3, "");

DEFCVAR_FLOAT(fo_hud_idle_alpha, 0.3);
DEFCVAR_FLOAT(fo_adminrefresh, 2);

// 1: Force blue/red
// 2: Force attack/defense colors
// 3: Force enemy/team colors
DEFCVAR_FLOAT(tf_forcecolors, 0);
DEFCVAR_STRING(tf_color_enemy, "");
DEFCVAR_STRING(tf_color_team, "");
DEFCVAR_STRING(tf_color_attack, "");
DEFCVAR_STRING(tf_color_defense, "");

DEFCVAR_FLOAT(r_rocketlight, 1);
DEFCVAR_FLOAT(r_rocketlight, 1);

// Glow attached to player models.  CSQC has to add these lights itself --
// deltalisten takes the player entity away from the engine, which would
// otherwise apply them -- so the engine cvar had no say and the glow stayed on
// however it was set.  Items keep their glow either way; this is players only.
//
//   0  off for everyone
//   1  on for everyone
//   2  on for everyone except yourself
DEFCVAR_FLOAT(r_powerupglow, 1);
DEFCVAR_STRING(r_rocketlight_colour, "");  // Radius ignored.

DEFCVAR_STRING(r_dimlight_colour, "");
DEFCVAR_STRING(r_brightlight_colour, "");
DEFCVAR_STRING(r_redlight_colour, "");
DEFCVAR_STRING(r_bluelight_colour, "");

// Which web client this is, if any. Set from the engine config the page
// serves: 0 = a normal client, 1 = the demo player, 2 = the live viewer.
// Read through the helpers below rather than comparing the cvar, so the
// intent of a check is visible at the call site.
#define WEB_NONE 0
#define WEB_DEMO 1
#define WEB_LIVE 2
#define WEB_RACE 3

DEFCVAR_FLOAT(qwtf_web, 0);

inline float web_any()  { return CVARF(qwtf_web) != WEB_NONE; }
inline float web_demo() { return CVARF(qwtf_web) == WEB_DEMO; }
inline float web_live() { return CVARF(qwtf_web) == WEB_LIVE; }
inline float web_race() { return CVARF(qwtf_web) == WEB_RACE; }

DEFCVAR_FLOAT(tf_dispcam, 1);

struct {
    vector r_rocketlight_colour;
    vector tf_color_enemy, tf_color_team;
    vector tf_color_attack, tf_color_defense;

    vector fo_hittext_reg, fo_hittext_noarmor, fo_hittext_friendly;
    vector outline_friendly, outline_enemy;
    vector r_dimlight_colour, r_brightlight_colour;
    vector r_redlight_colour, r_bluelight_colour;
} CVAR;

static vector stov_def(string val, vector def) {
    return (val == "") ? def : stov(val);
}

static float kCvarUpdateInterval = 0.2;
void UpdateCachedCvars() {
    static float next;
    if (time < next)
        return;
    next = time + kCvarUpdateInterval;

    static float batch;
    batch = (batch + 1) % 3;
    switch (batch) {
    case 0:
        CVAR.r_rocketlight_colour = stov_def(CVARS(r_rocketlight_colour), '2.0 1.0 0.25');
        // Bright and saturated, and at matching intensity: colormod above 1
        // overbrightens, and team was at 1x against the enemy's 2x, so team
        // players read as washed out beside them.
        CVAR.tf_color_enemy = stov_def(CVARS(tf_color_enemy), '0 2 0');
        CVAR.tf_color_team = stov_def(CVARS(tf_color_team), '2 0 2');
        CVAR.tf_color_attack = stov_def(CVARS(tf_color_attack), '0.5 0.5 2');
        CVAR.tf_color_defense = stov_def(CVARS(tf_color_defense), '2 0.5 0.5');
        break;
    case 1:
        CVAR.fo_hittext_reg = stov_def(CVARS(fo_hittext_colour), '1 1 1');
        CVAR.fo_hittext_noarmor = stov_def(CVARS(fo_hittext_colour2), '1 0 1');
        CVAR.fo_hittext_friendly = stov_def(CVARS(fo_hittext_colour3), '1 0 0');

        // '0 0 0' is the "unset" marker -- an all-black outline would be
        // invisible anyway, so it is free to use as a sentinel.
        CVAR.outline_friendly =
            stov_def(CVARS(cg_player_outline_friendly), '0 0 0');
        CVAR.outline_enemy =
            stov_def(CVARS(cg_player_outline_enemy), '0 0 0');
        break;
    case 2:
        CVAR.r_brightlight_colour = stov_def(CVARS(r_brightlight_colour), '2 1 0.5');
        CVAR.r_dimlight_colour = stov_def(CVARS(r_dimlight_colour), '2 1 0.5');
        CVAR.r_redlight_colour = stov_def(CVARS(r_redlight_colour), '3 0.5 0.5');
        CVAR.r_bluelight_colour = stov_def(CVARS(r_bluelight_colour), '0.5 0.5 3');
        break;
    }
}

// Anything unrecognised reads as 1, so a bad value leaves the glow on rather
// than silently hiding it.
float PowerupGlowVisible(float is_local) {
    float mode = CVARF(r_powerupglow);
    if (mode == 0)
        return FALSE;
    if (mode == 2 && is_local)
        return FALSE;
    return TRUE;
}

void EffectToDynamicLight(vector org, float emask) {
    const float MASK_ALL = EF_BRIGHTLIGHT | EF_DIMLIGHT | EF_RED | EF_BLUE;
    if (emask & MASK_ALL == 0)
        return;

    float rad = 200;
    vector col = '0 0 0';
    if (emask & EF_BRIGHTLIGHT) {
        col += CVAR.r_brightlight_colour;
        rad = 400;
    }
    if (emask & EF_DIMLIGHT)
        col += CVAR.r_dimlight_colour;
    if (emask & EF_RED)
        col += CVAR.r_redlight_colour;
    if (emask & EF_BLUE)
        col += CVAR.r_bluelight_colour;

    dynamiclight_add(org, rad, col, 0, "", 0);
}
