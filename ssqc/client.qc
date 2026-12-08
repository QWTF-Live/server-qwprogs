void (entity et, float f) player_pain;
void () player_stand1;

void (vector org) spawn_tfog;
void (vector org, entity death_owner) spawn_tdeath;

float modelindex_eyes;
float modelindex_player;
float modelindex_null;

float (entity pe_player) Spy_CheckArea;

void () TeamFortress_CheckTeamCheats;
void () TeamFortress_CheckforCheats;
void (entity Viewer, float pc, float rpc) TeamFortress_PrintClassName;
void () TeamFortress_RemoveTimers;
void (float Suicided) TeamFortress_SetupRespawn;

float (float pc) IsLegalClass;
void () SetupTeamEqualiser;
void () CeaseFire_think;

void () RemovePrimeTimers;
void () RemoveGasTimers;
void () RemoveGrenades;

void (entity eng) Engineer_RemoveBuildings;
void (entity eng) Engineer_QuietlyRemoveBuildings;

void (string halias, float himpulse1, float himpulse2) TeamFortress_Alias;

void (entity p) CheckAutoKick;
void (entity p) KickCheater;

void (entity p) TeamFortress_ExecMapScript;

void () PreMatch_Think;

void () DumpClanScores;

void (entity p) SetTeamName;

void () autokick_think;
float (float pf_team_no, float pf_class) CF_ClassIsRestricted;

void (entity AD) ParseTFDetect;
entity(float ino) Finditem;

void (entity Item, entity AP, entity Goal) tfgoalitem_GiveToPlayer;

void () CTF_FlagCheck;
void (entity pl) Sniper_ZoomReset;
void () StartTimer;
void () StopTimer;
void () StartQuadRound;
void Pug_Init();   // ssqc/pug.qc, compiled after this file
float Pug_Frozen();
void () PreMatch_Message;
void () UpdateReadyStatus;
float () CheckAllPlayersReady;
string(float)TeamFortress_TeamGetColorString;
void (float tno, float scoretoadd) TeamFortress_TeamIncreaseScore;
float (entity pe, float tno, float skipclasscheck) TeamFortress_TeamSet_Options;
float (float tno) TeamFortress_TeamGetLives;
void () InitReverseCap;
entity (entity e)TeamFortress_GetPracticeSpawn;
void () NextLevel;

void StopAssCan();

void () info_intermission =
{
    if (CheckExistence() == 0) {
        dremove(self);
        return;
    }
};

void () info_player_intermission =
{
    self.classname = "info_intermission";
    if (CheckExistence() == 0) {
        dremove(self);
        return;
    }
};

void () SetChangeParms = {
    if (self.health <= 0 && !cb_keepteams) {
        SetNewParms();
        return;
    }
    self.items &= ~(IT_KEY1 | IT_KEY2 | IT_INVISIBILITY | IT_INVULNERABILITY |
                    IT_SUIT | IT_QUAD);
    if (self.health > 100)
        self.health = 100;
    if (self.health < 50)
        self.health = 50;

    parm1 = self.items;
    parm2 = self.health;
    parm3 = self.armorvalue;

    if (self.ammo_shells < 25)
        parm4 = 25;
    else
        parm4 = self.ammo_shells;

    parm5 = self.ammo_nails;
    parm6 = self.ammo_rockets;
    parm7 = self.ammo_cells;
    parm8 = SlotIndex(self.current_slot) + 1;
    parm9 = self.armortype * 100;
    parm10 = 0;
    parm11 = 0;
    parm12 = cb_keepteams?self.playerclass:0;
    parm13 = self.team_no;
    parm14 = 0;
    parm15 = 0;
};

void () SetNewParms = {
    parm1 = 0;
    parm2 = 100;
    parm3 = 0;
    parm4 = 25;
    parm5 = 0;
    parm6 = 0;
    parm6 = 0;
    parm8 = 1;
    parm9 = 0;
    parm10 = 0;
    parm11 = 0;
    parm12 = 0;
    parm13 = 0;
    parm14 = 0;
    parm15 = 0;
};

void () autoteam_think = {
    toggleflags = toggleflags | TFLAG_AUTOTEAM;
    dremove(self);
};

void () autokick_think = {
    self.owner.teamkills = 0;
    dremove(self);
};

string (entity ent, string ps_short, string ps_setting, string ps_default) FO_GetUserSettingString = {
    local string st;

    st = infokey(ent, ps_short);
    if (st == string_null) {
        st = infokey(ent, ps_setting);
        if (st == string_null) {
            st = ps_default;
        }
    }

    return st;
};

string FO_GetUserSettingRaw(entity ent, string ps_short, string ps_setting,
                            string ps_default) {
    string st = infokey(ent, ps_short);
    if (st == string_null) {
        st = infokey(ent, ps_setting);
        if (st == string_null) {
            st = ps_default;
        }
    }
    return st;
}

//if ent is world, return serverinfo, if ent is a player, return that client's setinfo key
float FO_GetUserSetting(entity ent, string ps_short, string ps_setting,
                        string ps_default) {
    string st = FO_GetUserSettingRaw(ent, ps_short, ps_setting, ps_default);

    switch (st)
    {
        case "on":
            return TRUE;
        case "off":
            return FALSE;
        default:
            return stof(st);
    }
};

string CF_GetSettingRaw(string ps_short, string ps_setting,
                        string ps_default) {
    return FO_GetUserSettingRaw(world, ps_short, ps_setting, ps_default);
};

float CF_GetSetting(string ps_short, string ps_setting, string ps_default) {
    return FO_GetUserSetting(world, ps_short, ps_setting, ps_default);
};

void InitPrematch()
{
    localcmd ("serverinfo status Standby\n");
    
    clan_scores_dumped = 0;
    cb_prematch = 1;
    local entity pm_message = spawn();
    pm_message.owner = world;
    pm_message.classname = "pmmessage";
    pm_message.think = PreMatch_Message;
    pm_message.nextthink = 1;
    
    UpdateClientPrematch(self, !cb_prematch);
    UpdateClientMOTD(self);
}

static void SetAllRoles(float pc, float gren, float limit) {
    if (gren == 1)
        Role_None.gren1_limits[pc] = Role_Attack.gren1_limits[pc] =
            Role_Defence.gren1_limits[pc] = limit;
    else
        Role_None.gren2_limits[pc] = Role_Attack.gren2_limits[pc] =
            Role_Defence.gren2_limits[pc] = limit;
}

static float UseMinPing() {
    if (ServerIsOCE())
        return FALSE;

    if (ServerRegion() == kRegionUnknown)
        return FALSE;  // e.g. random server, including LAN
    return TRUE;
}

void ActivateOrgGame() {
    disable_resup_gren = 2;  // No gren2 pickups

    drop_gren1 = 0;  // No grenades in backpacks

    int i;
    for (i = 1; i <= 9; i++) // 3 gren spawn
        SetAllRoles(i, 1, 3);

    SetAllRoles(4, 2, 1);  // 1 mirv for demoman
    SetAllRoles(6, 2, 1);  // 1 mirv for hwguy
    SetAllRoles(9, 2, 1);  // 1 emp for engineer
    SetAllRoles(9, 1, 4);  // 4 gren1 for engineer
    SetAllRoles(3, 1, 4);  // 4 gren1 for soldier

    if (tfx_exp) {
        SetAllRoles(1, 1, 2);  // 2 flash/conc for scout
        SetAllRoles(1, 2, 2);
        cussgrentime = 5;
    }


    PC_PYRO_AIRBLAST_COOLDOWN = 10;
    PC_ENGINEER_GRENADE_TYPE_2_RANGE = 200;

    float use_new_cap = CF_GetSetting("nbcc", "new_balance_conc_cap", "0");

    if (use_new_cap)
        tf_config.new_balance_flags |= NBF_CONC_NEW_CAP;

    if (CF_GetSetting("nbnc", "new_balance_no_cap", "0"))
        tf_config.new_balance_flags |= NBF_NO_CAP;
}

// Pugs and duels.  Called after Pug_Init, which is what sets pugmode.
static void SetupMinPing() {
    if (!(PugGame() || duelmode) || !UseMinPing())
        return;

    min_ping_limit_ms = CF_GetSetting("mplm", "min_ping_limit_ms", "50");

    // Default to 100 for league games when not set
    if (ServerIsLeague()) {
        if (CF_GetSetting("mpm", "min_ping_ms", "-1") == -1)
            localcmd("localinfo mpm 100\n");
    }
}

// Player and spectator slots by mode, 32 in all.  In a pug or a duel whoever is
// not playing spectates (ssqc/spect.qc), and in a race everyone but the racer
// does: half and half.  Everything else keeps the legacy 24 and 8, set here too so a
// server switched over from a pug does not keep 16 spectators and grow past 32
// slots, which the engine sizes as maxclients + maxspectators.
// Called after Pug_Init, which is what sets pugmode.
static void SetupClientSlots() {
    float players = 24, specs = 8;
    if (duelmode) {
        players = 2;
        specs = 16;
    } else if (PugGame() || race_mode) {
        players = 16;
        specs = 16;
    }
    if (cvar("maxclients") != players)
        cvar_set("maxclients", ftos(players));
    if (cvar("maxspectators") != specs)
        cvar_set("maxspectators", ftos(specs));
}

void () DecodeLevelParms = {
    local float fl;
    local string st;
    local entity ent;

    local entity te;

    if (serverflags)
        if (world.model == "maps/start.bsp")
            SetNewParms();

    self.items = parm1;
    self.health = parm2;
    self.armorvalue = parm3;
    self.ammo_shells = parm4;
    self.ammo_nails = parm5;
    self.ammo_rockets = parm6;
    self.ammo_cells = parm7;
    self.armortype = parm9 * 0.01;

    if (!(toggleflags & TFLAG_FIRSTENTRY)) {
        toggleflags = parm10;
        flagem_checked = 0;

        if (coop || !deathmatch)
            toggleflags = toggleflags | TFLAG_CLASS_PERSIST;

        if(nextmap == "") {
            nextmap = strzone(mapname);
        }

        ent = get_tfdet();
        if (ent != world) {

            ParseTFDetect(ent);

            if ((number_of_teams <= 0) || (number_of_teams >= 5))
                number_of_teams = 4;

        } else {

            ent = find(world, classname, "info_player_team1");
            if ((ent != world) || (CTF_Map == 1)) {

                CTF_Map = TRUE;

                ent = spawn();
                ent.nextthink = time + 30;
                ent.think = CTF_FlagCheck;

                number_of_teams = 2;

            } else
                number_of_teams = 4;

            team1lives = -1;
            team2lives = -1;
            team3lives = -1;
            team4lives = -1;

            illegalclasses1 = 0;
            illegalclasses2 = 0;
            illegalclasses3 = 0;
            illegalclasses4 = 0;

            team1maxplayers = 100;
            team2maxplayers = 100;
            team3maxplayers = 100;
            team4maxplayers = 100;
            civilianteams = 0;
        }
        bprint(PRINT_HIGH, "Mapname: ", mapname, "\n");

        SetupTeamEqualiser();

        team1frags = 0;
        team2frags = 0;
        team3frags = 0;
        team4frags = 0;

        team1score = 0;
        team2score = 0;
        team3score = 0;
        team4score = 0;

        autokick_kills = 0;
        autokick_time = 0;

        cease_fire = 0;
        cs_paused = 0;

        toggleflags = toggleflags - (toggleflags & TFLAG_TEAMFRAGS);
        toggleflags = toggleflags - (toggleflags & TFLAG_CHEATCHECK);

        st = infokey(world, "temp1");
        toggleflags = (toggleflags | TFLAG_FIRSTENTRY) | stof(st);

        local float autoteam_time;
        autoteam_time = 30;

        clanbattle = CF_GetSetting("c", "clan", "off");
        quadmode = CF_GetSetting("quadmode", "quadmode", "off");
        duelmode = CF_GetSetting("duelmode", "duelmode", "off");

        disable_voting = (clanbattle || quadmode);
        org_game = (clanbattle || quadmode);

        rounds = CF_GetSetting("rounds","rounds","on");
        if (!rounds)
            rounds = -1;
        else if (rounds > 0)
            rounds = rounds + 1;

        if (clanbattle) {
            InitPrematch();
        } else {
            clanbattle = FALSE;
            localcmd ("serverinfo status Normal\n");
        }
        if (rounds) {
            st = infokey (world, "round_time");
            te = spawn ();
            te.owner = world;
            te.classname = "round";
            te.cnt = stof(st);
        }

        tfl_debug = CF_GetSetting("tfl_debug", "tfl_debug", "off");
        tfl_endpoint = CF_GetSettingRaw("tfl_endpoint", "tfl_endpoint",
                                        "http://logs.qwtf.live");

        // automatically assign team [off]
        fl = CF_GetSetting("a", "autoteam", "off");
        if (fl > 1) {
            toggleflags = toggleflags | TFLAG_AUTOTEAM;
            autoteam_time = fl;
        } else if (fl) {
            toggleflags = toggleflags | TFLAG_AUTOTEAM;
        } else {
            toggleflags = toggleflags - (toggleflags & TFLAG_AUTOTEAM);
        }

        // auto kick team killers [4 tks per 60 seconds]
        autokick_kills = CF_GetSetting("akk", "autokick_kills", "4");
        autokick_time = CF_GetSetting("akt", "autokick_time", "60");

        // show team cap frags for all team members [off]
        if (CF_GetSetting("t", "teamfrags", "off")) {
            toggleflags = toggleflags | TFLAG_TEAMFRAGS;
        } else {
            toggleflags = toggleflags - (toggleflags & TFLAG_TEAMFRAGS);
        }

        // every team member carry the total frags for the team [off]
        if (CF_GetSetting("fts", "fullteamscore", "off")) {
            toggleflags = toggleflags | TFLAG_FULLTEAMSCORE;
        } else {
            toggleflags = toggleflags - (toggleflags & TFLAG_FULLTEAMSCORE);
        }
        
        // climbing spikes
        spurs_scout	= CF_GetSetting("spscout", "spurs_scout"	, "1");		// scouts allowed to spawn spurs
        spurs_spy	= CF_GetSetting("spspy", "spurs_spy"	 	, "1");		// spy allowed to spawn spurs
        spurs_engineer	= CF_GetSetting("speng", "spurs_engineer"	, "1");		// engineer allowed to spawn spurs
        spurs_duration	= CF_GetSetting("spd", 	"spurs_duration"	 	, "2");		// how long until self destroy
        spurs_boost	= CF_GetSetting("spb", "spurs_boost"	 	, "300");	// height gained from touch
        spurs_enabled	= CF_GetSetting("spe", "spurs_enabled"	 	, "0");		// 0 = OFF , 1 = useable by owner , 2 = useable by owners team, 3 = useable by both teams
        spurs_consume	= CF_GetSetting("spc", "spurs_consume" 	 	, "0");		// destroy on touch
        spurs_flag	= CF_GetSetting("spf", "spurs_flag" 		, "0");		// can climb with flag


        // nail gren types 0 = NGR_TYPE_NAIL, 1 = NGR_TYPE_LASER, 2 = NGR_TYPE_BURST
        nailgren_type = CF_GetSetting("ngt", "nailgren_type", ftos(NGR_TYPE_LASER));
        
        // how many rotations the nailgren does [2]
        lasergren_rotationcount = CF_GetSetting("lgrc", "lasergren_rotationcount", ftos(NGR_LASER_DEFAULT_ROTATIONCOUNT));
        
        // time each rotation takes [1]
        lasergren_rotationtime = CF_GetSetting("lgrt", "lasergren_rotationtime", ftos(NGR_LASER_DEFAULT_ROTATIONTIME));
        
        // damage [20]
        lasergren_damage = CF_GetSetting("lgd", "lasergren_damage", ftos(NGR_LASER_DEFAULT_DAMAGE));
        
        // think time for lightning, lower is smoother [0.1]
        lasergren_thinktime = CF_GetSetting("lgtt", "lasergren_thinktime", "0.01"); //ftos cuts off after 1 dec place, using ftos here would result in 0 and crash?
        
        // range of shaft [150]
        lasergren_range = CF_GetSetting("lgr", "lasergren_range", ftos(NGR_LASER_DEFAULT_RANGE));
        
        // how many bursts of nails [2]
        burstgren_count = CF_GetSetting("bgc", "burstgren_count", ftos(NGR_BURST_DEFAULT_COUNT));
        
        // time between each burst [0.7]
        burstgren_interval = CF_GetSetting("bgi", "burstgren_interval", ftos(NGR_BURST_DEFAULT_INTERVAL));
        
        // time before nail projectile destroys itself [0.3]
        burstgren_range = CF_GetSetting("bgr", "burstgren_range", ftos(NGR_BURST_DEFAULT_RANGE));
        // use old concussion, gas and flash grenades [off]
        old_grens = CF_GetSetting("og", "old_grens", "off");

        // use fortress one flash
        fo_flash = CF_GetSetting("ff", "fo_flash", "on");

        // drop primed hand grenades to ground when dying [on]
        drop_grenades = CF_GetSetting("dg", "drop_grenades", "on");

        // drop grenades in backpack upon death [on]
        drop_grenpack = CF_GetSetting("dgp", "drop_grenpack", "on");

        // maximum grenades type 1 to drop in backpack [1]
        drop_gren1 = CF_GetSetting("dg1", "drop_gren1", "1");

        // maximum grenades type 2 to drop in backpack [0]
        drop_gren2 = CF_GetSetting("dg2", "drop_gren2", "0");

        // show sentry gun health + misc extras in id string [on]
        id_extended = CF_GetSetting("ie", "id_extended", "on");

        // remember weapon across deaths [on]
        remember_weapon = CF_GetSetting("rw", "remember_weapon", "on");

        // pick up discardable ammo in discarded backpacks [off]
        discammo_pickup = CF_GetSetting("da", "discammo_pickup", "off");

        // use old tf style dropflag (map decides on/off) [off]
        old_dropflag = CF_GetSetting("odf", "old_dropflag", "off");

        // use old tf sniper range (shorter) [off]
        old_sniperrange = CF_GetSetting("os", "old_sniperrange", "off");

        // maximum amount of pipebombs per demoman [6]
        Role_None.detpipe_limit = CF_GetSetting("dl", "detpipe_limit", "6");

        // maximum amount of pipebombs in game [unlimited]
        detpipe_limit_world = CF_GetSetting("dw", "detpipe_limit_world", "-1");

        // allow medic aura [on]
        medicaura = CF_GetSetting("ma", "medicaura", "on");

        // use old tf style bioweapon (less damage) [off]
        old_biodamage = CF_GetSetting("ob", "old_biodamage", "off");

        // use old tf style spanner (non-automated) [off]
        old_spanner = CF_GetSetting("os", "old_spanner", "off");

        // use old tf style dispenser (non-auto stocking) [off]
        old_dispenser = CF_GetSetting("od", "old_dispenser", "off");

        // enable flamethrower knockback [on]
        flame_knockback = CF_GetSetting("fk", "flame_knockback", "on");

        // allow building in water [on]
        build_water = CF_GetSetting("bw", "build_water", "on");

        // allow assault cannon lock mechanism [on]
        cannon_lock = CF_GetSetting("cl", "cannon_lock", "on");

        // allow assault cannon fire in air [on]
        cannon_air = CF_GetSetting("ca", "cannon_air", "on");

        // allow movement while firing assault cannon [on]
        cannon_move = CF_GetSetting("cm", "cannon_move", "on");

        // make assault cannon spin while moving [off]
        cannon_movespin = CF_GetSetting("cms", "cannon_movespin", "off");
        if (cannon_movespin) {
            cannon_move = TRUE; // required for this to work
        }

        // assault cannon accuracy (0 = cf, 1 = tf 2.8, 2 = tf 2.9) [0]
        cannon_accuracy = CF_GetSetting("cac", "cannon_accuracy", "0");

        // allow feign death in air [on]
        feign_air = CF_GetSetting("fa", "feign_air", "on");

        // drop an empty backpack when feigning death [on]
        feign_pack = CF_GetSetting("fp", "feign_pack", "on");

        // print fake death message when feigning death [on]
        feign_msg = CF_GetSetting("fm", "feign_msg", "on");

        // rate limit on feign
        feign_rate_limit = CF_GetSetting("frl", "feign_rate_limit", "2");

        // turn off spy [off]
        spy_off = CF_GetSetting("spy", "spy", "off");

        // Scout Scanner spike on / off
        scoutscanspike = CF_GetSetting("sss", "scoutscanspike", "on");

        // HwGuy Assault Cannon Range default as 0 to disable, and die time once range hit.
        asscanrange = CF_GetSetting("acr", "asscanrange", "0");
        asscanrangedie = CF_GetSetting("acrd", "asscanrangedie", "0");

        // allow scout dash [on]
        scoutdash = CF_GetSetting("sd", "scoutdash", "on");

        // spawn with full ammo/armor [off]
        spawnfull = CF_GetSetting("sf", "spawnfull", "off");

        // stock full ammo/armor [on]
        stockfull = CF_GetSetting("stf", "stockfull", "on");

        // stock on cap [on]
        stock_on_cap = CF_GetSetting("soc", "stock_on_cap", "on");

        // stock clip to full for reloading guns [on]
        stock_reload = CF_GetSetting("srd", "stock_reload", "on");

        // concussion grenade effect time [19]
        cussgrentime = CF_GetSetting("cgt", "cussgrentime", "10");

        // concussion grenade effect time proportional to distance from explosion
        distance_based_cuss_duration = CF_GetSetting("dbcd", "distance_based_cuss_duration", "off");

        // medic immune to concussion grenade effects [on]
        medicnocuss = CF_GetSetting("mnc", "medicnocuss", "on");

        // aim based concussion grenade effect
        fo_concuss = CF_GetSetting("foc", "fo_concuss", "0");
        if (fo_concuss & FOC_ON_DEF)
            fo_concuss |= foc_defaults;

        // Tie some of these other options together for convenience / other
        if (fo_concuss & FOC_DISTANCE)
            distance_based_cuss_duration = TRUE;
        if (fo_concuss & FOC_AFF_MED)
            medicnocuss = FALSE;

        // use old init/max hp/armor [off]
        old_hp_armor = CF_GetSetting("oh", "old_hp_armor", "off");

        // configure max armor of heavy weapons guy [300]
        max_armor_hwguy = CF_GetSetting("mah", "max_armor_hwguy", ftos(PC_HVYWEAP_MAXARMOR));
        
        // Scout Scanner spike on / off
        scoutscanspike = CF_GetSetting("sss", "scoutscanspike", "on");
        
        // HwGuy Assault Cannon Range default as 0 to disable, and die time once range hit.
        asscanrange = CF_GetSetting("acr", "asscanrange", "0");
        asscanrangedie = CF_GetSetting("acrd", "asscanrangedie", "0");

        // delay respawning by this many seconds [0]
        Role_None.respawn_delay_time = CF_GetSetting("rd", "respawn_delay", "0");
        if (Role_None.respawn_delay_time) {
            toggleflags = toggleflags | TFLAG_RESPAWNDELAY;
        }
        if ((toggleflags & TFLAG_RESPAWNDELAY) && !Role_None.respawn_delay_time) {
            Role_None.respawn_delay_time = RESPAWN_DELAY_TIME;
        }

        if (toggleflags & TFLAG_AUTOTEAM) {
            toggleflags = toggleflags - (toggleflags & TFLAG_AUTOTEAM);
            ent = spawn();
            ent.nextthink = time + autoteam_time;
            ent.think = autoteam_think;
        }

        // fortress one
        ng_damage = CF_GetSetting("ngd", "ng_damage", "9");
        sng_damage = CF_GetSetting("sngd", "sng_damage", "13");

        // allow axe to hit on any frame of animation
        superaxe = CF_GetSetting("ss", "superaxe", "on");

        // allow medikit to hit on any frame of animation
        supermedikit = CF_GetSetting("sm", "supermedikit", "on");

        // allow spanner to hit on any frame of animation
        superspanner = CF_GetSetting("ss", "superspanner", "off");

        // allow knife to hit on any frame of animation
        superknife = CF_GetSetting("sk", "superknife", "on");

        // whitelists detpack impulses on the list of commands that you're allowed to use while reloading [off]
        detpack_when_reloading = CF_GetSetting("detreload", "detpack_while_reloading", "off");

        // ceasefire type - 0: default; 1: pause
        ceasefire_type = CF_GetSetting("ceasefiretype", "cft", "1");

        // enable flag model following the player who has it
        flag_follow = CF_GetSetting("flagfollow", "flag_follow", "on");

        // override map-set class restrictions [off]
        override_mapclasses = CF_GetSetting("omc", "override_mapclasses", "off");

        // Maximum number of primary grenades per class
        /*
        max_gren1_scout = CF_GetSetting("mg1_1", "max_gren1_scout", ftos(PC_SCOUT_GRENADE_MAX_1));
        max_gren1_sniper = CF_GetSetting("mg1_2", "max_gren1_sniper", ftos(PC_SNIPER_GRENADE_MAX_1));
        max_gren1_soldier = CF_GetSetting("mg1_3", "max_gren1_soldier", ftos(PC_SOLDIER_GRENADE_MAX_1));
        max_gren1_demoman = CF_GetSetting("mg1_4", "max_gren1_demoman", ftos(PC_DEMOMAN_GRENADE_MAX_1));
        max_gren1_medic = CF_GetSetting("mg1_5", "max_gren1_medic", ftos(PC_MEDIC_GRENADE_MAX_1));
        max_gren1_hwguy = CF_GetSetting("mg1_6", "max_gren1_hwguy", ftos(PC_HVYWEAP_GRENADE_MAX_1));
        max_gren1_pyro = CF_GetSetting("mg1_7", "max_gren1_pyro", ftos(PC_PYRO_GRENADE_MAX_1));
        max_gren1_spy = CF_GetSetting("mg1_8", "max_gren1_spy", ftos(PC_SPY_GRENADE_MAX_1));
        max_gren1_engineer = CF_GetSetting("mg2_9", "max_gren1_engineer", ftos(PC_ENGINEER_GRENADE_MAX_1));
        */
        Role_None.gren1_limits[0] = 0; 
        Role_None.gren1_limits[1] = CF_GetSetting("mg1_1", "max_gren1_scout", ftos(PC_SCOUT_GRENADE_MAX_1));
        Role_None.gren1_limits[2]  = CF_GetSetting("mg1_2", "max_gren1_sniper", ftos(PC_SNIPER_GRENADE_MAX_1));
        Role_None.gren1_limits[3]  = CF_GetSetting("mg1_3", "max_gren1_soldier", ftos(PC_SOLDIER_GRENADE_MAX_1));
        Role_None.gren1_limits[4]  = CF_GetSetting("mg1_4", "max_gren1_demoman", ftos(PC_DEMOMAN_GRENADE_MAX_1));
        Role_None.gren1_limits[5]  = CF_GetSetting("mg1_5", "max_gren1_medic", ftos(PC_MEDIC_GRENADE_MAX_1));
        Role_None.gren1_limits[6]  = CF_GetSetting("mg1_6", "max_gren1_hwguy", ftos(PC_HVYWEAP_GRENADE_MAX_1));
        Role_None.gren1_limits[7]  = CF_GetSetting("mg1_7", "max_gren1_pyro", ftos(PC_PYRO_GRENADE_MAX_1));
        Role_None.gren1_limits[8]  = CF_GetSetting("mg1_8", "max_gren1_spy", ftos(PC_SPY_GRENADE_MAX_1));
        Role_None.gren1_limits[9]  = CF_GetSetting("mg2_9", "max_gren1_engineer", ftos(PC_ENGINEER_GRENADE_MAX_1));

        // Maximum number of secondary grenades per class
        Role_None.gren2_limits[1] = CF_GetSetting("mg2_1", "max_gren2_scout", ftos(PC_SCOUT_GRENADE_MAX_2));
        Role_None.gren2_limits[2] = CF_GetSetting("mg2_2", "max_gren2_sniper", ftos(PC_SNIPER_GRENADE_MAX_2));
        Role_None.gren2_limits[3] = CF_GetSetting("mg2_3", "max_gren2_soldier", ftos(PC_SOLDIER_GRENADE_MAX_2));
        Role_None.gren2_limits[4] = CF_GetSetting("mg2_4", "max_gren2_demoman", ftos(PC_DEMOMAN_GRENADE_MAX_2));
        Role_None.gren2_limits[5] = CF_GetSetting("mg2_5", "max_gren2_medic", ftos(PC_MEDIC_GRENADE_MAX_2));
        Role_None.gren2_limits[6] = CF_GetSetting("mg2_6", "max_gren2_hwguy", ftos(PC_HVYWEAP_GRENADE_MAX_2));
        Role_None.gren2_limits[7] = CF_GetSetting("mg2_7", "max_gren2_pyro", ftos(PC_PYRO_GRENADE_MAX_2));
        Role_None.gren2_limits[8] = CF_GetSetting("mg2_8", "max_gren2_spy", ftos(PC_SPY_GRENADE_MAX_2));
        Role_None.gren2_limits[9] = CF_GetSetting("mg2_9", "max_gren2_engineer", ftos(PC_ENGINEER_GRENADE_MAX_2));

        // disable resupply giving grenades (1-bit for gren1, 2-bit for gren2)
        disable_resup_gren = CF_GetSetting("drg", "disable_resup_gren", "0");

        // All Walls Block EMP [0]
        walls_block_emp = CF_GetSetting("wbp", "walls_block_emp", "0");

        // new emp range and set damage values (so no dropammo to reduce)
        new_emp = CF_GetSetting("nemp", "new_emp", "1");

        fo_sentry_targeting = CF_GetSetting("fosgt", "fo_sentry_targ", "1");

        // For duelmode, how soon to reset the winning player (allows for double KOs)
        duel_reset_delay = CF_GetSetting("drd", "duel_reset_delay", "3.9");
        // remove packs in duelmode [1]
        duel_no_packs = CF_GetSetting("dnp", "duel_no_packs", "1");
        // spawn with all possible grenades [0]
        duel_all_grens = CF_GetSetting("dag", "duel_all_grens", "0");
        // After a duel round, print the winners' health stats
        round_winner_print_health = CF_GetSetting("dph", "duel_print_health", "0");
        // After respawning in duel mode, nobody shoots until
        // 0 - immediately
        // 1 - all players have moved away from spawn
        duel_spawn_guard = CF_GetSetting("dsg", "duel_spawn_guard", "1");
        // If 0, first to reach fraglimit wins
        // If 1, a double-ko (with delay) will end the match in a draw
        duel_allow_draw = CF_GetSetting("dad", "duel_allow_draw", "1");
        // Sets the number of frags difference required to break a tie after a double-ko upon fraglimit
        duel_tie_break = CF_GetSetting("dtb", "duel_tie_break", "2");
        // If 0, in case of a double-ko, reset immediately
        // If 1, round countdown always happens, even with a double-ko
        duel_draw_countdown = CF_GetSetting("ddc", "duel_draw_countdown", "1");
        // If 1, clients that have 'setinfo dap 1' will prime a gren as soon as they leave spawn
        duel_autoprime = CF_GetSetting("dap", "duel_autoprime", "0");
        
        //Proportion required to trigger a map change
        vote_threshold = CF_GetSetting("vt", "vote_threshold", "0.5");
        if(vote_threshold <= 0 || vote_threshold > 1) {
            dprint("localinfo vote_threshold was outside of valid range, defaulting to 0.5\n");
            vote_threshold = 0.5;
        }
        
        //default round interval between rounds, quad and pug (seconds)
        round_delay_time = CF_GetSetting("round_delay_time", "rdt", "15");

        map_restart_time = CF_GetSetting("map_restart_Time", "mrt", "120");

        // specify discord channel [""]
        discord_channel_id = infokey(world, "discord_channel_id");

        // fortress one flash time in seconds
        fo_flashtime = CF_GetSetting("ff", "fo_flashtime", "2");

        // health repair 
        fo_repair_ratio = CF_GetSetting("forep", "fo_repair_ratio", "2");

        // keep teams on map change [off]
        cb_keepteams = CF_GetSetting("kt", "keep_teams", "0");

        // how a team spawn is chosen: 0 classical, 1 random [random]
        spawn_location = CF_GetSetting("sl", "spawn_location", "1");

        // opens the debug commands to everyone, not just admins [off]
        qwtf_debug = CF_GetSetting("qwtf_debug", "qwtf_debug", "0");

        // use att/def roles in quad mode [off]
        quad_roles = CF_GetSetting("qr", "quad_roles", "0");

        LoadRole(&Role_Attack);
        LoadRole(&Role_Defence);
        InitTeamRoles();


        // whether the nailgren can be jumped off of
        solid_nailgren = CF_GetSetting("sng", "solid_nailgren", "1");

        // never return the goalitems [off]
        noreturn = CF_GetSetting("nr", "noreturn", "0");

        // disable hit sounds [off]
        nohitsounds = CF_GetSetting("nhs", "nohitsounds", "0");

        //test zutmode for testing stuff [off]
        zutmode = CF_GetSetting("zm", "zutmode", "1");

        // disable hit text [off]
        nohittext = CF_GetSetting("nht", "nohittext", "0");

        // disable setinfo keepcells [off]
        nokeepcells = CF_GetSetting("nkc", "nokeepcells", "0");

        // allow clients to place a personal practice spawn [off]
        allowpracspawns = CF_GetSetting("aps", "allowpracspawns", "0");

        // split backpack.mdl into deathbag.mdl and discard.mdl [on] (visual change only)
        splitbackpackmodels = CF_GetSetting("sbm", "splitbackpackmodels", "on");
	
	// standardize contents of backpack dropped on a players death [on]
	standardizedeathammo = CF_GetSetting("sda", "standardizedeathammo", "on");
	
	// if standardizedeathbags set to 1 use these settings instead of players ammo to fill bag on death 
	deathammo_shells = CF_GetSetting("das", "deathammo_shells", "25");
	deathammo_nails = CF_GetSetting("dan", "deathammo_nails", "25");
	deathammo_cells = CF_GetSetting("dac", "deathammo_cells", "50");
	deathammo_rockets = CF_GetSetting("dar", "deathammo_rockets", "10");

        reverse_cap = CF_GetSetting("rcap","reverse_cap", "0");

        if (reverse_cap) 
        {
           InitReverseCap();
        }

        engineer_move = CF_GetSetting("em","engineer_move", "1");

        max_active_gren2_soldier = CF_GetSetting("mg2s","max_active_gren2_soldier", "3");

        st = infokey(world, "default");
        if (st == "on") {
            server_default = TRUE;
            old_grens = FALSE;
            drop_grenades = TRUE;
            drop_grenpack = TRUE;
            drop_gren1 = 1;
            drop_gren2 = 0;
            id_extended = TRUE;
            remember_weapon = TRUE;
            discammo_pickup = FALSE;
            old_dropflag = FALSE;
            scoutdash = TRUE;
            old_sniperrange = FALSE;
            Role_None.detpipe_limit = 6;
            detpipe_limit_world = -1;
            tf_config.pipe_cooldown = 0.5;
            medicaura = TRUE;
            old_biodamage = FALSE;
            cannon_lock = TRUE;
            cannon_air = TRUE;
            cannon_move = TRUE;
            cannon_movespin = FALSE;
            cannon_accuracy = 0;
            flame_knockback = TRUE;
            old_spanner = FALSE;
            old_dispenser = FALSE;
            build_water = TRUE;
            feign_air = TRUE;
            feign_pack = TRUE;
            feign_msg = TRUE;
            spawnfull = TRUE;
            stockfull = TRUE;
            stock_on_cap = TRUE;
            stock_reload = TRUE;
            old_hp_armor = FALSE;
            superaxe = TRUE;
            supermedikit = TRUE;
            superspanner = FALSE;
            superknife = TRUE;
            Role_None.gren1_limits[1] = PC_SCOUT_GRENADE_MAX_1;
            Role_None.gren1_limits[2] = PC_SNIPER_GRENADE_MAX_1;
            Role_None.gren1_limits[3] = PC_SOLDIER_GRENADE_MAX_1;
            Role_None.gren1_limits[4] = PC_DEMOMAN_GRENADE_MAX_1;
            Role_None.gren1_limits[5] = PC_MEDIC_GRENADE_MAX_1;
            Role_None.gren1_limits[6] = PC_HVYWEAP_GRENADE_MAX_1;
            Role_None.gren1_limits[7] = PC_PYRO_GRENADE_MAX_1;
            Role_None.gren1_limits[8] = PC_SPY_GRENADE_MAX_1;
            Role_None.gren1_limits[9] = PC_ENGINEER_GRENADE_MAX_1;
            Role_None.gren2_limits[1] = PC_SCOUT_GRENADE_MAX_2;
            Role_None.gren2_limits[2] = PC_SNIPER_GRENADE_MAX_2;
            Role_None.gren2_limits[3] = PC_SOLDIER_GRENADE_MAX_2;
            Role_None.gren2_limits[4] = PC_DEMOMAN_GRENADE_MAX_2;
            Role_None.gren2_limits[5] = PC_MEDIC_GRENADE_MAX_2;
            Role_None.gren2_limits[6] = PC_HVYWEAP_GRENADE_MAX_2;
            Role_None.gren2_limits[7] = PC_PYRO_GRENADE_MAX_2;
            Role_None.gren2_limits[8] = PC_SPY_GRENADE_MAX_2;
            Role_None.gren2_limits[9] = PC_ENGINEER_GRENADE_MAX_2;
            walls_block_emp = FALSE;
            solid_nailgren = FALSE;
            scoutscanspike = TRUE;
        }

        st = infokey(world, "faithful");
        if (st == "on") {
            server_faithful = TRUE;
            drop_grenades = FALSE;
            drop_grenpack = FALSE;
            drop_gren1 = 0;
            drop_gren2 = 0;
            id_extended = FALSE;
            remember_weapon = FALSE;
            discammo_pickup = TRUE;
            old_dropflag = TRUE;
            scoutdash = FALSE;
            old_sniperrange = TRUE;
            Role_None.detpipe_limit = 7;
            detpipe_limit_world = 7;
            tf_config.pipe_cooldown = 0.8;
            medicaura = FALSE;
            old_biodamage = TRUE;
            cannon_lock = FALSE;
            cannon_air = TRUE;
            cannon_move = TRUE;
            cannon_movespin = TRUE;
            cannon_accuracy = 1;
            flame_knockback = FALSE;
            old_spanner = TRUE;
            old_dispenser = TRUE;
            build_water = FALSE;
            feign_air = FALSE;
            feign_pack = FALSE;
            feign_msg = FALSE;
            spawnfull = FALSE;
            stockfull = FALSE;
            stock_on_cap = FALSE;
            stock_reload = FALSE;
            old_hp_armor = TRUE;
            superaxe = FALSE;
            supermedikit = FALSE;
            superspanner = FALSE;
            superknife = FALSE;
            Role_None.gren1_limits[1] = 4;
            Role_None.gren1_limits[2] = 4;
            Role_None.gren1_limits[3] = 4;
            Role_None.gren1_limits[4] = 4;
            Role_None.gren1_limits[5] = 4;
            Role_None.gren1_limits[6] = 4;
            Role_None.gren1_limits[7] = 4;
            Role_None.gren1_limits[8] = 4;
            Role_None.gren1_limits[9] = 4;
            Role_None.gren2_limits[1] = 3;
            Role_None.gren2_limits[2] = 4;
            Role_None.gren2_limits[3] = 3;
            Role_None.gren2_limits[4] = 4;
            Role_None.gren2_limits[5] = 3;
            Role_None.gren2_limits[6] = 4;
            Role_None.gren2_limits[7] = 4;
            Role_None.gren2_limits[8] = 4;
            Role_None.gren2_limits[9] = 4;
            walls_block_emp = FALSE;
            solid_nailgren = TRUE;
            scoutscanspike = FALSE;
            tf_config.old_ng_rof = TRUE;
        }

        st = infokey(world, "huetf");
        if (st == "on") {
            server_huetf = TRUE;
            flag_follow = FALSE;
            ng_damage = 18;
            sng_damage = 26;
            superaxe = FALSE;
            supermedikit = FALSE;
            superspanner = FALSE;
            superknife = FALSE;
            scoutdash = FALSE;
            fo_flash = FALSE;
            nailgren_type = NGR_TYPE_NAIL;
            Role_None.detpipe_limit = 7;
            detpipe_limit_world = 7;
            medicaura = FALSE;
            medicnocuss = FALSE;
            distance_based_cuss_duration = FALSE;
            drop_grenades = FALSE;
            drop_grenpack = FALSE;
            drop_gren1 = 0;
            drop_gren2 = 0;
            cussgrentime = 19;
            spawnfull = FALSE;
            stockfull = FALSE;
            stock_on_cap = FALSE;
            stock_reload = FALSE;
            nohitsounds = TRUE;
            nohittext = TRUE;	//damned luddites
            zutmode = FALSE;
            detpack_when_reloading = TRUE;
            old_hp_armor = TRUE;
            //server_sbflaginfo = FALSE;
            localcmd("localinfo server_sbflaginfo 0\n");
            walls_block_emp = FALSE;
            Role_None.gren2_limits[1] = 3;
            Role_None.gren2_limits[3] = 2;
            Role_None.gren2_limits[4] = 4;
            Role_None.gren2_limits[5] = 3;
            Role_None.gren2_limits[8] = 3;
            max_active_gren2_soldier = 1;
            round_delay_time = 10;
            tf_config.old_ng_rof = TRUE;
        }

        // Must be after we've set up conditional options (e.g. hwguy reload).
        FO_Weapons_Init();
        InitFppProjectiles();
    }

    if (parm11)
        self.tfstate = parm11;
    if (!self.team_no && cb_keepteams && clanbattle && parm13 && parm13 > 0 && parm13 <= number_of_teams) {
        // 1 = same, 2+ = rotate
        if(cb_keepteams == 1) {
            //self.team_no = parm13;
            TeamFortress_TeamSet(parm13);
        } else {
            //self.team_no = (parm13 % number_of_teams) + 1;
            TeamFortress_TeamSet((parm13 % number_of_teams) + 1);
        }
        self.lives = TeamFortress_TeamGetLives(parm13);
        //Menu_Class(0);
    }
    if (self.playerclass == 0 && self.team_no) {
        TeamFortress_ChangeClass(parm12);
    }
    // Process these options after game modes which might set defaults above
    float pipe_cooldown = CF_GetSetting("pcdt", "pipecooldown_time", "-1");
    if (pipe_cooldown != -1)
        tf_config.pipe_cooldown = pipe_cooldown;

    float old_ngrof = CF_GetSetting("ongrof", "old_ng_rof", "-1");
    if (old_ngrof != -1)
        tf_config.old_ng_rof = old_ngrof;

    tfx_exp = CF_GetSetting("tfx_exp", "tfx_exp", "0");
    if (tfx_exp)
        tf_config.tfx_flags |= TFX_SCOUT_SEE_ENEMIES;

    if (org_game)  // This used to depend on new balance
        ActivateOrgGame();

    // After ActivateOrgGame, not before: pug carries its own balance table and
    // would otherwise be overwritten by it.  org_game is read just above and
    // nowhere else in here, so setting it this late costs nothing.
    // No-op unless localinfo "pug" is set; see ssqc/pug.qc.
    Pug_Init();
    PublishGameMode(FALSE);
    SetupMinPing();
    SetupClientSlots();

    Config_Final();
};

entity() FindIntermission =
{
    local entity spot;
    local float cyc;

    spot = find(world, classname, "info_intermission");
    if (spot)
        return (spot);

    spot = find(world, classname, "info_player_start");
    if (spot)
        return (spot);

    spot = find(world, classname, "info_player_deathmatch");
    if (spot) {
        cyc = random() * 6;
        while (cyc > 1) {
            spot = find(spot, classname, "info_player_deathmatch");
            if (!spot)
                spot = find(spot, classname, "info_player_deathmatch");
            cyc = cyc - 1;
        }
        return (spot);
    }

    objerror("FindIntermission: no spot");
    return (world);
};

entity(entity start_point) FindNextIntermission =
{
    local entity spot;

    if (deathmatch) {

        if ((start_point.classname == "info_intermission") ||
            (start_point == world)) {

            spot = find(start_point, classname, "info_intermission");
            if (spot)
                return (spot);
            else
                start_point = world;
        }
        if ((start_point.classname == "info_player_deathmatch") ||
            (start_point == world)) {

            spot = find(start_point, classname, "info_player_deathmatch");
            if (spot)
                return (spot);
        }
        spot = find(world, classname, "info_intermission");
        if (spot)
            return (spot);

        spot = find(world, classname, "info_player_deathmatch");
        if (spot)
            return (spot);

    } else {
        spot = find(world, classname, "info_player_start");
        if (spot)
            return (spot);
    }
    return (FindIntermission());
};

void () TF_MovePlayer = {
    local entity place;

    place = FindNextIntermission(self.observer_list);
    self.observer_list = place;
    setorigin(self, place.origin + '0 0 1');
    self.angles = place.angles;
    self.fixangle = 1;
};

void () GotoNextMap = {
    if (vote_result != string_null && (nextmap == string_null || nextmap == ""))
        nextmap = strzone(vote_result);

    if (nextmap != mapname || vote_result != string_null) {
        changelevel(nextmap);
        already_chosen_map = time;
    }

    strunzone(nextmap);

    // avoid endless intermission by restarting the current map
    if ((already_chosen_map + 10) < time) {
        changelevel(mapname);
        already_chosen_map = time;
    }

    intermission_running = 0;
};

void () ExitIntermission = {
    dprint("Exiting intermission...\n");
    if (deathmatch) {
        dprint("Exit intermission in deathmatch\n");
        GotoNextMap();
        return;
    }

    intermission_exittime = time + 1;

    dprint("Exit intermission\n");
    GotoNextMap();
};

void () IntermissionThink = {
    if (time < intermission_exittime)
        return;
    if ((!self.button0 && !self.button1) && !self.button2)
        return;
    Log_Close();
    dprint("Intermission think\n");
    GotoNextMap();
};

void () PutClientInIntermission =
{
    local entity pos;

    pos = FindIntermission ();

    if (pos) {
        WriteByte (MSG_ONE, SVC_CDTRACK);
        WriteByte (MSG_ONE, 3);

        WriteByte (MSG_ONE, SVC_INTERMISSION);
        WriteCoord (MSG_ONE, pos.origin_x);
        WriteCoord (MSG_ONE, pos.origin_y);
        WriteCoord (MSG_ONE, pos.origin_z);
        WriteAngle (MSG_ONE, pos.mangle_x);
        WriteAngle (MSG_ONE, pos.mangle_y);
        WriteAngle (MSG_ONE, pos.mangle_z);
    }

    self.takedamage = DAMAGE_NO;
    self.solid = SOLID_NOT;
    self.movetype = MOVETYPE_NONE;
    self.modelindex = 0;
}

float Race_HoldsLevelChange();
void () execute_changelevel = {
    local entity pos;

    if (Race_HoldsLevelChange())
        return;

    PublishGameMode(FALSE);
    intermission_running = 1;
    intermission_exittime = time + 5;

    pos = FindIntermission();

    WriteByte(MSG_ALL, SVC_CDTRACK);
    WriteByte(MSG_ALL, 3);

    WriteByte(MSG_ALL, SVC_INTERMISSION);
    WriteCoord(MSG_ALL, pos.origin_x);
    WriteCoord(MSG_ALL, pos.origin_y);
    WriteCoord(MSG_ALL, pos.origin_z);
    WriteAngle(MSG_ALL, pos.mangle_x);
    WriteAngle(MSG_ALL, pos.mangle_y);
    WriteAngle(MSG_ALL, pos.mangle_z);

    local string nextmapstring = nextmap;
    if((vote_result == string_null || vote_result == "") && (nextmap == string_null || nextmap == "")) {
        local string vm = FO_GetUserSettingString(world, "vote_map", "votemap", "se2");
        vote_style = CF_GetSetting("vs", "vote_style", "2");
        if (vote_style || votemode == 2){
            if(votemode == 1 && vote_result && vote_result != vm) {
                localcmd ("localinfo votemode off\n");
                //changelevel(vote_result);
            } 
            if((vote_style & 1 && (vote_result == vm || vote_result == "")) || votemode == 2) {
                vote_result = vm;
                if(!(vote_style & 4)) {
                     localcmd ("localinfo votemode on\n");
                 }
                //changelevel(FO_GetUserSettingString(world, "vote_map", "votemap", "se2"));
            } 
            if(vote_style & 2 && (vote_result == vm || vote_result == "")) {
                vote_result = mapname;
            }
        }
        //if(!votemode) {
        //    vote_result = FO_GetUserSettingString(world, "vote_map", "votemap", "se2");
        //    nextmapstring = strcat(vote_result, " \b(voting)\b");
        //}
    }
    if(vote_result != string_null && vote_result != "" && vote_result != mapname) {
        nextmapstring = vote_result;
        nextmap = vote_result;
    }


    other = find(world, classname, "player");
    while (other != world) {
        if (nextmapstring != string_null && nextmapstring != "")
            sprint(other, PRINT_HIGH, "Next up: ", nextmapstring, "\n");
        other.takedamage = DAMAGE_NO;
        other.solid = SOLID_NOT;
        other.movetype = MOVETYPE_NONE;
        other.modelindex = 0;
        other = find(other, classname, "player");
    }
    if (!clan_scores_dumped) {
        DumpClanScores();
        MapEndSequence();
        clan_scores_dumped = 1;
    }
};

void () changelevel_touch = {
    if (other.classname != "player")
        return;

    if ((cvar("samelevel") == 2) ||
        ((cvar("samelevel") == 3) && (mapname != "start")))
        return;

    bprint(PRINT_HIGH, other.netname, " exited the level\n");

    nextmap = strzone(self.map);
    SUB_UseTargets();

    if ((self.spawnflags & 1) && (deathmatch == 0)) {
        GotoNextMap();
        return;
    }
    self.touch = SUB_Null;
    self.think = execute_changelevel;
    self.nextthink = time + 0.1;
};

void () trigger_changelevel = {
    if (CheckExistence() == 0) {
        dremove(self);
        return;
    }
    if (!self.map)
        objerror("changelevel trigger doesn't have map");

    InitTrigger();
    self.touch = changelevel_touch;
};

void () set_suicide_frame;

void () respawn = {
    if (self.has_disconnected == 1)
        return;
    if (cease_fire)
        return;
    // A duel round waits on its reset for its dead: ResetPlayers puts
    // everybody back in, and until then nobody respawns.  Held here, before
    // the corpse and the parms, rather than in PutClientInServer, which ran
    // half a spawn -- health, solidity, a model -- before refusing the rest.
    if (no_fire_mode)
        return;
    if (votemode && vote_anarchy_mode) {
        return;
    }

    if (coop) {
        AddToBodyQueue(self);
        setspawnparms(self);
        PutClientInServer();
    } else if (deathmatch) {
        AddToBodyQueue(self);
        SetNewParms();
        PutClientInServer();
    } else
        localcmd("restart\n");
};

float () CloseToSpawnPoint = {
    local entity spot = nil;
    local entity te = nil;
    local float i;
    string searchstr;
    searchstr = "";

    switch (self.team_no)
    {
        case 1:
            searchstr = "ts1";
            break;
        case 2:
            searchstr = "ts2";
            break;
        case 3:
            searchstr = "ts3";
            break;
        case 4:
            searchstr = "ts4";
            break;
        default:
            return 0;
    }

    spot = find(world, team_str_home, searchstr);
    for(i = 1; i < 30; i++) {
        te = findradius(spot.origin, 185);
        while (te != world) {
            if (te == self)
                return 1;
            te = te.chain;
        }
        spot = find(spot, team_str_home, searchstr);
    }

    return 0;
};

void () RemovePlayerOwnedEnts = {
    local entity te;

    te = find(world, classname, "pipebomb");
    while (te) {
        if (te.owner == self) {
            dremove(te);
        }
        te = find(te, classname, "pipebomb");
    }
    TeamFortress_RemoveTimers();
    RemoveGasTimers();
    Engineer_QuietlyRemoveBuildings(self);
    TeamFortress_RemovePracticeSpawn(self);
    te = find(world, classname, "detpack");
    while (te) {
        if (te.owner == self) {
            if (te.is_disarming == 1) {
                TeamFortress_SetSpeed(te.enemy);
                dremove(te.oldenemy);
                dremove(te.observer_list);
            }
            dremove(te);
            te = world;
        }
        te = find(te, classname, "detpack");
    }
    te = find(world, classname, "countdown_timer");
    while (te) {
        if (te.owner == self) {
            if (te.is_disarming == 1) {
                TeamFortress_SetSpeed(te.enemy);
                dremove(te.oldenemy);
                dremove(te.observer_list);
            }
            dremove(te);
            te = world;
        }
        te = find(te, classname, "countdown_timer");
    }
    RemoveGrenades();
    RemoveDeadBody(self);
}

void (string cn) RemoveAllEntsByClassname = {
    local entity te = find(world, classname, cn);
    while (te) {
        dremove(te);
        te = find(te, classname, cn);
    }
}

void () spawn_guard_think = {
    local entity te, oldself;
    local float no_fire = 0;
    te = find(world, classname, "player");
	while (te != world) {
		if(!te.has_disconnected) {
            if(te.duel_guarded != world) {
                if(vlen(te.duel_guarded.origin - te.origin) > 200) {
                    te.duel_guarded = world;
                    te.invincible_finished = 0;
                    te.invincible_time = 0;
                    te.effects = 0;
                    bprint(PRINT_HIGH, te.netname, " \bhas left the spawn!\b\n");
                    FO_Sound(world, CHAN_AUTO, "misc/basekey.wav", 1, ATTN_NONE);
                } else {
                    no_fire++;
                }
            }
        }
		te = find (te, classname, "player");
	}
    self.nextthink = time + 0.1;
	if(!no_fire) {
        no_fire_mode = 0;
        bprint(PRINT_HIGH, "\bFIGHT!\b\n");
        FO_Sound(world, CHAN_AUTO, "fight.wav", 1, ATTN_NONE);
        self.think = SUB_Remove;
        if(duel_autoprime) {
            te = find(world, classname, "player");
            while (te != world) {
                if(!te.has_disconnected && infokey(te, "dap") == "1") {
                    oldself = self;
                    self = te;
                    TeamFortress_PrimeGrenade(1, FALSE);
                    self = oldself;
                }
                te = find (te, classname, "player");
            }
        }
    }
};

void () StartSpawnGuard = {
    no_fire_mode = 1;
    entity reset_timer = spawn();
    reset_timer.classname = "spawn_guard_check";
    reset_timer.think = spawn_guard_think;
    reset_timer.nextthink = time + 0.1;
    bprint(PRINT_HIGH, "\bLeave the spawn to begin!\b\n");
    FO_Sound(world, CHAN_AUTO, "come_get.wav", 1, ATTN_NONE);
};

void () DuelFinish = {
    FO_Sound(world, CHAN_AUTO, "boss1/sight1.wav", 1, ATTN_NONE);
    NextLevel();
    RemovePrimeTimers();
    RemoveGrenades();
};

void (entity winner) DuelWin = {
    bprint(PRINT_HIGH, "\sDuel over!\s ", winner.netname,  " \sis victorious!\s\n");
    DuelFinish();
};


void () ResetPlayers = {
    local entity te, oldself, reset_timer, winner = world;
    local float teamsleft;
    local float maxscore = 0, nextscore = 0;
    no_fire_mode = 0;

    reset_timer = find(world, classname, "duel_reset_timer");
    while (reset_timer != world) {
        oldself = reset_timer;
        reset_timer = find (reset_timer, classname, "duel_reset_timer");
        dremove(oldself);
    }
    if(cb_prematch)
        return;

    TeamFortress_TeamShowScores(2);

    teamsleft = CountRemainingTeams();
    if(teamsleft == 1) {
        if(round_winner) {
            bprint(PRINT_HIGH, round_winner.netname, " of team ", TeamFortress_TeamGetColorString(round_winner.team_no) ,", wins the round!\n");
            if(round_winner_print_health && round_winner.health == round_winner.max_health && round_winner.armorvalue == round_winner.maxarmor ) {
                bprint(PRINT_HIGH, "\t\t\t \sFLAWLESS VICTORY\s \t\t\t\n");
            }
        } else {
            bprint(PRINT_HIGH, TeamFortress_TeamGetColorString(round_winner_team), " team wins the round!\n");
        }
        TeamFortress_TeamIncreaseScore(round_winner_team, 1);
    } else if(teamsleft == 0) {
        bprint(PRINT_HIGH, "Everybody died! It's a draw.\n");
    }
    
    RemoveAllEntsByClassname("proj_bullet");
    RemoveAllEntsByClassname("proj_rocket");
    RemoveAllEntsByClassname("grenade");
    RemoveAllEntsByClassname("pipebomb");
    RemoveAllEntsByClassname("spike");
    RemoveAllEntsByClassname("railslug");
    RemoveAllEntsByClassname("pyro_flame");
    RemoveAllEntsByClassname("fire");
    RemoveAllEntsByClassname("flamerflame");
    RemoveAllEntsByClassname("pyro_rocket");
    RemoveAllEntsByClassname("proj_tranq");
   
    te = find(world, classname, "player");
	while (te != world) {
		if(!te.has_disconnected) {
            if(te.health > 0) {
                if(round_winner_print_health) {
                    bprint(PRINT_HIGH, te.netname, ": \sHealth:\s ", ftos(te.health), " \sArmour:\s " , ftos(te.armorvalue), "\n");
                }
            }
            oldself = self;
            self = te;
            if(duelmode && duel_allow_draw && fraglimit) {
                //if(duel_tie_break > 0) {
                    if(maxscore <= te.frags) {
                        nextscore = maxscore;
                        maxscore = te.frags;
                        winner = te;
                    }
                //} else if (te.frags >= fraglimit) {
                //    DuelWin(te);
                //    return;
                //}
            }            
            RemovePlayerOwnedEnts();
            setspawnparms(self);
            PutClientInServer();
            self.respawn_time = 0;
            self = oldself;
        }
		te = find (te, classname, "player");
	}
    if(duelmode && duel_allow_draw) {
        if(fraglimit) {
            if(duel_tie_break > 0) {
                if(maxscore == fraglimit && maxscore == nextscore) {
                    bprint(PRINT_HIGH, "\sFraglimit reached, but the fight's not over!\s\n\sYou must reach\s ", ftos(duel_tie_break), " \sfrag difference to win!\s\n");
                    FO_Sound(world, CHAN_AUTO, "items/suit.wav", 1, ATTN_NONE);
                }
                if((maxscore >= fraglimit && nextscore < fraglimit) || (maxscore > fraglimit && maxscore >= (nextscore + duel_tie_break) )) {
                    DuelWin(winner);
                    return;
                }
            } else {
                if(maxscore >= fraglimit) {
                    if(maxscore == nextscore) {
                        bprint(PRINT_HIGH, "\sDuel over! It is a\s DRAW\s!\s\n");
                        DuelFinish();
                    } else {
                        DuelWin(winner);
                    }
                    return;
                }
            }
        }
    }
    
    if(duelmode && duel_spawn_guard) {
        StartSpawnGuard();
    }

}

float () CountRemainingTeams = {
    local float teamsleft, teamflags, playersleft;
    local entity te, lastplayer;

    lastplayer = world;
    teamflags = 0;
    playersleft = 0;

    te = find(world, classname, "player");
    while (te != world) {
        if(!te.has_disconnected && te.health > 0) {
            teamflags = teamflags | pow(2, te.team_no);
            lastplayer = te;
            playersleft++;
        }
        te = find (te, classname, "player");
    }
    teamsleft = 0;
    if(teamflags & 2) {
        teamsleft++;
    }
    if(teamflags & 4) {
        teamsleft++;
    }
    if(teamflags & 8) {
        teamsleft++;
    }
    if(teamflags & 16) {
        teamsleft++;
    }
    round_winner_team = 0;
    round_winner = world;
    if(teamsleft == 1) {
        if(playersleft == 1) {
            //bprint(PRINT_HIGH, lastplayer.netname, " of team ", TeamFortress_TeamGetColorString(lastplayer.team_no) ,", wins the round!\n");
            round_winner = lastplayer;
            round_winner_team = lastplayer.team_no;
        } else {
            //bprint(PRINT_HIGH, TeamFortress_TeamGetColorString(lastplayer.team_no), " team wins the round!\n");
            round_winner_team = lastplayer.team_no;
        }
    //} else if(teamsleft == 0) {
        //bprint(PRINT_HIGH, "Everybody died! It's a draw.\n");
    }
    return teamsleft;
}

void () ClientKill = {
    local entity te;
    local float timeleft;

    if (self.has_disconnected == 1)
        return;
    if (self.deadflag)
        return;
    if (Pug_Frozen())
        return;
    if(!votemode) {
        if (self.playerclass == PC_UNDEFINED)
            return;

        if (self.suicide_time > time && self.clientkillforce == 0) {
            timeleft = self.suicide_time - time;
            sprint(self, PRINT_HIGH, "You have to wait ", ftos(ceil(timeleft)), " more seconds to suicide\n");
            return;
        }
    }

    Sniper_ZoomReset(self);

    set_suicide_frame();
    self.modelindex = modelindex_player;

    self.tfstate |= TFSTATE_NO_WEAPON;
    self.view_ofs = '0 0 -8';
    self.movetype = MOVETYPE_NONE;
    TeamFortress_RemoveTimers();

    // players can't suicide again for 10 seconds
    // Race mode puts a racer who suicides back at the start at once (ssqc/race.qc).
    if (race_mode)
        self.race_suicide = TRUE;
    if(!allowpracspawns && !race_mode)
    	self.suicide_time = time + 5 + random() * 5;
    else
    	self.suicide_time = time;

    if (self.clientkillfree == 1 && !self.has_throwngren && (self.has_changedteam || self.has_changedclass)) {
        TeamFortress_SetupRespawn(FALSE);
    } else {
        bprint(PRINT_MEDIUM, self.netname, " suicides\n");

        // If infected, give the medic a frag
        if (self.tfstate & TFSTATE_INFECTED) {
            te = find(world, classname, "timer");
            while (te) {
                if ((te.owner == self) && (te.think == BioInfection_Decay)) {
                    logfrag(te, self);
                    TF_AddFrags(te.enemy, 1);
                }
                te = find(te, classname, "timer");
            }
        } else
            logfrag(self, self);

        TF_AddFrags(self, -1);
        TeamFortress_SetupRespawn(TRUE);
        self.th_die();
    }

    self.clientkillforce = 0;
    self.clientkillfree = 0;
    self.health = -1;
    self.deadflag = DEAD_RESPAWNABLE;
    self.tfstate = self.tfstate | TFSTATE_RESPAWN_READY;
    self.takedamage = 0;
    if(duelmode && !cb_prematch) {
        if(CountRemainingTeams() < 2) {
            ResetPlayersWithCountdown();
        }
    }
    if(votemode && vote_anarchy_mode) {
        CheckVoting();
    }
};


float (vector orig) CheckSpawnPoint =
{
    local entity at_spot;

    at_spot = findradius(orig, 60);
    while (at_spot != world) {
        if ((at_spot.classname == "player") && (at_spot.deadflag == 0)) {
            if (at_spot.team_no == self.team_no)
                return 0;
            else
                return 1;
        }
        at_spot = at_spot.chain;
    }

    return 1;
};

float CP_SpawnUsable(entity spot);

// A spot the map has switched on: its goal criteria, and the control point
// it may depend on.
static float TeamSpawnOn(entity spot) {
    return Activated(spot, self) && CP_SpawnUsable(spot);
}

// Spawn keys as the map sets them, indexed by team - 1.
static const string kTeamSpawnKey[4] = {"ts1", "ts2", "ts3", "ts4"};

// Classical: a per-team cursor walked forward through the map's spawn order
// until it found a free one, giving up after 30 tries and taking whatever it
// had landed on.  Predictable, and it clumps when several players die
// together, but it is what every previous release did.
entity lastspawn_team[4];

static entity FindTeamSpawnClassic(float team_num, string key) {
    entity spot = lastspawn_team[team_num - 1];
    float attempts = 0;

    while (1) {
        attempts++;

        spot = find(spot, team_str_home, key);
        if (spot == world)
            spot = find(world, team_str_home, key);
        if (spot == world)
            return world;

        float ok = CheckSpawnPoint(spot.origin);
        if (!TeamSpawnOn(spot))
            ok = 0;

        if (ok || attempts >= 30) {
            lastspawn_team[team_num - 1] = spot;
            return spot;
        }
    }
}

// Random: pick evenly among the spots that are actually usable.
//
// Two passes instead of building a shortlist: fteqcc arrays are fixed size and
// a map can carry more spawns than any sensible bound.
static entity FindTeamSpawnRandom(float team_num, string key) {
    int count, i;
    entity* spots = find_list(team_str_home, key, EV_STRING, count);
    if (!count)
        return world;

    float usable = 0;
    for (i = 0; i < count; i++)
        if (TeamSpawnOn(spots[i]) && CheckSpawnPoint(spots[i].origin))
            usable++;

    if (usable) {
        float pick = floor(random() * usable);
        for (i = 0; i < count; i++) {
            if (!TeamSpawnOn(spots[i]) || !CheckSpawnPoint(spots[i].origin))
                continue;
            if (pick <= 0)
                return spots[i];
            pick--;
        }
    }

    // Every spot is occupied.  The old code gave up after 30 tries and
    // returned whatever it had landed on, so a crowded spawn still spawns you
    // -- prefer one the map has activated, else anything.
    for (i = 0; i < count; i++)
        if (TeamSpawnOn(spots[i]))
            return spots[i];

    return spots[floor(random() * count)];
}

// "cmd spawn_debug": send every spawn point so CSQC can draw them.  A test aid
// for the spawn_location work -- which spots are candidates, and how far, is
// otherwise guesswork.
//
// More than the cap and only the nearest are sent, so what you get is always
// the set you would care about first.
const float kSpawnDebugMax = 32;

void SpawnDebug_Send(entity pl) {
    int count, i, j;
    entity* spots = find_list(classname, "info_player_teamspawn",
                              EV_STRING, count);

    float n = min(count, kSpawnDebugMax);

    msg_entity = pl;
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_SPAWN_DEBUG);
    WriteByte(MSG_MULTICAST, n);

    // Selection sort, emitting as it goes: n is at most 32 and a map's spawn
    // count is small, so this is cheaper than building and sorting a list --
    // and fteqcc has no array big enough to hold an arbitrary map's worth.
    // Ties break on index so a repeated distance cannot be picked twice.
    float last_d = -1, last_i = -1;

    for (j = 0; j < n; j++) {
        float best = -1, best_d = 0;

        for (i = 0; i < count; i++) {
            float d = vlen(spots[i].origin - pl.origin);

            if (d < last_d || (d == last_d && i <= last_i))
                continue;
            if (best < 0 || d < best_d) {
                best = i;
                best_d = d;
            }
        }

        if (best < 0)
            break;

        WriteCoord(MSG_MULTICAST, spots[best].origin_x);
        WriteCoord(MSG_MULTICAST, spots[best].origin_y);
        WriteCoord(MSG_MULTICAST, spots[best].origin_z);
        WriteByte(MSG_MULTICAST, spots[best].team_no);

        last_d = best_d;
        last_i = best;
    }

    multicast('0 0 0', MULTICAST_ONE_R);
}

entity(float team_num) FindTeamSpawnPoint =
{
    if (team_num < 1 || team_num > 4)
        return world;

    string key = kTeamSpawnKey[team_num - 1];

    if (spawn_location == 1)
        return FindTeamSpawnRandom(team_num, key);

    return FindTeamSpawnClassic(team_num, key);
};

void (entity e) ValidateUser = {
};

entity () SelectSpawnPoint = {
    if (allowpracspawns && self != world)
    {
        local entity spot2;
        spot2 = TeamFortress_GetPracticeSpawn(self);

        if(spot2 != world)
            return spot2;
    }
    
    local entity spot;
    local float attempts;

    if (self.spawn_at_last_spawn_spot == 1) {
        self.spawn_at_last_spawn_spot = 0;
        return(self.last_spawn_spot);
    }

    if (self.team_no != 0) {
        spot = FindTeamSpawnPoint(self.team_no);
        if (spot != world) {
            self.last_spawn_spot = spot;
            return (spot);
        }
    }
    if (coop) {
        lastspawn = find(lastspawn, classname, "info_player_coop");
        if (lastspawn == world) {
            lastspawn = find(world, classname, "info_player_coop");
        }
        if (lastspawn != world) {
            self.last_spawn_spot = lastspawn;
            return (lastspawn);
        }
    } else {
        if (deathmatch) {
            spot = find(lastspawn, classname, "info_player_deathmatch");
            if (spot == world) {
                spot = find(world, classname, "info_player_deathmatch");
            }
            attempts = 0;
            while ((spot != world) && (attempts < 100)) {
                attempts = attempts + 1;
                if (CheckSpawnPoint(spot.origin) || (attempts >= 10)) {
                    lastspawn = spot;
                    self.last_spawn_spot = spot;
                    return (spot);
                }
                spot = find(spot, classname, "info_player_deathmatch");
                if (spot == world) {
                    spot =
                        find(world, classname, "info_player_deathmatch");
                }
            }
        }
    }
    if (serverflags) {
        spot = find(world, classname, "info_player_start2");
        if (spot) {
            self.last_spawn_spot = spot;
            return (spot);
        }
    }
    spot = find(world, classname, "info_player_start");
    if (!spot) {
        spot = find(world, classname, "info_player_teamspawn");
    }

    if (!spot) {
        error("PutClientInServer: no info_player_start on level\n");
    }
    self.last_spawn_spot = spot;
    return (spot);
};

void () PlayerDie;
void () TeamFortress_SetHealth;
void () TeamFortress_SetEquipment;
void () TeamFortress_StartTimers;
void () player_touch;


void (entity p) SetVoteParams = {
    if (!(toggleflags & TFLAG_FIRSTENTRY)) {
        toggleflags = parm10;
        toggleflags = (toggleflags | TFLAG_FIRSTENTRY);

        //Proportion required to trigger a map change
        vote_threshold = CF_GetSetting("vt", "vote_threshold", "0.5");
        if(vote_threshold <= 0 || vote_threshold > 1) {
            dprint("localinfo vote_threshold was outside of valid range, defaulting to 0.5\n");
            vote_threshold = 0.5;
        }
    }

    sprint(p, PRINT_HIGH, "Voting time! Use \bcmd listmaps\b to see available maps\n");
    sprint(p, PRINT_HIGH, "Use \bcmd votemap <mapname>\b to state your preference\n");
    sprint(p, PRINT_HIGH, "Use \bcmd showvotes\b to see the current voting status\n");
    p.items = 0;
    p.health = 100;
    p.armorvalue = 0;
    p.ammo_shells = 0;
    p.ammo_nails = 0;
    p.ammo_rockets = 0;
    p.ammo_cells = 0;
    p.armortype = 0;
    // why?
    p.team_no = 0;
    p.playerclass = 0;
    p.flags |= FL_ONGROUND;
    p.skin = rint(random() * 9); //self.playerclass;
    stuffcmd(p, strcat("color ", ftos(rint(random() * 12)), " ", ftos(rint(random() * 12)), "\n"));

    p.takedamage = DAMAGE_AIM; //DAMAGE_YES;
    p.attack_finished = time + 0.3;
    p.th_pain = player_pain;
    p.th_die = PlayerDie;
    p.height = 0;
    Sniper_ZoomReset(p);

    p.deadflag = 0;
    p.pausetime = 0;

    TeamFortress_StartTimers();

    local entity spot = SelectSpawnPoint();

    p.observer_list = spot;
    p.origin = spot.origin + '0 0 1';
    p.angles = spot.angles;
    p.fixangle = 1;
    
    FO_SetModel(p, "progs/player.mdl");
    p.modelindex = modelindex_player;
    setsize(p, VEC_HULL_MIN, VEC_HULL_MAX);
    
    p.view_ofs = '0 0 22';
    p.velocity = '0 0 0';
    player_stand1();

    makevectors(p.angles);
    spawn_tfog(p.origin + v_forward * 20);
}

void (entity player, string field, float fieldval) CheckSetInfoKey =
{
    // Whole numbers.  Every one of these is drawn as an integer, and damage
    // after armour is not: ftos gives nine significant digits, so "sdg" was
    // carrying "987.600037" rather than "988" -- eleven bytes instead of four,
    // on the key that changes most often in a fight.
    fieldval = rint(fieldval);

    // TODO - this isn't needed on later versions of fte, we can spam set the value
    if (infokeyf(player, field) != fieldval)
        forceinfokey(player, field, ftos(fieldval));
};

void (entity player) UpdateScoreboardInfo = {
    if (time < player.next_scoreboard_update)
        return;
    player.next_scoreboard_update = time + 1;

    // Counters are published relative to the round baseline so the in-game
    // scoreboard resets each round.  base_* is rebased by
    // Stats_CaptureRoundBase() at each round edge and is zero during round one,
    // so these are whole-game figures until the first edge.  The HTTP
    // scoreboard reports each round separately and is unaffected by this.
    // The team as other clients should see it, forced rather than inferred.
    //
    // CSQC used to derive this from the player's bottomcolor, which drifts:
    // players re-set their own colour from configs and binds, and the resync
    // in TeamFortress_TeamSet only catches it a cycle later -- meanwhile they
    // read as the wrong team, wrong outline colour and enemy grenade timers.
    //
    // Deliberately the *apparent* team, so a disguised spy still publishes the
    // team they are pretending to be.  Same expression as combat.qc:195.
    // Publishing the real one would defeat the disguise, which is what the
    // colour-derived version got right by accident.
    float apparent = player.undercover_team;
    if (apparent == 0)
        apparent = player.team_no;

    CheckSetInfoKey(player, SBK_TEAM_APPARENT, apparent);

    CheckSetInfoKey(player, SBK_AFFLICTED, player.afflicted - player.base_afflicted);
    CheckSetInfoKey(player, SBK_TEAMAFFLICTED, player.teamafflicted - player.base_teamafflicted);
    CheckSetInfoKey(player, SBK_DAMAGEGIVEN, player.damagegiven - player.base_damagegiven);
    CheckSetInfoKey(player, SBK_DAMAGETAKEN, player.damagetaken - player.base_damagetaken);
    CheckSetInfoKey(player, SBK_KILLS, player.kills - player.base_kills);
    CheckSetInfoKey(player, SBK_TEAMKILLS, player.sbteamkills - player.base_sbteamkills);
    CheckSetInfoKey(player, SBK_DEATHS, player.deaths - player.base_deaths);
    CheckSetInfoKey(player, SBK_CAPS, player.caps - player.base_caps);
    CheckSetInfoKey(player, SBK_TOUCHES, player.touches - player.base_touches);
    CheckSetInfoKey(player, SBK_TEAM, player.team_no);
    CheckSetInfoKey(player, SBK_CLASS, player.playerclass);
    CheckSetInfoKey(player, SBK_READY, player.stat_flags & PLAYER_READY);
};

void (float all_dimensions) SetDimensions = {
    if (all_dimensions)
    {
        self.dimension_seen = DMN_NOFLASH;
        self.tfstate &= ~TFSTATE_FLASHED;

        switch (self.team_no)
        {
            case TEAM_BLUE:
                self.dimension_see = DMN_NOFLASH | DMN_TEAMBLUE;
                break;
            case TEAM_RED:
                self.dimension_see = DMN_NOFLASH | DMN_TEAMRED;
                break;
            case TEAM_YELL:
                self.dimension_see = DMN_NOFLASH | DMN_TEAMYELL;
                break;
            case TEAM_GREN:
                self.dimension_see = DMN_NOFLASH | DMN_TEAMGREN;
                break;
            default:
                self.dimension_see = DMN_NOFLASH;
                break;
        }
    }
};

void () PutClientInServer = {
    local float oldclass;
    local entity spot;
    local entity te;

    self.spawn_gen += 1;

    self.touch = player_touch;
    self.classname = "player";
    // What a player is, set first.  A client that joined during a duel spawn
    // guard once left here without them, was made damageable by the class
    // pick's own spawn, and its first death called a null th_die.
    self.th_pain = player_pain;
    self.th_die = PlayerDie;
    self.health = 100;
    self.solid = SOLID_SLIDEBOX;
    self.movetype = MOVETYPE_WALK;

    // Fresh spawns are phased for a while, so a spawn wave does not jam itself
    // in its own doorway: everyone's movement passes through them and theirs
    // through everyone, while every trace still hits them.  Dimension masks
    // carry it; the fork reports an entity non-solid to a viewer whose
    // movement passes through it, so prediction agrees on both sides.  Not
    // per-team: enemies pass through too.  For the window, damage between
    // them and their own team is dropped (SpawnProtectedFrom); enemies are
    // unaffected in both directions.
    self.spawn_protect_until = 0;
    self.spawn_passthrough = FALSE;
    self.dimension_solid = DIM_PLAYER;
    self.dimension_hit = DIM_ALL;
    self.dimension_move = DIM_ALL & ~DIM_PHASED;
    self.alpha = 0;   // 0 is remapped to opaque
    float spawn_prot = CF_GetSetting("spd", "spawn_protect_dur", "5");
    // All-time attackers always get it: they are offense every round by
    // definition, so gating them on which team currently attacks would leave
    // them without it for half the game.
    if (spawn_prot > 0 && (cb_prematch ||
                           self.all_time == ALL_TIME_ATTACK ||
                           self.team_no == team_no_attack)) {
        self.spawn_passthrough = TRUE;
        self.dimension_solid = DIM_PHASED;
        self.dimension_move = DIM_ALL & ~(DIM_PHASED | DIM_PLAYER);
        self.alpha = kSpawnProtectAlpha;
        self.spawn_protect_until = time + spawn_prot;
        self.spawn_protect_start = time;
        self.spawn_pulse_phase = 0;
        self.spawn_pulse_next = 0;
    }

    self.show_hostile = 0;
    self.FlashTime = 0;
    self.max_health = 100;
    self.flags = FL_CLIENT;

    self.air_finished = time + 12;
    self.dmg = 2;
    self.super_damage_finished = 0;
    self.radsuit_finished = 0;
    self.invisible_finished = 0;
    self.invincible_finished = 0;
    self.effects = 0;
    self.invincible_time = 0;
    self.spawn_time = time;
    self.vote_close = 0;
    self.has_throwngren = FALSE;
    self.saveme_time = 0;
    self.conc_state.mag = 0;
    self.detpipe_queued = 0;

    FO_InstantReloadAllWeapons(self);

    // Only need initial init here.
    // For hwguy we rotate the seed value, each seed generates many random nums.
    for (int i = 0; i < PRNG_NUM_STATES; i++)
        self.prng_base[i] = 65535 * random();
    self.primed_gren_exp = 0;

    self.immune_to_check = time + 10;
    SetDimensions(TRUE);
    self.special_next = 0;

    setmodel(self, string_null);
    modelindex_null = self.modelindex;

    setmodel(self, "progs/eyes.mdl");
    modelindex_eyes = self.modelindex;

    setmodel(self, "progs/player.mdl");
    modelindex_player = self.modelindex;

    // TODO: There's a bug here where self.team_no is set to 0 immediately after joining team
    /* if(votemode) { */
    /*     SetVoteParams(self); */
    /* } */

    // remove prime timers to avoid getting an old grenade in your face
    float had_primetimer = FALSE;
    te = find(world, classname, "primetimer");
    while (te != world) {
        if (te.owner == self) {
            // Not a bare removal: this left grenade_timer pointing at the
            // removed timer, and last_prime set, for the new life to find.
            FO_RetireGrenTimer(te);
            had_primetimer = TRUE;
        }
        te = find(te, classname, "primetimer");
    }

    // Removed without exploding, so retire the overhead timer teammates are
    // showing; otherwise it counts down over the respawned player until the
    // original fuse would have run out.
    if (had_primetimer)
        UpdateClientGrenadeThrown(self);

    DecodeLevelParms();

    if (self.playerclass != PC_CIVILIAN && TeamFortress_TeamIsCivilian(self.team_no)) {
        TeamFortress_ChangeClass(11);
    }

    int prev_playerclass = self.playerclass;

    if (deathmatch == 3) {
        LogEventPlayerStart(self);
        if(self.nextpc != self.playerclass) {
            if (self.playerclass != 0) {
                local float timeplayed = gametime - self.classtime;
                LogEventChangeClass(self, self.playerclass, self.nextpc, timeplayed, CC_CHANGE);
                self.classtime = gametime;
            }
            self.playerclass = self.nextpc;
        }
        if (self.playerclass == PC_RANDOM)
            self.tfstate = self.tfstate | TFSTATE_RANDOMPC;
        else {
            self.tfstate =
                self.tfstate - (self.tfstate & TFSTATE_RANDOMPC);
        }
    }

    /*
        if ((!IsLegalClass(self.playerclass) && !override_mapclasses) || CF_ClassIsRestricted(self.team_no, self.playerclass)) {
            TeamFortress_ChangeClass(0);
            Menu_Class(0);
        }
    */

    if (self.tfstate & TFSTATE_RANDOMPC) {
        oldclass = self.playerclass;
        self.playerclass = 1 + floor(random() * (10 - 1));
        while ((!IsLegalClass(self.playerclass) && !override_mapclasses) ||
               (self.playerclass == oldclass)
               || CF_ClassIsRestricted(self.team_no, self.playerclass)) {
            self.playerclass = 1 + floor(random() * (10 - 1));
        }
        self.tfstate = TFSTATE_RANDOMPC;
    } else
        self.tfstate = 0;

    if (self.playerclass != PC_ENGINEER)
        Engineer_RemoveBuildings(self);

    self.skin = self.playerclass;

    self.takedamage = 2;

    TeamFortress_PrintClassName(self, self.playerclass,
                                self.tfstate & TFSTATE_RANDOMPC);

    self.attack_finished = 0;  // Allow below to change weapon freely.
    TeamFortress_SetEquipment();
    TeamFortress_SetHealth();
    TeamFortress_SetSpeed(self);
    TeamFortress_SetSkin(self);
    TeamFortress_StartTimers();

    if(quadmode && quad_roles) {
        sprint(self, PRINT_HIGH, "\sRole:\s ", GetTeamRole(self.team_no).name, "\n");
    }

    stuffcmd(self, "v_idlescale 0\n");
    stuffcmd(self, "v_cshift; wait; bf\n");
    SetTeamName(self);

    self.attack_finished = time + 0.3;
    self.height = 0;
    Sniper_ZoomReset(self);

    self.deadflag = 0;
    self.pausetime = 0;

    spot = SelectSpawnPoint();

    self.observer_list = spot;
    self.origin = spot.origin + '0 0 1';
    self.angles = spot.angles;
    self.fixangle = 1;

    if (self.playerclass != 0)
        spawn_tdeath(self.origin, self);

    if ((spot.classname == "info_player_teamspawn") &&
        (!cb_prematch)) {

        if (spot.items != 0) {
            te = Finditem(spot.items);
            if (te)
                tfgoalitem_GiveToPlayer(te, self, self);
            if (!(spot.goal_activation & TFGA_TOUCH))
                spot.items = 0;
        }
        if (spot.message) {
            CenterPrint(self, spot.message);
            if (!(spot.goal_activation & 2))
                spot.message = string_null;
        }
        if (spot.activate_goal_no != 0) {
            te = Findgoal(spot.activate_goal_no);
            if (te)
                AttemptToActivate(te, self, spot);
        }
        if (spot.goal_effects == 1) {
            spot.classname = "deadpoint";
            spot.team_str_home = string_null;
            spot.nextthink = time + 1;
            spot.think = SUB_Remove;
        }
    }

    setmodel(self, string_null);
    modelindex_null = self.modelindex;

    setmodel(self, "progs/eyes.mdl");
    modelindex_eyes = self.modelindex;

    setmodel(self, "progs/player.mdl");
    modelindex_player = self.modelindex;

    if (self.playerclass == 0) {
        self.modelindex = modelindex_null;
        self.menu_input = nil;
    }

    setsize(self, VEC_HULL_MIN, VEC_HULL_MAX);
    self.view_ofs = '0 0 22';
    self.velocity = '0 0 0';
    player_stand1();

    if (deathmatch || coop) {
        makevectors(self.angles);
        if (self.playerclass != 0)
            spawn_tfog(self.origin + v_forward * 20);
    }

    if (stof(infokey(world, "rj")) != 0)
        rj = stof(infokey(world, "rj"));
    else
        rj = 1;

    if (cease_fire) {
        sprint(self, PRINT_HIGH, "\n\nCease fire mode\n");
        self.immune_to_check = time + 10;
        self.tfstate |= TFSTATE_CANT_MOVE;
    }

    if (self.playerclass == 0 && self.team_no > 0) {
        Menu_Class(0);
    }

    if(duelmode && duel_spawn_guard && self.team_no && self.playerclass) {
        self.duel_guarded = spot;
        self.invincible_finished = time + 666;
    }

    local float autodisguise = FO_GetUserSetting(self, "autodisguise", "ad", "off");
    if (self.playerclass == PC_SPY) {
        switch(autodisguise) {
            case 1:
                FO_Spy_DisguiseLastSpawned(self, FALSE);
                break;
            case 2:
                FO_Spy_DisguiseLast(self, FALSE);
                break;
        }
    }

    if(self.playerclass == PC_SCOUT && self.ScannerOn == 1) {
        te = spawn();
        te.nextthink = time + 2;
        te.think = TeamFortress_Scan;
        te.owner = self;
        te.classname = "timer";
        te.netname = "scanner";
        sprint(self, PRINT_HIGH, "Scanner on\n");
        self.ScannerOn = 1;

        if (!(self.tf_items_flags & NIT_SCANNER_ENEMY))
            self.tf_items_flags = self.tf_items_flags | NIT_SCANNER_ENEMY;
    }

    // Activate medic aura by default when changing to class and off
    if (self.playerclass == PC_MEDIC && prev_playerclass != PC_MEDIC &&
        !self.aura_active)
        CF_Medic_AuraToggle();

    UpdateReadyStatus();
    Spec_AfterSpawn();
};

//void () info_player_start = {
//    if (CheckExistence() == FALSE) {
//        dremove(self);
//        return;
//    }
//};

void () info_player_start2 = {
    if (CheckExistence() == FALSE) {
        dremove(self);
        return;
    }
};

void () testplayerstart = {
    if (CheckExistence() == FALSE) {
        dremove(self);
        return;
    }
};

void () info_player_deathmatch = {
    if (CheckExistence() == FALSE) {
        dremove(self);
        return;
    }
};

void () info_player_coop = {
    if (CheckExistence() == FALSE) {
        dremove(self);
        return;
    }
};

void (entity c) PrintClientScore = {
    if ((c.frags > -10) && (c.frags < 0))
        bprint(PRINT_MEDIUM, " ");
    else if (c.frags >= 0) {
        if (c.frags < 100)
            bprint(PRINT_MEDIUM, " ");
        if (c.frags < 10)
            bprint(PRINT_MEDIUM, " ");
    }
    bprint(PRINT_MEDIUM, ftos(c.frags), " ", c.netname, "\n");
};

void () DumpScore = {
    local entity e;
    local entity sort;
    local entity walk;

    if (world.chain) {
        error("DumpScore: world.chain is set");
    }
    e = find(world, classname, "player");
    sort = world;
    while (e) {
        if (!sort) {
            sort = e;
            e.chain = world;
        } else if (e.frags > sort.frags) {
            e.chain = sort;
            sort = e;
        } else {
            walk = sort;
            do {
                if (!walk.chain) {
                    e.chain = world;
                    walk.chain = e;
                } else if (walk.chain.frags < e.frags) {
                    e.chain = walk.chain;
                    walk.chain = e;
                } else
                    walk = walk.chain;
            } while (walk.chain != e);
        }
        e = find(e, classname, "player");
    }
    bprint(PRINT_MEDIUM, "\n");
    while (sort) {
        PrintClientScore(sort);
        sort = sort.chain;
    }
    bprint(PRINT_MEDIUM, "\n");
};

float already_cycled;

void () NextLevel = {
    local entity o;

    if (already_cycled)
        return;
    
    already_cycled = 1;
    vote_style = CF_GetSetting("vs", "vote_style", "1");
    local string vm = FO_GetUserSettingString(world, "vote_map", "votemap", "se2");
    if (vote_style || votemode == 2){
        if(votemode == 1 && nextmap && nextmap != vm) {
            localcmd ("localinfo votemode off\n");
            //changelevel(vote_result);
        } else if(vote_style & 1 || votemode == 2) {
            nextmap = vm;
            if(!(vote_style & 4)) {
                localcmd ("localinfo votemode on\n");
            }
            //changelevel(FO_GetUserSettingString(world, "vote_map", "votemap", "se2"));
        } else if (nextmap == "" || nextmap == string_null) {
            nextmap = mapname;
        }
    }
    o = spawn();
    o.map = nextmap;
    o.think = execute_changelevel;
    o.nextthink = time + 0.1;
};

void () CheckRules = {
    // Pug mode runs its own match clock -- Pug_Think against pug.deadline, set
    // relative to when the round actually began -- and ends the match itself.
    // The engine timelimit is absolute from map load, and Pug_BeginRound sets
    // it for the scoreboard, so leaving this armed ended the level partway
    // through round 1: the round began 261 seconds after the map did, so a ten
    // minute timelimit fired 339 seconds in.  Quad and clan never saw it
    // because they set localinfo clan on and take the branch below.
    if (pugmode)
        return;

    if (!clanbattle)
    {
        if ((timelimit && (time >= timelimit)))
        {
            NextLevel();
            RemovePrimeTimers();
            RemoveGrenades();
        }
    }
    if ((fraglimit && (self.frags >= fraglimit)))
    {
        NextLevel();
        RemovePrimeTimers();
        RemoveGrenades();
    }
};

void () PlayerDeathThink = {
    if (Race_HoldsRespawn(self))
        return;
    if (self.flags & FL_ONGROUND)
        Corpse_Slow(self);
    if (self.deadflag == DEAD_DEAD) {
        if (self.button2 || self.button1 || self.button0)
            return;
        self.deadflag = DEAD_RESPAWNABLE;
        self.tfstate &= ~TFSTATE_RESPAWN_READY;
        return;
    }
    if ((!self.button2 && !self.button1) && !self.button0) {
        if (self.tfstate & TFSTATE_RESPAWN_READY) {
            if (self.respawn_time <= time) {
                self.button0 = 0;
                self.button1 = 0;
                self.button2 = 0;
                respawn();
            }
        }
        return;
    } else {
        self.tfstate = self.tfstate | TFSTATE_RESPAWN_READY;
        if (self.respawn_time <= time) {
            self.button0 = 0;
            self.button1 = 0;
            self.button2 = 0;
            respawn();
        }
        return;
    }
};

void player_asscan_down1();

enum ConcMode {
    CONC_IDLESCALE,
    CONC_CLASSIC,
    CONC_AIM,
};

ConcMode GetConcMode() {
    if (old_grens)
        return CONC_IDLESCALE;
    else if (fo_concuss)
        return CONC_AIM;
    else
        return CONC_CLASSIC;
}

entity FindConcTimer(entity player);

void () PlayerJump = {
    local entity te;
    local float stumble;

    if (self.has_disconnected == 1)
        return;
    if (self.flags & FL_WATERJUMP)
        return;


    if (self.waterlevel >= 2) {
        if (self.watertype == CONTENT_WATER)
            self.velocity_z = 100;
        else if (self.watertype == CONTENT_SLIME)
            self.velocity_z = 80;
        else
            self.velocity_z = 50;

        if (self.swim_flag < time) {
            self.swim_flag = time + 1;

            float rand = shared_prng(PRNG_MOVE);
            if (rand < 0.5)
                FO_Sound(self, CHAN_BODY, "misc/water1.wav", 1, ATTN_NORM);
            else
                FO_Sound(self, CHAN_BODY, "misc/water2.wav", 1, ATTN_NORM);
        }

        if (self.tfstate & TFSTATE_AC_FIRING)
            StopAssCan();

        return;
    }

    if (!(self.flags & FL_ONGROUND))
        return;

    if (!(self.flags & FL_JUMPRELEASED))
        return;

    self.flags = self.flags - (self.flags & FL_JUMPRELEASED);
    self.button2 = 0;

    NB_ConcCapAction(self, self.playerclass, &self.tfstate,
                     time, &self.conc_cap_time, kLand);
    FO_Sound(self, CHAN_AUTO, "player/plyrjmp8.wav", 1, ATTN_NORM);

    if (!cannon_air && self.tfstate & TFSTATE_AC_FIRING) {
        if (self.antispam_cannon_air < time) {
            sprint(self, PRINT_MEDIUM, "You cannot fire the assault cannon without your feet on the ground...\n");
            self.antispam_cannon_air = time + 3;
        }
        StopAssCan();
    }

    if (GetConcMode() == CONC_CLASSIC && (self.tfstate & TFSTATE_CONC))
        Conc_Jump(&self.conc_state, self);
};

.float dmgtime;

void () WaterMove = {
    if (self.movetype == MOVETYPE_NOCLIP)
        return;
    if (self.health < 0)
        return;

    if (self.waterlevel != 3) {
        if (self.air_finished < time) {
            FO_Sound(self, CHAN_VOICE, "player/gasp2.wav", 1, 1);
        } else if (self.air_finished < (time + 9)) {
            FO_Sound(self, CHAN_VOICE, "player/gasp1.wav", 1, 1);
        }
        self.air_finished = time + 12;
        self.dmg = 2;
    } else if (self.air_finished < time) {
        if (self.pain_finished < time) {
            self.dmg = self.dmg + 2;
            if (self.dmg > 15)
                self.dmg = 10;
            TF_T_Damage(self, world, world, self.dmg, 1, 0);
            self.pain_finished = time + 1;
        }
    }

    if (!self.waterlevel) {
        if (self.flags & FL_INWATER) {
            FO_Sound(self, CHAN_BODY, "misc/outwater.wav", 1, 1);
            self.flags = self.flags - FL_INWATER;
        }
        return;
    }
    if (self.watertype == CONTENT_LAVA) {
        if (self.dmgtime < time) {
            if(votemode && !vote_anarchy_mode) {
                respawn();
            } else {
                if (self.radsuit_finished > time)
                    self.dmgtime = time + 1;
                else
                    self.dmgtime = time + 0.2;
                TF_T_Damage(self, world, world, (10 * self.waterlevel), 0, 16);
            }
        }
    } else if (self.watertype == -4) {
        if ((self.dmgtime < time) && (self.radsuit_finished < time)) {
            if(votemode && !vote_anarchy_mode) {
                respawn();
            } else {
                self.dmgtime = time + 1;
                T_Damage(self, world, world, (4 * self.waterlevel));
            }
        }
    }
    if (!(self.flags & FL_INWATER)) {
        switch(self.watertype) {
            case CONTENT_LAVA:
                FO_Sound(self, CHAN_BODY, "player/inlava.wav", 1, 1);
                break;
            case CONTENT_WATER:
                FO_Sound(self, CHAN_BODY, "player/inh2o.wav", 1, 1);
                break;
            case CONTENT_SLIME:
                FO_Sound(self, CHAN_BODY, "player/slimbrn2.wav", 1, 1);
                break;
        }
        self.flags = self.flags + FL_INWATER;
        self.dmgtime = 0;
    }
};

void () CheckWaterJump = {
    local vector start;
    local vector end;

    makevectors(self.angles);
    start = self.origin;
    start_z = start_z + 8;
    v_forward_z = 0;
    normalize(v_forward);
    end = start + v_forward * 24;

    traceline(start, end, 1, self);
    if (trace_fraction < 1) {
        start_z = start_z + self.maxs_z - 8;
        end = start + v_forward * 24;
        self.movedir = trace_plane_normal * -50;

        traceline(start, end, 1, self);
        if (trace_fraction == 1) {
            self.flags = self.flags | FL_WATERJUMP;
            self.velocity_z = 225;
            self.flags = self.flags - (self.flags & FL_JUMPRELEASED);
            self.teleport_time = time + 2;
            return;
        }
    }
};

void SpawnBubble(vector origin);

static void ConcUpdate() {
    if (self.tfstate & TFSTATE_CONC == 0)
        return;

    if (self.invincible_finished > time) {
        self.conc_state.mag = 0;
    } else {
        if (!Conc_Update(&self.conc_state, self, time))
            return;
    }

    if (self.conc_state.mag) {
        if (self.conc_state.mag % CONC_HZ == 0)
            SpawnBubble(self.origin);
    } else {
        RemoveConc(self, FALSE);
        sprint(self.owner, PRINT_HIGH, "Your head feels better now\n");
    }
}

// Ends the window early.  The point of it is to stop a spawn wave jamming
// itself in its own doorway; once the enemy is already on top of the spawn it
// would be cover instead, letting people walk out through a fight untouchable
// by anything but a shotgun.
const float kSpawnProtectEnemyDist = 750;

// Runs on every command of every protected player, so it walks the client
// slots rather than findradius over every entity on the map.
static float spawnprotect_slots;
float SpawnProtectEnemyNear(entity p) {
    if (!spawnprotect_slots)
        spawnprotect_slots = cvar("maxclients");
    for (float i = 1; i <= spawnprotect_slots; i++) {
        entity te = edict_num(i);
        if (te == p || te.classname != "player" || te.health <= 0)
            continue;
        if (!te.team_no || te.team_no == p.team_no)
            continue;
        if (vlen(te.origin - p.origin) <= kSpawnProtectEnemyDist)
            return TRUE;
    }
    return FALSE;
}

// Would turning solid right now leave us wedged inside another player?
// Only a player counts: stuck in the map, waiting cannot help, so we go
// solid at once as we always did.
float SpawnProtectWouldStick(entity p) {
    tracebox(p.origin, p.mins, p.maxs, p.origin, MOVE_NORMAL, p);
    // A phased player does not count: each still passes through the other
    // after we go solid.
    return trace_startsolid && trace_ent.classname == "player" && !trace_ent.spawn_passthrough;
}

// The command clock chains the msec the engine runs this command with
// (input_timelength), which is the same length the client replays the frame
// with, so the client's chain of echoed state time plus frame lengths equals
// it exactly.  The wire stamp itself can't be used for this: it is the time
// of the server frame the command's packet acknowledged, which the client
// does not know.  Anchored to real time at first use and when it is more than
// CMD_CLOCK_SNAP from it; in between it moves only by the command lengths and
// by corrections announced ahead, which the client folds in too.
//
// How far ahead of the world clock the chain's lower envelope may sit before a
// correction pulls it back: half the frame KNOCK_LEAD covers, so the sawtooth
// on top still lands inside the lead.  The window is long enough to see the
// sawtooth's bottom at any client rate.
const float CMD_CLOCK_LEAD_MAX = SERVER_FRAME_DT / 2;
const float CMD_CLOCK_LEAD_WINDOW = 0.25;
// How far the stamp chain may sit from the wire's upper envelope before it is
// corrected onto it.  The envelope wanders ~15 ms window to window.
const float CMD_STAMP_TOL = 0.020;

static void CmdClock_Update() {
    self.cmd_len = input_timelength;
    if (!tf_config.cmd_time || input_timelength <= 0) {
        self.cmd_clock = 0;
        self.cmd_clock_last = 0;
        self.cmd_stamp_clock = 0;
        return;
    }
    float clk = self.cmd_clock_last + input_timelength;
    // Keep an announced correction if it still recovers the chain. Commands
    // can remain in flight across a delay large enough to cross the snap limit.
    // Synthetic idle commands have no sequence that can reach its target.
    float scheduled_recovery = self.cmd_clock_fix_seq && self.cmd_sequence > 0 &&
        fabs(time - (clk + self.cmd_clock_fix)) <= CMD_CLOCK_SNAP;
    if (!self.cmd_clock_last ||
        (fabs(time - clk) > CMD_CLOCK_SNAP && !scheduled_recovery)) {
        // First command, or even the scheduled correction cannot recover a
        // grossly displaced chain. Snap immediately; commands in flight across
        // this unannounced boundary reconcile when they receive the new seed.
        clk = time;
        self.cmd_clock_fix = 0;
        self.cmd_clock_fix_seq = 0;
        self.cmd_clock_k += 1;
    } else if (self.cmd_clock_fix_seq && self.cmd_sequence >= self.cmd_clock_fix_seq) {
        // A correction we announced earlier, arriving on the command we said it
        // would.  The client was told before it generated this command, so it
        // folds the same amount into the same place and the two chains stay
        // identical.  Snapping the moment we noticed the drift would move
        // commands the client had already predicted.
        clk += self.cmd_clock_fix;
        self.cmd_clock_fix = 0;
        self.cmd_clock_fix_seq = 0;
        self.cmd_clock_k += 1;
    }
    self.cmd_clock = clk;
    self.cmd_clock_last = clk;

    // The chain is an estimate of the world clock, shared with the client.  It
    // advances by each command's own length while the world advances by real
    // time, so packet bursts walk it forward and sparse patches walk it back.
    // Announce a correction when the walk gets too far out, to land well past
    // anything the client has already predicted.
    //
    // Ahead is the side that matters.  KNOCK_LEAD covers a chain up to a frame
    // past the world clock at a blast; one sitting further ahead releases every
    // push a command late, and the catch-up steps for it in front of everyone
    // watching -- the 2026-09-19 log had it 31-37 ms ahead, under the 52 ms
    // floor, and four steps in five were that one command.  The instantaneous
    // difference carries the frame sawtooth CmdClockTol describes, so it is
    // the window's lower envelope that is held near zero, and the correction is
    // that envelope, not the reading.  Behind only delays a push and keeps the
    // wide floor.
    float lead = clk - time;
    if (time >= self.cmd_clock_lead_at) {
        if (!self.cmd_clock_fix_seq && self.cmd_clock_lead_at &&
            self.cmd_clock_lead_min > CMD_CLOCK_LEAD_MAX) {
            self.cmd_clock_fix = -self.cmd_clock_lead_min;
            self.cmd_clock_fix_seq = self.cmd_sequence + CMD_CLOCK_LEAD;
        }
        self.cmd_clock_lead_min = lead;
        self.cmd_clock_lead_at = time + CMD_CLOCK_LEAD_WINDOW;
    } else
        self.cmd_clock_lead_min = min(self.cmd_clock_lead_min, lead);
    if (!self.cmd_clock_fix_seq && time - clk > CmdClockTol(input_timelength)) {
        self.cmd_clock_fix = time - clk;
        self.cmd_clock_fix_seq = self.cmd_sequence + CMD_CLOCK_LEAD;
    }

    // The stamp chain.  No single wire stamp is a reference: one holds for
    // every command of a bunched packet and the next fresh one jumps on, tens
    // of milliseconds each way, and a chain that followed them would move
    // unseen by the client for a round trip, a shot fired meanwhile credited
    // differently on each side.  The wire's upper envelope over a window is
    // steady (within ~15 ms), so the chain is held to that: a correction onto
    // it is announced CMD_CLOCK_LEAD commands ahead, as the command clock's
    // is, and the client folds it at the same command.
    float wire = self.cmd_servertime;
    float sclk = self.cmd_stamp_clock + input_timelength;
    if (!self.cmd_stamp_clock || wire <= 0 || fabs(wire - sclk) > CMD_CLOCK_SNAP) {
        sclk = wire;
        self.cmd_stamp_fix = 0;
        self.cmd_stamp_fix_seq = 0;
        self.cmd_stamp_lead_at = 0;
    } else if (self.cmd_stamp_fix_seq && self.cmd_sequence >= self.cmd_stamp_fix_seq) {
        sclk += self.cmd_stamp_fix;
        self.cmd_stamp_fix = 0;
        self.cmd_stamp_fix_seq = 0;
        self.cmd_stamp_lead_at = 0;   // the window so far measured the old chain
    }
    self.cmd_stamp_clock = sclk;
    if (sclk > 0) {
        float ahead = wire - sclk;
        if (time >= self.cmd_stamp_lead_at) {
            if (!self.cmd_stamp_fix_seq && self.cmd_stamp_lead_at &&
                fabs(self.cmd_stamp_lead_max) > CMD_STAMP_TOL) {
                self.cmd_stamp_fix = self.cmd_stamp_lead_max;
                self.cmd_stamp_fix_seq = self.cmd_sequence + CMD_CLOCK_LEAD;
            }
            self.cmd_stamp_lead_max = ahead;
            self.cmd_stamp_lead_at = time + CMD_CLOCK_LEAD_WINDOW;
        } else
            self.cmd_stamp_lead_max = max(self.cmd_stamp_lead_max, ahead);
    }
}

// Feign water, jump and pause work precede movement once per command.
// A death ghost restores alive state after the real body's PreThink returned.
static void PlayerMovePreThink() {
    if (IsFeigned(self)) {
        Feign_WaterMove(self, &self.waterlevel, &self.watertype);
    } else {
        if (self.button2)
            PlayerJump();
        else
            self.flags |= FL_JUMPRELEASED;
    }
    if (time < self.pausetime || cease_fire == 1)
        self.velocity = '0 0 0';
}

void DoorNet_ConsumePush();
void Race_CommandBegin();
void () PlayerPreThink = {
    // With SV_RunClientCommand defined the engine calls this from its hook
    // path, which does not write the command's sequence and stamp onto the
    // entity as SV_RunCmd did (the fork's engine does; an unpatched one does
    // not), and runs it for engine spectators too, which SV_RunCmd never did.
    self.cmd_sequence = input_sequence;
    self.cmd_servertime = input_servertime;
    if (self.is_spectator)
        return;
    PMQC_HoldAngles();

    self.pm_in_command = TRUE;
    cmd_world_time = time;
    PMD_BeginCommand(self);
    DoorNet_ConsumePush();
    CmdClock_Update();
    Race_CommandBegin();
    self.pp_vel_pre = self.velocity;   // for the pusher-stop detector

    if (self.rj_trace_until > time)
        rj_trace("S: pt t=%.3f org=%v vel=%v og=%.0f\n",
                 time, self.origin, self.velocity, (float)!!(self.flags & FL_ONGROUND));
    // A low-rate sample of how far the chain sits from the world clock, always
    // on.  The dense per-command lines only run in bursts around firing, which
    // is no use for watching drift, and a line per command is far too much from
    // a client running at several hundred frames a second.
    if (RealTime() >= self.cmd_clock_sample_at) {
        self.cmd_clock_sample_at = RealTime() + 0.5;
        rj_trace("S: clk seq=%.0f err=%+.1fms lead=%+.1fms msec=%.2f fix=%+.1fms@%.0f fixes=%.0f\n",
                 self.cmd_sequence, (self.cmd_clock - time) * 1000, self.cmd_clock_lead_min * 1000,
                 input_timelength * 1000, self.cmd_clock_fix * 1000, self.cmd_clock_fix_seq, self.cmd_clock_k);
    }

    // Both halves are one line; without the braces the tail printed for every
    // command of every player and made up a third of the log, orphaned from
    // the head that says which command it belongs to.
    if (self.rj_cmd_trace_until > time) {
        rj_trace("S: cmd seq=%.0f st=%.3f t=%.3f clk=%.4f msec=%.2f", self.cmd_sequence, self.cmd_servertime, time, self.cmd_clock, input_timelength * 1000);
        rj_trace(" err=%+.1fms fix=%+.1fms@%.0f fixes=%.0f\n", (self.cmd_clock - time) * 1000,
                 self.cmd_clock_fix * 1000, self.cmd_clock_fix_seq, self.cmd_clock_k);
    }

    // Time, or an enemy close enough that the protection would be cover.
    // Enemy damage ends it too, from SpawnProtectedFrom.
    if (self.spawn_protect_until &&
        (time > self.spawn_protect_until || SpawnProtectEnemyNear(self)))
        SpawnProtect_End(self);

    // Guarded on being in play so dying mid-window does not resurrect
    // anything -- PlayerDie has already set SOLID_NOT and cleared the flag.
    if (self.spawn_protect_grace) {
        if (!self.spawn_passthrough || self.solid != SOLID_SLIDEBOX) {
            self.spawn_protect_grace = 0;
        } else {
            float wedged = SpawnProtectWouldStick(self);
            if (!wedged || time >= self.spawn_protect_grace) {
                self.spawn_protect_grace = 0;
                self.spawn_passthrough = FALSE;
                self.dimension_solid = DIM_PLAYER;
                self.dimension_move = DIM_ALL & ~DIM_PHASED;
                self.alpha = 0;   // opaque again

                // Still inside us after the whole grace period: telefragged.
                // They held control of the collision throughout -- we were
                // passable and they chose to stay -- and the alternative is two
                // players wedged solid with neither able to move out.
                // spawn_tdeath skips its own owner, so this cannot kill us.
                if (wedged)
                    spawn_tdeath(self.origin, self);
            }
        }
    }

    if (self.impulse) {
        if (self.impulse == TF_VOTENEXT) {
            Vote_NextMap(self);
            self.impulse = 0;
        } else if (self.impulse == TF_VOTETRICK) {
            Vote_TrickMap(self);
            self.impulse = 0;
        } else if (self.impulse == TF_VOTERACE) {
            Vote_RaceMap(self);
            self.impulse = 0;
        } else if (self.impulse == TF_FORCENEXT) {
            Vote_ForceNext(self);
            self.impulse = 0;
        }
    }

    if (self.cheat_level > 0) {
        self.cheat_level = self.cheat_level - 1;
    }
    
    if (intermission_running) {
        IntermissionThink();
        return;
    }
    makevectors(self.v_angle);
    if (self.view_ofs == '0 0 0') {
        return;
    }

    // Check if timelimit/fraglimit has been met
    if(!votemode && !(duelmode && duel_allow_draw)) CheckRules();

    if (self.playerclass != 0 || votemode) {
        WaterMove();
    }

    if (self.deadflag >= DEAD_DEAD) {
        PlayerDeathThink();
        return;
    }
    if ((self.undercover_team || self.undercover_skin) ||
        self.is_undercover) {
        if (self.effects & (8 | 4)) {
            sprint(self, PRINT_MEDIUM,
                   "The glowing removes your disguise\n");
            Spy_RemoveDisguise(self);
        }
    }
    if (self.deadflag == DEAD_DYING) {
        return;
    }

    if (IsFeigned(self)) {
        if (self.flags & FL_ONGROUND) {
            // check area for entities - if found, bounce player forward
            if (!self.feign_areachecked) {
                local float check_area = Spy_CheckArea(self);
                if (check_area == 1 || check_area == 3) {
                    self.velocity = v_forward * 200;
                    self.velocity_z = 200;
                } else {
                    self.feign_areachecked = 1;
                    if (!(self.tfstate & TFSTATE_CANT_MOVE)) {
                        self.movetype = MOVETYPE_NONE;
                        self.tfstate |= TFSTATE_CANT_MOVE;
                    }
                }
            }
        }
    }
    PlayerMovePreThink();

    // Catch all.
    FO_WeapState ws;
    FO_FillCurrentWeapState(&ws);
    if ((time >= self.attack_finished) &&
        (ws.weapon > WEAP_AXE) && ((ws->wi)->ammo_type != AMMO_NONE)) {
        if (*ws->ammo_remaining == 0)
            W_ChangeToBestWeapon();
    }
};

void () CheckPowerups = {
    local float lighton;
    local entity te;

    if (self.health <= 0) {
        return;
    }
    if (self.playerclass == 0 && !votemode) {
        self.modelindex = modelindex_null;
    } else {
        if (self.invisible_finished) {
            if (self.pstate & PSTATE_INVISIBLE) {
                if (self.invisible_finished < (time + 10)) {
                    self.invisible_finished = time + 666;
                }
            }
            if (self.invisible_sound < time) {
                FO_Sound(self, CHAN_AUTO, "items/inv3.wav", 0.5, 2);
                self.invisible_sound = time + ((random() * 3) + 1);
            }
            if (self.invisible_finished < (time + 3)) {
                if (self.invisible_time == 1) {
                    sprint(self, PRINT_HIGH,
                            "Ring of shadows magic is fading\n");
                    stuffcmd(self, "bf\n");
                    FO_Sound(self, CHAN_AUTO, "items/inv2.wav", 1, 1);
                    self.invisible_time = time + 1;
                }
                if (self.invisible_time < time) {
                    self.invisible_time = time + 1;
                    stuffcmd(self, "bf\n");
                }
            }
            if (self.invisible_finished < time) {
                self.items &= ~IT_INVISIBILITY;
                self.invisible_finished = 0;
                self.invisible_time = 0;
            }
            self.frame = 0;
            self.modelindex = modelindex_eyes;
        } else {
            self.modelindex = modelindex_player;
        }
    }

    if (self.invincible_finished) {
        if (self.pstate & PSTATE_INVINCIBLE) {
            if (self.invincible_finished < (time + 10)) {
                self.invincible_finished = time + 666;
            }
        }
        if (self.invincible_finished < (time + 3)) {
            if (self.invincible_time == 1) {
                sprint(self, PRINT_HIGH,
                       "Protection is almost burned out\n");
                stuffcmd(self, "bf\n");
                FO_Sound(self, CHAN_AUTO, "items/protect2.wav", 1, 1);
                self.invincible_time = time + 1;
            }
            if (self.invincible_time < time) {
                self.invincible_time = time + 1;
                stuffcmd(self, "bf\n");
            }
        }
        if (self.invincible_finished < time) {
            self.items &= ~IT_INVULNERABILITY;
            self.invincible_time = 0;
            self.invincible_finished = 0;
        }
        if (self.invincible_finished > time) {
            self.effects = self.effects | 8;
            self.effects = self.effects | 128;
        } else {
            lighton = 0;
            te = find(world, classname, "item_tfgoal");
            while (te) {
                if (te.owner == self) {
                    if (te.goal_activation & 1) {
                        lighton = 1;
                    }
                }
                te = find(te, classname, "item_tfgoal");
            }
            if (!lighton) {
                self.effects = self.effects - (self.effects & 8);
                self.effects = self.effects - (self.effects & 128);
            }
        }
    }
    if (self.super_damage_finished) {
        if (self.pstate & PSTATE_QUAD) {
            if (self.super_damage_finished == (time + 10)) {
                self.super_damage_finished = time + 666;
            }
        }
        if (self.super_damage_finished < (time + 3)) {
            if (self.super_time == 1) {
                sprint(self, PRINT_HIGH, "Quad damage is wearing off\n");
                stuffcmd(self, "bf\n");
                FO_Sound(self, CHAN_AUTO, "items/damage2.wav", 1, ATTN_NORM);
                self.super_time = time + 1;
            }
            if (self.super_time < time) {
                self.super_time = time + 1;
                stuffcmd(self, "bf\n");
            }
        }
        if (self.super_damage_finished < time) {
            self.items &= ~IT_QUAD;
            self.super_damage_finished = 0;
            self.super_time = 0;
        }
        if (self.super_damage_finished > time) {
            self.effects |= EF_DIMLIGHT | EF_BLUE;
        } else {
            lighton = 0;
            te = find(world, classname, "item_tfgoal");
            while (te) {
                if (te.owner == self) {
                    if (te.goal_activation & TFGA_TOUCH)
                        lighton = 1;
                }
                te = find(te, classname, "item_tfgoal");
            }
            if (!lighton) {
                self.effects = self.effects - (self.effects & 8);
                self.effects = self.effects - (self.effects & 64);
            }
        }
    }
    if (self.radsuit_finished) {
        self.air_finished = time + 12;
        if (self.pstate & PSTATE_RADSUIT) {
            if (self.radsuit_finished == (time + 10)) {
                self.radsuit_finished = time + 666;
            }
        }
        if (self.radsuit_finished < (time + 3)) {
            if (self.rad_time == 1) {
                sprint(self, PRINT_HIGH,
                       "Air supply in biosuit expiring\n");
                stuffcmd(self, "bf\n");
                FO_Sound(self, CHAN_AUTO, "items/suit2.wav", 1, 1);
                self.rad_time = time + 1;
            }
            if (self.rad_time < time) {
                self.rad_time = time + 1;
                stuffcmd(self, "bf\n");
            }
        }
        if (self.radsuit_finished < time) {
            self.items &= ~IT_SUIT;
            self.rad_time = 0;
            self.radsuit_finished = 0;
        }
    }
};

void FO_HandleTFStateUpdate() {
    if (self.last_tfstate == self.tfstate)
        return;

    float state_changed = self.last_tfstate ^ self.tfstate;
    if (state_changed & (TFSTATE_NO_WEAPON | TFSTATE_RELOADING))
        W_UpdateWeaponModel(self);
    if (state_changed & (TFSTATE_AIMING | TFSTATE_CANT_MOVE | TFSTATE_TRANQUILISED))
        TeamFortress_SetSpeed(self);

    self.last_tfstate = self.tfstate;
}

static void PlayerPostThinkAlive() {
    float fdmg;

    FO_WeapState ws;
    FO_FillCurrentWeapState(&ws);
    self.currentammo =
        (ws->wi)->ammo_type != AMMO_NONE ? *ws->ammo_remaining : 0;

    ConcUpdate();

    if (((self.jump_flag < -300) && (self.flags & FL_ONGROUND)) &&
        (self.health > 0)) {
        if (self.watertype == CONTENT_WATER) {
            FO_Sound(self, CHAN_BODY, "player/h2ojump.wav", 1, ATTN_NORM);
        } else {
            if (self.jump_flag < -650) {
                fdmg = 5;
                fdmg = (fdmg * (self.jump_flag / 300)) * -1;
                if (self.playerclass == 1) {
                    fdmg = fdmg / 2;
                } else {
                    if (self.playerclass == 6) {
                        fdmg = fdmg * 1.5;
                    }
                }
                fdmg = rint(fdmg);
                TF_T_Damage(self, world, world, fdmg, 1, 0);
                FO_Sound(self, CHAN_BODY, "player/land2.wav", 1, ATTN_NORM);
                self.deathtype = "falling";
            } else {
                FO_Sound(self, CHAN_BODY, "player/land.wav", 1, ATTN_NORM);
            }
        }
    }
    self.jump_flag = self.velocity_z;

    Forward_OpenDoors(self);

    if(votemode) {
        CheckPowerups();
        FO_ReloadFrame();
        W_WeaponFrame();
        FO_AutoReload();
        //TeamFortress_CheckforCheats();
    } else {
        CheckPowerups();
        FO_ReloadFrame();
        ButtonFrame();
        W_WeaponFrame();
        FO_AutoReload();
        if (self.cheat_check <= time) {
            TeamFortress_CheckTeamCheats();
            self.cheat_check = time + 3;
        }
    }

    FO_HandleTFStateUpdate();
    HandleStatusString(self);
    if (time >= self.StatusRefreshTime)
        RefreshStatusBar(self);
}

.float sent_tf_config;
void PlayerPeriodicThink(float is_player) {
    if (time < self.periodic_think_time)
        return;
    self.periodic_think_time = time + 1;

    PMD_Refresh(world);


    // This will generate extra sends on spec/client transition; but not worth
    // making sure we have a unique *setinfo cookie (or clearing in
    // SetChangeParms).
    if (!self.sent_tf_config) {
        TFL_SendConfig(self);
        self.sent_tf_config = 1;
    }

    TFL_SendLogin();
}

void PlayerKnock_Apply();
void PMQC_MoveCommand();

// ---- Ghost: commands the client generated before it learned of its death ----
//
// A dead player's commands keep arriving, and the client that generated them
// was predicting itself alive until the snapshot carrying the death reached
// it.  Whatever it fired in those commands it has already shown itself.
// Rather than have the client report where it was (the sendevent attack),
// keep a copy of the player as of its last command applied alive and run
// those commands against it with the same command move as the live player.
// The fire then goes through the normal weapon path at the position the server
// computes from the actual inputs, on the command clock, with the stamp
// forward, and credits the real player.  The copy collides with the map only
// and touches nothing.  Godmode on it lets a push land (T_Damage pushes
// before it checks godmode) without a second death.
//
// The window is exact: cmd_acked_time is the server time of the latest
// snapshot the client had received when it generated the command, and every
// snapshot sent from last_death on carries the death.  localinfo
// ghost_lockout_snapshots (default 1) ends it early by that many snapshots:
// a command generated against one of the last N snapshots before the death
// is not replayed.  Snapshots go out once per client packet, so the client's
// own command length is the interval.

static entity ghost_stash;   // the player's own state while the ghost runs a command

// Storage only: never linked, thought, touched, run or sent.
//
// Its own classname, not a generic one.  A stash is a whole copy of a live
// player, so it answers every find() the player would; anything sweeping the
// name it is wearing frees it under us.
#define GHOST_CLASSNAME "predghost"

static void Ghost_Neutralise(entity e) {
    e.ghost_movetype = e.movetype;
    e.classname = GHOST_CLASSNAME;
    e.solid = SOLID_NOT;
    e.movetype = MOVETYPE_NONE;
    e.flags &= ~FL_CLIENT;
    e.modelindex = 0;
    e.model = "";
    e.effects = 0;
    e.think = SUB_Null;
    e.nextthink = 0;
    e.touch = SUB_Null;
    e.SendEntity = __NULL__;
    // A text menu open at death would build or set a detpack from the ghost.
    e.menu_input = nil;
}

// End of every command applied alive.
static void Ghost_Snapshot() {
    if (!tf_config.cmd_time || !self.cmd_acked_time ||
        self.deadflag || self.health <= 0 || self.playerclass == 0)
        return;
    if (!self.ghost)
        self.ghost = spawn();
    copyentity(self, self.ghost);
    Ghost_Neutralise(self.ghost);
    self.ghost_gen = self.spawn_gen;
}

// The last real time this death's ghost can run a command, or 0 if it never
// will.  The window's own bound, and what the death holds a grenade for.
float Ghost_HoldUntil(entity p) {
    if (!tf_config.cmd_time || !p.cmd_acked_time)
        return 0;
    if (!p.ghost)
        return 0;   // no snapshot taken yet: run the command live
    // Taken in the life that just ended (PlayerDie moved spawn_gen on by one).
    // Not by time: a death dealt in the physics phase is dated by the physics
    // frame, which trails the commands already run in that server frame, so
    // the ghost taken after the last of them is stamped later than the death.
    if (p.ghost_gen != p.spawn_gen - 1)
        return 0;
    return p.last_death + tf_config.max_rewind_ms / 1000 + 0.1;   // sanity bound
}

// Was the command being run generated before the client saw its death?
static float Ghost_Window() {
    float until = Ghost_HoldUntil(self);
    if (!until)
        return FALSE;
    float lockout = CF_GetSetting("gls", "ghost_lockout_snapshots", "1") * input_timelength;
    if (self.cmd_acked_time >= self.last_death - lockout)
        return FALSE;
    if (RealTime() > until)
        return FALSE;
    return TRUE;
}

// The command's own state belongs to the command, not to either copy.
static void Ghost_Carry(entity from, entity to) {
    to.v_angle = from.v_angle;
    // From the command itself: PlayerPreThink may have consumed the entity's
    // copy (a respawn clears the buttons that triggered it).
    to.button0 = (input_buttons & BUTTON_ATTACK) ? 1 : 0;
    to.button1 = from.button1;
    to.button2 = (input_buttons & BUTTON_JUMP) ? 1 : 0;
    to.impulse = input_impulse;
    to.movement = from.movement;
    to.cmd_servertime = from.cmd_servertime;
    to.cmd_sequence = from.cmd_sequence;
    to.cmd_len = from.cmd_len;
    to.cmd_acked_time = from.cmd_acked_time;
    to.cmd_clock = from.cmd_clock;
    to.cmd_clock_k = from.cmd_clock_k;
    to.cmd_clock_last = from.cmd_clock_last;
    to.cmd_stamp_clock = from.cmd_stamp_clock;
    to.cmd_stamp_fix = from.cmd_stamp_fix;
    to.cmd_stamp_fix_seq = from.cmd_stamp_fix_seq;
    to.cmd_stamp_lead_max = from.cmd_stamp_lead_max;
    to.cmd_stamp_lead_at = from.cmd_stamp_lead_at;
    to.cmd_clock_lead_min = from.cmd_clock_lead_min;
    to.cmd_clock_lead_at = from.cmd_clock_lead_at;
    to.dn_retirements = from.dn_retirements;
    to.dn_streamed_doors = from.dn_streamed_doors;
    to.dn_collisions = from.dn_collisions;
    to.pending_knock = from.pending_knock;   // one list, drained by whoever runs the command
    to.last_death = from.last_death;
    to.ghost = from.ghost;
    to.ghost_gen = from.ghost_gen;
    to.rj_trace_until = from.rj_trace_until;
    to.rj_cmd_trace_until = from.rj_cmd_trace_until;
}

// The grenade in hand is the player's, not either copy's.  Its timer is one
// entity owned by this edict, and the death, the fuse or a respawn may have
// retired it since the snapshot was taken.  The ghost throwing on the prime it
// remembered was handed a freed timer, and a throw it did make retired the
// timer on the copy alone, leaving the player primed on a dead handle until
// the respawn.  So the ghost acts on the grenade the player has now, and what
// it does to it goes back to the player: both ways, around every ghost command.
static void Ghost_CarryGrenade(entity from, entity to) {
    to.tfstate = (to.tfstate & ~TFSTATE_GREN_MASK_ALL) |
                 (from.tfstate & TFSTATE_GREN_MASK_ALL);
    to.grenade_timer = from.grenade_timer;
    to.primed_gren_type = from.primed_gren_type;
    to.primed_gren_exp = from.primed_gren_exp;
    to.last_prime = from.last_prime;
    to.last_throw = from.last_throw;
    to.held_gren = from.held_gren;   // one list, as pending_knock is
}

// Run the current command as the ghost: the player entity takes on the ghost's
// state for the duration, so the fire is owned by the real player.
static void Ghost_RunCommand() {
    if (!ghost_stash)
        ghost_stash = spawn();
    copyentity(self, ghost_stash);
    copyentity(self.ghost, self);
    Ghost_Carry(ghost_stash, self);
    Ghost_CarryGrenade(ghost_stash, self);
    // Restore the saved movement type too: a feigned or frozen player must
    // not become a walking player for the death window.
    self.classname = "player";
    self.movetype = self.ghost_movetype;
    self.modelindex = ghost_stash.modelindex;
    self.model = ghost_stash.model;
    self.touch = ghost_stash.touch;
    self.solid = SOLID_NOT;
    self.flags |= FL_CLIENT | FL_GODMODE;
    // Move against the map only: the replay is catching up with where these
    // commands already took the client, and the players it passes are not where
    // they were then.  dimension_move governs movement alone, so what the ghost
    // fires still hits normally -- zeroing dimension_hit, as this did before the
    // masks split, took its hitscan with it.
    float held_move = self.dimension_move;
    // Zero falls back to dimension_hit. Use a nonzero mask outside DIM_ALL
    // to exclude entities; the engine includes the world unconditionally.
    self.dimension_move = DIM_WORLD_ONLY;

    ghost_command = TRUE;
    PMQC_LimitVelocity(self, pmqc_maxvelocity);
    // PreThink uses world time; the surrounding action completion is already
    // warped to the command clock. Apply movement work to the restored alive copy.
    float held_time = time;
    time = RealTime();
    PlayerMovePreThink();
    time = held_time;
    PMQC_MoveCommand();

    rj_trace("S: ghost seq=%.0f acked=%.3f death=%.3f t=%.3f clk=%.4f",
             self.cmd_sequence, self.cmd_acked_time, self.last_death, RealTime(), self.cmd_clock);
    rj_trace(" att=%.0f org=%v vel=%v\n", self.button0, self.origin, self.velocity);

    FO_CheckClientThink();
    PlayerPostThinkAlive();
    FO_ReleaseLatched();
    PlayerKnock_Apply();
    ghost_command = FALSE;

    rj_trace("S: ghost-state af=%.4f cnt=%.4f ti=%.0f tfs=%.0f weap=%.0f imp=%.0f",
             self.attack_finished, self.client_nextthink, self.client_thinkindex, self.tfstate, FO_CurrentWeapon(), self.impulse);
    rj_trace(" dead=%.0f hp=%.0f ammo=%.0f\n", self.deadflag, self.health, self.currentammo);

    self.dimension_move = held_move;
    self.flags &= ~FL_GODMODE;
    copyentity(self, self.ghost);
    Ghost_Neutralise(self.ghost);

    // The stash carries the player's own classname until the Neutralise below,
    // so nothing here may be conditional on it holding GHOST_CLASSNAME.
    entity knocks = self.pending_knock;
    DN_Retirement* retirements = self.dn_retirements;
    Ghost_CarryGrenade(self, ghost_stash);
    copyentity(ghost_stash, self);
    self.dn_retirements = retirements;
    self.pending_knock = knocks;
    Ghost_Neutralise(ghost_stash);
    setorigin(self, self.origin);   // relink after the copy
}

void PlayerGren_Apply();
void PlayerGren_Blast();

void PlayerPostThinkCommand() {
    // The engine sets `time` for PreThink and for the packet's PostThink, not
    // for this.  A touch inside the engine's move (runstandardplayerphysics)
    // leaves the global at the physics frame's, up to a tick behind the
    // command, and so does the player's own think ahead of the hook; all of
    // this takes it for the command's real time -- the start of what it
    // fires, the skew, the ghost's stamp.
    time = cmd_world_time;

    Sentry_CheckAimStat(self);
    // Run weapon and think work on the command clock, so every schedule set
    // here and every comparison against it uses the clock the client rebuilds
    // from the echoed state plus exact frame lengths: the fire frame then
    // falls out the same on both sides.  Anything needing real time
    // (projectile forwarding, the rewind log) reads cmd_real_time or runs
    // after the restore.
    float held_time = time;
    if (self.cmd_clock) {
        cmd_real_time = time;
        time = self.cmd_clock;
    }

    FO_CheckClientThink();
    UpdateScoreboardInfo(self);

    float ghosted = Ghost_Window();
    if (ghosted) {
        Ghost_RunCommand();   // the alive path and the knock drain, on the ghost
    } else if (self.deadflag || self.playerclass == 0) {
        // The client knows it is dead: what the death held for the ghost goes,
        // before an impulse here could throw it from the corpse.
        FO_EndGrenHold(self);
        ImpulseCommands();
    } else {
        PlayerPostThinkAlive();
        FO_ReleaseLatched();
    }

    // After the weapon frame, so a projectile fired by this command that
    // explodes within its own forward is pushed on this command, not the next.
    if (!ghosted)
        PlayerKnock_Apply();
    // Same reason and the same clock: a held grenade materialises on the
    // command whose clock reaches its fuse, which is the command the client
    // picks.  The blast still hangs off the world instant both sides agree on.
    if (!ghosted)
        PlayerGren_Apply();
    // And its blast, for the same reason: queued from inside a command the due
    // is ahead of the clock we are on, so a burst cannot have carried the chain
    // past the command the client chose.
    if (!ghosted)
        PlayerGren_Blast();
    self.cmd_clock_skew = cmd_real_time ? time - cmd_real_time : 0;

    // The rest runs at world time, outside the command warp.
    time = held_time;
    cmd_real_time = 0;

    // The crossing check ends in self.touch(), which for a direct hit pushes
    // the player.  It runs here so that the command's journal and the state
    // the packet publishes (PlayerPostThink) both carry that push: a state
    // sent ahead of it left the client's replay to rebuild the next command
    // without the push, and the whole of it came back as a correction.
    if (RewindFlagEnabled(REWIND_PROJ_CROSSING))
        Antilag_CrossCheck(self);

    if (!ghosted)
        Ghost_Snapshot();

    self.al_cmd_prev = self.origin;
    PP_PlayerPostThink();
    PlayerPeriodicThink(TRUE);
    PMD_EndCommand(self);
    self.pm_in_command = FALSE;
}

void () PlayerPostThink = {
    // The movement hook finished every command already. Engine physics paths
    // that did not use the hook still finish their normal PostThink here.
    if (self.pm_in_command)
        PlayerPostThinkCommand();
    PMQC_PacketEnd(self);

    // Keep publication at packet end: filter redundancy and periodic
    // refreshes must not be consumed by several recovered commands at once.
    float packet_time = time;
    if (self.cmd_clock) {
        cmd_real_time = time;
        time = self.cmd_clock;
    }
    Predict_Update(TRUE);
    time = packet_time;
    cmd_real_time = 0;
};

void () UpdateAllClientsTeamScores = {
    local entity e;

    e = find(world, classname, "player");
    while (e) {
        UpdateClientTeamScores(e);
        e = find(e, classname, "player");
    }

    e = find(world, classname, "observer");
    while (e) {
        UpdateClientTeamScores(e);
        e = find(e, classname, "observer");
    }
}

void ClientsFlagUpdate(entity only);

void FO_RefreshUserSettings(entity p);

void Race_ClientConnect();
void Race_Disconnect(entity p);
void () ClientConnect = {
    // csqc is required, and the engine has already dropped anyone without it
    // (sv_csqc_required, set in worldspawn).
    bprint(PRINT_HIGH, self.netname, " entered the game\n");

    SendPushVolumes(self);

    self.connect_time = time;
    self.motd = 0;
    self.is_spectator = 0;
    self.spec_on_spawn = TRUE;  // no team by the spawn after this: spectate
    // The userinfo a player connects with never reaches UserInfo_Changed, and
    // a map change wipes the fields: read the cached settings here.
    FO_RefreshUserSettings(self);

    if (self.netname == string_null)
        KickCheater(self);

    TeamFortress_ExecMapScript(self);
    self.has_disconnected = 0;

    // Complete any spectator track that was refused while this player was
    // still connecting (latched in SV_ParseClientCommand): the slot looked
    // trackable on the spectator's client the moment our userinfo broadcast,
    // but the engine refuses ptrack until the target is spawned, which a
    // map or csprogs download can hold off for a long time.  track-by-userid:
    // a digits-only argument falls through Cam_TrackPlayer's nick search to
    // its userid match.
    float myslot = num_for_edict(self) - 1;
    entity spec = find(world, classname, "observer");
    while (spec) {
        if (spec.pending_track == myslot + 1) {
            spec.pending_track = 0;
            stuffcmd(spec, sprintf("track %d\n", infokeyf(self, INFOKEY_P_USERID)));
        }
        spec = find(spec, classname, "observer");
    }

    if (intermission_running) {
        PutClientInIntermission();
        GotoNextMap();
    }

    InitAllStatuses(self);
    ClientsFlagUpdate(self);
    UpdateClientMOTD(self);
    UpdateClientTeamScores(self);
    UpdateClientPrematch(self, !cb_prematch);
    UpdateClient_VoteMap_AddAll(self);

    forceinfokey(self, "dupe", "1");

    TFL_CheckLogin(string_null);
    Race_ClientConnect();

    if (cb_prematch)
        sprint(self, PRINT_HIGH, "Currently in \sprematch\s time\n");
};

void (entity pl) ResetAndRespawnPlayer = {
    if(pl.team_no && pl.playerclass) {
        pl.classname = "player";
        pl.takedamage = DAMAGE_AIM;
        pl.solid = SOLID_SLIDEBOX;
        pl.movetype = MOVETYPE_WALK;
        TeamFortress_RemoveTimers();
        setspawnparms(pl);
        PutClientInServer();
    }
    UpdateClientPrematch(pl, FALSE);
}

void () CountMatchPlayersAndReset = {
    local float playersleft = 0;
    local entity te = find (world, classname, "player");
    while (te) {
        if (!te.has_disconnected) {
            playersleft = playersleft + 1;
        }
        te = find (te, classname, "player");
    }
    if (!playersleft) {
        bprint(PRINT_HIGH, "Match \sabandoned\s, resetting to prematch\n");
        InitPrematch();
    } else if(CountRemainingTeams() < 2) {
        ResetPlayersWithCountdown();
    }
}

void () ClientDisconnect = {
    Race_Disconnect(self);
    self.dn_streamed_doors = FALSE;
    DoorNet_ClearRetirements(self);
    DoorNet_ClearCollisions(self);
    PMD_Refresh(self);
    if (self.ghost) {
        remove(self.ghost);
        self.ghost = world;
    }
    local string st;
    local float fr;

    fr = rint(self.frags);
    st = ftos(fr);

    local float timeplayed = gametime - self.classtime;
    LogEventChangeClass(self, self.playerclass, 0, timeplayed, CC_DISCONNECT);
    self.classtime = gametime;

    // Our own observe of someone who never had a team: they are not leaving.
    if (!self.spec_auto) {
        bprint(PRINT_HIGH, self.netname, " left the game with ", st,
                " frags\n");
        FO_Sound(self, CHAN_BODY, "player/tornoff2.wav", 1, ATTN_NONE);
    }
    self.has_disconnected = 1;
    RemovePlayerOwnedEnts();

    if (duelmode && clanbattle && !cb_prematch) {
        //In duelmode, reset back to prematch if everyone leaves half-way through a round
        CountMatchPlayersAndReset();
    }
    set_suicide_frame();
    self.netname = string_null;
    self.team_no = 0;
    self.solid = 0;
    setsize(self, '0 0 0', '0 0 0');

    if(cb_prematch) {
        //Check in case the player leaving is the last not-readied player
        if(self.stat_flags & PLAYER_READY) {
            v_ready = (v_ready - 1);
        } else if (!CheckAllPlayersReady()) {
            UpdateReadyStatus();
        }
    }

    if(votemode) {
        UnvoteForMap(self);
    }
};

string (entity pe_target, entity pe_attacker, float pf_deathmsg) GetDeathMessage = {
    local string s_deathstring = "", s_deathstring2 = "\n";
    local float rnum;

    rnum = random();

    if (pe_target.classname == "player") {
        if (pe_attacker.classname == "teledeath2") {
            return strcat("Satan's power deflects ",
                    strcat(pe_target.netname, "'s telefrag\n"));
        }
        if (pe_attacker.classname == "teledeath") {
            return strcat(pe_target.netname,
                    strcat(" was telefragged by ",
                    strcat(pe_attacker.owner.netname, "\n")));
        }
        if (pf_deathmsg == DMSG_TEAMKILL) {
            return strcat(pe_attacker.netname, " shoots his teammate one too many times\n");
        }
        if (pe_attacker.classname == "player" || pe_attacker.classname == "bot") {
            if (pe_target == pe_attacker) {

                if (pf_deathmsg == DMSG_GREN_HAND) {

                    if (pe_target.playerclass == PC_SNIPER)
                        s_deathstring = " got splattered by his own grenade\n";
                    else if (pe_target.playerclass == PC_SOLDIER)
                        s_deathstring = " sat on his own grenade\n";
                    else if (pe_target.playerclass == PC_DEMOMAN)
                        s_deathstring = " got to know his grenade too well\n";
                    else if (pe_target.playerclass == PC_MEDIC)
                        s_deathstring = " caught the end of his own grenade\n";
                    else if (pe_target.playerclass == PC_HVYWEAP)
                        s_deathstring = " got too close to his own grenade\n";
                    else if (pe_target.playerclass == PC_PYRO)
                        s_deathstring = " let his own grenade get the best of him\n";
                    else if (pe_target.playerclass == PC_SPY)
                        s_deathstring = " tiptoed over his own grenade\n";
                    else if (pe_target.playerclass == PC_ENGINEER)
                        s_deathstring = " stared at his grenade too long\n";
                    else
                        s_deathstring = " grenades himself\n";
                    return strcat(pe_target.netname, s_deathstring);
                } else if (pf_deathmsg == DMSG_GREN_NAIL) {
                    return strcat(pe_target.netname, " hammers himself\n");
                } else if (pf_deathmsg == DMSG_GREN_SHOCK) {
                    return strcat(pe_target.netname, " electrocutes himself\n");
                } else if (pf_deathmsg == DMSG_GREN_BURST) {
                    return strcat(pe_target.netname, " peppers himself\n");
                } else if (pf_deathmsg == DMSG_GREN_MIRV) {
                    if (pe_target.playerclass == PC_DEMOMAN)
                        s_deathstring = " practiced his own Mirv dance\n";
                    else if (pe_target.playerclass == PC_HVYWEAP)
                        s_deathstring = " allowed his Mirv to turn against him\n";
                    else
                        s_deathstring = " goes to pieces\n";
                    return strcat(pe_target.netname, s_deathstring);
                } else if (pf_deathmsg == DMSG_GREN_PIPE) {
                    return strcat(pe_target.netname, " ambushes himself with his own pipebombs\n");
                }
                else if (pf_deathmsg == DMSG_GREN_PIPE_AIR)
                    s_deathstring = " tried to juggle his own pipebombs\n";
                else if (pf_deathmsg == DMSG_GREN_GAS)
                    s_deathstring = " chokes on his own gas\n";
                else if (pf_deathmsg == DMSG_GREN_EMP)
                    s_deathstring = " explodes his ammo and body\n";
                else if (pf_deathmsg == DMSG_GREN_CALTROP)
                    s_deathstring = " stepped on too many of his own caltrops\n";
                else if (pf_deathmsg == DMSG_GREN_FLASH)
                    s_deathstring = " is charred by his own flash grenade\n";
                else if (pf_deathmsg == DMSG_GREN_EMP_AMMO)
                    s_deathstring = " detonates an ammo box too close to him\n";
                else if (pf_deathmsg == DMSG_DETPACK)
                    s_deathstring = " set the detpack and forgot to run\n";
                else if (pf_deathmsg == DMSG_BIOWEAPON)
                    s_deathstring = " died impossibly!\n";
                else if (pf_deathmsg == DMSG_ROCKETL) {
                    if (rnum)
                        s_deathstring = " becomes bored with life\n";
                    else
                        s_deathstring = " checks if his weapon is loaded\n";
                } else if (pf_deathmsg == DMSG_INCENDIARY)
                    s_deathstring = " chars himself with an incendiary rocket\n";
                else if (pf_deathmsg == DMSG_GRENADEL)
                    s_deathstring = " tries to put the pin back in\n";
                else if (pf_deathmsg == DMSG_FLAME)
                    s_deathstring = " torches himself\n";
                else if (pf_deathmsg == DMSG_LIGHTNING && pe_target.waterlevel > 1)
                    s_deathstring = " discharges into the water\n";
                else if (pf_deathmsg == DMSG_SENTRYGUN_EXPLODE)
                    s_deathstring = " gets too friendly with his sentry gun\n";
                else if (pf_deathmsg == DMSG_DISPENSER_EXPLODE)
                    s_deathstring = " dispenses with himself\n";
                else if (pf_deathmsg == DMSG_IMPELLER)
                    s_deathstring = " couldn't resist their inner impelsions\n";

                return strcat(pe_target.netname, s_deathstring);

            } else if ((teamplay && (pe_attacker.team_no == pe_target.team_no)) && (pe_attacker.team_no > 0)) {

                if (rnum < 0.25)
                    s_deathstring = " mows down teammate ";
                else if (rnum < 0.5)
                    s_deathstring = " checks his glasses after killing ";
                else if (rnum < 0.75) {
                    s_deathstring = " gets a frag for the other team with ";
                    s_deathstring2 = "'s death\n";
                } else
                    s_deathstring = " killed his supposed friend ";

                if (pf_deathmsg == DMSG_MEDIKIT)
                    return strcat(pe_target.netname,
                            strcat(" didn't survive the operation by ",
                            strcat(pe_attacker.netname, "\n")));

                return strcat(pe_attacker.netname,
                        strcat(s_deathstring,
                        strcat(pe_target.netname, s_deathstring2)));

            } else {

                if (pf_deathmsg == DMSG_GREN_HAND) {
                    if (pe_attacker.playerclass == PC_SNIPER) {
                        s_deathstring = " got up-close and personal with ";
                        s_deathstring2 = "'s grenade\n";
                    } else if (pe_attacker.playerclass == PC_SOLDIER) {
                        s_deathstring = " played catch with ";
                        s_deathstring2 = "'s grenade\n";
                    } else if (pe_attacker.playerclass == PC_DEMOMAN) {
                        s_deathstring = " received a pineapple enema from ";
                        s_deathstring2 = "\n";
                    } else if (pe_attacker.playerclass == PC_MEDIC) {
                        s_deathstring = " fetched ";
                        s_deathstring2 = "'s pineapple\n";
                    } else if (pe_attacker.playerclass == PC_HVYWEAP) {
                        s_deathstring = " caught too much shrapnel from ";
                        s_deathstring2 = "'s grenade\n";
                    } else if (pe_attacker.playerclass == PC_PYRO) {
                        s_deathstring = " tried to pick up ";
                        s_deathstring2 = "'s hot potato\n";
                    } else if (pe_attacker.playerclass == PC_SPY) {
                        s_deathstring = " thought ";
                        s_deathstring2 = " was tossing him a spare grenade\n";
                    } else if (pe_attacker.playerclass == PC_ENGINEER) {
                        s_deathstring = " stops to ponder the technical details of ";
                        s_deathstring2 = "'s grenade\n";
                    } else {
                        s_deathstring = " surfs on a grenade from ";
                        s_deathstring2 = "\n";
                    }

                } else if (pf_deathmsg == DMSG_GREN_NAIL) {
                        s_deathstring = " gets flayed by ";
                        s_deathstring2 = "'s nail grenade\n";
                } else if (pf_deathmsg == DMSG_GREN_SHOCK) {
                        s_deathstring = " gets melted by ";
                        s_deathstring2 = "'s shock grenade\n";
                } else if (pf_deathmsg == DMSG_GREN_BURST) {
                        s_deathstring = " gets peppered by ";
                        s_deathstring2 = "'s burst grenade\n";
                } else if (pf_deathmsg == DMSG_GREN_MIRV) {
                    if (pe_attacker.playerclass == PC_DEMOMAN) {
                        s_deathstring = " does a dance on ";
                        s_deathstring2 = "'s Mirv grenade\n";
                    } else {
                        s_deathstring = " gets spammed by ";
                        s_deathstring2 = "'s Mirv grenade\n";
                    }
                } else if (pf_deathmsg == DMSG_GREN_PIPE) {
                    s_deathstring = " is caught by ";
                    s_deathstring2 = "'s pipebomb trap\n";
                } else if (pf_deathmsg == 40) {
                    s_deathstring = " fell victim to ";
                    s_deathstring2 = "'s fireworks\n";
                } else if (pf_deathmsg == DMSG_GREN_GAS) {
                    s_deathstring = " gags on ";
                    s_deathstring2 = "'s noxious gasses\n";
                } else if (pf_deathmsg == DMSG_GREN_EMP) {
                    s_deathstring = "'s ammo detonates him as ";
                    s_deathstring2 = "'s EMP fries it\n";
                } else if (pf_deathmsg == DMSG_GREN_CALTROP) {
                    s_deathstring = " stepped on too many of ";
                    s_deathstring2 = "'s caltrops\n";
                } else if (pf_deathmsg == DMSG_GREN_FLASH) {
                    s_deathstring = " is charred by ";
                    s_deathstring2 = "'s flash grenade\n";
                } else if (pf_deathmsg == DMSG_GREN_EMP_AMMO) {
                    s_deathstring = " stands near some ammo as ";
                    s_deathstring2 = "'s EMP nukes it\n";
                } else if (pf_deathmsg == DMSG_DETPACK) {
                    s_deathstring = " reaches orbit via ";
                    s_deathstring2 = "'s detpack\n";
                } else if (pf_deathmsg == DMSG_DETPACK_DIS) {
                    s_deathstring = " cut the red wire of ";
                    s_deathstring2 = "'s detpack\n";
                } else if (pf_deathmsg == DMSG_BIOWEAPON) {
                    s_deathstring = " dies from ";
                    s_deathstring2 = "'s mysterious tropical disease\n";
                } else if (pf_deathmsg == DMSG_BIOWEAPON_ATT) {
                    s_deathstring = " escapes infection from ";
                    s_deathstring2 = " by dying first\n";
                } else if (pf_deathmsg == DMSG_GRENADEL) {
                    s_deathstring = " eats ";
                    s_deathstring2 = "'s pineapple\n";
                    if (pe_target.health < -40) {
                        s_deathstring = " was gibbed by ";
                        s_deathstring2 = "'s grenade\n";
                    }
                } else if (pf_deathmsg == DMSG_ROCKETL) {
                    s_deathstring = " rides ";
                    s_deathstring2 = "'s rocket\n";
                    if (pe_target.health < -40) {
                        s_deathstring = " was gibbed by ";
                        s_deathstring2 = "'s rocket\n";
                    }
                } else if (pf_deathmsg == DMSG_FLAME) {
                    if (rnum < 0.2) {
                        s_deathstring = " is burnt up by ";
                        s_deathstring2 = "'s flame\n";
                    } else if (rnum < 0.4) {
                        s_deathstring = " is fried by ";
                        s_deathstring2 = "'s fire\n";
                    } else if (rnum < 0.6) {
                        s_deathstring = " feels ";
                        s_deathstring2 = "'s fire of wrath\n";
                    } else if (rnum < 0.8) {
                        s_deathstring = " is reduced to ashes by ";
                        s_deathstring2 = "\n";
                    } else {
                        s_deathstring = " is grilled by ";
                        s_deathstring2 = "'s flame\n";
                    }
                } else if (pf_deathmsg == DMSG_AXE) {
                    s_deathstring2 = "\n";
                    if (pe_attacker.playerclass == PC_SCOUT)
                        s_deathstring = "'s mellon was split by ";
                    else if (pe_attacker.playerclass == PC_SNIPER)
                        s_deathstring = " was put on the chop block by ";
                    else if (pe_attacker.playerclass == PC_SOLDIER) {
                        s_deathstring = " was sliced and diced by ";
                        s_deathstring2 = "'s blade\n";
                    } else if (pe_attacker.playerclass == PC_DEMOMAN) {
                        s_deathstring = " is split from crotch to sternum by ";
                        s_deathstring2 = "'s axe swing\n";
                    } else if (pe_attacker.playerclass == PC_HVYWEAP)
                        s_deathstring = " is split in two with a powerful axe blow from ";
                    else if (pe_attacker.playerclass == PC_PYRO) {
                        s_deathstring = "'s death put another notch on ";
                        s_deathstring2 = "'s axe\n";
                    } else
                        s_deathstring = " was ax-murdered by ";
                } else if (pf_deathmsg == DMSG_KNIFE) {
                    s_deathstring = " was knife-murdered by ";
                    s_deathstring2 = "\n";
                } else if (pf_deathmsg == DMSG_BACKSTAB) {
                    s_deathstring = " gets knifed from behind by ";
                    s_deathstring2 = "\n";
                } else if (pf_deathmsg == DMSG_SPANNER) {
                    s_deathstring = " was spanner-murdered by ";
                    s_deathstring2 = "\n";
                } else if (pf_deathmsg == DMSG_SHOTGUN) {
                    if (pe_attacker.playerclass == PC_SCOUT) {
                        s_deathstring = " got too close to ";
                        s_deathstring2 = "'s muzzleflash\n";
                    } else if (pe_attacker.playerclass == PC_SOLDIER) {
                        s_deathstring = " practices being ";
                        s_deathstring2 = "'s clay pigeon\n";
                    } else if (pe_attacker.playerclass == PC_DEMOMAN) {
                        s_deathstring = " was on the receiving end of ";
                        s_deathstring2 = "'s shotgun barrel\n";
                    } else if (pe_attacker.playerclass == PC_MEDIC) {
                        s_deathstring = " was fed a lead diet by ";
                        s_deathstring2 = "\n";
                    } else if (pe_attacker.playerclass == PC_HVYWEAP) {
                        s_deathstring = " got blasted by ";
                        s_deathstring2 = "'s last resort\n";
                    } else if (pe_attacker.playerclass == PC_PYRO) {
                        s_deathstring = " got more than a powderburn from ";
                        s_deathstring2 = "'s shotgun blast\n";
                    } else {
                        s_deathstring = " chewed on ";
                        s_deathstring2 = "'s boomstick\n";
                    }
                } else if (pf_deathmsg == DMSG_SSHOTGUN) {
                    if (pe_attacker.playerclass == PC_SOLDIER) {
                        s_deathstring = " was turned into swiss cheese by ";
                        s_deathstring2 = "'s buckshot\n";
                    } else if (pe_attacker.playerclass == PC_MEDIC) {
                        s_deathstring = " got a double-dose of ";
                        s_deathstring2 = "'s buckshot\n";
                    } else if (pe_attacker.playerclass == PC_HVYWEAP) {
                        s_deathstring = " unfortunately forgot ";
                        s_deathstring2 = " carried a super-shotgun\n";
                    } else if (pe_attacker.playerclass == PC_SPY) {
                        s_deathstring = " gets ventilated by ";
                        s_deathstring2 = "'s super-shotgun blast\n";
                    } else if (pe_attacker.playerclass == PC_ENGINEER) {
                        s_deathstring = "'s body got chuck full of ";
                        s_deathstring2 = "'s lead pellets\n";
                    } else {
                        s_deathstring = " ate 2 loads of ";
                        s_deathstring2 = "'s buckshot\n";
                    }
                } else if (pf_deathmsg == DMSG_NAILGUN) {
                    if (pe_attacker.playerclass == PC_SCOUT) {
                        s_deathstring = " caught one too many nails from ";
                        s_deathstring2 = "\n";
                    } else if (pe_attacker.playerclass == PC_SNIPER) {
                        s_deathstring = " ran into ";
                        s_deathstring2 = "'s nails\n";
                    } else if (pe_attacker.playerclass == PC_SPY) {
                        s_deathstring = " was turned into ";
                        s_deathstring2 = "'s pin-cushion\n";
                    } else {
                        s_deathstring = " was nailed by ";
                        s_deathstring2 = "\n";
                    }
                } else if (pf_deathmsg == DMSG_SNAILGUN) {
                    s_deathstring = " was punctured by ";
                    s_deathstring2 = "\n";
                } else if (pf_deathmsg == DMSG_LIGHTNING) {
                    s_deathstring = " accepts ";
                    if (pe_attacker.waterlevel > 1)
                        s_deathstring2 = "'s discharge\n";
                    else
                        s_deathstring2 = "'s shaft\n";
                } else if (pf_deathmsg == DMSG_SNIPERRIFLE) {
                    if (rnum <= 0.3) {
                        s_deathstring = " takes a bullet in the chest from ";
                        s_deathstring2 = "\n";
                    } else {
                        s_deathstring = " succumbs to sniperfire from ";
                        s_deathstring2 = "\n";
                    }
                } else if (pf_deathmsg == DMSG_SNIPERHEADSHOT) {
                    if (rnum <= 0.5) {
                        s_deathstring = " gets a third eye from ";
                        s_deathstring2 = "\n";
                    } else {
                        s_deathstring = " gets his head blown off by ";
                        s_deathstring2 = "\n";
                    }
                } else if (pf_deathmsg == DMSG_SNIPERLEGSHOT) {
                    if (rnum <= 0.5) {
                        s_deathstring = " is made legless by ";
                        s_deathstring2 = "\n";
                    } else {
                        s_deathstring = " gets his legs blown off by ";
                        s_deathstring2 = "\n";
                    }
                } else if (pf_deathmsg == DMSG_AUTORIFLE) {
                    s_deathstring = " collects ";
                    s_deathstring2 = "'s bullet spray.\n";
                } else if (pf_deathmsg == DMSG_ASSAULTCANNON) {
                    s_deathstring = " gets sawn in half by ";
                    s_deathstring2 = "\n";
                } else if (pf_deathmsg == DMSG_TRANQ) {
                    s_deathstring = " is put to sleep by ";
                    s_deathstring2 = "\n";
                } else if (pf_deathmsg == DMSG_LASERBOLT) {
                    s_deathstring = " gets a hole in his heart from ";
                    s_deathstring2 = "'s railgun\n";
                } else if (pf_deathmsg == DMSG_IMPELLER) {
                    s_deathstring = " gets pushed around by ";
                    s_deathstring2 = "\n";
                } else if (pf_deathmsg == DMSG_INCENDIARY) {
                    s_deathstring = " gets well done by ";
                    s_deathstring2 = "'s incendiary rocket\n";
                } else if (pf_deathmsg == DMSG_SENTRYGUN_EXPLODE) {
                    s_deathstring = " gets destroyed by ";
                    s_deathstring2 = "'s exploding sentrygun\n";
                } else if (pf_deathmsg == DMSG_DISPENSER_EXPLODE) {
                    s_deathstring = " didn't insert the correct change into ";
                    s_deathstring2 = "'s dispenser.\n";
                }

                if (pe_attacker.has_disconnected == 1 || pe_attacker.netname == string_null) {
                    s_deathstring = " died.";
                    s_deathstring2 = "\n";
                }

                return strcat(pe_target.netname,
                        strcat(s_deathstring,
                        strcat(pe_attacker.netname, s_deathstring2)));

            }

        } else if (pe_attacker.classname == "building_sentrygun") {

            if (pe_target == pe_attacker.real_owner) {

                if (pf_deathmsg == DMSG_SENTRYGUN_ROCKET)
                    s_deathstring = " intercepts his sentry gun's rocket\n";
                else if (pf_deathmsg == DMSG_SENTRYGUN_BULLET)
                    s_deathstring = " crossed his sentry gun's line of fire\n";

                return strcat(pe_target.netname, s_deathstring);

            } else if ((teamplay && (pe_attacker.team_no == pe_target.team_no)) && (pe_attacker.team_no > 0)) {

                return strcat(pe_target.netname, " obstructs his team's sentry gun\n");

            } else {

                if (pf_deathmsg == DMSG_SENTRYGUN_ROCKET) {
                    s_deathstring = " hates ";
                    s_deathstring2 = "'s sentry gun\n";
                } else if (pf_deathmsg == DMSG_SENTRYGUN_BULLET) {
                    s_deathstring = " is mown down by ";
                    s_deathstring2 = "'s sentry gun\n";
                }

                return strcat(pe_target.netname,
                        strcat(s_deathstring,
                        strcat(pe_attacker.real_owner.netname, s_deathstring2)));

            }
        //only do world-based deaths if not caused by a tf goal with a defined custom death (or broadcast) message
        } else if (!((
            pe_attacker.classname == "info_tfgoal" || 
            pe_attacker.classname == "info_tfgoal_timer" || 
            pe_attacker.classname == "item_tfgoal"
        ) && (pe_attacker.deathtype || pe_attacker.n_b || pe_attacker.netname_broadcast))) {
            rnum = pe_target.watertype;

            if (rnum == -3) {
                if (random() < 0.5)
                    s_deathstring = " sleeps with the fishes\n";
                else
                    s_deathstring = " sucks it down\n";
            } else if (rnum == -4) {
                if (random() < 0.5)
                    s_deathstring = " gulped a load of slime\n";
                else
                    s_deathstring = " can't exist on slime alone\n";
            } else if (rnum == CONTENT_LAVA) {
                if (pe_target.health < -15)
                    s_deathstring = " burst into flames\n";
                else if (random() < 0.5)
                    s_deathstring = " turned into hot slag\n";
                else
                    s_deathstring = " visits the Volcano God\n";
            } else if (pe_attacker.classname == "explo_box")
                s_deathstring = " blew up\n";
            else if ((pe_attacker.solid == SOLID_BSP) && (pe_attacker != world))
                s_deathstring = " was squished\n";
            else if (pe_target.deathtype == "falling") {
                s_deathstring = " fell to his death\n";
            } else if ((pe_attacker.classname == "trap_shooter")
                       || (pe_attacker.classname == "trap_spikeshooter"))
                s_deathstring = " was spiked\n";
            else if (pe_attacker.classname == "fireball")
                s_deathstring = " ate a lavaball\n";
            else if (pe_attacker.classname == "trigger_changelevel")
                s_deathstring = " tried to leave\n";
            else
                s_deathstring = " died\n";

            return strcat(pe_target.netname, s_deathstring);

        }

    } else if (pe_target.classname == "building_sentrygun") {

        if (pe_attacker.classname == "teledeath") {
            return strcat(pe_target.real_owner.netname,
                    strcat("'s sentrygun was telefragged by ",
                    strcat(pe_attacker.owner.netname, "\n")));
        }
        if (pe_attacker.classname == "player") {
            if (pe_attacker == pe_target.real_owner) {
                return strcat(pe_target.real_owner.netname, " destroys his sentrygun\n");
            }
            return strcat(pe_target.real_owner.netname,
                    strcat("'s sentrygun was destroyed by ",
                    strcat(pe_attacker.netname, "\n")));
        }

    }

    return "";
};

void (entity targ, entity attacker) ClientObituary = {
    local string deathstring;

    Sniper_ZoomReset(targ);

    if (cb_prematch)
        return;

    deathstring = GetDeathMessage(targ, attacker, deathmsg);
    bprint(PRINT_MEDIUM, deathstring);

    if (targ.classname == "player") {
        if (attacker.classname == "teledeath") {

            if (attacker.owner.team_no != targ.team_no || attacker.owner.team_no < 1)
                TF_AddFrags(attacker.owner, 1);

        }
        if (attacker.classname == "teledeath2") {

            TF_AddFrags(targ, -1);
            logfrag(targ, targ);

        }
        if (attacker.classname == "info_tfgoal" || attacker.classname == "item_tfgoal") {

            if (attacker.deathtype != "")
                bprint(PRINT_MEDIUM, targ.netname, attacker.deathtype);

            logfrag(targ, targ);

        }
        if (attacker.classname == "player" || attacker.classname == "bot") {

            if (targ == attacker) {

                // killed self
                TF_AddFrags(attacker, -1);
                return;

            } else if ((teamplay && attacker.team_no == targ.team_no) && attacker.team_no > 0) {

                // killed a team member
                TF_AddFrags(attacker, -1);

                if (targ.undercover_team == 0)
                    attacker.teamkills = attacker.teamkills + 1;

                CheckAutoKick(attacker);
                return;

            } else {

                TF_AddFrags(attacker, 1);
                logfrag(attacker, targ);

            }

        } else if (attacker.classname == "building_sentrygun") {

            if (targ != attacker.real_owner) {

                TF_AddFrags(attacker.real_owner, 1);
                logfrag(attacker.real_owner, targ);

            }

        } else {

            logfrag(targ, targ);
            TF_AddFrags(targ, -1);

        }

    } else if (targ.classname == "building_sentrygun") {

        if (attacker.team_no > 0 && attacker.team_no == targ.real_owner.team_no) {

            TF_AddFrags(attacker, -1);
            attacker.teamkills = attacker.teamkills + 1;
            CheckAutoKick(attacker);

        } else {

            TF_AddFrags(attacker, 1);

        }

    } else if (targ.classname == "building_dispenser") {

        if (attacker.team_no > 0 && attacker.team_no == targ.real_owner.team_no) {
            TF_AddFrags(attacker, -1);
            attacker.teamkills = attacker.teamkills + 1;
            CheckAutoKick(attacker);
        }

    }

};

// Re-read the userinfo the server consults every command into cached fields:
// the settings (SETTING_* in share/weapons.qc) and the prediction capabilities
// (ClientPred_Enabled).  Parsing userinfo on each lookup was a measurable share
// of the per-command QC.
void FO_RefreshUserSettings(entity p) {
    p.setting_cfpi = FO_GetUserSetting(p, SETTING_CFPI);
    p.setting_owi = FO_GetUserSetting(p, SETTING_OWI);
    p.setting_hg = FO_GetUserSetting(p, SETTING_HG);
    p.fo_wpp_status = infokeyf(p, "fo_wpp_status");
}

// The engine calls this with self = the client on every setinfo they send,
// CSQC's setlocaluserinfo included.  Not for the userinfo they connect with
// (ClientConnect and SpectatorConnect read that), nor for keys the server sets
// itself with forceinfokey.
void(string key, string oldvalue, string newvalue) UserInfo_Changed = {
    switch (key) {
        case "cfpi":
        case "cf_pyro_impulses":
        case "owi":
        case "old_weapon_impulses":
        case "hg":
        case "hold_grens":
        case "fo_wpp_status":
            FO_RefreshUserSettings(self);
            break;
    }
};

float GetMaxWeaponInput()  {
    return IsUsingOldImpulses() ? 7 : 4;
}

void () InitReverseCap = {
    local entity te = world, tg, tfdet;
    local vector originbkp;

    te = world;
    tfdet = find(world, classname, "info_tfdetect");
    for (float t = 1; t <= number_of_teams; t++) {
        switch (t)
        {
            case 1:
                te = Finditem(tfdet.display_item_status1);
                break;
            case 2:
                te = Finditem(tfdet.display_item_status2);
                break;
            case 3:
                te = Finditem(tfdet.display_item_status3);
                break;
            case 4:
                te = Finditem(tfdet.display_item_status4);
                break;
        }

        if (te) {
            tg = find(world, classname, "info_tfgoal");
            while (tg) {
                if (tg.items_allowed == te.goal_no) {
                   originbkp = te.origin;

                   te.oldorigin = tg.origin;
                   te.origin = tg.origin;
                   setsize(te, te.goal_min, te.goal_max);

                   tg.oldorigin = originbkp;
                   tg.origin = originbkp;
                   setsize(tg, tg.mins, tg.maxs);
                }
                tg = find(tg, classname, "info_tfgoal");
            }
        }
    }
}

void ClientsFlagUpdate(entity only) {
    float do_flag = 0, do_button = 0;
    if (only) {
        do_flag = do_button = 1;  // forced
    } else {
        if (button_update) {
            do_button = 1;
            button_update = 0;
        }

        if (flag_update && time >= flag_update) {
            do_flag = 1;
            flag_update = 0;
        }
    }

    if (do_flag) {
        entity tfdet = find(world, classname, "info_tfdetect");
        if (tfdet) {
            float item_status[] = {tfdet.display_item_status1, tfdet.display_item_status2,
                tfdet.display_item_status3, tfdet.display_item_status4};

            for (float i = 0; i < item_status.length; i++) {
                entity fe = Finditem(item_status[i]);
                if (fe) {
                    UpdateClientsFlagStatus(fe, only);

                    if (fe.owner == world && vlen(fe.velocity) > 0)
                        flag_update = time + 0.5;
                }
            }
        }
    }

    if (do_button) {
        int c;
        entity* list = find_list(classname, "info_tfgoal", EV_STRING, c);
        for (int i = 0; i < c; i++)
            if (list[i].track_goal)
                UpdateClientsButtonStatus(list[i], only);
    }
}

void AL_Refresh();

void EndFrame() {
    ClientsFlagUpdate(world);
    AL_Refresh();
}

#if 0
// Not used because (server) runstandardplayerphysics() does not handle airstep.
void SV_RunClientCommand() {
    if (vlen(input_movevalues) > self.csqc_maxspeed)
        input_movevalues = normalize(input_movevalues) * self.csqc_maxspeed;

    // Auto bunny
    self.pmove_flags &= ~PMF_JUMP_HELD;
    // Work around v_angle change bug
    // Needs reset of v_angle to input_angles in postthink
    vector cache_vangles = self.v_angle;
    self.v_angle = input_angles;
    runstandardplayerphysics(self);
    self.v_angle = cache_vangles;
}
#endif
