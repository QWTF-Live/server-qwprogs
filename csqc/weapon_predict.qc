DEFCVAR_FLOAT(wpp_debug, 0);

DEFCVAR_FLOAT(fo_predict_weapons, 1);
DEFCVAR_FLOAT(fo_predict_projectiles, 1);

DEFCVAR_FLOAT(fo_pmove, 0);
DEFCVAR_FLOAT(fopmd_force_pos, 0);

DEFCVAR_FLOAT(fo_client_sniper_sight, 1);


DEFCVAR_FLOAT(r_drawviewmodel, 1);
DEFCVAR_FLOAT(fo_reloadalpha, 0);

// Alpha of weapon when unable to attck (e.g. time < attack_finished).
// Default: -1 means no change to alpha when in this state.
DEFCVAR_FLOAT(fo_nofirealpha, -1);

// HueTF style -- does not wait for attack finished to render the queued weapon;
// purely visual, still have to wait for attack_finished.
DEFCVAR_FLOAT(fo_hue_weaponswap, 0);

static const float kRenderDt = 1.0 / 144.0;

struct pengine_t {
    float pp_enabled;
    float wp_enabled;
    float pm_enabled;
    float is_effectframe;
    float last_effectframe;

    float player_entnum;  // player_localentnum iff is_player == 1
    entity player_ent;
    entity viewmodel;
    entity renderself;

    float preview, preview_rotation;
    entity building_preview, building_owner;

    float pipe_cooldown;

    float next_end_time;

    // Must include MASK_PRED_ENT or we lose updates.
    // We only add/remove MASK_VIEWMODEL and MASK_PRED_PROJECTILE
    float view_mask;
} pengine;

static float inst_ping_ms;
static float inst_ping_t;
static float last_still_loading;

inline float PP_Enabled() { return pengine.pp_enabled; }
inline float WP_Enabled() { return pengine.wp_enabled; }
inline float WPP_ViewModelMask() { return pengine.view_mask; }

inline float PM_Enabled() { return pengine.pm_enabled; }
float PM_CmdClock();
float PM_WantPmove();
float PM_KnockSelf();
float PM_KnockOther();
float PM_DoorPred();       // doorpred.qc

float WP_PlayerClass() {
    return pstate_server.playerclass;
}

void WP_UpdateViewModel();

inline float server_time_ms() {
    return (pstate_pred.seq - pstate_server.seq) * SERVER_FRAME_MS;
}

inline float server_time_dt() {
    return server_time_ms() / 1000.0;
}

inline float server_time() {
    return time + server_time_dt();
}

DEFCVAR_FLOAT(cl_predict_players, 1);
// Engine cvars, read rather than defined: cl_ents.c interpolates other players
// by these, and this file reproduces the same offset so our projectiles fly in
// step with where those players are actually drawn.  The defaults here are
// never used -- the cvars always exist -- so they have to match the engine's or
// they are a lie about what the code does.
DEFCVAR_FLOAT(cl_predict_players_latency, 1.0);
DEFCVAR_FLOAT(cl_predict_players_nudge, 0.02);
DEFCVAR_FLOAT(cl_predict_players_frac, 0.9);

static float pred_time_dt;  // delta-time that the world predicted forward by

// Allows temporarily disabling prediction around events that we do not yet
// fully implement a client-side state machine for, e.g. priming a detpack.
static float filter_pproj_time;

// Match up local interpolation of projectile position with that of players.
static void update_interp_time_dt() {
    if (!CVARF(cl_predict_players)) {
        pred_time_dt = 0;
        return;
    }

    // Maybe prefer smoothed value here?
    pred_time_dt = inst_ping_t;

    // Clamped, not skipped.  Above 1 the guard dropped the term altogether --
    // no latency push at all -- where the setting is asking for the most of it.
    pred_time_dt *= 1 - bound(0, CVARF(cl_predict_players_latency), 1);
    pred_time_dt *= CVARF(cl_predict_players_frac);

    // cl_predict_players_nudge only.  wpp_adv_selfp_ms sat beside it adding a
    // number named in milliseconds straight into a value in seconds -- a
    // thousandfold out the moment anybody set it, and harmless only because
    // nobody had.
    pred_time_dt += CVARF(cl_predict_players_nudge);
    pred_time_dt = min(pred_time_dt, inst_ping_t);
}

// Unlike server_time(), interp_time() is continuous and reflects how much we've
// projected the local copy of the world forward.  Monotonic.
float interp_time() {
    static float last_interp_time = 0;

    last_interp_time = max(last_interp_time, time + pred_time_dt);
    return last_interp_time;
}

#define csqc_print(...) \
    do { if (CVARF(wpp_debug) & 4) { \
        print("CSQC: ", __VA_ARGS__); \
    } else { print(__VA_ARGS__); } } while(0)

DECLARE_MOVING_AVG(avg_ping, 20);

string getPingPanelText() {
    float minv, maxv, avg, varr;

    read_online_avg(&avg_ping, &avg, &varr);
    compute_maxmin(&avg_ping.samples, &minv, &maxv);
    float pl = getplayerkeyfloat(player_localnum, INFOKEY_P_PACKETLOSS);

    return sprintf("^7%d^1/^7%d^1/^7%d ^8ms ^7%d^8%%\n", minv, avg, maxv, pl);
}

static void update_avg_ping() {
    // We use a fairly low clamp here because:
    //  a) We want to limit the effect of momentary total loss
    //  b) We actually want high pings to have low effective variance and
    //     trigger it on consistently.
    float newv = min(inst_ping_ms, 300);

    update_online_avg(&avg_ping, newv);
}

static float fill_avg_ping(float* mean, float* variance) {
    return read_online_avg(&avg_ping, mean, variance);
}
float csqc_get_user_setting(string s_short, string s_long, string def);

// Order of preference:
//   server disable, client enable/disable, server/ping enable
static float CalcPredEnabled(float current_enable, float cvar,
                             float dependent_enabled, string* set_by) {

    if (!dependent_enabled) {
        // PP depends on WP, so !WP => !PP
        *set_by = "[weapon prediction disabled]";
        return FALSE;
    }

    if (game_state.is_spectator) {
        *set_by = "[spectator]";
        return FALSE;
    }

    if (!cvar) {
        *set_by = "[disabled]";
        return FALSE;
    }

    *set_by = "[default]";
    return TRUE;
}

static float client_delay_packets;
void(float seat, string keyname, string newvalue) setlocaluserinfo = #0:setlocaluserinfo;

#define PRINT_CONFIG(_field) \
    printf(" ." #_field " = %d\n", tf_config.##_field)
#define PRINT_CONFIG_ACTIVE(_field) \
    if (tf_config.##_field) printf(" ." #_field " = %d\n", tf_config.##_field)

static void PrintFlagField(string desc, float bits, float nbits,
                           string* bit_desc) {
    if (!bits)
        return;

    printf(desc, bits);
    for (float i = 0; i < nbits; i++) {
        float flag = 1 << i;
        string enabled = (bits & flag) ? "on" : "off";
        printf(" %3d [%-3s]: %s\n", flag, enabled, bit_desc[i]);
    }
    printf("\n");
}

void WPP_Status() {
    string wp_source, pp_source;
    float wp_enabled = pengine.wp_enabled, pp_enabled = pengine.pp_enabled;

    CalcPredEnabled(wp_enabled, CVARF(fo_predict_weapons), TRUE, &wp_source);
    CalcPredEnabled(pp_enabled, CVARF(fo_predict_projectiles), wp_enabled, &pp_source);

    printf("Prediction Status:\n");
    printf(" Weapon: %s %s\n",
            wp_enabled ? "enabled" : "disabled", wp_source);
    printf(" Projectile: %s %s\n",
            pp_enabled ? "enabled" : "disabled", pp_source);
    printf(" Movement: %s\n",
            PM_Enabled() ? "enabled" : "disabled");
    printf(" Knock: self %s, others %s\n",
            PM_KnockSelf() ? "on" : "off", PM_KnockOther() ? "on" : "off");

    float avg, variance;
    fill_avg_ping(&avg, &variance);
    printf(" inst_ping = %d avg_ping = %d var = %d\n",
            inst_ping_ms, avg, variance);
    if (tf_config.min_ping_ms)
        printf(" client_delay_packets = %d\n", client_delay_packets);
    printf(" maxspeed = %d\n", pstate_server.csqc_maxspeed);
    printf("\n");

    printf("Config:\n");
    PRINT_CONFIG(min_ping_ms);
    PRINT_CONFIG(static_newmis_ms);
    PRINT_CONFIG(dynamic_newmis_ms);
    PRINT_CONFIG_ACTIVE(gren_beta_disable);
    PRINT_CONFIG_ACTIVE(old_ng_rof);
    PRINT_CONFIG(max_rewind_ms);
    PRINT_CONFIG(max_rewind_slow_projectile_ms);
    PRINT_CONFIG(max_rewind_fast_projectile_ms);
    PRINT_CONFIG(rewind_fast_projectile_thresh);
    printf("\n");

    PrintFlagField("Rewind Settings [rewind_flags=%d]\n",
                   tf_config.rewind_flags, REWIND_DESC.length, REWIND_DESC);

    PrintFlagField("TFX [tfx_flags=%d]:\n", tf_config.tfx_flags,
                   TFX_DESC.length, TFX_DESC);

    PrintFlagField("Clown mode [clown_flags=%d]\n",
                   tf_config.clown_flags, CLOWN_DESC.length, CLOWN_DESC);

    PrintFlagField("NewBalance Flags [newbalance_flags=%d]:\n",
                   tf_config.new_balance_flags, NBF_DESC.length, NBF_DESC);

    PrintFlagField("Concs [fo_concuss=%d]\n",
                   tf_config.fo_concuss, FO_CONC.length, FO_CONC);
}
#undef PRINT_CONFIG

void TFX_Init();
void TFX_Flag_Init();
void RegisterPlayerListener();

void WPP_UpdateEnable(float force) {
    static float next_ping_update;
    static float PING_PERIOD = 0.250;

    if (time > next_ping_update) {
        update_avg_ping();
        update_interp_time_dt();
        next_ping_update = time + PING_PERIOD / avg_ping.samples.max_count;
    }

    // Immediate updates any time there's a cvar change.
    static float next_wpp_enable_check;
    static float last_fo_predict_weapons, last_fo_predict_projectiles;

    if (CVARF(fo_predict_weapons) != last_fo_predict_weapons ||
        CVARF(fo_predict_projectiles) != last_fo_predict_projectiles) {
        next_wpp_enable_check = 0;
        last_fo_predict_weapons = CVARF(fo_predict_weapons);
        last_fo_predict_projectiles = CVARF(fo_predict_projectiles);
    }

#ifdef 0
    if (avg_ping.samples.count < 5)
        return;  // Skip until we have a useful number of samples.
#endif

    if (!force && time < next_wpp_enable_check)
        return;
    next_wpp_enable_check = time + 1;

    float wp_enabled = pengine.wp_enabled, pp_enabled = pengine.pp_enabled;
    float wp_new = -1, pp_new = -1;
    string wp_source, pp_source;

    wp_new = CalcPredEnabled(wp_enabled, CVARF(fo_predict_weapons), TRUE, &wp_source);
    pp_new = CalcPredEnabled(pp_enabled, CVARF(fo_predict_projectiles), wp_new, &pp_source);

    static float once;
    if (wp_new != pengine.wp_enabled || !once) {
        if (!CVARF(fo_predict_projectiles) && game_state.is_player)
            printf("QWTF.live: Weapon prediction (no projectiles) %s %s\n",
                    wp_new ? "enabled" : "disabled", wp_source);
        pengine.wp_enabled = wp_new;

        if (wp_new) {
            entity player = edict_num(player_localentnum);
            pengine.player_entnum = player_localentnum;
            pengine.player_ent = player;
            player.classname = "player_ent";
        } else {
            pengine.player_entnum = -1;
        }
    }

    if (pp_new != pengine.pp_enabled || !once) {
        if (game_state.is_player)
            printf("QWTF.live: Weapon/Projectile prediction %s %s\n",
                    pp_new ? "enabled" : "disabled", pp_source);
        pengine.pp_enabled = pp_new;

        next_wpp_enable_check += 9;
    }
    once = TRUE;

    float wpp_status = 0;
    if (pengine.wp_enabled) {
        wpp_status |= CSQC_WEAP_PRED;
        if (pengine.pp_enabled)
            wpp_status |= CSQC_PROJ_PRED;
        if (CVARF(fo_client_sniper_sight))
            wpp_status |= CSQC_SNIPER_SIGHT;
    }

    // Set this independently of init above so that it can come up faster.
    if (PM_WantPmove()) {
        wpp_status |= CSQC_PMOVE;
        // What the replay will push us for.  The server's catch-up step for
        // a late push is owed only to a victim who has already applied it.
        if (PM_KnockSelf())
            wpp_status |= CSQC_KNOCK_SELF;
        if (PM_KnockOther())
            wpp_status |= CSQC_KNOCK_OTHER;
    }
    // With pmove, never alone: the replay is the doors' collision once the
    // server stops sending them.  The server waits for the replay to be on
    // (PF_PMOVE) before it does, since this is only checked every few seconds.
    if (PM_WantPmove() && PM_DoorPred())
        wpp_status |= CSQC_DOOR_PRED;
    // Asking for the journal rather than having it configured on the server:
    // one switch, on the side that knows whether the lines are being read.
    if (CVARF(fopm_debug))
        wpp_status |= CSQC_PMDEBUG;
    if (CVARF(fopmd_force_pos))
        wpp_status |= CSQC_FORCE_POS;

    setlocaluserinfo(0, "fo_wpp_status", ftos(wpp_status));
    // We always need to "render" the view model to trigger predraw compute.
    pengine.view_mask = MASK_PRED_ENT | (pp_new ? MASK_PRED_PROJECTILE : 0);

    if (tf_config.tfx_flags)
        TFX_Init();

    TFX_Flag_Init();

    WP_UpdateViewModel();
}

DEFCVAR_FLOAT(fo_minping_min, 0);    // Can be used to set a lower-bound on
                                     // what minping will be chosen.
DEFCVAR_FLOAT(cl_delay_packets, 0);  // Can be used to query, but not set.

struct {
    float last_val;
    float minv, user_controlled;
    float fo_min_ping;
} DelayPacketState;

static void UpdateDelayPackets(float val, float user) {
    string sv = sprintf("%d", val);
    setlocaluserinfo(0, "csqc_dp", user ? "0" : "1");
    setlocaluserinfo(0, "cl_delay_packets", sv);
    setlocaluserinfo(0, "client_delay_packets", "");  // Remove legacy var

    DelayPacketState.user_controlled = user;
    DelayPacketState.last_val = val;

    if (val != CVARF(cl_delay_packets)) {
        CVARF(cl_delay_packets) = val;
        localcmd("cl_delay_packets ", sv, "\n");
    }
}

void UpdateFoMinPing(string arg) {
    float fmp = DelayPacketState.fo_min_ping;

    if (arg != "") {
        float nv = stoi(arg);

        // Don't bother posting if we'll ignore it.
        if (nv != fmp && nv > tf_config.min_ping_ms)
            localcmd(sprintf("say SET: fo_min_ping %d\n", nv));

        DelayPacketState.fo_min_ping = fmp = nv;
        DelayPacketState.user_controlled = FALSE;
    }

    float min_ping = max(tf_config.min_ping_ms, fmp);
    printf("Min ping is: %d [%s specified]\n", min_ping,
            min_ping == fmp ? "client" : "server");
}

string(float seat, string keyname) getlocaluserinfo = #0:getlocaluserinfo;
void ModulateDelayPackets() {
    static float once;

    float dp = CVARF(cl_delay_packets), nv;

    if (!once) {
        if (getlocaluserinfo(0, "csqc_dp") == "1") {
            // Set from a previous game, clear.
            UpdateDelayPackets(0, TRUE);
            return;
        }

        DelayPacketState.last_val = dp;
        DelayPacketState.user_controlled = TRUE;
        once = TRUE;
    }

    if (dp != DelayPacketState.last_val && dp > DelayPacketState.minv) {
        UpdateDelayPackets(dp, TRUE);
        localcmd(sprintf("say SET: cl_delay_packets %d\n", dp));
    } else if (dp < DelayPacketState.minv ||
        (dp > DelayPacketState.minv && !DelayPacketState.user_controlled)) {

        if (dp != DelayPacketState.last_val)
            localcmd(sprintf("say IGNORED: cl_delay_packets %d [< min of %d]\n",
                        dp, DelayPacketState.minv));
        UpdateDelayPackets(DelayPacketState.minv, FALSE);
    }
}


void UpdateMinPing() {
    static float next_ping_update, next_minv_update;

    ModulateDelayPackets();

    float min_ping = max(tf_config.min_ping_ms, DelayPacketState.fo_min_ping);

    if (!min_ping) {
        DelayPacketState.minv = 0;
        return;
    }

    // Ideally we want to span more than one update here to better handle
    // averaging of clamping to server frames.
    const float PING_SAMPLES = 50;
    static float num_samples;
    static float ping_cache[PING_SAMPLES];

    if (time < next_ping_update || !game_state.is_player)
        return;
    next_ping_update = time + 0.2;

    float cache_index = (num_samples++) % ping_cache.length;

    float cping = inst_ping_ms;
    ping_cache[cache_index] = max(0,  cping - DelayPacketState.last_val);

    float true_avg = 0;
    float N = min(num_samples, PING_SAMPLES);
    for (int i = 0; i < N; i++)
        true_avg += ping_cache[i];
    true_avg /= N;

    // Accuracy limitations hurt us here.
    true_avg = max(true_avg, SERVER_FRAME_MS - 1);

    if (time < next_minv_update)
        return;

    float old = DelayPacketState.minv;
    float target = max(ceil(min_ping - true_avg), 0);

    if (target > 0)
        target += 1; // Slightly bias up for stability and better equalization.

    if (fabs(target - old) >= 25) {
        target = floor(target * 0.975);  // Take big steps conservatively
        next_ping_update = time + 3;              // Time to reconverge
    } else {
        target = max(min(target, old + 3), old - 3);  // Bound smaller updates.
        next_ping_update = time + 3;              // Time to reconverge
    }

    DelayPacketState.minv = target;
    next_minv_update = next_ping_update + 1;  // Limit modulation
}

// Our own ping, straight from the engine.  The server used to send its reading
// of the same key back in the predict state; there is no reason to spend the
// wire on a number we can already read.
float WP_PingMs() { return inst_ping_ms; }

void WP_UpdatePings() {
    inst_ping_ms = getplayerkeyfloat(player_localnum, INFOKEY_P_PING);
    inst_ping_t = inst_ping_ms / 1000.0;

    update_interp_time_dt();
    UpdateMinPing();
    WPP_UpdateEnable(FALSE);
}

float IsEffectFrame() {
    if (!pengine.is_effectframe)
        return FALSE;

#if 0
    // At ultra-low latencies it's possible that we're only one frame in front
    // of the server.  But this can mean that we get that frame back immediately
    // (and our input applies to the one after it).
    if (servercommandframe + 2 >= pengine.last_effectframe) {
        pengine.last_effectframe++;
        if (CVARF(wpp_debug) & 8) print("Effect bump!\n");
    }
#endif
    return TRUE;
}

// This covers frames that would have been effect frames, but were missed client
// side due to <reasons>.  It's too loose for things like lining up
// projectiles where we just take the miss, but for things like sound it's
// better to have minutely off than not play.
float IsEffectFrameMulti() {
    return (pengine.is_effectframe ||
            (pstate_pred.seq > pengine.last_effectframe &&
             pstate_pred.seq < clientcommandframe)) ? TRUE : FALSE;
}

void Attack_Finished(float attack_time) {
    // The server's (ssqc/weapons.qc) doubles every cooldown while
    // tranquilised; tfstate is predicted, so this can too.
    if (pstate_pred.tfstate & TFSTATE_TRANQUILISED)
        attack_time *= 2;
    pstate_pred.attack_finished = pstate_pred.server_time + attack_time;
}
////////////////////////////////////////////////////////////////////////////////
/// Weapon models
////////////////////////////////////////////////////////////////////////////////
static inline Slot CurrentSlot() { return pstate_pred.current_slot; }
static inline FO_WeapInfo* SlotWI(Slot slot) {
    return FO_SlotWeapInfo(pstate_pred.playerclass, slot, self_pyro_swapped());
}

inline FO_WeapInfo* WP_CurrentWeapon() {
    return SlotWI(CurrentSlot());
}

void Predicted_Sound(string samp, float chan, float vol);

void RawPred_Sound(SoundIndex snd, float channel, float vol = 1) {
    if (snd == SND_NONE || pstate_pred.tfstate & TFSTATE_FLASHED)
        return;

    Predicted_Sound(Snd_Get(snd)->sound, channel, vol);
}

void Pred_Sound(SoundIndex snd, float vol = 1) {
    if (IsEffectFrame())
        RawPred_Sound(snd, CHAN_WEAPON, vol);
}

void PredProj_Sound(int proj_type, float vol = 1) {
    Pred_Sound(FPP_Get(proj_type)->snd, vol);
}

void PM_ServerUpdate();


void WP_ProcessServerUpdate() {
    // Force WF to zero, in case we missed a packet.
    if (pstate_server.attack_finished < pstate_server.server_time)
        pstate_server.weaponframe = 0;

    // Match up melee animations when they don't match.  The easiest way for
    // this to happen is effectframe miss.
    if (IsSlotMelee(pstate_server.current_slot) &&
            pstate_server.weaponframe >= 1 && pstate_server.weaponframe < 8 &&
            pstate_pred.weaponframe >= 1 && pstate_pred.weaponframe < 8) {
        pstate_server.weaponframe = (pstate_server.weaponframe - 1) % 4;
        if (pstate_pred.weaponframe > 4)
            pstate_server.weaponframe += 4;
        pstate_server.weaponframe += 1;
    }

    if (PM_Enabled())
        phys_sim_dt = 3 * SERVER_FRAME_DT;
    else
        phys_sim_dt = -1;

    PM_ServerUpdate();
}

inline float WP_IsReloading() {
    return pstate_pred.tfstate & TFSTATE_RELOADING;
}

static float AmmoToStat(float ammo_type) {
    switch (ammo_type) {
        case AMMO_SHELLS: return STAT_SHELLS;
        case AMMO_ROCKETS: return STAT_ROCKETS;
        case AMMO_NAILS: return STAT_NAILS;
        case AMMO_CELLS: return STAT_CELLS;
    }
    return STAT_AMMO;
}

float WP_GetAmmo(float ammo_type) {
    if (!WP_Enabled() || !game_state.is_alive)
        return getstatf(AmmoToStat(ammo_type));

    if (ammo_type == AMMO_NONE)
        return 0;

    float base = getstatf(AmmoToStat(ammo_type));
    base -= pstate_pred.ammo_used[ammo_type];
    return max(0, base);
}

float WP_CurrentAmmo() {
    if (!WP_Enabled())
        return getstatf(STAT_AMMO);

    return WP_GetAmmo(WP_CurrentWeapon()->ammo_type);
}


float WP_CheckAmmo(FO_WeapInfo* wi) {
    if (wi->ammo_type == AMMO_NONE)
        return TRUE;

    if (wi->weapon == WEAP_MEDIKIT || wi->weapon == WEAP_SPANNER)
        return TRUE;

    int ammo = WP_GetAmmo(wi->ammo_type);
    return (ammo >= wi->ammo_per_shot) ? TRUE : FALSE;
}

void WP_DeactivateBuildingPreview();
float WP_StopReload(float for_shot);

void WP_ChangeWeapon(Slot slot) {
    // W_ChangeWeaponSlot's refusals: no ammo at all, unless melee -- not
    // "less than a shot", which kept us on the old weapon while the server
    // switched -- and the slot already held, which touched nothing there and
    // here rewrote last_slot to the current one.
    FO_WeapInfo* wi = SlotWI(slot);
    if (wi->ammo_type != AMMO_NONE && WP_GetAmmo(wi->ammo_type) == 0 &&
        !IsSlotMelee(slot))
        return;
    if (IsSameSlot(slot, pstate_pred.current_slot))
        return;

    // W_ChangeWeaponSlot: the reload in progress stops with the weapon.
    WP_StopReload(FALSE);

    pstate_pred.last_slot = pstate_pred.current_slot;
    pstate_pred.current_slot = slot;
    pstate_pred.weaponframe = 0;
    // UpdateViewModel will propagate.

    if (pengine.preview && SlotIndex(slot) != 3)
        WP_DeactivateBuildingPreview();
}

// Alternate between opt1/opt2, activating opt1 if neither is active.
// Useful for demoman to have red/yellows bound to 1 key.
void W_ChangeToSlotAlternate(string opt1, string opt2, string opt3, string opt4) {
    float v[4], nv = 0, idx = -1;
    string s[4] = {opt1, opt2, opt3, opt4};

    for (int i = 0; i < s.length; i++) {
        if (strlen(s[i]) == 0)
            break;

        float t = stof(s[i]);
        if (t < 1 || t > TF_NUM_SLOTS)
            return;

        if (SlotIndex(pstate_pred.current_slot) + 1 == t)
            idx = nv;
        v[nv++] = t;
    }

    idx = (idx + 1) % nv;
    localcmd(sprintf("impulse %d\n", TF_SLOT1 + v[idx] - 1));
}

Slot WP_BestWeaponSlot() {
    for (float i = 1; i <= TF_NUM_SLOTS; i++) {
        Slot slot = MakeSlot(i);
        FO_WeapInfo* wi = SlotWI(slot);

        if (wi->weapon == WEAP_NONE || !WP_CheckAmmo(wi))
            continue;

        return slot;
    }

    return SlotMelee;
}

void W_ChangeToBestWeapon() {
    WP_ChangeWeapon(WP_BestWeaponSlot());
}

float WP_LockedCannon() {
    return pstate_pred.tfstate & TFSTATE_LOCK;
}

static void WP_HandleHeavyInputs() {
    if (pstate_pred.playerclass != PC_HVYWEAP)
        return;

    // +special toggles lock.
    if (pstate_pred.buttons_down & BUTTON_SPECIAL1)
        pstate_pred.tfstate ^= TFSTATE_LOCK;

    float match = TRUE;
    switch (pstate_pred.impulse) {
        case TF_LOCKON: pstate_pred.tfstate |= TFSTATE_LOCK; break;
        case TF_LOCKOFF: pstate_pred.tfstate &= ~TFSTATE_LOCK; break;
        case TF_SPECIAL_SKILL1: pstate_pred.tfstate ^= TFSTATE_LOCK; break;
        default:
            match = FALSE;
    }

    if (match)
        pstate_pred.impulse = 0;
}

struct {
    float start_seq;
    entity sight;
    float sight_modelindex;
} SniperState;

static void WP_InitSniper() {
    entity sight = spawn();
    sight.solid = SOLID_NOT;
    sight.drawmask = 0;
    float index = getmodelindex("progs/sight.spr");
    setmodelindex(sight, index);
    setsize(sight, [0,0,0], [0,0,0]);

    SniperState.sight = sight;
}

float WP_SniperCharge() {
    if (!WP_Enabled())
        return SBAR.SniperDam;

    if (!SniperState.start_seq)
        return 0;

    float heat = 50 + (pstate_pred.seq - SniperState.start_seq) * 3;
    return min(heat, PC_SNIPER_MAXDAM);
}

static void WP_Sniper_UpdateSight() {
    if (pstate_pred.playerclass != PC_SNIPER || !CVARF(fo_client_sniper_sight) ||
        (pstate_pred.tfstate & TFSTATE_AIMING == 0)) {
        SniperState.sight.drawmask = 0;
        return;
    }

    SniperState.sight.drawmask = MASK_ENGINE;
    vector org = PM_Org() + v_forward * 10;
    org.z += PLAYER_MINS.z - 1 + (PLAYER_MAXS.z - PLAYER_MINS.z) * 0.7;
    traceline(org, org + v_forward * 9192, MOVE_NORMAL, 0);
    setorigin(SniperState.sight, trace_endpos);
}

static float WP_Sniper_IsAttack() {
    float aiming = pstate_pred.tfstate & TFSTATE_AIMING;

    // Just box these out up front
    if (pstate_pred.server_time < pstate_pred.attack_finished ||
        !WP_GetAmmo(AMMO_SHELLS))
        return FALSE;

    if (pstate_pred.buttons_held & BUTTON_ATTACK) {
        // Start charging when possible/necessary.  The server's test
        // (W_WeaponFrame): horizontal speed at most 50, on the ground or not
        // -- only the release needs the ground.  Requiring it here, and
        // measuring the full velocity, left a sniper holding fire in a jump
        // aiming on the server and not here.
        vector hv = PM_Vel();
        hv_z = 0;
        if (!aiming && vlen(hv) <= 50) {
            pstate_pred.tfstate |= TFSTATE_AIMING;
            SniperState.start_seq = pstate_pred.seq;
        }
        return FALSE;
    } else if (pstate_pred.buttons_up & BUTTON_ATTACK) {
        pstate_pred.tfstate &= ~TFSTATE_AIMING;
        SniperState.start_seq = 0;
        // Can fire iff already aiming and on ground
        return (aiming && pmove_onground);
    } else {
        return FALSE;
    }
}

void W_ThrowGren(float is_throw);
void W_PrimeGren(float index);

static void HandleButtonThrowgren(float index, float button) {
    float b_down = pstate_pred.buttons_down & button;
    float b_up = pstate_pred.buttons_up & button;

    if (IsHoldGrenades()) {
        if (b_down)
            W_PrimeGren(index);
        else if (b_up)
            W_ThrowGren(TRUE);
    } else if (b_down) {
        if (pstate_pred.tfstate & TFSTATE_GREN_MASK_PRIMED)
            W_ThrowGren(TRUE);
        else
            W_PrimeGren(index);
    }
}

float WP_ReloadSlot(Slot slot, float quiet = FALSE);
void WP_ReloadNext();
void WPP_Dump();

// WeaponReady: an interruptible reload holds nothing up.
float WP_WeaponReady() {
    float not_ready_mask = ReloadInterrupt() ? TFSTATE_NO_WEAPON :
                                               (TFSTATE_RELOADING | TFSTATE_NO_WEAPON);
    if (pstate_pred.server_time < pstate_pred.attack_finished)
        return FALSE;
    if (pstate_pred.tfstate & not_ready_mask)
        return FALSE;
    return TRUE;
}

static void WP_ChangeIfQueued() {
    if (!IsSlotNull(pstate_pred.queue_slot)) {
        WP_ChangeWeapon(pstate_pred.queue_slot);
        pstate_pred.queue_slot = SlotNull;
    }
}


// Priming is predicted for a grenade the server credits (FO_GrenRewound), so
// its throw has a copy to show; any other stays primed by the server's word, as
// it always was, and a throw of it predicts the hand and the sound alone.
void WP_HandleGrenadeInputs() {
    float clear_impulse = TRUE;

    switch (pstate_pred.impulse) {
        case TF_GRENADE_1: W_PrimeGren(1); break;
        case TF_GRENADE_2: W_PrimeGren(2); break;
        case TF_GRENADE_T: W_ThrowGren(TRUE); break;

        case TF_GRENADE_PT_1:
            if (pstate_pred.tfstate & TFSTATE_GREN_MASK_PRIMED)
                W_ThrowGren(TRUE);
            else
                W_PrimeGren(1);
            break;
        case TF_GRENADE_PT_2:
            if (pstate_pred.tfstate & TFSTATE_GREN_MASK_PRIMED)
                W_ThrowGren(TRUE);
            else
                W_PrimeGren(2);
            break;

        default: clear_impulse = FALSE; break;
    }

    HandleButtonThrowgren(1, BUTTON_GRENADE1);
    HandleButtonThrowgren(2, BUTTON_GRENADE2);

    if (clear_impulse)
        pstate_pred.impulse = 0;
}

float PM_Enabled();
void PM_AddNudgeDash(float cseq, vector command_angles);
static vector wp_move_angles;   // the command's own angles, before the weapon clamp


static float disp_index, sentry_index;

static void WP_InitSentryPreview() {
    // This is a bit annoying with pmove and !pmove..
    entity building_owner = spawn();
    building_owner.classname = "building_owner";
    building_owner.solid = SOLID_NOT;

    entity building = spawn();
    building.classname = "building_preview";
    building.owner = building_owner;

    building.drawmask = 0;
    building.alpha = 0.7;
    setsize(building, '0 0 0', '0 0 0');

    sentry_index = getmodelindex("progs/turrbase.mdl");
    disp_index = getmodelindex("progs/disp.mdl");

    pengine.building_preview = building;
    pengine.building_owner = building_owner;
}

void WP_ActivateBuildingPreview(float type) {
    if (type == 1) {
        setmodelindex(pengine.building_preview, sentry_index);
    } else {
        setmodelindex(pengine.building_preview, disp_index);
    }
    setsize(pengine.building_preview, '0 0 0', '0 0 0');
    pengine.preview = type;
}

void WP_DeactivateBuildingPreview() {
    pengine.preview = 0;
    pengine.building_preview.drawmask = 0;
}

DEFCVAR_FLOAT(tf_build_preview_range, 1);

void WP_PreviewSentry() {
    static float next_update;
    if (!pengine.preview || time < next_update)
        return;
    next_update = time + kRenderDt;

    entity building_preview = pengine.building_preview;

    vector b_angles = input_angles;
    b_angles_x = 0;
    float angle_mod = (180 + pengine.preview_rotation + 360) % 360;
    b_angles_y = anglemod(b_angles_y + angle_mod);

    building_preview.angles = b_angles;
    vector b_forward = normalize([v_forward.x, v_forward.y, 0]);
    setorigin(building_preview, PM_Org() + b_forward * 64);
    setorigin(building_preview.owner, PM_Org());

    const vector kColInvalid = '1 0.2 0.2';
    const vector kColJump = '1 0.6 0.2';
    const vector kColValid = '0.2 1.0 0.2';

    if (Build_CheckArea(building_preview, building_preview.owner) < 0)
        building_preview.colormod = kColInvalid;
    else if (!PM_onground())
        building_preview.colormod = kColJump;
    else
        building_preview.colormod = kColValid;

    vector org = building_preview.origin;
    tracebox(org, '-16 -16 0', '16 16 48', org + '0 0 -400', 1, building_preview);
    if (trace_fraction > 0)
        setorigin(building_preview, trace_endpos + '0 0 0');

    building_preview.drawmask = MASK_ENGINE;
}

// The sentry preview's range, drawn on the floor around it.
//
// What a sentry will shoot at, from Sentry_FindTarget: anyone it can see
// within 500 of its eye, in any direction; from 500 to 1000 only inside its
// front cone (infront: dot > 0.3, 72.5 degrees either side); nothing past
// 1000.  Idle, the gun sweeps 50 degrees either side of the yaw it was built
// at, so the outer band covers 122.5 degrees either side over a sweep, and the
// cone itself is drawn sweeping through it as the real one will.  Range is
// measured from the gun's eye, 8 above the base and 22 above that.
//
// Rays are cast from that eye and stop at walls, as `visible` does, and every
// vertex is dropped onto the floor beneath it, so the shape follows stairs
// and ledges and does not go through walls.  The rays are cast only when the
// preview moves; the polygons are emitted every frame, since a scene polygon
// lasts one renderscene.
static const float kSRNear = 500;
static const float kSRFar = 1000;
static const float kSREyeZ = 30;          // base to gun (8) plus view_ofs (22)
static const float kSRCone = 72.5424;     // acos(0.3), infront's half angle
static const float kSRSweep = 50;         // waitmin/waitmax about the build yaw
static const float kSRArc = 122.5424;     // kSRSweep + kSRCone
static const float kSRSweepRate = 100;    // yaw_speed 10 per 0.1 s think
static const float kSRRays = 72;          // 5 degrees apart
static const float kSRRings = 9;          // samples per ray, 0 .. kSRFar
static const float kSRRingStep = 125;     // kSRFar / (kSRRings - 1)
static const float kSRRim = 12;           // width of the glowing edge bands
static const float kSRLift = 1.5;         // above the floor, against z-fighting
static const float kSRRecastDt = 1.0 / 30.0;

static vector sr_pt[kSRRays * kSRRings];  // vertex on the floor per ray, ring
static float sr_reach[kSRRays];           // how far each ray sees, <= kSRFar
static vector sr_center;                  // the gun's eye
static float sr_yaw, sr_valid, sr_next_cast;
static string sr_shader;

// Plain additive colour, per-vertex colour and alpha: the range fill, and the
// laser's core and dot.  Named with the client source hash, as rnds() does in
// tfx.qc: an edited body gets a new name, which shaderforname's by-name cache
// would otherwise ignore.
static string SR_Shader() {
    if (!sr_shader) {
        sr_shader = strzone(strcat("sentry_range_", FO_NAME_SUFFIX));
        shaderforname(sr_shader,
            "{\n"
            "    cull disable\n"
            "    polygonoffset\n"
            "    {\n"
            "        map $whiteimage\n"
            "        blendfunc GL_SRC_ALPHA GL_ONE\n"
            "        rgbgen vertex\n"
            "        alphagen vertex\n"
            "    }\n"
            "}\n");
    }
    return sr_shader;
}

static float SR_FloorZ(vector p, float fallback) {
    traceline(p, p - '0 0 192', MOVE_NOMONSTERS, pengine.building_preview);
    return trace_fraction < 1 ? trace_endpos_z : fallback;
}

static void SR_Cast(vector base, float yaw) {
    entity ignore = pengine.building_preview;
    sr_center = base + [0, 0, kSREyeZ];
    sr_yaw = yaw;
    for (float i = 0; i < kSRRays; i++) {
        float a = (yaw + i * (360 / kSRRays)) * (M_PI / 180);
        vector dir = [cos(a), sin(a), 0];
        traceline(sr_center, sr_center + dir * kSRFar, MOVE_NOMONSTERS, ignore);
        // A unit short of whatever stopped it, so the drop starts in the open.
        float reach = kSRFar;
        if (trace_fraction < 1)
            reach = max(0, trace_fraction * kSRFar - 1);
        sr_reach[i] = reach;
        float z = base_z;
        for (float k = 0; k < kSRRings; k++) {
            vector p = sr_center + dir * min(k * kSRRingStep, reach);
            if (k)
                z = SR_FloorZ(p, z);
            p_z = z + kSRLift;
            sr_pt[i * kSRRings + k] = p;
        }
    }
    sr_valid = TRUE;
}

// Degrees from the build yaw, -180 .. 180, of ray i.
static float SR_Off(float i) {
    float off = i * (360 / kSRRays);
    return off > 180 ? off - 360 : off;
}

// The outer band's alpha scale at an offset: whole inside the arc the cone
// sweeps, fading to nothing over its last 12 degrees.
static float SR_ArcFade(float off) {
    return bound(0, (kSRArc - fabs(off)) / 12, 1);
}

static float SR_Sq(float x) { return x * x; }

// Brighter inside the cone as it is now, soft at its edges.
static float SR_ConeBoost(float off, float facing) {
    return bound(0, (kSRCone - fabs(off - facing)) / 10, 1);
}

static void SR_Quad(vector a, vector b, vector c, vector d, vector rgb,
                    float aa, float ab, float ac, float ad) {
    if (aa <= 0 && ab <= 0 && ac <= 0 && ad <= 0)
        return;
    R_PolygonVertex(a, '0 0 0', rgb, aa);
    R_PolygonVertex(b, '0 0 0', rgb, ab);
    R_PolygonVertex(c, '0 0 0', rgb, ac);
    R_PolygonVertex(d, '0 0 0', rgb, ad);
    R_EndPolygon();
}

// A ring sample pulled in toward the centre, keeping its height: the inner
// edge of a rim band.
static vector SR_Inset(vector p, float by) {
    vector flat = p - sr_center;
    flat_z = 0;
    float r = vlen(flat);
    vector q = p;
    if (r > by)
        q = sr_center + flat * ((r - by) / r);
    q_z = p_z;
    return q;
}

void WP_DrawSentryRange() {
    if (pengine.preview != 1 || !CVARF(tf_build_preview_range) ||
        !pengine.building_preview.drawmask) {
        sr_valid = FALSE;
        return;
    }

    entity bp = pengine.building_preview;
    if (!sr_valid || (time >= sr_next_cast &&
        (vlen(bp.origin + [0, 0, kSREyeZ] - sr_center) > 0.5 ||
         fabs(anglemod(bp.angles_y - sr_yaw + 180) - 180) > 0.5))) {
        SR_Cast(bp.origin, bp.angles_y);
        sr_next_cast = time + kSRRecastDt;
    }

    R_BeginPolygon(SR_Shader());

    const vector kNearRGB = '1 0.72 0.22';
    const vector kFarRGB = '1 0.28 0.18';
    const vector kBeamRGB = '1 0.92 0.75';

    // The cone's facing now, a triangle wave over the sweep, and a slow
    // breath on the edges.
    float s = time * kSRSweepRate / (4 * kSRSweep);
    s -= floor(s);
    float facing = kSRSweep * (s < 0.5 ? 4 * s - 1 : 3 - 4 * s);
    float pulse = 0.85 + 0.15 * sin(time * 3);

    float nearRing = kSRNear / kSRRingStep;
    for (float i = 0; i < kSRRays; i++) {
        float j = (i + 1) % kSRRays;
        float i0 = i * kSRRings, j0 = j * kSRRings;
        float offi = SR_Off(i), offj = SR_Off(j);

        // Inner disc: faint at the gun, brightening toward its edge.
        for (float k = 0; k < nearRing; k++) {
            float rk = k * kSRRingStep, rk1 = rk + kSRRingStep;
            if (sr_reach[i] <= rk && sr_reach[j] <= rk)
                break;
            float ri = min(rk, sr_reach[i]), ri1 = min(rk1, sr_reach[i]);
            float rj = min(rk, sr_reach[j]), rj1 = min(rk1, sr_reach[j]);
            SR_Quad(sr_pt[i0 + k], sr_pt[i0 + k + 1], sr_pt[j0 + k + 1], sr_pt[j0 + k],
                    kNearRGB,
                    0.03 + 0.13 * SR_Sq(ri / kSRNear),
                    0.03 + 0.13 * SR_Sq(ri1 / kSRNear),
                    0.03 + 0.13 * SR_Sq(rj1 / kSRNear),
                    0.03 + 0.13 * SR_Sq(rj / kSRNear));
        }
        // Its rim, where nothing stands in the way.
        if (sr_reach[i] >= kSRNear && sr_reach[j] >= kSRNear) {
            vector oi = sr_pt[i0 + nearRing], oj = sr_pt[j0 + nearRing];
            SR_Quad(SR_Inset(oi, kSRRim), oi, oj, SR_Inset(oj, kSRRim), kNearRGB,
                    0.12 * pulse, 0.55 * pulse, 0.55 * pulse, 0.12 * pulse);
        }

        // Outer band, over the arc the cone sweeps, the cone itself brighter.
        // Not where either ray stops short of it: that quad would fold back
        // over the inner disc.  The only gap where the offsets jump, from 180
        // to -175, is behind the arc and faded out.
        float fi = SR_ArcFade(offi), fj = SR_ArcFade(offj);
        if ((fi <= 0 && fj <= 0) || sr_reach[i] <= kSRNear || sr_reach[j] <= kSRNear)
            continue;
        float bi = 0.07 * SR_ConeBoost(offi, facing);
        float bj = 0.07 * SR_ConeBoost(offj, facing);
        for (float k = nearRing; k < kSRRings - 1; k++) {
            float rk = k * kSRRingStep, rk1 = rk + kSRRingStep;
            if (sr_reach[i] <= rk && sr_reach[j] <= rk)
                break;
            float ti = (min(rk, sr_reach[i]) - kSRNear) / (kSRFar - kSRNear);
            float ti1 = (min(rk1, sr_reach[i]) - kSRNear) / (kSRFar - kSRNear);
            float tj = (min(rk, sr_reach[j]) - kSRNear) / (kSRFar - kSRNear);
            float tj1 = (min(rk1, sr_reach[j]) - kSRNear) / (kSRFar - kSRNear);
            SR_Quad(sr_pt[i0 + k], sr_pt[i0 + k + 1], sr_pt[j0 + k + 1], sr_pt[j0 + k],
                    kFarRGB,
                    fi * (0.02 + 0.08 * SR_Sq(max(0, ti)) + bi),
                    fi * (0.02 + 0.08 * SR_Sq(max(0, ti1)) + bi),
                    fj * (0.02 + 0.08 * SR_Sq(max(0, tj1)) + bj),
                    fj * (0.02 + 0.08 * SR_Sq(max(0, tj)) + bj));
        }
        if (sr_reach[i] >= kSRFar && sr_reach[j] >= kSRFar) {
            vector oi = sr_pt[i0 + kSRRings - 1], oj = sr_pt[j0 + kSRRings - 1];
            SR_Quad(SR_Inset(oi, kSRRim), oi, oj, SR_Inset(oj, kSRRim), kFarRGB,
                    fi * 0.1 * pulse, fi * 0.45 * pulse,
                    fj * 0.45 * pulse, fj * 0.1 * pulse);
        }
    }

    // The gun's facing: a thin beam from the gun to as far as it sees,
    // between the two rays either side of it.
    float p = facing / (360 / kSRRays);
    float a0 = floor(p);
    float t = p - a0;
    float ra = (a0 + kSRRays) % kSRRays, rb = (a0 + 1 + kSRRays) % kSRRays;
    float fa = (sr_yaw + facing) * (M_PI / 180);
    vector side = [-sin(fa), cos(fa), 0] * 2.5;
    vector prev = '0 0 0';
    for (float k = 0; k < kSRRings; k++) {
        vector pa = sr_pt[ra * kSRRings + k], pb = sr_pt[rb * kSRRings + k];
        vector q = pa + (pb - pa) * t;
        if (k) {
            float al0 = 0.4 * (1 - (k - 1) / kSRRings);
            float al1 = 0.4 * (1 - k / kSRRings);
            SR_Quad(prev - side, q - side, q + side, prev + side, kBeamRGB,
                    al0, al1, al1, al0);
        }
        prev = q;
    }
}

// The laser sight on the engineer's own built sentry.
//
// The server names the gun and what it is tracking (STAT_SENTRY_GUN,
// STAT_SENTRY_ENEMY; Sentry_ReportAim).  The gun never pitches -- it turns
// and fires straight at its target -- so the beam leaves the barrel's tip on
// the model's interpolated yaw, which keeps it on the barrel as the gun
// turns, and takes its pitch from the target.  Idle it lies level
// and fades out toward the gun's 1000 reach; tracking, it reaches the target,
// with a dot once the gun is within the 10 degrees Sentry_Fire wants before
// it shoots.  Walls and doors stop it.
//
// Drawn as two boxes rather than a line: a translucent sheath with the pent
// shell's texture flowing along it toward the target, and a thin bright core.
DEFCVAR_FLOAT(tf_sentry_laser, 1);

// Where the barrel ends, ahead of and above the gun's origin, measured from
// progs/turrgun.mdl's rest frames: level 1 (frame 0) has one barrel; levels 2
// and 3 (frames 3 and 6) two, 10.7 either side, and the beam starts between
// them.  The server sets the skin to the level less one on an upgrade, which
// getentity can read where it cannot read the frame.
static const vector kSLTip1 = '25.2 0 32.4';
static const vector kSLTip23 = '21.6 0 28.9';
static const float kSLSheath = 1.6;     // half widths
static const float kSLCore = 0.45;
static const float kSLLockDeg = 10;     // Sentry_Fire's yaw tolerance
static string sl_shader;

static string SL_Shader() {
    if (!sl_shader) {
        sl_shader = strzone(strcat("sentry_laser_", FO_NAME_SUFFIX));
        // Additive, so its black is nothing and the pattern glows; scrolling
        // against s makes it flow from the gun toward the far end.
        shaderforname(sl_shader,
            "{\n"
            "    cull disable\n"
            "    {\n"
            "        map textures/sfx/pent.tga\n"
            "        blendfunc GL_ONE GL_ONE\n"
            "        rgbgen vertex\n"
            "        tcmod scroll -2.5 0.11\n"
            "    }\n"
            "}\n");
    }
    return sl_shader;
}

static vector SL_Cross(vector a, vector b) {
    return [a_y * b_z - a_z * b_y, a_z * b_x - a_x * b_z, a_x * b_y - a_y * b_x];
}

// A box from a to b, half width h about the axis, as four long faces and the
// far cap.  Colour runs from ca at a to cb at b; with alpha for the white
// shader, and texture s along the length for the textured one (one repeat per
// 48 units, so the pattern keeps its scale whatever the length).
static void SL_Box(vector a, vector b, float h, vector ca, vector cb,
                   float aa, float ab) {
    vector d = normalize(b - a);
    vector up = fabs(d_z) < 0.99 ? '0 0 1' : '1 0 0';
    vector r = normalize(SL_Cross(d, up)) * h;
    vector u = normalize(SL_Cross(r, d)) * h;
    float len = vlen(b - a) / 48;
    vector c[4];
    c[0] = r + u; c[1] = -r + u; c[2] = -r - u; c[3] = r - u;
    for (float f = 0; f < 4; f++) {
        vector p = c[f], q = c[(f + 1) % 4];
        float t0 = f * 0.125, t1 = t0 + 0.125;
        R_PolygonVertex(a + p, [0, t0, 0], ca, aa);
        R_PolygonVertex(b + p, [len, t0, 0], cb, ab);
        R_PolygonVertex(b + q, [len, t1, 0], cb, ab);
        R_PolygonVertex(a + q, [0, t1, 0], ca, aa);
        R_EndPolygon();
    }
    R_PolygonVertex(b + c[0], '0 0 0', cb, ab);
    R_PolygonVertex(b + c[1], '0 0 0', cb, ab);
    R_PolygonVertex(b + c[2], '0 0 0', cb, ab);
    R_PolygonVertex(b + c[3], '0 0 0', cb, ab);
    R_EndPolygon();
}

// A soft dot facing the view: bright centre fading to nothing at the rim.
static void SL_Dot(vector at, float radius, vector rgb, float alpha) {
    makevectors(getviewprop(VF_ANGLES));
    vector right = v_right, upv = v_up;
    R_PolygonVertex(at, '0 0 0', rgb, alpha);
    for (float i = 0; i <= 16; i++) {
        float a = i * (2 * M_PI / 16);
        R_PolygonVertex(at + (right * cos(a) + upv * sin(a)) * radius,
                        '0 0 0', rgb, 0);
    }
    R_EndPolygon();
}

static void SL_Draw();

// v_forward, v_right and v_up are left as the view set them: the build preview
// reads v_forward next frame as the way the player is looking, and
// getentity(GE_ORIGINANDVECTORS) and SL_Dot's makevectors would otherwise
// leave it pointing the way the sentry does.
void WP_DrawSentryLaser() {
    if (!CVARF(tf_sentry_laser))
        return;
    vector f = v_forward, r = v_right, u = v_up;
    SL_Draw();
    v_forward = f;
    v_right = r;
    v_up = u;
}

static void SL_Draw() {
    float gun = getstatf(STAT_SENTRY_GUN);
    if (!gun || !(float)getentity(gun, GE_ACTIVE))
        return;

    vector org = (vector)getentity(gun, GE_ORIGINANDVECTORS);
    vector fwd = v_forward;
    fwd_z = 0;
    if (vlen(fwd) < 0.001)
        return;
    fwd = normalize(fwd);
    vector tip = (float)getentity(gun, GE_SKIN) ? kSLTip23 : kSLTip1;
    vector muzzle = org + fwd * tip_x + [0, 0, tip_z];

    // Level along the gun's heading, or pitched to what it is tracking.
    vector dir = fwd;
    float reach = kSRFar, tracking = FALSE, locked = FALSE;
    float enemy = getstatf(STAT_SENTRY_ENEMY);
    if (enemy && (float)getentity(enemy, GE_ACTIVE)) {
        vector to = (vector)getentity(enemy, GE_ORIGIN) - muzzle;
        vector flat = to;
        flat_z = 0;
        float fl = vlen(flat);
        if (fl > 1) {
            tracking = TRUE;
            dir = normalize(fwd * fl + [0, 0, to_z]);
            // To the near side of them, not their centre, where the dot
            // would be inside the model and hidden by it.
            reach = min(max(0, vlen(to) - 14), kSRFar);
            locked = (flat * fwd) / fl > cos(kSLLockDeg * (M_PI / 180));
        }
    }
    traceline(muzzle, muzzle + dir * reach, MOVE_NOMONSTERS, world);
    vector end = trace_endpos;
    float blocked = trace_fraction < 1;

    // Idle and unobstructed it trails off; anything it reaches, it reaches
    // at full strength.
    float flicker = 0.9 + 0.1 * sin(time * 23) * sin(time * 7);
    vector hot = tracking ? '1 0.32 0.22' : '0.85 0.12 0.08';
    hot *= flicker;
    vector far = (blocked || tracking) ? hot * 0.8 : '0 0 0';

    R_BeginPolygon(SL_Shader());
    SL_Box(muzzle, end, kSLSheath, hot, far, 1, 1);

    R_BeginPolygon(SR_Shader());
    float core = tracking ? 0.75 : 0.45;
    SL_Box(muzzle, end, kSLCore, '1 0.55 0.45', '1 0.4 0.3', core * flicker,
           (blocked || tracking) ? core * 0.8 * flicker : 0);
    if (locked || blocked)
        SL_Dot(end - dir * 1.5, locked ? 9 : 5, '1 0.35 0.25',
               (locked ? 0.9 : 0.55) * flicker);
}

static void WP_Special() {
    if (prematch)
        return;

    if (pstate_pred.server_time < pstate_pred.special_next)
        return;

    float cooldown = 0;
    switch (WP_PlayerClass()) {
        case PC_SCOUT:
            if (tf_config.new_balance_flags & NBF_NO_SCOUT_DASH)
                return;   // CF_Scout_Dash refuses it, cooldown and all
            cooldown = 1;
            if (PM_Enabled() && IsEffectFrame()) {
                PM_AddNudgeDash(pstate_pred.seq, wp_move_angles);
                Predicted_Sound("dash.wav", CHAN_BODY, 1);
            }
            break;
        // Note: hwguy handled by WP_HandleHeavyInputs
    }

    if (cooldown)
        pstate_pred.special_next = pstate_pred.server_time + cooldown;
}

// W_WeaponFrame gives an open server text menu (PF_TEXT_MENU, from the
// server) impulses 1..10 ahead of everything else, and opens the legacy class
// menu on TF_CLASSMENU ahead of the slots; either ends the server's weapon
// frame for that command.  The opening itself is left to the server: an
// option picked inside the round trip after it is a weapon key for that long,
// and predicting it was wrong whenever the server refused (a glowing spy, a
// demoman with no detpack).
static float wp_menu_took;

static float WP_MenuImpulse(float impulse) {
    // Open until the server says otherwise: a pick may close it or show it
    // again (the cancel menus, a feigned spy's), and only the server knows.
    if ((pstate_pred.predict_flags & PF_TEXT_MENU) && impulse >= 1 && impulse <= 10)
        return TRUE;
    return impulse == TF_CLASSMENU && pstate_pred.playerclass != PC_MEDIC;
}

void WP_Impulse() {
    float local_impulse;

    // As ImpulseAllowed: nothing acts during a race's countdown hold.
    if (pstate_pred.race_phase == RACE_HOLD && Race_ActionImpulse(pstate_pred.impulse))
        pstate_pred.impulse = 0;

    WP_HandleGrenadeInputs();
    WP_HandleHeavyInputs();

    local_impulse = pstate_pred.impulse;
    pstate_pred.impulse = 0;
    wp_menu_took = WP_MenuImpulse(local_impulse);
    if (wp_menu_took)
        local_impulse = 0;
    switch (local_impulse) {
        case TF_DEBUG_CSQC:
            WPP_Dump();
            break;

        case TF_SPECIAL_SKILL1:
        case TF_DASH:  // This could use a clean-up server side
            WP_Special();
            break;

        case TF_SLOT1: case TF_SLOT2: case TF_SLOT3: case TF_SLOT4:
        case 1: case 2: case 3: case 4: case 5: case 6: case 7: {
            Slot slot = FO_SlotByInput(pstate_pred.playerclass, local_impulse);
            if (IsSameSlot(pstate_pred.current_slot, slot))
                    pstate_pred.queue_slot = SlotNull;
            else if (!IsSlotNull(slot))
                    pstate_pred.queue_slot = slot;
            break;
        }

        case TF_WEAPLAST:
            // Clearing queued counts as swap to whatever was pre-queued.
            if (!IsSlotNull(pstate_pred.queue_slot))
                pstate_pred.queue_slot = SlotNull;
            else
                pstate_pred.queue_slot = pstate_pred.last_slot;
            break;
        case TF_WEAPNEXT:
            pstate_pred.queue_slot = FO_FindPrevNextWeaponSlot(
                    pstate_pred.playerclass,CurrentSlot(), FALSE);
            break;
        case TF_WEAPPREV:
            pstate_pred.queue_slot = FO_FindPrevNextWeaponSlot(
                    pstate_pred.playerclass, CurrentSlot(), TRUE);
            break;


        case TF_DETPACK:
        case TF_DETPACK_5:
        case TF_DETPACK_20:
        case TF_DETPACK_50:
            filter_pproj_time = time + server_time_dt() + 3 * SERVER_FRAME_DT;
            break;

        default:
            pstate_pred.impulse = local_impulse;
            break;
    }

    if (input_buttons & BUTTON_SPECIAL1)
        WP_Special();

    if (wp_menu_took)
        return;

    // Impulses below this line depend on ready weapon.
    if (!WP_WeaponReady())
        return;

    WP_ChangeIfQueued();

    if (!pstate_pred.impulse)  // Handled above.
        return;

    local_impulse = pstate_pred.impulse;
    pstate_pred.impulse = 0;
    switch (local_impulse) {
        case TF_RELOAD:
            WP_ReloadSlot(CurrentSlot());
            break;
        case TF_RELOAD_NEXT:
            WP_ReloadNext();
            break;

        default:
            pstate_pred.impulse = local_impulse;
            break;
    }
}

static float* WP_ClipFired(Slot slot) {
    if (self_class() == PC_DEMOMAN && SlotIndex(slot) == 1)
        slot = MakeSlot(1);  // Special case: pipebomb shares with grenade launcher.

    return self_clip_fired(slot);
}

float WP_CurrentClipFired() {
    return *WP_ClipFired(CurrentSlot());
}

float WP_ReloadPercent() {
    if (!WP_IsReloading())
        return 1;

    return min(1, (pstate_pred.server_time - pstate_pred.reload_started) /
                  (pstate_pred.reload_finished - pstate_pred.reload_started));
}

string WP_GetClip() {
    Slot slot = CurrentSlot();
    FO_WeapInfo* wi = SlotWI(slot);

    if (!wi->needs_reload || IsSlotNull(slot))
        return "";

    float capacity = wi->clip_size;
    float still_loading = 0;
    float fired = *WP_ClipFired(slot);

    if (WP_IsReloading())
        still_loading = FO_ReloadStillLoading(wi, pstate_pred.server_time,
                                              pstate_pred.reload_started,
                                              pstate_pred.reload_finished);

    float clip = capacity - fired - still_loading;
    float rem = WP_GetAmmo(wi->ammo_type);

    // It's possible for the amount in clip to exceed remaining ammo (this
    // occurs because we load before we drop for example).  Render a clipped
    // clip when this occurs, with a visual indicator.
    if (clip > rem)
        return sprintf("*%d*/%d", rem, wi->clip_size);
    else
        return sprintf("%d/%d", clip, wi->clip_size);
}

float WP_CanReload(Slot slot, string* msg = __NULL__) {
    FO_WeapInfo* wi = SlotWI(slot);

    if (!wi->needs_reload || WP_IsReloading())
        return FALSE;

    // FO_CanReloadSlotMsg.
    if (ReloadInterrupt() && !IsSameSlot(slot, CurrentSlot())) {
        if (msg) *msg = "Only the weapon in hand reloads\n";
        return FALSE;
    }

    float clip_fired = *WP_ClipFired(slot);
    float ammo_rem = WP_GetAmmo(wi->ammo_type);
    return FO_CanReloadMsg(wi, ammo_rem, clip_fired, msg);
}

float WP_ReloadSlot(Slot slot, float quiet = FALSE) {
    FO_WeapInfo* wi = SlotWI(slot);

    string msg = "";
    if (!WP_CanReload(slot, &msg)) {
        if (IsEffectFrame() && msg != "")
            csqc_print(msg);
        return FALSE;
    }

    if (IsEffectFrame() && !quiet)
        csqc_print(strcat("Reloading ", FO_GetWeapName(wi->weapon), "...\n"));

    // FO_ReloadSlot sets the cooldown here too.  Without it a reload shorter
    // than both the round trip and the attack time -- one shotgun shell, two
    // for the super shotgun, a cannon shell -- ended with the client firing a
    // shot the server's cooldown still refused.  Neither does when firing
    // ends the reload.
    if (!ReloadInterrupt())
        Attack_Finished(wi->attack_time);

    pstate_pred.tfstate |= TFSTATE_RELOADING;
    float amt = min(*WP_ClipFired(slot), WP_GetAmmo(wi->ammo_type));
    (*WP_ClipFired(slot)) -= amt;

    pstate_pred.reload_started = pstate_pred.server_time;
    pstate_pred.reload_finished = pstate_pred.server_time +
        (amt / wi->clip_size) * wi->full_reload_time;

    return TRUE;
}

void WP_CheckSpecialReady() {
    if (!IsEffectFrame())
        return;

    if (pstate_pred.special_next > pstate_pred.server_time ||
        pstate_pred.special_next < pstate_pred.server_time - input_timelength)
        return;

    switch (pstate_pred.playerclass) {
        case PC_ENGINEER:
            printf("Impeller ready\n");
            break;
    }
}

void WP_CheckReloadFinished() {
    if (WP_IsReloading() && pstate_pred.reload_finished && pstate_pred.server_time >= pstate_pred.reload_finished) {
        pstate_pred.tfstate &= ~TFSTATE_RELOADING;

        if (IsEffectFrame() && !ReloadInterrupt())
            csqc_print("Finished reloading\n");
    }
}

// What the reload in progress has still to load, of the current weapon.
static float WP_ReloadStillLoading(FO_WeapInfo* wi) {
    return FO_ReloadStillLoading(wi, pstate_pred.server_time,
                                 pstate_pred.reload_started,
                                 pstate_pred.reload_finished);
}

// FO_StopReload (share/weapons.qc): end an interruptible reload, handing back
// what had not loaded; with `for_shot`, only when a shot has.
float WP_StopReload(float for_shot) {
    if (!WP_IsReloading() || !ReloadInterrupt())
        return FALSE;

    Slot slot = CurrentSlot();
    FO_WeapInfo* wi = SlotWI(slot);

    if (wi->needs_reload) {
        float still = WP_ReloadStillLoading(wi);
        float* fired = WP_ClipFired(slot);
        if (for_shot && wi->clip_size - *fired - still < wi->ammo_per_shot)
            return FALSE;
        *fired = min(*fired + still, wi->clip_size);
    }

    pstate_pred.tfstate &= ~TFSTATE_RELOADING;
    return TRUE;
}

// FO_AutoReload: reload the weapon in hand once its shot is done and the
// attack let go.
void WP_AutoReload() {
    Slot slot = CurrentSlot();
    if (!ReloadInterrupt() || (input_buttons & BUTTON_ATTACK) || IsSlotNull(slot))
        return;
    if (pstate_pred.tfstate & (TFSTATE_RELOADING | TFSTATE_NO_WEAPON |
                               TFSTATE_AC_MASK | TFSTATE_AIMING))
        return;
    if (pstate_pred.server_time < pstate_pred.attack_finished)
        return;

    FO_WeapInfo* wi = SlotWI(slot);
    if (wi->needs_reload && WP_CanReload(slot))
        WP_ReloadSlot(slot, TRUE);
}

// Interruptible: whether the clip as it stands holds a shot, so firing would
// end the reload.
float WP_ReloadCanFire() {
    if (!WP_IsReloading() || !ReloadInterrupt())
        return FALSE;

    Slot slot = CurrentSlot();
    FO_WeapInfo* wi = SlotWI(slot);
    if (!wi->needs_reload)
        return TRUE;

    return wi->clip_size - *WP_ClipFired(slot) - WP_ReloadStillLoading(wi) >=
           wi->ammo_per_shot;
}

// The j-th load counted back from the reload's end (FO_NumClipStillLoading
// loads in whole shots from there): where it falls on the reload bar when it
// makes another shot firable, 0 when it does not (a lone shell for the super
// shotgun), and -1 past the reload's start.
float WP_ReloadNotch(float j) {
    if (!WP_IsReloading())
        return -1;

    Slot slot = CurrentSlot();
    FO_WeapInfo* wi = SlotWI(slot);
    float span = pstate_pred.reload_finished - pstate_pred.reload_started;
    if (!wi->needs_reload || span <= 0)
        return -1;

    float aps = wi->ammo_per_shot;
    float at = 1 - j * (aps / wi->clip_size) * wi->full_reload_time / span;
    if (at <= 0.001)
        return -1;

    float amount = rint(span * wi->clip_size / wi->full_reload_time);
    float empty = wi->clip_size - *WP_ClipFired(slot);
    if (floor((empty - min(j * aps, amount)) / aps) >
        floor((empty - min((j + 1) * aps, amount)) / aps))
        return at;
    return 0;
}

#define eprintf(...) if (IsEffectFrame()) printf(__VA_ARGS__)

void WP_ReloadNext() {
    Slot slot = CurrentSlot();

    do {
        slot = FO_FindPrevNextWeaponSlot(pstate_pred.playerclass, slot, FALSE);

        // We check this manually because we don't want to spam reload msgs.
        if (WP_CanReload(slot)) {
            if (WP_ReloadSlot(slot))
                return;
        }
    } while (!IsSameSlot(slot, CurrentSlot()));

    if (IsEffectFrame())
        csqc_print("All clips full\n");
}

float WP_ReloadIfNeeded(Slot slot) {
    FO_WeapInfo* wi = SlotWI(slot);

    if (*WP_ClipFired(slot) >= wi->clip_size)
        return WP_ReloadSlot(slot, ReloadInterrupt());  // FO_CheckForReload

    return FALSE;
}

float WP_ReloadCurrentIfNeeded() { return WP_ReloadIfNeeded(CurrentSlot()); }

float WP_ConsumeAmmo(Slot slot) {
    if (WP_ReloadIfNeeded(slot))
        return FALSE;

    FO_WeapInfo* wi = SlotWI(slot);
    pstate_pred.ammo_used[wi->ammo_type] += wi->ammo_per_shot;
    *WP_ClipFired(slot) += wi->ammo_per_shot;

    WP_ReloadIfNeeded(slot);

    return TRUE;
}

float W_ConsumeAmmoIfPossible(float ammo_type, float amount) {
    if (WP_GetAmmo(ammo_type) < amount)
        return FALSE;

    pstate_pred.ammo_used[ammo_type] += amount;
    return TRUE;
}

var void() melee_anim = player_axeN;

void WP_AnimateModel() {
    if (pstate_pred.client_thinkindex == 0) {
        player_run();
        return;
    }

    switch (WP_CurrentWeapon()->weapon) {
        case WEAP_ROCKET_LAUNCHER:
        case WEAP_INCENDIARY:
        case WEAP_GRENADE_LAUNCHER:
        case WEAP_PIPE_LAUNCHER:
            player_rocketN(); break;

        case WEAP_TRANQ:
        case WEAP_RAILGUN:
        case WEAP_SHOTGUN:
        case WEAP_SUPER_SHOTGUN:
        case WEAP_SNIPER_RIFLE:
            player_shotN(); break;

        case WEAP_FLAMETHROWER:
            player_flamethrowerN(); break;

        case WEAP_NAILGUN:
        case WEAP_SUPER_NAILGUN:
            player_nailN(); break;

        case WEAP_ASSAULT_CANNON:
            player_assault_cannon();
            break;

        case WEAP_AXE:
        case WEAP_KNIFE:
        case WEAP_MEDIKIT:
            melee_anim(); break;
        case WEAP_SPANNER:
            player_axeN(); break;
    }
}

void WPP_Dump() {
    printf("cti p=%d s=%d wf=%d/%d\n",
            pstate_pred.client_thinkindex, pstate_server.client_thinkindex,
            pstate_pred.weaponframe, pstate_server.weaponframe);
    printf("t=%4.3f (%4.3f) af=%4.3f (%4.3f) rf=%4.3f (%4.3f)\n",
            pstate_pred.server_time, pstate_server.server_time,
            pstate_pred.attack_finished, pstate_server.attack_finished,
            pstate_pred.reload_finished, pstate_server.reload_finished);

    int slot_index = SlotIndex(pstate_pred.current_slot);
    if (slot_index >= 0) {
        printf("clip=%d/%d ammo_used=%d tfstate=%d/%d\n",
            pstate_pred.clip_fired[slot_index],
            pstate_server.clip_fired[slot_index],
            pstate_pred.ammo_used[WP_CurrentWeapon()->ammo_type],
            pstate_pred.tfstate, pstate_server.tfstate);
    }
}

void WP_Attack();
void WP_ExplodeGren();
DEFCVAR_FLOAT(cl_crossx, 0);

// The command's own clock while a think runs warped to an earlier one (0
// outside): what the server's real time inside the warp is taken against.
static float wp_warp_cmd_clock;

void WP_Frame() {
    if (!game_state.is_alive) {
        pstate_pred.current_slot = SlotNull;
        return;
    }

    while (pstate_pred.client_nextthink &&
            pstate_pred.server_time >= pstate_pred.client_nextthink) {
        float held_time = pstate_pred.server_time;

        pstate_pred.server_time = pstate_pred.client_nextthink;
        pstate_pred.client_nextthink = 0;
        wp_warp_cmd_clock = held_time;
        WP_AnimateModel();
        wp_warp_cmd_clock = 0;
        pstate_pred.server_time = held_time;
    }

    WP_CheckReloadFinished();
    WP_Impulse();
    WP_ExplodeGren();

    float is_attack = 0;

    // A menu impulse ends the server's weapon frame before its fire.
    if (wp_menu_took)
        is_attack = 0;
    else if (pstate_pred.playerclass != PC_SNIPER)
        is_attack = ((input_buttons & BUTTON_ATTACK) && WP_WeaponReady());
    else
        is_attack = WP_Sniper_IsAttack();

    if (is_attack)
        WP_Attack();

    WP_AutoReload();

    // A latched throw is released after the weapon frame, as FO_ReleaseLatched
    // runs after PlayerPostThinkAlive: the two draw on PRNG_WEAP in that order.
    W_ThrowGren(FALSE);

    WP_Sniper_UpdateSight();
}


////////////////////////////////////////////////////////////////////////////////
/// Projectiles
////////////////////////////////////////////////////////////////////////////////

entity predicted_projectiles;
.entity pred_next, pred_prev;

.float starttime, endtime, p_time;
.float traileffectnum;
.float created_seq;

struct trail_table_entry {
    string eff_name[2];

    // Automatically initialized below this line.
    float trail[2];
};

trail_table_entry trail_table[] = {
    {{"TR_GRENADE", "TR_ROCKET" }},
    {{"TR_ROCKET", "TR_GRENADE" }},
    {{"TR_ALTROCKET" }},
    {{"TR_BLOOD" }},
    {{"TR_SLIGHTBLOOD" }},
    {{"TR_WIZSPIKE" }},
    {{"TR_KNIGHTSPIKE" }},
    {{"TR_VORESPIKE" }},
    {{"TE_RAILTRAIL"}},
};

inline float get_phys_time(entity e) {
    // Ours by the engine's view of who we are, not prediction's: pengine's
    // entnum is -1 whenever weapon prediction is off, and that sent a
    // non-predicting client's own projectiles -- and every projectile a
    // spectator watches -- down the other branch, a round trip ahead of where
    // they should be drawn.  Where a projectile is drawn does not depend on
    // whether we predict it.
    if (e.owner_entnum == player_localentnum) {
        // We want to align our own entities with remote player interp so that
        // collisions feel correct.
        return interp_time();
    } else {
        // Somebody else's projectile, advanced to the command we have predicted
        // to -- one frame past it, so anything it sets off exists before the
        // replay reaches the command that consumes it.
        //
        // This used to be two estimates of the same quantity: a ping-derived
        // advance capped by a cvar, and a count of frames outstanding.  Both
        // stood in for "how far ahead of the last snapshot has our copy of the
        // world got", which is not a quantity to guess at any more -- cmd_base
        // and first_phys_time are a pair, so the projectile's own clock and our
        // command chain convert into each other exactly.
        float at;
        if (PM_Enabled() && e.has_cmd_base && e.first_phys_time)
            at = Proj_PhysTime(e, PM_CmdClock() + SERVER_FRAME_DT);
        else
            at = time + (clientcommandframe - servercommandframe - 1) * SERVER_FRAME_DT;

        // Monotonic for this projectile, independently of the order in which
        // other projectiles are advanced or when their command bases started.
        return max(e.phys_time, at);
    }
}

float WP_ClientThink();

void FO_Predict_Init() {
    entity viewmodel = spawn();
    viewmodel.classname = "viewmodel";
    viewmodel.drawmask = MASK_PRED_ENT;
    viewmodel.renderflags = RF_VIEWMODEL | RF_DEPTHHACK;
    viewmodel.predraw = WP_ClientThink;
    pengine.viewmodel = viewmodel;

    entity renderself = spawn();
    renderself.solid = SOLID_NOT;
    renderself.drawmask = 0;
    precache_model("progs/player.mdl");
    setmodel(renderself, "progs/player.mdl");
    pengine.renderself = renderself;

    WP_InitSniper();
    WP_InitSentryPreview();
    INIT_MOVING_AVG(avg_ping);
    InitFppProjectiles();

    for (float i = 0; i < trail_table.length; i++) {
        for (float j = 0; j < 2; j++) {
            trail_table_entry* entry = &trail_table[i];

            string name = entry->eff_name[j];
            if (name == "")
                name = entry->eff_name[0];

            entry->trail[j] = particleeffectnum(name);
        }
    }
}

void PP_Cleanup(entity proj) {
  if (predicted_projectiles == proj)
    predicted_projectiles = proj.pred_next;

  if (proj.pred_prev)
      proj.pred_prev.pred_next = proj.pred_next;

  if (proj.pred_next)
      proj.pred_next.pred_prev = proj.pred_prev;

  self.colormod = proj.colormod;

  if (proj.removefunc) {
      entity tmp = self;
      self = proj;
      self.removefunc();
      self = tmp;
  }
  remove(proj);
}

DEFCVAR_FLOAT(r_pyrotrail, 0);
DEFCVAR_FLOAT(r_rockettrail, 0);
DEFCVAR_FLOAT(r_grenadetrail, 0);

int FPP_FindTrail(entity e) {
    int idx = -1; int  is_g = 0;

    switch (e.fpp.index) {
        case FPP_ROCKET: idx = CVARF(r_rockettrail) - 1; break;
        case FPP_INCENDIARY: idx = CVARF(r_pyrotrail) - 1; break;
        case FPP_GRENADE: idx = CVARF(r_grenadetrail) - 1; is_g = 1; break;
    }

    if (idx >= 0 && idx < trail_table.length)
        return trail_table[idx].trail[is_g];

    return FPP_Get(e.fpp.index)->trailindex;
}

DEFCVAR_FLOAT(cl_p2r, 0);
DEFCVAR_FLOAT(cl_r2g, 0);

void FPP_Init(int fpp_type, entity proj) {
    fo_projectile* desc = FPP_Get(fpp_type);

    proj.fpp.index = fpp_type;

    int render_type = fpp_type;
    // If someone sets both p2r and r2g, we'll convert all the way.
    if (render_type == FPP_INCENDIARY && CVARF(cl_p2r) == 1)
        render_type = FPP_ROCKET;
    if (render_type == FPP_ROCKET && CVARF(cl_r2g) == 1)
        render_type = FPP_GRENADE;

    setmodelindex(proj, FPP_Get(render_type)->modelindex);
    setsize(proj, [0,0,0], [0,0,0]);

    proj.traileffectnum = FPP_FindTrail(proj);
    proj.movetype = desc->movetype;
}

static float HasLight(int fpp_type) {
    if (!CVARF(r_rocketlight))
        return FALSE;
    return (fpp_type == FPP_ROCKET || fpp_type == FPP_INCENDIARY) ? TRUE : FALSE;
}

.float trail_started;
float PP_PredrawActive() {
    if (self.voided)
        return PREDRAW_NEXT;

    Phys_Advance(self, get_phys_time(self), 0);
    Phys_Sim(self);

    // we need to space out the particles incase we're running at very high fps
    if (time > self.p_time) {
        if (self.p_time) {
            traceline(self.oldorigin, self.origin, MOVE_NOMONSTERS, self);
            if (trace_fraction < 1) {
                self.oldorigin = trace_endpos;
                return PREDRAW_NEXT;
            }
        }
        trailparticles(self.traileffectnum, self, self.oldorigin, self.origin);

        self.trail_started = TRUE;
        self.p_time = time + frametime;
        self.oldorigin = self.origin;
    }

    if (HasLight(self.fpp.index))
        dynamiclight_add(self.origin, 200, CVAR.r_rocketlight_colour);

    return PREDRAW_AUTOADD;
}

static void PP_PredictKnock(entity proj, float cmd_time, float lead = 0) {
    if (PM_Enabled() && proj.fire_cmd_time && proj.s_time &&
        (proj.fpp.index == FPP_ROCKET || proj.fpp.index == FPP_INCENDIARY))
        Phys_Sim(proj, proj.s_time + max(cmd_time - proj.fire_cmd_time, 0) + lead);
}

// Local copies are nonsolid and not returned by the movement replay's
// findradius. Discover their knock before caching the command that consumes it.
void PP_ForecastOwnedKnocks(float cmd_time) {
    for (entity proj = predicted_projectiles; proj; proj = proj.pred_next) {
        if (time <= proj.endtime)
            PP_PredictKnock(proj, cmd_time);
    }
}

float PP_PredrawPredicted() {
    // The drawing clock can sit behind commands already shown by pmove. Keep
    // rocket collision/knock prediction up to that command clock even before
    // its visual start; s_time and fire_cmd_time are its paired bases.
    PP_PredictKnock(self, PM_CmdClock(), SERVER_FRAME_DT);

    if (time < self.starttime || time > self.endtime) {
        if (time > self.endtime)
            PP_Cleanup(self);
        return PREDRAW_NEXT;
    }

    return PP_PredrawActive();
}

static float PP_EPS = 0.05;

enumflags {
    CP_DROP,
    CP_GREN1,   // grenade 1, the one hand grenade with a ping credit
};

void PM_CaptureRadiusFire(entity proj);

entity PP_CreateProjectile(int fpp_type, vector org, float cp_flags=0) {
  // Not for a drop: CP_DROP is a held grenade materialising in hand at the
  // end of its fuse, and the type's sound is the throw.
  if (!(cp_flags & CP_DROP))
      PredProj_Sound(fpp_type);

  if (!PP_Enabled())
      return __NULL__;

  entity proj = spawn();
  proj.owner_entnum = player_localentnum;
  proj.owner = pengine.player_ent;
  proj.phys_owner_hit = pstate_pred.dimension_hit;
  proj.phys_blast_hit = pstate_pred.trace_default;
  proj.src_is_player = TRUE;   // ours, so it always is
  proj.origin = org;
  FPP_Init(fpp_type, proj);

  float ms_ahead = (pstate_pred.server_time - pstate_server.server_time) * 1000;

  float gren1 = (cp_flags & CP_GREN1) != 0;
  ProjectResult push_t = Forward_ProjectOffset(fpp_type, ms_ahead, gren1);

  float uncorrected_dt = max(ms_ahead - push_t.dynamic_ms, 0) / 1000.0;
  if (cp_flags & CP_DROP)
      uncorrected_dt = 0;
  float static_dt = push_t.static_ms / 1000.0;

  // Note: We use true time here as created projectiles exist outside of pred.
  // Where the server's copy will start.  Forward_Projectile starts it at the
  // command clock less the type's ping credit for the command's age -- the
  // command clock less the stamp -- and pulls it back only where
  // REWIND_PROJ_FIRE applies.  Both are rebuilt here to the bit: the stamp and
  // the chain from the echoed state of the last acked command plus frame
  // lengths since.  So the start is exact, except where the server caps it at
  // its real time -- a chain leading the world by more than the credit, which
  // on a LAN is about half the shots -- and there movement's skew estimates
  // that real time.
  float stamp_anchor = pstate_pred.pmove.cmd_servertime;
  if (tf_config.cmd_time && stamp_anchor > 0) {
      float chain = pstate_pred.server_time;
      // The server's real time is the command's (RealTime() inside its think
      // warp is the world under the command, not under the think): from a
      // fire-in-anim weapon's think, the chain here is the think's, earlier by
      // up to a frame, and an assault cannon shot on a LAN -- no credit, so
      // capped -- started that much early (over 21 ms on a quarter of shots).
      float real_time = wp_warp_cmd_clock ? wp_warp_cmd_clock : chain;
      if (PM_Enabled())
          real_time -= pstate_pred.pmove.cmd_clock_skew;
      float age_ms = (chain - stamp_anchor) * 1000;
      ProjectResult srv = Forward_ProjectOffset(fpp_type,
          min(age_ms, tf_config.max_rewind_ms - 25) + SERVER_FRAME_MS, gren1);
      // FPF_NO_REWIND is server-side state, set on the in-hand blast alone,
      // and that copy sets its own start below (CP_DROP), so it is not asked.
      float pull = RewindFlagEnabled(REWIND_PROJ_FIRE) ? srv.dynamic_ms / 1000.0 : 0;
      proj.starttime = min(chain - pull, real_time);
  } else if (PM_Enabled() && pstate_pred.server_time > 0) {
      // With no echoed stamp, use the world estimate that movement rebuilds.
      // The render clock is behind receipt and can expire a local copy early.
      float receipt = pstate_pred.server_time - pstate_pred.pmove.cmd_clock_skew;
      proj.starttime = receipt -
          (RewindFlagEnabled(REWIND_PROJ_FIRE) ? push_t.dynamic_ms / 1000 : 0);
      proj.phys_door_fire_time = receipt;
  } else
      proj.starttime = time + uncorrected_dt - input_timelength / 2;
  proj.endtime = proj.starttime + ms_ahead / 1000.0 + PP_EPS;

  proj.predraw = PP_PredrawPredicted;
  proj.drawmask = MASK_PRED_PROJECTILE;

  float proj_speed = FPP_Get(fpp_type)->speed;
  if (!FPP_IsGrenade(fpp_type)) {
      proj.velocity = v_forward * proj_speed;
  } else if (cp_flags & CP_DROP) {
      proj.velocity = '0 0 0';
  } else {
      if (!input_angles_x) {
          proj.velocity = v_forward * proj_speed;
          proj.velocity_z = 200;
      } else {
          proj.velocity = (v_forward * proj_speed) +
              (200 + shared_crandom(PRNG_WEAP) * 10) * v_up +
              (shared_crandom(PRNG_WEAP) * 10 * v_right);
      }
  }
  if (fpp_type == FPP_GRENADE)
      proj.angles = vectoangles(proj.velocity);
  else {
      proj.angles = input_angles;
      proj.angles[0] *= -1;
  }

  proj.s_origin = proj.origin;
  proj.created_seq = pstate_pred.seq;
  proj.fire_seq = pstate_pred.seq;   // what the server's copy will carry back

  // Trail starts at 0.05, we, split physics calcs longer than this.
  float sdt2 = max(static_dt - 0.05, 0);
  // Before the static projection: an impact inside it schedules the push
  // from these, on the fire command, the same way the server does.
  proj.s_time = proj.starttime;   // the clock after the whole static projection
  // Rebuild a local forecast from before static projection too: that part
  // of its flight may already have hit a door whose leg has since changed.
  // s_origin is the launch position; first_phys_time pairs with it here.
  proj.first_phys_time = proj.s_time - static_dt;
  proj.s_velocity = proj.velocity;
  proj.self_knock_lead = max(SERVER_FRAME_DT, input_timelength);
  proj.fire_cmd_time = pstate_pred.server_time;   // the fire frame's command clock, equal to the server's
  PM_CaptureRadiusFire(proj);
  if (PM_Enabled() && tf_config.cmd_time && stamp_anchor > 0)
      proj.phys_door_fire_time = proj.fire_cmd_time - pstate_pred.pmove.cmd_clock_skew;
  // Separate from the door clock: even an unstamped flight needs to know
  // whether an impact belongs to its initial forward or later physics.
  // The server ends it at the fire command's clock or real time, whichever is
  // earlier, and at least a server frame past the start (Forward_Projectile);
  // the clock is exact here and real time is the door estimate.
  if (proj.phys_door_fire_time)
      proj.phys_forward_end = max(min(proj.fire_cmd_time, proj.phys_door_fire_time),
                                  proj.starttime + SERVER_FRAME_DT);
  else
      proj.phys_forward_end = proj.starttime +
          (RewindFlagEnabled(REWIND_PROJ_FIRE) ? push_t.dynamic_ms / 1000 : 0);
  Phys_Init(proj, proj.starttime - sdt2, static_dt - sdt2, PHYSF_CONSUME_ALL);

  {
      rj_trace("C: fire %s t=%.3f svt=%.3f seq=%.0f ccf=%.0f scf=%.0f ptime=%.3f",
               FPP_Name(proj.fpp.index), time, pstate_server.server_time, proj.created_seq, clientcommandframe, servercommandframe, proj.s_time);
      rj_trace(" cmdt=%.0f stamp=%.3f anchor=%.3f start=%.3f pseq=%i loaded=%.0f", tf_config.cmd_time, input_servertime, stamp_anchor, proj.starttime, pstate_pred.seq, rj_last_input_frame);
      rj_trace(" pt=%.4f cnt=%.4f af=%.4f len=%.2fms", pstate_pred.server_time, pstate_pred.client_nextthink, pstate_pred.attack_finished, input_timelength * 1000);
      rj_cmd_trace_until_seq = clientcommandframe + 12;
      rj_trace(" sorg=%v org=%v vel=%v\n", proj.s_origin, PM_Org(), PM_Vel());
  }

  proj.oldorigin = proj.origin;
  if (sdt2 > 0)
      Phys_Advance(proj, proj.starttime, PHYSF_CONSUME_ALL);

  proj.pred_next = predicted_projectiles;
  if (predicted_projectiles)
    predicted_projectiles.pred_prev = proj;
  predicted_projectiles = proj;

  return proj;
}

static void FPP_ApplyGrenadeProperties(entity proj) {
    if (!FPP_IsGrenade(proj.fpp.index))
        return;

    if (proj.fpp.gren_type < GREN_FIRST) {
        printf("proj (%s) missing gren_type, tell newby\n", proj.model);
        proj.fpp.gren_type = GREN_FIRST;
    }
    FO_GrenInfo* gdesc = FO_GrenDesc(proj.fpp.gren_type);

    setmodelindex(proj, gdesc->modelindex);
    setsize(proj, [0,0,0], [0,0,0]);
    proj.skin = gdesc->skin;
    proj.avelocity = gdesc->avelocity;
    proj.classname = gdesc->name;
}

DEFCVAR_FLOAT(tfl_render_pipe_lockout, 1);

static void RenderPipeLockout(float new_lockout) {
    if (!CVARF(tfl_render_pipe_lockout) || (!pengine.pipe_cooldown && !new_lockout))
        return;

    if (new_lockout)
        pengine.pipe_cooldown = time + tf_config.pipe_cooldown;

    vector col;
    if (time > pengine.pipe_cooldown) {
        col = '0 0 0';
        pengine.pipe_cooldown = 0;
    } else {
        col = '1 0.4';
    }

    entity* ents;
    int c;
    ents = find_list(classname, "pipe", EV_STRING, c);
    for (int i = 0; i < c; i++)
        if (ents[i].owner == pengine.player_ent)
            ents[i].colormod = col;
}

void W_FireGrenade(int gren_type) {
    entity proj = PP_CreateProjectile(FPP_GRENADE, PM_Org());
    if (proj) {   // none with projectile prediction off
        proj.fpp.gren_type = gren_type;
        FPP_ApplyGrenadeProperties(proj);
    }

    if (gren_type == GREN_PIPE)
        RenderPipeLockout(TRUE);
}

void W_FireAssaultCannon() {
    if (!WP_ConsumeAmmo(CurrentSlot()))
        return;

    if (!IsEffectFrame() || !PP_Enabled())
        return;

    WeapPred_FireAssCan(input_angles, 5, '0.04 0.04 0');
}

void (float ox) W_FireSpikes = {
    FO_WeapInfo* wi = WP_CurrentWeapon();

    if (!WP_CheckAmmo(wi)) {
        W_ChangeToBestWeapon();
        return;
    }

    WP_ConsumeAmmo(CurrentSlot());
    Attack_Finished(wi->attack_time);

    if (!IsEffectFrame())
        return;

    if (wi->weapon == WEAP_NAILGUN)
        PP_CreateProjectile(FPP_NAIL, PM_Org() + ox * v_right + '0 0 16');
    else
        PP_CreateProjectile(FPP_SUPER_NAIL, PM_Org() + '0 0 16');

};

static float CanThrowGrenade(int gren_type) {
    if (pstate_pred.server_time < pstate_pred.last_prime + 0.8)
        return FALSE;  // Not time to throw yet, THROWING set if necessary.

    float last_possible_throw = pstate_pred.last_prime + 3.7;

    // We're conservative here, a missed predicted projectile throw into what's
    // actually a held grenade is frustrating.  Better to leave it up to the
    // server when it's really tight.
    if (pstate_pred.server_time > last_possible_throw - 1.5 * SERVER_FRAME_DT)
        return FALSE;  // Buckle up... probably.

    return TRUE;
}

float WP_GrenCount(float index) {
    return index == 1 ? pstate_pred.no_grenades_1 : pstate_pred.no_grenades_2;
}

CsGrenTimer ParseGrenPrimed(float grentype, float explodes_at,
                            float timer_flags = 0, float due_chain = 0);

static void W_PrimeGren(float index) {
    if (!game_state.is_alive || getstatf(STAT_NOFIRE))
        return;
    if (!FO_GrenRewound(pstate_pred.playerclass, FO_ClassGren(pstate_pred.playerclass, index - 1)->id))
        return;

    if (pstate_pred.tfstate & TFSTATE_GREN_MASK_PRIMED)
        return;

    index -= 1;  // We work with zero-based index here.
    float* gc = index == 0 ? &pstate_pred.no_grenades_1 :
                             &pstate_pred.no_grenades_2;
    if (*gc < 1)
        return;  // No grenades left

    *gc -= 1;
    pstate_pred.tfstate |= index ? TFSTATE_GREN2_PRIMED : TFSTATE_GREN1_PRIMED;

    pstate_pred.primed_gren_type = FO_ClassGren(pstate_pred.playerclass, index)->id;

    static float held_gren_exp;
    if (IsEffectFrame()) {
        held_gren_exp = time + 3.8 + input_timelength / 2;
        // The server anchors the fuse on this command's chain less its age,
        // which only the ping estimates until its last_prime arrives.
        float due_est = pstate_pred.server_time + GREN_FUSE
                        - min(WP_PingMs(), tf_config.max_rewind_ms) / 1000;
        ParseGrenPrimed(pstate_pred.primed_gren_type, held_gren_exp, FL_GT_LOCAL, due_est);
    }
    pstate_pred.primed_gren_exp = held_gren_exp;
}

// The fuse we have already materialised a grenade for.  Clearing the predict
// state is not a latch: it is re-derived from the server's every cycle, so the
// only thing stopping a second spawn was the server's own clear coming back a
// round trip later -- seven commands at a hundred ping, and a grenade on each.
static float held_gren_done;

static void WP_ExplodeGren() {
    if (pstate_pred.tfstate & TFSTATE_GREN_MASK_PRIMED == 0)
        return;

    // Two clocks, two jobs.  explode_at is the world instant the grenade goes
    // off at, and everything it is stamped with measures from there -- its
    // start, its expiry, and the duration the blast is scheduled by.  Which
    // command we materialise it on is a separate question and cannot be asked
    // of a world instant, because our chain sits a per-player offset from one.
    // last_prime is that same prime on our own clock, so the fuse falls out of
    // it with nothing sent per grenade.
    float explode_at = pstate_server.primed_gren_exp;
    float explode_cmd = pstate_server.last_prime + GREN_FUSE;
    float tfstate = pstate_pred.tfstate;

    if (!explode_at || !pstate_server.last_prime ||
        explode_cmd > pstate_pred.server_time)
        return;

    // Only the frame that acts retires it.  Catching up several commands in one
    // pass -- after a hitch -- used to clear the primed bit on a command that
    // was not the effect frame, and the next pass then returned at the top: a
    // held blast with no prediction behind it at all.
    if (!IsEffectFrame())
        return;

    if (held_gren_done == explode_cmd)
        return;
    held_gren_done = explode_cmd;

    pstate_pred.primed_gren_exp = 0;
    pstate_pred.tfstate &= ~TFSTATE_GREN_MASK_ALL;

    rj_cmd_trace_until_seq = clientcommandframe + 12;

    // The same step back the server takes, from the same two numbers: where
    // this command left us and how fast we were going.  The grenade falls from
    // here for a hundred milliseconds, so it has to start where we were when
    // the fuse went and not where the command ended.
    float over = bound(0, pstate_pred.server_time - explode_cmd, input_timelength);
    vector gren_org = PM_Org() - PM_Vel() * over;

    rj_trace("C: gren-held seq=%.0f pt=%.4f fuse=%.4f over=%.2fms org=%v ccf=%.0f\n",
             (float)pstate_pred.seq, pstate_pred.server_time, explode_cmd, over * 1000,
             gren_org, (float)clientcommandframe);

    int type_index = (tfstate & TFSTATE_GREN1_PRIMED) ? 0 : 1;
    int gren_type = FO_ClassGren(pstate_pred.playerclass, type_index)->id;
    entity gren = PP_CreateProjectile(FPP_HANDGRENADE, gren_org, CP_DROP);
    // None with projectile prediction off, and the server's copy carries the
    // blast.  The null entity is the read-only world: Phys_Sim on it is a
    // bad pointer write, which ends the game.
    if (!gren)
        return;
    gren.fpp.gren_type = gren_type;
    FPP_ApplyGrenadeProperties(gren);

    gren.starttime = explode_at;
    gren.phys_time = explode_at;
    gren.fpp.expires_at = explode_at + 0.1;
    // The blast, on our own clock, from the same anchor the server uses.  Only
    // for this copy: if it is still ours when the fuse runs out it pushes us
    // from here, and if the server's has arrived by then that one carries the
    // same number down the wire.
    gren.blast_cmd_due = explode_cmd + 0.1;

    Phys_Sim(gren, explode_at + 0.1);
}

// RJ_TRACE: why a throw we have latched is not being predicted.  A latched
// throw the server spawned but we did not cost a whole grenade jump in the
// last trace -- 680 u/s the server pushed and we predicted nothing -- and
// silence from this path is indistinguishable from never having latched.
static float gren_decline;
static void GrenDecline(float why) {
    if (gren_decline == why)
        return;
    gren_decline = why;
    rj_trace("C: gren-decline why=%.0f seq=%.0f pt=%.4f open=%.4f prime=%.4f tfs=%.0f\n",
             why, (float)pstate_pred.seq, pstate_pred.server_time,
             pstate_pred.last_prime + 0.8, pstate_pred.last_prime,
             pstate_pred.tfstate);
}

static void W_ThrowGren(float is_throw) {
    // The throw's state and sound are predicted for every grenade: the hand
    // empties and the throw is heard on the command, and that costs nobody
    // anything.  The predicted copy of the grenade is another matter.  A copy
    // starts where the server's will (PP_CreateProjectile mirrors it), and a
    // grenade with no ping credit starts there when the command arrives -- a
    // round trip after the throw, which is when the real one reaches us
    // anyway -- so a copy could show nothing before then and could only be
    // wrong.  Grenade 1 alone has a credit (Forward_ProjectOffset), so it
    // alone gets a copy.
    //
    // What has to hold either way is that we never predict a throw the server
    // refuses, or the hand empties and fills again.  CanThrowGrenade below is
    // the same window the server applies, evaluated on the same clock now that
    // last_prime is on the chain, and it declines a command and a half early.
    if (getstatf(STAT_NOFIRE)) {
        if (is_throw) GrenDecline(5);   // firing blocked
        return;
    }

    // Feigned, the server keeps a pressed throw in hand (ImpulseAllowed,
    // TeamFortress_PrimeThrowGrenade); one latched before the feign still goes.
    if (is_throw && (pstate_pred.tfstate & TFSTATE_FEIGNED)) {
        GrenDecline(6);
        return;
    }

    if (pstate_pred.tfstate & TFSTATE_GREN_MASK_PRIMED == 0) {
        if (is_throw) GrenDecline(2);   // nothing primed to throw
        return;
    }

    if (is_throw)
        pstate_pred.tfstate |= TFSTATE_GRENTHROWING;
    else if (pstate_pred.tfstate & TFSTATE_GRENTHROWING == 0)
        return;

    int type_index = (pstate_pred.tfstate & TFSTATE_GREN1_PRIMED) ? 0 : 1;
    int gren_type = FO_ClassGren(pstate_pred.playerclass, type_index)->id;
    if (!CanThrowGrenade(gren_type) && !IsClownMode(CLOWN_SPAM_GRENADES)) {
        GrenDecline(3);   // outside the window CanThrowGrenade will predict in
        return;
    }

    if (!IsEffectFrame())
        GrenDecline(4);   // in the window, but this replay is not the one that acts

    if (IsEffectFrame()) {
        // via matches the server's: 0 is the release itself, 1 is a release
        // latched during the prime window and spawned when the window opens.
        rj_trace("C: gren-thrown via=%.0f seq=%.0f pt=%.4f open=%.4f org=%v ccf=%.0f\n",
                 (float)!is_throw, (float)pstate_pred.seq, pstate_pred.server_time,
                 pstate_pred.last_prime + 0.8, PM_Org(), (float)clientcommandframe);
        rj_cmd_trace_until_seq = clientcommandframe + 12;
        gren_decline = 0;
        if (FO_GrenRewound(pstate_pred.playerclass, gren_type)) {
            // Where the server spawns it: the thrower's origin on this command
            // (FO_SpawnThrownGrenade does setorigin(proj, user.origin)).
            entity gren = PP_CreateProjectile(FPP_HANDGRENADE, PM_Org(), CP_GREN1);
            if (gren) {
                gren.fpp.gren_type = gren_type;
                FPP_ApplyGrenadeProperties(gren);
            }
        } else {
            PredProj_Sound(FPP_HANDGRENADE);   // what the copy would have played
        }
    }

    pstate_pred.tfstate &= ~TFSTATE_GREN_MASK_ALL;
}


void FO_FireAssCanPellet(vector org, vector dir, float proj_speed, int index) {
    entity proj = PP_CreateProjectile(FPP_ASSAULT_CANNON, org);

    if (proj == __NULL__)
        return;

    proj.s_origin = org;
    setorigin(proj, org);
    proj.frame = hwguy_random() * 15;
    proj.skin = 16 + hwguy_random() * 7;
    proj.velocity = dir * proj_speed;
    proj.angles = vectoangles(dir);
    proj.fpp.ammo_index = WP_GetAmmo(AMMO_SHELLS) * 100 + index;
}

float NB_ImpellerCoolDown(FO_WeapInfo* wi) {
    if (wi->weapon != WEAP_IMPELLER)
        return FALSE;

    return pstate_pred.server_time < pstate_pred.special_next;
}

void WP_Attack() {
    if (getstatf(STAT_NOFIRE))
        return;

    // W_Attack: a loaded shot ends an interruptible reload; an empty clip
    // does nothing.
    if (WP_IsReloading() && !WP_StopReload(TRUE))
        return;

    FO_WeapInfo* wi = WP_CurrentWeapon();

    if (wi->predict_type == NO_PREDICT)
        return;

    if (!WP_CheckAmmo(wi))
        return;

    if (NB_ImpellerCoolDown(wi))
        return;

    // Whether firing occurs here, or is embedded in the frame animation code
    // (because continuous fire).
    int in_anim = wi->weapon == WEAP_NAILGUN ||
                  wi->weapon == WEAP_SUPER_NAILGUN ||
                  wi->weapon == WEAP_ASSAULT_CANNON;

    if (!wi->fire_in_anim && !WP_ConsumeAmmo(CurrentSlot()))
        return;

    // OK.  We're ready to pew.

    // Must be set prior to animation code, which might internally modify.
    pstate_pred.client_thinkindex = 1;

    if (IsEffectFrame() && !wi->fire_in_anim && (time > filter_pproj_time)) {
        switch (wi->weapon) {
            case WEAP_ROCKET_LAUNCHER:
                PP_CreateProjectile(FPP_ROCKET, PM_Org() + v_forward * 8 + '0 0 16');
                break;
            case WEAP_INCENDIARY:
                PP_CreateProjectile(FPP_INCENDIARY, PM_Org() + v_forward * 8 + '0 0 16');
                break;
            case WEAP_TRANQ:
                PP_CreateProjectile(FPP_TRANQ, PM_Org() + v_forward * 8 + '0 0 16');
                break;
            case WEAP_RAILGUN:
                PP_CreateProjectile(FPP_RAILGUN, PM_Org() + v_forward * 8 + '0 0 16');
                break;

            case WEAP_GRENADE_LAUNCHER:
            case WEAP_PIPE_LAUNCHER:
                W_FireGrenade((wi->weapon == WEAP_GRENADE_LAUNCHER || prematch) ?
                        GREN_RED : GREN_PIPE);
                break;

            case WEAP_AXE:
            case WEAP_KNIFE:
            case WEAP_MEDIKIT:
                melee_anim = shared_prng(PRNG_WEAP) < 0.5 ? player_axeN : player_axebN;
                // Fall through for sound.
            case WEAP_SPANNER:
                Pred_Sound(SND_AXE); break;

            case WEAP_SHOTGUN: Pred_Sound(SND_SG); break;
            case WEAP_SUPER_SHOTGUN: Pred_Sound(SND_SSG); break;
            case WEAP_SNIPER_RIFLE: Pred_Sound(SND_SNIPER_RIFLE); break;
        }
    }

    if (!wi->fire_in_anim)
        Attack_Finished(wi->attack_time);

    // Start the AC state machine when necessary.
    if (wi->weapon == WEAP_ASSAULT_CANNON && (pstate_pred.tfstate & TFSTATE_AC_MASK) == 0)
        pstate_pred.tfstate |= TFSTATE_AC_SPINUP;
#if 0
    // If our latency is higher than forward projection, synchronize animation
    // with when it will actually start/finish.  The projectile internally
    // synchronizes also.
    //
    // ** Not currently doing this because playing animation in advance is better
    // for understanding attack_finished as a player. **
    float offset =
    // max(PP_PredictStartOffset() - 2*SERVER_FRAME_MS, 0);
    if (offset > 0) {
        if ((CVARF(wpp_debug) & 2) && pengine.is_effectframe)
            printf("held for %0.3f\n", offset);

        pstate_pred.client_nextthink = animate_s_time;
        return;
    }
#endif

    WP_AnimateModel();
}


void PredProjectile_DebugMatch(entity cprj, entity sprj) {
    static float S = 0, N = 0;

    S += vlen(cprj.origin - sprj.origin); N++;
    if (N > 1000) {
        S /= 1000;
        N /= 1000;
    }

    string sgn =
        vlen(cprj.origin - PM_Org()) > vlen(sprj.origin - PM_Org()) ? "+" : "-";

    string s = sprintf(" p_diff: %s %s%-2.1f [%0.3f] ", FPP_Name(sprj.fpp.index), sgn,
                    vlen(cprj.origin - sprj.origin),
                    vlen(cprj.origin - sprj.origin) / vlen(cprj.velocity));
    s = strcat(s, sprintf("t=%0.3f p_t=[c:%0.3f s:%0.3f d=%0.3f]",
                time, cprj.phys_time, sprj.phys_time,
                sprj.phys_time - cprj.phys_time));

    s = strcat(s, sprintf(" [c=%d s=%d] err=%0.3f al=%d\n",
            vlen(cprj.origin - PM_Org()), vlen(sprj.origin - PM_Org()),
            S/N, self.antilag_ms));
    print(s);
}

float PredProjectile_MatchProjectile() {
    entity proj, match = __NULL__;
    float best = 64;

    for(proj = predicted_projectiles; proj != __NULL__; proj = proj.pred_next) {
        if (proj == self)
            error("???");

        if (proj.fpp.index != self.fpp.index || proj.fpp.aux != self.fpp.aux)
            continue;

        if (time > proj.endtime - 0.01)
            break;   // Projectile list is time ordered

        Phys_Advance(proj, get_phys_time(self), PHYSF_CONSUME_ALL);

        // Compared at one clock, the earlier of the two.  Either can be ahead
        // of the clock we draw on: ours starts on the command's stamp, and the
        // server's arrives where the server took it, on to its firing
        // command's clock (an assault cannon pellet, up to 50 ms past ours:
        // 119u apart unpaired, both drawn).  A straight flier is back along
        // its line from there.
        float tc = min(proj.phys_time, self.phys_time);
        vector at = proj.origin, sat = self.origin;
        if (proj.movetype == MOVETYPE_FLY || proj.movetype == MOVETYPE_FLYMISSILE) {
            at -= proj.velocity * (proj.phys_time - tc);
            sat -= self.velocity * (self.phys_time - tc);
        }
        float d = vlen(at - sat);
        if (!best || d < best) {
            best = d;
            match = proj;
        }
    }

    if (match) {
        self.oldorigin = match.oldorigin;  // Mate up trails.
        self.p_time = match.p_time;
        self.trail_started = match.trail_started;

        if (FPP_IsGrenade(self.fpp.index))
            self.angles = match.angles;

        // It replaces ours, drawn from the clock we draw on or, before the
        // shot's start, held there.  The server copy reached its own clock
        // alive along a straight line, so back along it to the later of those
        // -- never further, or it lands behind the muzzle and its next trace
        // starts there (a LAN shot, 65 ms: 195u).
        float keep_at = max(get_phys_time(self), match.phys_time);
        if (keep_at < self.phys_time &&
            (self.movetype == MOVETYPE_FLY || self.movetype == MOVETYPE_FLYMISSILE)) {
            self.origin -= self.velocity * (self.phys_time - keep_at);
            self.phys_time = keep_at;
            setorigin(self, self.origin);
        }

        if (CVARF(wpp_debug) & 1)
            PredProjectile_DebugMatch(match, self);

        PP_Cleanup(match);
        return TRUE;
    }

    return FALSE;
}

// Called on `self`.
void InitProjectileEnt(float sendflags) {
    if (self.fpp.index == FPP_NONE) {
      printf("ERROR: Missing FPP flags=%d\n", sendflags);
      self.fpp.index = FPP_RAILGUN;  // Something people will notice.
    }

    self.created_seq = servercommandframe;

    self.drawmask = MASK_ENGINE;
    self.predraw = PP_PredrawActive;
    // Never solid on our side, so findradius would not return it and the
    // command-driven crossing test saw no projectiles at all.
    self.flags |= FL_FINDABLE_NONSOLID;
    if (sendflags & FOPP_ANGLES == 0)
        self.angles = vectoangles(self.velocity);

    FPP_Init(self.fpp.index, self);
    FPP_ApplyGrenadeProperties(self);

    if (self.owner_entnum == pengine.player_entnum)
        self.owner = pengine.player_ent;

    float ptime = get_phys_time(self);
    // RJ_TRACE: how far ahead of the server's last known position this copy is
    // drawn.  The match traces compare the two copies at one clock and say
    // nothing about that; this is the display offset itself.  sent is the
    // clock the server stamped, draw the clock it is advanced to, and lead
    // their difference: our own should sit a nudge past the snapshot (~20 ms),
    // somebody else's a round trip past it.
    if (sendflags & FOPP_INIT)
        rj_trace("C: proj-draw %s own=%.0f sent=%.3f draw=%.3f lead=%.0fms snap=%.3f t=%.3f\n",
                 FPP_Name(self.fpp.index), (float)(self.owner_entnum == player_localentnum),
                 self.phys_time, ptime, (ptime - self.phys_time) * 1000,
                 pstate_server.server_time, time);
    if (ptime > self.phys_time /* from server */) {
        Phys_Advance(self, ptime, PHYSF_CONSUME_ALL);
    } else {
        setorigin(self, self.origin);
    }

    float simto = max(self.forward_knock, self.fpp.expires_at);
    if (PM_Enabled())
        Phys_Sim(self, simto);


    if (self.created_at < pstate_server.server_time - 0.05) {
        // Retransmit.  Patch up trail, but no predicted / sound / etc.
        self.oldorigin = self.s_origin;
        return;
    }

    // We still check this with projectile prediction as there could be in
    // flight projectiles on the transition.  This is effectively a nop in the
    // off case since the projectile list will just be empty.
    float has_predicted = FALSE;
    if (PP_Enabled() && self.owner_entnum == pengine.player_entnum) {
        has_predicted = PredProjectile_MatchProjectile();
    }

    if (!has_predicted) {
        // Back-track trail for entities without a local prediction.  We use
        // s_origin here as that's what we know antilag_ms to be relative to.
        float trail_ms = (self.antilag_ms - 50) / 1000.0;
        self.oldorigin = self.s_origin - trail_ms * self.velocity;
    }
}

void WP_UpdateViewModel() {
    static float next, prev;
    if (time < next)
        return;
    float delta = time - prev;
    next = time + kRenderDt;
    prev = time;

    entity viewmodel = pengine.viewmodel;
    float pmodelindex, pframe;

    FO_WeapInfo* wi = WP_CurrentWeapon();

    if (!WP_Enabled() || wi->predict_type == NO_PREDICT) {
        // Fall back to engine.
        viewmodel.modelindex = 0;
        pengine.view_mask |= MASK_VIEWMODEL;
        return;
    } else {
        pengine.view_mask &= ~MASK_VIEWMODEL;
    }

    static float no_weap_mask = TFSTATE_NO_WEAPON | TFSTATE_FLASHED;
    if (pstate_pred.tfstate & no_weap_mask || CVARF(r_drawviewmodel) == 0) {
        viewmodel.modelindex = 0;
        return;
    }

    float alph;
    // Interruptible, a reload that can fire leaves the weapon as it is.
    if (pstate_pred.tfstate & TFSTATE_RELOADING && !WP_ReloadCanFire()) {
        alph = CVARF(fo_reloadalpha);
    } else {
        alph = CVARF(r_drawviewmodel);
        float ready = WP_WeaponReady() && !NB_ImpellerCoolDown(wi);
        if (!ready && CVARF(fo_nofirealpha) != -1)
            alph = CVARF(fo_nofirealpha);
    }

    if (alph > 0) {
        viewmodel.alpha = alph;
    } else {
        viewmodel.modelindex = 0;
        return;
    }

    pframe = pstate_pred.weaponframe;
    if (CVARF(fo_hue_weaponswap) && !IsSlotNull(pstate_pred.queue_slot)) {
        wi = SlotWI(pstate_pred.queue_slot);
        pframe = 0;
    }

    pmodelindex = (wi->models)->modelindex;

    if (viewmodel.modelindex != pmodelindex) {
        viewmodel.frame = pframe;
        viewmodel.modelindex = pmodelindex;
        viewmodel.lerpfrac = 0;
    } else if (viewmodel.frame != pframe) {
        viewmodel.frame2 = viewmodel.frame;
        viewmodel.frame = pframe;
        viewmodel.lerpfrac = 1;
    }
    viewmodel.lerpfrac = max(0, viewmodel.lerpfrac - delta * 10);

    if (CVARF(tf_forcecolors)) {
        viewmodel.colormod = team_no == team_no_attack ?  '0.3 0.3 1' : '1 0.3 0.3';
    } else {
        viewmodel.colormod = '1 1 1';
    }
}

struct {
    float cussed;
    float end_time;
    vector c_view;
    vector c_forward;

    float last_a;
} cuss_state;

float ClownConcPeriod();
void StopGrenTimers();

DEFCVAR_FLOAT(fo_grentimer_debug, 0);

static void WP_GrenadeTimers() {
    static float last_gen;
    static float last_server_exp;

    // New life or player, reset and resync.
    if (game_state.spawn_gen != last_gen) {
        last_gen = game_state.spawn_gen;
        StopGrenTimers();
        last_server_exp = 0;
    }

    float server_exp = pstate_server.primed_gren_exp;

    // Retired -- thrown, blown, or dropped.  Nothing to match and nothing to
    // create: reaching ParseGrenPrimed below with 0 spawned a timer with a
    // zero expiry on every throw, which then owned Match(0) and GetLast for
    // the rest of the map.  The THROWN dimming already happened on the frame
    // the throw was predicted, while server_exp still carried the prime.
    if (!server_exp) {
        // The server retiring a prime we were still showing primed is a throw
        // we did not predict -- released inside the window CanThrowGrenade
        // declines, or with prediction off -- so the dim happens here, on the
        // acknowledgement, instead of never.  A blast retires it too, and that
        // timer is expiring anyway.
        if (last_server_exp) {
            CsGrenTimer gone = CsGrenTimer::Match(last_server_exp, 25*MSEC);
            if (gone == world)
                gone = CsGrenTimer::MatchLocal();
            if (gone != world)
                gone.set_flag(FL_GT_THROWN);
        }
        last_server_exp = 0;
        return;
    }

    CsGrenTimer srv = CsGrenTimer::Match(server_exp, 25*MSEC);
    // A miss with our own predicted timer running is a stamp a jitter apart,
    // not a second grenade: creating a sibling here left two countdowns
    // sounding at once, and the local one never dimmed on the throw.
    if (srv == world)
        srv = CsGrenTimer::MatchLocal();

    if (server_exp != last_server_exp) {
        last_server_exp = server_exp;

        if (srv == world) {
            // last_prime arrives with the prime: the fuse on the chain.  The
            // two ride separate dirty bits of an unreliable message, so after
            // a lost prime the expiry can come back first, with last_prime
            // still zero or the previous grenade's.  The fuse on the chain
            // and the expiry are one instant a clock skew apart; anything
            // further off is not this grenade's, and the ping stands in.
            float due_chain = pstate_server.last_prime + GREN_FUSE;
            if (fabs(due_chain - server_exp) > 0.5)
                due_chain = 0;
            srv = ParseGrenPrimed(pstate_server.primed_gren_type, server_exp, 0,
                                  due_chain);
        } else {
            if (CVARF(fo_grentimer_debug) & 2)
                printf("gt update local: delta=%0.3f\n", server_exp - srv.raw_expiry());

            // Previous local.  Behind the same switch as the line above it:
            // this is a diagnostic, and a prime the server never retires
            // repeats it into the player's console for the rest of the life.
            if (!srv.test_flag(FL_GT_LOCAL) && (CVARF(fo_grentimer_debug) & 2))
                printf("Warning: local grenade mismatch! %0.3f %0.3f\n", server_exp, srv.raw_expiry());
            srv.clear_flag(FL_GT_LOCAL);
            // The key later matches go by; the countdown keeps its own end.
            srv.adj_sync(server_exp - srv.raw_expiry());
        }
    }

    if (srv != world && (pstate_pred.tfstate & TFSTATE_GREN_MASK_PRIMED == 0))
        srv.set_flag(FL_GT_THROWN);
}

static void PredictConc() {
    if (IsClownMode(CLOWN_CONC)) {
        if (cuss_state.end_time < time)
            cuss_state.end_time = time + ClownConcPeriod();

        pstate_pred.conc_amp = 100;
        pstate_pred.tfstate |= TFSTATE_CONC;
        return;
    }

    if (!tf_config.fo_concuss)
        return;  // Not enabled.

    if (pstate_server.tfstate & TFSTATE_CONC == 0)
        return;

    static float last_conc_finished;
    if (pstate_server.conc_finished != last_conc_finished) {
        // New conc, use a single fixed local finish time.
        last_conc_finished = pstate_server.conc_finished;
        cuss_state.end_time = pstate_server.conc_finished - server_time_dt();
        cuss_state.last_a = 0;
    }

    if (time > cuss_state.end_time)
        pstate_pred.tfstate &= ~TFSTATE_CONC;
}

void PM_SyncTo(float seq);
void PM_TestJump();

static vector WP_ClampActionAngles(vector angles, float minpitch, float maxpitch) {
    if (pstate_server.predict_flags & PF_CLAMP_PITCH)
        angles.x = bound(minpitch, angles.x, maxpitch);
    return angles;
}

static void WP_UpdatePredict() {
    PredictConc(); // Looks like this is missing time/prediction interp
    getinputstate(pstate_server.seq); // Input belonging to the received state.

    string pitch = serverkey("minpitch");
    float minpitch = pitch != "" ? stof(pitch) : -70;
    pitch = serverkey("maxpitch");
    float maxpitch = pitch != "" ? stof(pitch) : 80;

    float old_input_buttons;
    int pframe = pstate_server.seq + 1;
    int eframe = clientcommandframe - 1;
    int effect_frame = clientcommandframe - 1;

    for(; pframe <= eframe; pframe++) {
        old_input_buttons = input_buttons;
        rj_last_input_frame = pframe;
        if (!getinputstate(pframe) || input_timelength <= 0)
            break;
        makevectors(input_angles);
        wp_move_angles = input_angles;
        // Native clamps v_angle after movement, before weapon actions. FO
        // concussion can exceed the limits after the engine's input clamp.
        vector action_angles = WP_ClampActionAngles(input_angles, minpitch, maxpitch);

        pstate_pred.seq = pframe;
        float chain_len = input_timelength;
        // server_time is the chain (the server stamps it inside the command
        // warp), and the server folds an announced correction into the command
        // it named -- as the movement replay does in PM_RunMovement.  Rebuilt
        // by command length alone, every cooldown, throw window and fire
        // anchor here would sit a correction's worth (at least the CmdClockTol
        // floor, 50 ms) from the server's for an RTT after each one.  The
        // stamp clock below is the server's stamp chain echoed back; its own
        // corrections are announced the same way (CmdClock_Update).
        float clock_fix = 0;
        if (pstate_server.pmove.cmd_clock_fix_seq &&
            pframe == pstate_server.pmove.cmd_clock_fix_seq)
            clock_fix = pstate_server.pmove.cmd_clock_fix;
        pstate_pred.server_time = Predict_CommandClockEnd(pstate_pred.server_time, chain_len, clock_fix);
        // Race (share/race.qc): the same boundary decision the server makes
        // in PreThink, on the same chain, before this command's weapon frame.
        float race_before = pstate_pred.race_phase;
        float race_msec = Race_CommandMsec();
        if (race_before == RACE_HOLD || race_before == RACE_ARMED) {
            float race_after = Race_PhaseAt(race_before, pstate_pred.race_armed_at,
                                            pstate_pred.server_time);
            float race_adv = Race_AdvanceFlags(race_before, race_after);
            if (race_adv & RACE_ADV_ARMED)
                pstate_pred.tfstate &= ~TFSTATE_NO_WEAPON;
            if (race_adv & RACE_ADV_RELEASED)
                pstate_pred.race_ms = 0;
            pstate_pred.race_phase = race_after;
        }
        pstate_pred.pmove.cmd_clock_skew += clock_fix;
        pstate_pred.pmove.cmd_servertime += chain_len;
        if (pstate_server.pmove.cmd_stamp_fix_seq &&
            pframe == pstate_server.pmove.cmd_stamp_fix_seq)
            pstate_pred.pmove.cmd_servertime += pstate_server.pmove.cmd_stamp_fix;
        if (pframe == eframe && pframe < rj_cmd_trace_until_seq)
            rj_trace("C: pf seq=%i pt=%.4f echo=%.4f scf=%.0f len=%.2fms\n", pframe, pstate_pred.server_time, pstate_server.server_time, servercommandframe, input_timelength * 1000);

        pstate_pred.buttons_held = input_buttons;
        pstate_pred.buttons_up = old_input_buttons & (~input_buttons);
        pstate_pred.buttons_down = (~old_input_buttons) & input_buttons;

        if (pframe == effect_frame && pframe > pengine.last_effectframe) {
            pengine.is_effectframe = TRUE;
            pengine.last_effectframe = pframe;
            PM_SyncTo(pframe);
        } else {
            pengine.is_effectframe = FALSE;
        }

        if (input_impulse)
          pstate_pred.impulse = input_impulse;

        // PM_SyncTo can leave input_angles on the rendered view. Actions use
        // this command's post-move aim; movement (including dash) keeps its
        // original input. Leave the caller's input and aim basis intact.
        vector held_angles = input_angles;
        vector held_forward = v_forward, held_right = v_right, held_up = v_up;
        input_angles = action_angles;
        makevectors(action_angles);
        WP_Frame();
        input_angles = held_angles;
        v_forward = held_forward; v_right = held_right; v_up = held_up;
        if (pstate_pred.race_phase == RACE_RUNNING)
            pstate_pred.race_ms += race_msec;
    }

    RenderPipeLockout(FALSE);
}

DEFCVAR_FLOAT(tfl_beta_noskip_predict, 0);
float WP_ClientThink() {
    static float lscf, lccf;
    if (lscf != servercommandframe || lccf != clientcommandframe || wp_serverstate_pending ||
            CVARF(tfl_beta_noskip_predict)) {
        pstate_pred = pstate_server;

        if (lscf != servercommandframe || wp_serverstate_pending) {
            wp_serverstate_pending = FALSE;
            WP_ProcessServerUpdate();
        }

        if (WP_Enabled())
            WP_UpdatePredict();

        WP_GrenadeTimers();

        lscf = servercommandframe;
        lccf = clientcommandframe;
    }

    WP_UpdateViewModel();
    WP_PreviewSentry();

    // This entity must still run prediction even when the weapon is hidden.
    // Health can reach zero between throttled viewmodel refreshes.
    if (getstatf(STAT_HEALTH) <= 0 && getstatf(STAT_TEAMNO) > 0 &&
        !getplayerkeyfloat(player_localnum, "*spectator") && !isdemo())
        return PREDRAW_NEXT;
    return PREDRAW_AUTOADD;
}

void PM_Refresh();

void WP_ServerFrame() {
    if (game_state.is_player != prev_game_state.is_player)
        WPP_UpdateEnable(TRUE);

    if (game_state.spawn_gen != prev_game_state.spawn_gen)
        PM_Refresh();

    if (!game_state.is_alive)
        WP_DeactivateBuildingPreview();
}


// Sound
struct SndLog {
    string sound;
    int channel;
    float when;
};

static const float kSndLogSize = 50;
SndLog sound_log[kSndLogSize];
int snd_last;

void SndLog_Append(string sound, int channel) {
    int idx = snd_last++ % kSndLogSize;
    SndLog* e = &sound_log[idx];
    e->sound = sound;
    e->channel = channel;
    e->when = pstate_pred.server_time;
}

float SndLog_Search(float stime, string sound, int channel) {
    float eps = 2.1 * SERVER_FRAME_DT;

    for (int i = 1; i < kSndLogSize; i++) {
        int idx = (snd_last - i + kSndLogSize) % kSndLogSize;
        SndLog* e = &sound_log[idx];

        if (e->when > stime + eps)
            continue;

        if (e->when < stime - eps) // Time ordered
            return FALSE;

        if (e->channel != channel || e->sound != sound)
            continue;

        return TRUE;

    }

    return FALSE;
}

void Predicted_Sound(string samp, float channel, float vol) {
    localsound(samp, channel, vol);
    SndLog_Append(samp, channel);
}

void Predictable_Sound(float stime, float ent_no, string samp, float chan,
                       vector org, float vol) {
    if (ent_no == pengine.player_entnum && SndLog_Search(stime, samp, chan))
        return;

    // Handle flash
    if (pstate_pred.tfstate & TFSTATE_FLASHED)
        return;

    precache_sound(samp);
    // Unlike search above, we do want to use localsound for spectators
    if (ent_no == player_localentnum)
        localsound(samp, chan, vol);
    else
        pointsound(org, samp, vol, ATTN_NORM);
}
