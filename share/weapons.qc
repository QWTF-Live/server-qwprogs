#ifdef CSQC
/*
 * This is a hack so that we can have our client entity be closer to server for
 * shared code.  We'll refactor this on both sides to be cleaner incrementally,
 * but it gets us started.
 */
.float ammo_shells;
.float ammo_nails;
.float ammo_rockets;
.float ammo_cells;
#endif

// Use SlotIndex() to convert a slot if you're indexing an array.
Slot MakeSlot(float slot_num) {
    if (slot_num < 1 || slot_num > TF_NUM_SLOTS)
        errorf("invalid slot %d\n", slot_num);

    Slot result;
    result.id = slot_num;
    return result;
}

const Slot SlotMelee = { 4 };
const Slot SlotNull = { 0 };
// Convert comparisons through signed int for the fte_5768 float ABI.
inline float IsSlotNull(Slot slot) { return (int)(slot.id == 0); }
inline float IsSlotMelee(Slot slot) { return (int)(slot.id == 4); }
inline float IsSameSlot(Slot slot1, Slot slot2) { return (int)(slot1.id == slot2.id); }

// Returns dense [0..TF_NUM_SLOTS-1]
float SlotIndex(Slot slot) {
    if (slot.id > 4) {
        printf("ERROR: OOB slot id (%d) found.  Continuing.\n", (float)slot.id);
        return TF_NUM_SLOTS - 1;
    }
    return slot.id - 1;
}

enum AmmoType {
    AMMO_NONE,
    AMMO_SHELLS,
    AMMO_NAILS,
    AMMO_CELLS,
    AMMO_ROCKETS,
    AMMO_NUM_TYPES = AMMO_ROCKETS + 1,
};

struct FO_WeapModels;
struct FO_WeapToItem;

enum PredictionType {
    NO_PREDICT,
    PRED_MODEL,
    PRED_PROJ,
};

struct FO_WeapInfo {
    int weapon;  // Verification
    int predict_type;
    AmmoType ammo_type;
    float clip_size;
    float ammo_per_shot;
    float attack_time;
    float full_reload_time;
    float fire_in_anim;  // firing triggered from animation (e.g. continuous fire)

    // Fields below this are automatically initialized by Init.
    // ** Do not include in table. **
    float needs_reload;
    FO_WeapModels* models;
    FO_WeapToItem* items;
};

// -ve values are placeholders signifying conditional init based on game modes.
FO_WeapInfo weapon_info[] = {
    { WEAP_NONE,             NO_PREDICT, AMMO_NONE,    0, 0,  0.5,  0 },
    { WEAP_HOOK,             NO_PREDICT, AMMO_NONE,    0, 0,  0.5,  0 },
    { WEAP_KNIFE,            PRED_MODEL, AMMO_NONE,    0, 0,  0.5,  0 },
    { WEAP_MEDIKIT,          PRED_MODEL, AMMO_CELLS,   0, 0,  0.5,  0 },
    { WEAP_SPANNER,          PRED_MODEL, AMMO_CELLS,   0, 0,  0.5,  0 },
    { WEAP_AXE,              PRED_MODEL, AMMO_NONE,    0, 0,  0.5,  0 },
    { WEAP_SNIPER_RIFLE,     PRED_MODEL, AMMO_SHELLS, -9, 1,  1.5,  4 },
    { WEAP_AUTO_RIFLE,       PRED_MODEL, AMMO_SHELLS,  0, 1,  0.1,  0 },
    { WEAP_SHOTGUN,          PRED_MODEL, AMMO_SHELLS,  8, 1,  0.5,  2 },
    { WEAP_SUPER_SHOTGUN,    PRED_MODEL, AMMO_SHELLS, 16, 2,  0.7,  3 },
    { WEAP_NAILGUN,           PRED_PROJ, AMMO_NAILS,   0, 1,  0.2,  0, 1 },
    { WEAP_SUPER_NAILGUN,     PRED_PROJ, AMMO_NAILS,   0, 2,  0.2,  0, 1 },
    { WEAP_GRENADE_LAUNCHER , PRED_PROJ, AMMO_ROCKETS, 6, 1,  0.6,  4 },
    { WEAP_PIPE_LAUNCHER,     PRED_PROJ, AMMO_ROCKETS, 6, 1,  0.6,  4 },  // Overlaps GL
    { WEAP_FLAMETHROWER,      PRED_PROJ, AMMO_CELLS,   0, 1,  0.15, 0, 1 },
    { WEAP_ROCKET_LAUNCHER,   PRED_PROJ, AMMO_ROCKETS, 4, 1,  0.8,  5 },
    { WEAP_INCENDIARY,        PRED_PROJ, AMMO_ROCKETS, 0, 3,  0.9,    0 },
    { WEAP_ASSAULT_CANNON,    PRED_PROJ, AMMO_SHELLS, 100, 1,  0.2,  4, 1 },
    { WEAP_LIGHTNING,        NO_PREDICT, AMMO_CELLS,   0, 1,  0.1,  0 },
    { WEAP_DETPACK,          NO_PREDICT, AMMO_NONE,    0, 0,  0,    0 },
    { WEAP_TRANQ,             PRED_PROJ, AMMO_SHELLS,  0, 1,  1.5,  0 },
    { WEAP_RAILGUN,           PRED_PROJ, AMMO_NAILS,    0, 1,  0.4,  0 },
    { WEAP_IMPELLER,           PRED_PROJ, AMMO_NAILS,   0, 1,  0.6,  0 },
};

inline var FO_WeapInfo* FO_GetWeapInfo(float weapon) {
    return &weapon_info[weapon];
}

struct FO_ClassWeapons {
    float id;
    float slots[4];
    FO_WeapInfo *info[4];
};

// Indexed by class ID, e.g. PC_SOLDIER
FO_ClassWeapons class_weapons[] = {
    { PC_UNDEFINED, { 0, 0, 0, WEAP_AXE } },
    { PC_SCOUT, { WEAP_NAILGUN, WEAP_SHOTGUN, 0, WEAP_AXE } },
    { PC_SNIPER, { WEAP_SNIPER_RIFLE, WEAP_AUTO_RIFLE, WEAP_NAILGUN, WEAP_AXE } },
    { PC_SOLDIER, { WEAP_ROCKET_LAUNCHER, WEAP_SUPER_SHOTGUN, WEAP_SHOTGUN, WEAP_AXE } },
    { PC_DEMOMAN, { WEAP_GRENADE_LAUNCHER, WEAP_PIPE_LAUNCHER, WEAP_SHOTGUN, WEAP_AXE } },
    { PC_MEDIC, { WEAP_SUPER_NAILGUN, WEAP_SUPER_SHOTGUN, WEAP_SHOTGUN, WEAP_MEDIKIT } },
    { PC_HVYWEAP, { WEAP_ASSAULT_CANNON, WEAP_SUPER_SHOTGUN, WEAP_SHOTGUN, WEAP_AXE } },
    { PC_PYRO, { WEAP_INCENDIARY, WEAP_FLAMETHROWER, WEAP_SHOTGUN, WEAP_AXE } },
    { PC_SPY, { WEAP_TRANQ, WEAP_SUPER_SHOTGUN, WEAP_NAILGUN, WEAP_KNIFE } },
    { PC_ENGINEER, { WEAP_RAILGUN, WEAP_SUPER_SHOTGUN, WEAP_IMPELLER, WEAP_SPANNER } },
    { PC_RANDOM, { 0, 0, 0, WEAP_AXE } },  // TODO: Probably needs attention
    { PC_CIVILIAN, { 0, 0, 0, WEAP_AXE } },
};

enum {
    GREN_FIRST = 100,
    GREN_NORMAL = GREN_FIRST,
    GREN_CONC,
    GREN_NAIL,
    GREN_SHOCK,
    GREN_BURST,
    GREN_MIRV,
    GREN_NAPALM,
    GREN_FLARE,    // Not correctly predicted
    GREN_GAS,
    GREN_EMP,
    GREN_FLASH,
    GREN_CALTROP,
    GREN_MIRVLET,
    GREN_RED,
    GREN_PIPE,
    GREN_NONE,
};

// The last type fo_grenades has a row for.  Indexing either grenade table is
// only safe between GREN_FIRST and its own end, and the field being indexed by
// is an int on an entity that anything can zero or recycle.
const float GREN_LAST_DESC = GREN_NONE;

struct FO_GrenInfo {
    int id;
    string name;
    string model;
    int skin;
    string icon;
    vector avelocity;

    // Automatically initialized below this line.
    float modelindex;
    string logname;
};

FO_GrenInfo fo_grenades[] = {
    { GREN_NORMAL,  "normal",    "hgren2.mdl",     0, ICON_GREN_NORMAL, '300 300 300',},
    { GREN_CONC,    "concussion", "hgren2.mdl",    1, ICON_GREN_CONCUSSION, '300 300 300'},
    { GREN_NAIL,    "nail",       "biggren.mdl",   1, ICON_GREN_NAIL, '0 300 0'},
    { GREN_SHOCK,   "shock",      "biggren.mdl",   1, ICON_GREN_NAIL, '0 300 0'},
    { GREN_BURST,   "burst",      "biggren.mdl",   1, ICON_GREN_NAIL, '0 300 0'},
    { GREN_MIRV,    "mirv",       "biggren.mdl",   0, ICON_GREN_MIRV, '0 300 0'},
    { GREN_NAPALM,  "napalm",     "biggren.mdl",   2, ICON_GREN_NAPALM, '0 300 0'},
    { GREN_FLARE,   "flare",      "flare.mdl",     1, ICON_GREN_FLARE, '300 300 300'},
    { GREN_GAS,     "gas",        "grenade2.mdl",  3, ICON_GREN_GAS, '300 300 300'},
    { GREN_EMP,     "emp",        "grenade2.mdl",  4, ICON_GREN_EMP, '300 300 300'},
    { GREN_FLASH,   "flash",      "flashgren.mdl", 0, ICON_GREN_FLASH, '300 300 300'},
    { GREN_CALTROP, "caltrop",    "",              0, ICON_GREN_CALTROP, '300 300 300'},
    { GREN_MIRVLET, "mirv",       "grenade2.mdl",  1, ICON_GREN_NONE, '250 300 400'},
    { GREN_RED,     "gl",         "grenade2.mdl",  1, ICON_GREN_NONE, '300 300 300'},
    { GREN_PIPE,    "pipe",       "grenade2.mdl",  2, ICON_GREN_NONE, '300 300 300'},
    { GREN_NONE,    "none",       "",          0, ICON_GREN_NONE, '0 0 0'},
};

string FO_GrenName(float gtype) {
    switch (gtype) {
      case GREN_CONC: return "Concussion grenade";
      case GREN_NAIL: return "Nail grenade";
      case GREN_MIRV: return "Mirv grenade";
      case GREN_NAPALM: return "Napalm grenade";
      case GREN_FLARE: return "Flare";
      case GREN_GAS: return "Gas grenade";
      case GREN_EMP: return "EMP grenade";
      case GREN_FLASH: return "Flash grenade";
      case GREN_CALTROP: return "Caltrop canister";
      case GREN_SHOCK: return "Shock grenade";
      case GREN_BURST: return "Burst grenade";
      default: return "Grenade";
  }
}

// How a blast turns into velocity.  One distinction, named once: what a
// grenade type explodes into, what a pending blast is, and what the shared
// evaluator does with it are all the same question.
enum {
    KNOCK_RADIUS,   // adds to velocity
    KNOCK_BOUNCE,   // replaces it: a conc's direction is the whole of the effect
    KNOCK_DIRECT,   // a hit, not a blast: full damage, no falloff
};

// What a direct rocket hit shoves with.  The damage it deals is 92 + a roll of
// 20 and stays that way; the push is this whether the roll is 92 or 112.
//
// A blast is something the client can evaluate for itself -- it knows where the
// explosion was and where it is -- but a die roll is not, and the push was
// coming out thirty per cent short because the client was predicting a radius
// blast against a direct hit that is excluded from the radius pass entirely.
// Predicting the mean would leave it ten per cent out every single time, which
// at these magnitudes is sixty units a second of correction on the one player
// who feels it.  Fixing the number costs nothing anyone can see: the damage
// still varies, only the shove does not.
const float KNOCK_DIRECT_DMG = 102;
// The incendiary's direct hit rolls 42 + 20 and had no fixed push at all, so
// the client -- which handles rockets and incendiaries in one place -- was
// predicting the rocket's 102 against a shove of about half that.
const float KNOCK_DIRECT_IC_DMG = 52;

struct FO_GrenExp {
    int type;
    int dmg;
    int deathmsg;

};

float FO_GrenGetExp(int gren_type, __out FO_GrenExp exp) {
    exp.type = KNOCK_RADIUS;
    switch (gren_type) {
        case GREN_NORMAL:
            exp.dmg = 180;
            exp.deathmsg = DMSG_GREN_HAND;
            break;
        case GREN_MIRVLET:
            exp.dmg = 180;
            exp.deathmsg = DMSG_GREN_MIRV;
            break;
        case GREN_CONC:
            exp.dmg = 240;
            exp.type = KNOCK_BOUNCE;
            break;
        case GREN_MIRV:
            exp.dmg = 100;
            exp.deathmsg = DMSG_GREN_MIRV;
            break;
        case GREN_RED:   // the grenade launcher's, on its fuse (GrenadeExplode)
            exp.dmg = 120;
            exp.deathmsg = DMSG_GRENADEL;
            break;
        default:
            return FALSE;
    }

    return TRUE;
}

struct FO_ClassGrenades {
    float id;
    float gren[2];
};

FO_ClassGrenades class_grenades[] = {
    { PC_UNDEFINED, {GREN_NONE,   GREN_NONE} },
    { PC_SCOUT,     {GREN_FLASH,  GREN_CONC} },
    { PC_SNIPER,    {GREN_NORMAL, GREN_FLARE} },
    { PC_SOLDIER,   {GREN_NORMAL, GREN_SHOCK} },
    { PC_DEMOMAN,   {GREN_NORMAL, GREN_MIRV} },
    { PC_MEDIC,     {GREN_NORMAL, GREN_CONC} },
    { PC_HVYWEAP,   {GREN_NORMAL, GREN_MIRV} },
    { PC_PYRO,      {GREN_NORMAL, GREN_NAPALM} },
    { PC_SPY,       {GREN_NORMAL, GREN_GAS} },
    { PC_ENGINEER,  {GREN_NORMAL, GREN_EMP} },
    { PC_RANDOM,    {GREN_NONE,   GREN_NONE} },  // TODO: Probably needs attention
    { PC_CIVILIAN,  {GREN_NONE,   GREN_NONE} },
};

// Both ends.  The low guard has been here a while -- a zeroed gren_type indexes
// at minus a hundred -- but the high end was open, and the enum runs past the
// table: GREN_MIRVLET, GREN_RED, GREN_PIPE and GREN_NONE are all valid values
// of the field and none of them has a row here.
FO_GrenInfo* FO_GrenDesc(float gren_type) {
    if (gren_type < GREN_FIRST || gren_type > GREN_LAST_DESC) {
        // Once.  Whatever hands this a bad type hands it the same bad type on
        // every frame the projectile lives, and a per-call print buries the
        // console it is trying to report into.
        PRINT_ONCE("proj bad gren_type [%d], tell newby\n", gren_type);
        gren_type = GREN_FIRST;
    }
    return &fo_grenades[gren_type - GREN_FIRST];
}

FO_GrenInfo* FO_ClassGren(int playerclass, int index) {
    return FO_GrenDesc(class_grenades[playerclass].gren[index]);
}

// Grenade 1 is the class's first slot: the normal grenade for everyone but the
// scout, whose is the flash.  It alone has a ping credit (Forward_ProjectOffset)
// and alone gets a predicted copy of its throw (W_ThrowGren).
float FO_IsGren1(int playerclass, int gren_type) {
    return (gren_type != GREN_NONE && class_grenades[playerclass].gren[0] == gren_type) ? TRUE : FALSE;
}

// Per-player settings the weapon code consults on every command, defined once
// for both sides: the short key, then the long one, then the default, read as
// on/off or a number.  Neither side parses userinfo per lookup: the server
// caches them on the player (FO_RefreshUserSettings, on connect and on
// setinfo), the client once a frame (FO_RefreshLocalSettings).
//   cfpi: the pyro's first two slots are swapped.
//   owi:  impulses 1-7 pick weapons the classic way rather than slots 1-4.
//   hg:   a grenade key primes while held and throws on release.
#define SETTING_CFPI "cfpi", "cf_pyro_impulses", "off"
#define SETTING_OWI "owi", "old_weapon_impulses", "off"
#define SETTING_HG "hg", "hold_grens", "off"

#ifdef SSQC
float (entity ent, string ps_short, string ps_setting, string ps_default) FO_GetUserSetting;

float IsUsingOldImpulses() {
    return self.setting_owi;
}

float IsHoldGrenades() {
    return self.setting_hg;
}

FO_GrenInfo* FO_PlayerGren(entity player, int index) {
    return FO_ClassGren(player.playerclass, index);
}
#else
string(entity e, string key) infokey = #80;

float csqc_get_user_setting(string s_short, string s_long, string def) {
    string s = getplayerkeyvalue(player_localnum, s_short);
    if (s == "") {
        s = getplayerkeyvalue(player_localnum, s_long);
        if (s == "")
            s = def;
    }

    switch (s) {
        case "on": return TRUE;
        case "off": return FALSE;
        default: return stof(s);
    }
}

// The local player's copies of the settings above, refreshed at the top of
// every frame: prediction consults them many times a frame.
float cs_setting_cfpi, cs_setting_owi, cs_setting_hg;

void FO_RefreshLocalSettings() {
    cs_setting_cfpi = csqc_get_user_setting(SETTING_CFPI);
    cs_setting_owi = csqc_get_user_setting(SETTING_OWI);
    cs_setting_hg = csqc_get_user_setting(SETTING_HG);
}

float IsUsingOldImpulses() {
    return cs_setting_owi;
}

float IsHoldGrenades() {
    return cs_setting_hg;
}
#endif
// We keep these out of the main table just to keep things a little more
// wieldly/readable.
static string weapon_names[] = {
    "None", "Hook", "Knife", "Medikit", "Spanner", "Axe", "Sniper Rifle",
    "Auto Rifle", "Shotgun", "Super Shotgun", "Nailgun", "Super Nailgun",
    "Grenade Launcher", "Pipebomb Launcher", "Flamethrower", "Rocket Launcher",
    "Incendiary Launcher", "Assault Cannon", "Lightning Gun", "Detpack",
    "Tranquilizer", "Railgun", "Impeller"
};

string FO_GetWeapName(float weapon) {
    return weapon_names[weapon];
}


struct FO_WeapModels {
    int weapon;
    string model;

    // Automatically populated.
    int modelindex;

};

static FO_WeapModels weapon_models[] = {
  { WEAP_NONE,             ""},
  { WEAP_HOOK,             "progs/v_grap.mdl" },
  { WEAP_KNIFE,            "progs/v_knife.mdl" },
  { WEAP_MEDIKIT,          "progs/v_medi.mdl" },
  { WEAP_SPANNER,          "progs/v_span.mdl" },
  { WEAP_AXE,              "progs/v_axe.mdl" },
  { WEAP_SNIPER_RIFLE,     "progs/v_srifle.mdl" },
  { WEAP_AUTO_RIFLE,       "progs/v_srifle.mdl" },
  { WEAP_SHOTGUN,          "progs/v_shot.mdl" },
  { WEAP_SUPER_SHOTGUN,    "progs/v_shot2.mdl" },
  { WEAP_NAILGUN,          "progs/v_nail.mdl" },
  { WEAP_SUPER_NAILGUN,    "progs/v_nail2.mdl" },
  { WEAP_GRENADE_LAUNCHER, "progs/v_rock.mdl" },
  { WEAP_PIPE_LAUNCHER,    "progs/v_pipe.mdl" },
  { WEAP_FLAMETHROWER,     "progs/v_flame.mdl" },
  { WEAP_ROCKET_LAUNCHER,  "progs/v_rock2.mdl" },
  { WEAP_INCENDIARY,       "progs/v_irock.mdl" },
  { WEAP_ASSAULT_CANNON,   "progs/v_asscan.mdl" },
  { WEAP_LIGHTNING,        "" },
  { WEAP_DETPACK,          "" },
  { WEAP_TRANQ,            "progs/v_tranq.mdl" },
  { WEAP_RAILGUN,          "progs/v_rail.mdl" },
  { WEAP_IMPELLER,          "progs/v_light.mdl" },
};

// REQUIRES: Order must match above.
static string AMMO_to_s[] = {"none", "shells", "nails", "cells", "rockets"};

Slot WEAP_to_slot(float playerclass, float weapon) {
    for (float i = 0; i < TF_NUM_SLOTS; i++) {
        if (class_weapons[playerclass].slots[i] == weapon)
            return MakeSlot(i + 1);
    }
    return SlotNull;
}

struct FO_WeapToItem {
    int weapon;
    float it_weapon;

    // Fields below this line automatically populated.
    float ammo_mask;
};

FO_WeapToItem weapon_to_items[] = {
    { WEAP_NONE,             0},
    { WEAP_HOOK,             IT_HOOK},
    { WEAP_KNIFE,            0},
    { WEAP_MEDIKIT,          0},
    { WEAP_SPANNER,          0},
    { WEAP_AXE,              0},
    { WEAP_SNIPER_RIFLE,     IT_SHOTGUN},
    { WEAP_AUTO_RIFLE,       IT_SUPER_SHOTGUN},
    { WEAP_SHOTGUN,          IT_SHOTGUN},
    { WEAP_SUPER_SHOTGUN,    IT_SUPER_SHOTGUN},
    { WEAP_NAILGUN,          IT_NAILGUN},
    { WEAP_SUPER_NAILGUN,    IT_SUPER_NAILGUN},
    { WEAP_GRENADE_LAUNCHER, IT_GRENADE_LAUNCHER},
    { WEAP_PIPE_LAUNCHER,    IT_GRENADE_LAUNCHER},
    { WEAP_FLAMETHROWER,     IT_GRENADE_LAUNCHER},
    { WEAP_ROCKET_LAUNCHER,  IT_ROCKET_LAUNCHER},
    { WEAP_INCENDIARY,       IT_ROCKET_LAUNCHER},
    { WEAP_ASSAULT_CANNON,   IT_ROCKET_LAUNCHER},
    { WEAP_LIGHTNING,        IT_LIGHTNING},
    { WEAP_DETPACK,          0},
    { WEAP_TRANQ,            IT_SHOTGUN},
    { WEAP_RAILGUN,          IT_SHOTGUN},
    { WEAP_IMPELLER,          IT_SHOTGUN},
};

float FO_WeapAvailable(float weapon) {
    return TRUE;
}

// The weapon in a class's slot.  pyro_swapped is the asking player's cfpi
// setting (SETTING_CFPI): the caller passes it, since only the caller knows
// whose weapon this is -- self is not always that player.
FO_WeapInfo* FO_SlotWeapInfo(float playerclass, Slot slot, float pyro_swapped) {
    if (IsSlotNull(slot))
        return FO_GetWeapInfo(WEAP_NONE);

    float idx = SlotIndex(slot);
    if (playerclass == PC_PYRO && (idx == 0 || idx == 1) && pyro_swapped)
        idx = 1 - idx;

    FO_WeapInfo* wi = class_weapons[playerclass]->info[idx];

    if (!wi || !FO_WeapAvailable(wi->weapon))
        return FO_GetWeapInfo(WEAP_NONE);

    return wi;
}

#ifndef CSQC
// Whether the player's class carries the weapon in any slot.  WEAP_* are
// indices, not bits, so there is no mask of them to test against.
float FO_HasWeapon(entity player, float weapon) {
    return !IsSlotNull(WEAP_to_slot(player.playerclass, weapon));
}
#endif

float OldNgRof() {
    return tf_config.old_ng_rof;
}

// Slightly awkward construction, but convenient for calling from CSQC and SSQC.
float FO_NumClipStillLoading(FO_WeapInfo* wi, float now, float reload_finished) {
    float tick = (wi->ammo_per_shot / wi->clip_size) * wi->full_reload_time;
    return ceil((reload_finished - now) / tick) * wi->ammo_per_shot;
}

float FO_CanReloadMsg(FO_WeapInfo* wi, int ammo_remaining, int clip_fired,
                      string* msg = __NULL__) {

    if (!wi->needs_reload || wi->ammo_type == AMMO_NONE) {
        if (msg) *msg = "No clip for this weapon";
    } else if (clip_fired == 0) {
        if (msg) *msg = "Clip full\n";
    } else if (ammo_remaining == 0) {
        if (msg) *msg = strcat("Out of ", AMMO_to_s[wi->ammo_type], "\n");
    } else if ((wi->clip_size - clip_fired) * wi->ammo_per_shot >= ammo_remaining) {
        if (msg) *msg = strcat("All ", AMMO_to_s[wi->ammo_type], " are in the clip\n");
    } else {
        return TRUE;
    }

    return FALSE;  // msg filled in above.
}

// Interruptible reloads (localinfo reload_interrupt).  The reload credits the
// whole clip when it starts, as ever, and what is still loading is shown
// against it; firing a loaded shot ends the reload and gives back to the clip
// only what had not loaded.  A weapon reloads whenever it is idle, the weapon
// in hand only, so the reload in progress is always the current slot's.
float ReloadInterrupt() {
    return tf_config.new_balance_flags & NBF_RELOAD_INTERRUPT;
}

// What a reload started at `started` has still to load at `now`.  At most the
// reload's own amount: FO_NumClipStillLoading counts whole shots, and a reload
// of an odd shell for the super shotgun is half of one.
float FO_ReloadStillLoading(FO_WeapInfo* wi, float now, float started,
                            float finished) {
    float amount = rint((finished - started) * wi->clip_size / wi->full_reload_time);
    return max(0, min(FO_NumClipStillLoading(wi, now, finished), amount));
}

float self_class();
Slot self_current_slot();
float* self_clip_fired(Slot slot);
float self_pyro_swapped();

float FO_CurrentWeapon() {
    FO_WeapInfo* wi = FO_SlotWeapInfo(self_class(), self_current_slot(), self_pyro_swapped());
    if (!wi)
        return WEAP_NONE;
    return wi->weapon;
}

#ifdef SSQC
float FO_PlayerCurrentWeapon(entity player) {
    FO_WeapInfo* wi = FO_SlotWeapInfo(player.playerclass, player.current_slot, player.setting_cfpi);
    if (!wi)
        return WEAP_NONE;
    return wi->weapon;
}

struct FO_WeapState {
    float weapon;
    Slot slot;

    // Constant and relative to weapon.  TODO, migrate similar to WeapInfo.
    FO_WeapInfo* wi;

    /* These are relative to the player passed. */
    float* ammo_remaining;
    float* clip_fired;
};


float* W_ammo_to_p(entity player, AmmoType ammo_type);

void FO_FillWeapState(entity player, Slot slot, FO_WeapState* result) {
    FO_WeapInfo* wi = FO_SlotWeapInfo(player.playerclass, slot, player.setting_cfpi);

    result->weapon =  wi->weapon;
    result->slot = slot;
    result->wi = wi;

    result->ammo_remaining = W_ammo_to_p(player, wi->ammo_type);

    if (!IsSlotNull(slot))
        result->clip_fired = &player.clip_fired[SlotIndex(slot)];
    else
        result->clip_fired = __NULL__;

    // Special case: Overlap with grenade launcher.
    if (wi->weapon == WEAP_PIPE_LAUNCHER)
        result->clip_fired = &player.clip_fired[0];
}


// Expand at the call site to avoid the inline void regression in FTEQCC 6729.
#define FO_FillCurrentWeapState(result) FO_FillWeapState(self, self.current_slot, (result))

void (float att_delay) Attack_Finished;

void W_UpdateCurrentWeapon(entity pl);
void sprint_pred(entity client, float msglevel, string s);

void FO_ReloadFrame() {
    if (self.tfstate & TFSTATE_RELOADING == 0)
        return;

    FO_WeapState ws;
    FO_FillWeapState(self, self.current_slot, &ws);
    FO_WeapInfo* wi = ws.wi;

    if (self.reload_finished && (time >= self.reload_finished)) {
        self.tfstate &= ~TFSTATE_RELOADING;
        W_UpdateCurrentWeapon(self);
        // Interruptible, a reload follows every burst; the bar says when.
        if (!ReloadInterrupt())
            sprint_pred(self, PRINT_HIGH, "Finished reloading\n");

        return;
    }

    if (wi->weapon == WEAP_NONE)
        return;
}

float FO_CanReloadSlotMsg(Slot slot, FO_WeapState* ws, string* msg = __NULL__) {
    if (ReloadInterrupt() && !IsSameSlot(slot, self.current_slot)) {
        if (msg) *msg = "Only the weapon in hand reloads\n";
        return FALSE;
    }
    return FO_CanReloadMsg(ws->wi, *ws->ammo_remaining, *ws->clip_fired, msg);
}

float FO_CanReload(Slot slot) {
    FO_WeapState ws;
    FO_FillWeapState(self, slot, &ws);

    return FO_CanReloadSlotMsg(slot, &ws);
}

void FO_ReloadSlot(Slot slot, float force, float quiet = FALSE) {
    if (self.tfstate & TFSTATE_RELOADING || IsSlotNull(slot))
        return;

    FO_WeapState ws;
    FO_FillWeapState(self, slot, &ws);
    FO_WeapInfo* wi = ws->wi;

    if (!wi->needs_reload)
        return;

    string msg;
    if (!FO_CanReloadSlotMsg(slot, &ws, &msg)) {
        sprint_pred(self, PRINT_HIGH, msg);
        return;
    }

    if (!quiet)
        sprint_pred(self, PRINT_HIGH,
               strcat("Reloading ", FO_GetWeapName(ws->weapon), "...\n"));

    // Not when firing ends the reload: it would hold the shot that does.
    if (!ReloadInterrupt())
        Attack_Finished(wi->attack_time);  // Carried.. but not sure it's necessary.

    self.tfstate |= TFSTATE_RELOADING;

    float reload_count = min(*ws->clip_fired, *ws->ammo_remaining);
    float reload_duration =
        (reload_count / wi->clip_size) * wi->full_reload_time;

    // TODO: Make ammo in clip independent from ammo_remaining (so you can't
    // have shots in clip that are discarded and other weirdness.)
    (*ws->clip_fired) -= reload_count;

    self.reload_started = time;
    self.reload_finished = time + reload_duration;
}

// Interruptible reloads: end the reload in progress, handing back to the clip
// what it had not loaded yet.  With `for_shot`, only when a shot has loaded
// (the clip as it stands now holds one), and the reload goes on otherwise.
// Mirrored by WP_StopReload (csqc/weapon_predict.qc).
float FO_StopReload(float for_shot) {
    if (!(self.tfstate & TFSTATE_RELOADING) || !ReloadInterrupt())
        return FALSE;

    FO_WeapState ws;
    FO_FillCurrentWeapState(&ws);
    FO_WeapInfo* wi = ws->wi;

    if (wi->needs_reload) {
        float still = FO_ReloadStillLoading(wi, time, self.reload_started,
                                            self.reload_finished);
        if (for_shot && wi->clip_size - *ws->clip_fired - still < wi->ammo_per_shot)
            return FALSE;
        *ws->clip_fired = min(*ws->clip_fired + still, wi->clip_size);
    }

    self.tfstate &= ~TFSTATE_RELOADING;
    return TRUE;
}

// Interruptible reloads: once the weapon in hand has finished its shot and
// the attack is let go, reload whatever it has fired.  After the weapon frame,
// as WP_AutoReload is after the client's.
void FO_AutoReload() {
    if (!ReloadInterrupt() || self.button0 || IsSlotNull(self.current_slot))
        return;
    if (self.tfstate & (TFSTATE_RELOADING | TFSTATE_NO_WEAPON | TFSTATE_AC_MASK |
                        TFSTATE_AIMING))
        return;
    if (time < self.attack_finished)
        return;

    FO_WeapState ws;
    FO_FillCurrentWeapState(&ws);
    if ((ws->wi)->needs_reload && FO_CanReloadSlotMsg(self.current_slot, &ws))
        FO_ReloadSlot(self.current_slot, FALSE, TRUE);
}

float FO_CheckForReload() {
    FO_WeapState ws;
    FO_FillCurrentWeapState(&ws);
    FO_WeapInfo* wi = ws->wi;

    if (wi->needs_reload && *ws->clip_fired >= wi->clip_size &&
        *ws->ammo_remaining >= wi->ammo_per_shot) {
        // Interruptible, firing through the reload forces one per shot.
        FO_ReloadSlot(self.current_slot, TRUE, ReloadInterrupt());
        return TRUE;
    } else {
        return FALSE;
    }
}

void FO_InstantReloadAllWeapons(entity player) {
    player.tfstate &= ~TFSTATE_RELOADING;
    player.reload_finished = 0;
    for (int i = 0; i < TF_NUM_SLOTS; i++)
        player.clip_fired[i] = 0;
}
#endif

struct ImpulseWeapon {
    int class;
    float weapons[7];

    // Autogenerated
    Slot slots[7];
};

ImpulseWeapon impulse_weapons[] = {
    { PC_UNDEFINED, { WEAP_AXE } },
    { PC_SCOUT,
        { WEAP_AXE, WEAP_SHOTGUN, 0, WEAP_NAILGUN } },
    { PC_SNIPER,
        { WEAP_AXE, WEAP_SNIPER_RIFLE, WEAP_AUTO_RIFLE, WEAP_NAILGUN } },
    { PC_SOLDIER,
        { WEAP_AXE, WEAP_SHOTGUN, WEAP_SUPER_SHOTGUN, 0, 0, 0, WEAP_ROCKET_LAUNCHER } },
    { PC_DEMOMAN,
        { WEAP_AXE, WEAP_SHOTGUN, 0, 0, 0, WEAP_GRENADE_LAUNCHER, WEAP_PIPE_LAUNCHER} },
    { PC_MEDIC,
        { WEAP_MEDIKIT, WEAP_SHOTGUN, WEAP_SUPER_SHOTGUN, 0, WEAP_SUPER_NAILGUN } },
    { PC_HVYWEAP,
        { WEAP_AXE, WEAP_SHOTGUN, WEAP_SUPER_SHOTGUN, 0, 0, 0, WEAP_ASSAULT_CANNON } },
    { PC_PYRO,
        { WEAP_AXE, WEAP_SHOTGUN, 0, 0, 0, WEAP_FLAMETHROWER, WEAP_INCENDIARY } },
    { PC_SPY,
        { WEAP_KNIFE, WEAP_TRANQ, WEAP_SUPER_SHOTGUN, WEAP_NAILGUN } },
    { PC_ENGINEER,
        { WEAP_SPANNER, WEAP_RAILGUN, WEAP_SUPER_SHOTGUN, WEAP_IMPELLER } },
    { PC_RANDOM, { WEAP_AXE } },  // Never instantiated
    { PC_CIVILIAN,  { WEAP_AXE } },
};

Slot FO_ImpulseToSlot(float playerclass, float impulse) {
    if (impulse < 1 || impulse > 7) return SlotNull;
    Slot r = impulse_weapons[playerclass].slots[impulse - 1];
    return r;
}

Slot FO_SlotByInput(float playerclass, float input) {
    if (input >= TF_SLOT1 && input <= TF_SLOT4)
        return MakeSlot(input - TF_SLOT1 + 1);
    else if (IsUsingOldImpulses() && (input >= 1 && input <= 7)) {
        return impulse_weapons[playerclass].slots[input - 1];
    } else if (input >= 1 && input <= TF_NUM_SLOTS) {
        return MakeSlot(input);
    } else {
        return SlotNull;
    }
}

Slot FO_FindPrevNextWeaponSlot(float playerclass, Slot slot, float is_prev) {
    float i, len;
    float direction = is_prev ? -1 : 1;

    if (IsUsingOldImpulses()) {
        ImpulseWeapon* impulse_table = &impulse_weapons[playerclass];
        // For reasons that seem to rhyme with -ompilerbug, reads from
        // impulse_table[offset] return junk so we use a pointer cursor.
        Slot* cur;
        len = 7;
        direction = (direction + len) % len;

        for (i = 0; i < len; i++) {
            cur = &impulse_table.slots[i];
            if (IsSameSlot(*cur, slot))
                break;
        }
        do {
            i = (i + direction) % len;
            if (!FO_WeapAvailable(impulse_table.weapons[i]))
                continue;
            cur = &impulse_table.slots[i];
        } while (IsSlotNull(*cur));

        // Technically this will flip OWI+CFPI, but this is a nonsense combo.
        return *cur;
    } else {
        len = 4;
        direction = (direction + len) % len;
        float idx = SlotIndex(slot);
        for (i = 0; i < len - 1; i++) {
            idx += direction;
            Slot c = MakeSlot(1 + (idx % len));
            FO_WeapInfo* wi = FO_SlotWeapInfo(playerclass, c, self_pyro_swapped());
            if (wi->weapon != WEAP_NONE)
                return c;
        }

        return slot;
    }
}


void FO_Weapons_Init() {
    float i, j;

    ASSERTD_EQ(weapon_names.length, weapon_info.length);

    FO_WeapInfo* WI_sr = FO_GetWeapInfo(WEAP_SNIPER_RIFLE);

    for (i = 0; i < weapon_info.length; i++) {
        FO_WeapInfo* wi = &weapon_info[i];

        if (wi->weapon == WEAP_PIPE_LAUNCHER) {
            FO_WeapInfo* parent = FO_GetWeapInfo(WEAP_GRENADE_LAUNCHER);
            wi->ammo_type = parent->ammo_type;
            wi->clip_size = parent->clip_size;
            wi->full_reload_time = parent->full_reload_time;
            wi->needs_reload = parent->needs_reload;
        } else if (wi->clip_size > 0) {
            wi->needs_reload = TRUE;
        } else {
            wi->needs_reload = FALSE;
        }

        FO_WeapModels* wm = &weapon_models[i];
        precache_model(wm->model);
#ifdef CSQC
        wm->modelindex = getmodelindex(wm->model);
#endif
        wi->models = wm;

        FO_WeapToItem* wti = &weapon_to_items[i];

        wi->items = wti;
        switch (wi->ammo_type) {
            case AMMO_SHELLS: wti->ammo_mask = IT_SHELLS; break;
            case AMMO_CELLS: wti->ammo_mask = IT_CELLS; break;
            case AMMO_NAILS: wti->ammo_mask = IT_NAILS; break;
            case AMMO_ROCKETS: wti->ammo_mask = IT_ROCKETS; break;
        }
    }

    if (OldNgRof()) {
        FO_WeapInfo* wi = FO_GetWeapInfo(WEAP_NAILGUN);
        wi->ammo_per_shot = 2;
        FO_WeapInfo* wi = FO_GetWeapInfo(WEAP_SUPER_NAILGUN);
        wi->ammo_per_shot = 4;
    }

    for (i = 0; i < class_weapons.length; i++) {
        for (j = 0; j < 4; j++) {
            FO_ClassWeapons* cw = &class_weapons[i];

            if (cw->slots[j])
                cw->info[j] = &weapon_info[cw->slots[j]];
            else
                cw->info[j] = &weapon_info[0];  // WEAP_NONE
        }
    }

    for (i = 0; i < impulse_weapons.length; i++) {
        ImpulseWeapon* iw = &impulse_weapons[i];

        for (j = 0; j < 7; j++)
            if (iw->weapons[j])
                iw->slots[j] = WEAP_to_slot(iw->class, iw->weapons[j]);
    }

    for (i = 0; i < fo_grenades.length; i++) {
        FO_GrenInfo* gdesc = &fo_grenades[i];
        ASSERTD_EQ(GREN_FIRST + i, gdesc->id);

        gdesc->logname = gdesc->name;
        if (i < GREN_RED)
            gdesc->logname = strcat(strtolower(gdesc->logname), "grenade");

        if (gdesc->model != "") {
            gdesc->model = strcat("progs/", gdesc->model);
            gdesc->modelindex = getmodelindex(gdesc->model);
        }
    }

    for (i = 0; i < class_grenades.length; i++) {
        FO_ClassGrenades* cg = &class_grenades[i];
        ASSERTD_EQ(i, cg->id);
    }
}

enumflags {
    KF_SRC_PLAYER,
    KF_TARG_PLAYER,
    KF_SELF,
    KF_QUAD,
};

const float KF_BOTH_PLAYER = KF_SRC_PLAYER | KF_TARG_PLAYER;

// (*) Unbelievably knock-direction and moment calculation use different origins
// (centroid vs origin).  For now just preserve what I can only assume is an old
// terrible mistake.  We undo half of this by ignoring on src as mins/maxs==0.

// at is the target's centre at the instant this blast is measured at, which for
// a deferred push is a command edge in the past.  Zero means now.
float CalcRadiusDamage(vector src, entity targ, float flags, float damage,
                       vector at = '0 0 0') {
    vector targ_origin = at != '0 0 0' ? at
                       : targ.origin + (targ.mins + targ.maxs) * 0.5;  // (*)
    damage -= vlen(src - targ_origin) / 2;

    if (flags & KF_SELF)
        damage *= 0.75;

    return damage;
}

// Scaling applied to damage between the radius falloff and Class_ScaleMoment().
// Shared because knockback derives from the *scaled* damage, so the client's
// nudge prediction has to reproduce every step -- including the floor(), which
// quantises to whole damage and would otherwise leave a sub-unit difference
// even when everything else matches.
//
// Order matters and mirrors TF_T_Damage(): burn amp, source scale, quad, then
// armour.  Not covered: TeamEqualiseDamage(), which depends on server-side team
// balance state the client has no view of.
enumflags {
    DSF_BURNING,         // target is burning
    DSF_SAVE_EXPLOSION,  // target's armour absorbs explosion damage
    DSF_SAVE_FIRE,       // target's armour absorbs fire damage
};

float Damage_Scale(float damage, float kflags, float dsflags) {
    if (dsflags & DSF_BURNING)
        damage *= PC_PYRO_BURN_DAMAGE_AMP;

    if (kflags & KF_SRC_PLAYER)
        damage *= 0.9;

    if (kflags & KF_QUAD)
        damage *= 4;

    if (dsflags & DSF_SAVE_EXPLOSION)
        damage = floor(damage * 0.5);

    if (dsflags & DSF_SAVE_FIRE)
        damage = floor(damage * 0.5);

    return damage;
}

// The push direction reads the raw origin rather than the centre, as it always
// has; only the instant it is taken at is new.
vector CalcKnock(vector src, entity targ, float flags, float moment,
                 vector at = '0 0 0') {
    float mult = 8;
    if (moment < 60 && (flags & (KF_BOTH_PLAYER | KF_SELF) == KF_BOTH_PLAYER))
            mult = 11;

    // The raw origin here and the centre in CalcRadiusDamage, as they have
    // always been; only the instant they are taken at is new, so back out the
    // centre offset rather than reading a second position.
    vector org = at != '0 0 0' ? at - (targ.mins + targ.maxs) * 0.5 : targ.origin;
    vector dir = normalize(org - src);

    vector result = dir * moment * mult;
    if (tf_config.rj > 1)
        result += dir * moment * tf_config.rj;

    return result;
}

// A blast waiting to be applied, as both sides hold one: the server on a
// player's pending_knock list, the client in its nudge array.  Both evaluate it
// at the same moment, the end of the command it was due on, so the arithmetic
// that turns it into a velocity lives here once rather than twice.
//
// What stays with the caller is the damage scaling between the falloff and the
// push, because the two genuinely differ there: we know what armour and team
// rules actually took off, and the client can only model it from the predict
// flags it holds.
struct KnockBlast {
    float type;
    vector src;     // where it went off
    float base;     // its damage before the radius falloff
    float flags;    // KF_*
    // How far back from the end of the command applying this to measure the
    // target: clk - due, the part of the command that had already elapsed when
    // the blast was due.  Zero means the end of the command, which is what this
    // used to do unconditionally.
    float back;
};

// How long a primed grenade holds before it goes off.  Both sides add it to the
// prime -- which last_prime records on the holder's own clock -- so each names
// the same command for the blast with nothing sent per grenade.
const float GREN_FUSE = 3 + 0.8;

#ifdef SSQC
float RealTime();   // ssqc/antilag.qc: real time even inside the command warp

// The length of the target's own command.  input_timelength is that of the
// command being run, and only its last step where the engine split one; a
// target that has run no command keeps the caller's.
float Knock_CommandLength(entity targ) {
    return targ.cmd_len > 0 ? targ.cmd_len : input_timelength;
}
#endif

// Where every stage measures the target from.  Measuring from the origin puts
// it four units out, which near the edge of the radius is the difference
// between a push and nothing.
//
// And measured at the instant the blast was due, not at the end of the command
// that happens to carry it.  On a grenade jump the target is standing more or
// less on the blast, so a few units of travel swings the direction through a
// large angle and moves them along the falloff at the same time: the two sides
// once landed a command apart on the same blast and came out with 333 and 80 of
// upward push.  Stepping both back to the same instant leaves a tie costing
// only when the push lands, not what it is -- the two step-backs then differ by
// the curvature over one command, about a tenth of a unit, instead of the whole
// of the travel.
//
// The instant is a command edge, not a point inside a command: the push lands
// at the end of the command whose window covers the due, and that edge is what
// both sides have a real position for.  The client's replay produces it; the
// server has it in the rewind log.  Neither has to extrapolate to it.
vector Knock_Org(KnockBlast* b, entity targ) {
#ifdef SSQC
    // Which edge: the first one at or after the due.  back is how far this
    // command's clock is past it, so while back is inside a command we are
    // standing on that edge already and targ.origin is it.  Past that we are
    // late -- a burst carried the chain beyond the due before the knock was
    // queued -- and the edge the push belongs to is whole commands behind us.
    // Step back by those commands and read the position out of the rewind log
    // rather than guessing at it from the present.
    //
    // Per player on purpose.  Each victim's edge is their own command, and one
    // rewind of the world to a single instant cannot be right for all of them
    // once their clocks have drifted apart.
    float duration = Knock_CommandLength(targ);
    if (b->back >= duration && duration > 0) {
        float behind = floor(b->back / duration) * duration;
        vector at = laggedorigin(targ, RealTime() - behind);
        if (at != '0 0 0')
            return at + (targ.mins + targ.maxs) * 0.5;
    }
    return targ.origin + (targ.mins + targ.maxs) * 0.5;
#else
    // The client is standing on the edge it applies the nudge at, so it needs
    // no lookup and no step: PM_Org() at the end of that command is the edge.
    return targ.origin + (targ.mins + targ.maxs) * 0.5;
#endif
}

// Use the same box gather as T_RadiusDamage, rather than the centre used for
// damage falloff. A nonsolid probe lets both VMs query the box at
// Knock_Org's time without moving the actual player.
static entity knock_radius_probe;

static float Knock_InRadius(vector src, entity targ, vector at, float radius) {
    if (!knock_radius_probe)
        knock_radius_probe = spawn();
    entity probe = knock_radius_probe;
    // SOLID_NOT entities remain area-linked with FTE's default
    // sv_gameplayfix_nolinknonsolid=1, as findradius_list requires.
    probe.flags = FL_FINDABLE_NONSOLID;
    setsize(probe, targ.mins, targ.maxs);
    setorigin(probe, at - (targ.mins + targ.maxs) * 0.5);

    int count;
    entity* found = TF_FindRadius(src, radius, count);
    float reached = FALSE;
    for (int i = 0; i < count; i++) {
        if (found[i] == probe) {
            reached = TRUE;
            break;
        }
    }

    // Unlink it from area queries between evaluations. It has no model,
    // collision, damage or gameplay callbacks, and is never sent to clients.
    probe.flags = 0;
    setorigin(probe, '0 0 0');
    return reached;
}

// Damage after the radius falloff, or nothing when the blast does not reach.
// Conc gathers centres; damage blasts gather boxes before centre falloff.
float Knock_Points(KnockBlast* b, entity targ) {
    vector at = Knock_Org(b, targ);
    if (b->type == KNOCK_BOUNCE) {
        // T_RadiusBounce uses findradius, not the damage blast's list form.
        if (vlen(at - b->src) > b->base + 40)
            return 0;
    } else if (b->type != KNOCK_DIRECT && !Knock_InRadius(b->src, targ, at, b->base + 40))
        return 0;

    float points;
    if (b->type == KNOCK_DIRECT)
        points = b->base;   // it hit them; there is no distance to fall off over
    else if (b->type == KNOCK_BOUNCE)
        points = b->base - vlen(at - b->src) * 0.5;
    else
        points = CalcRadiusDamage(b->src, targ, b->flags, b->base, at);
    return points > 0 ? points : 0;
}

// The velocity it imparts: added for a radius blast, assigned for a bounce.
vector Knock_Velocity(KnockBlast* b, entity targ, float moment) {
    if (b->type == KNOCK_BOUNCE)
        return (Knock_Org(b, targ) - b->src) * (moment / 20);
    return CalcKnock(b->src, targ, b->flags, moment, Knock_Org(b, targ));
}

// One line, the same fields in the same order on both sides, so a log can be
// compared by sequence rather than read across two formats.
void Knock_Trace(KnockBlast* b, entity targ, float seq, float clk, float due,
                 float moment, vector vel, float inst, float frame) {
#ifdef SSQC
    string side = "S";
#else
    string side = "C";
#endif
    vector at = Knock_Org(b, targ);
    // edge is how far into this command the due landed; slack is the smaller of
    // that and what is left of the command.  A due decides a discrete command,
    // so the two sides part company when slack is under whatever their
    // arithmetic disagrees by -- a few hundredths of a millisecond.  Slips are
    // rare enough to wait a long time for; near misses are not, and the slack
    // distribution gives the rate without one having to happen.
    float edge = (clk - due) * 1000;
#ifdef SSQC
    float duration = Knock_CommandLength(targ);
#else
    float duration = input_timelength;
#endif
    float slack = min(edge, duration * 1000 - edge);
    rj_trace("%s%.0f: knock f=%.0f seq=%.0f clk=%.5f due=%.5f",
             side, inst, frame, seq, clk, due);
    rj_trace(" edge=%+.2fms slack=%.2fms", edge, slack);
    rj_trace(" src=%v at=%v d=%.2f mom=%.1f vel=%v\n", b->src, at, vlen(at - b->src),
             moment, vel);
}
