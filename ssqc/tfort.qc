void (entity Goal, entity Player, entity Item) DisplayItemStatus;
void () TeamFortress_CheckClassStats;
void (entity Player, float Armorclass) TeamFortress_DescribeArmor;
void () TeamFortress_AmmoboxTouch;

void () TeamFortress_ExplodePerson;
void () CF_Medic_Regenerate;
void () TeamFortress_CheckforCheats;
void (entity pe_player, float f_type) CF_Identify;

float () CloseToSpawnPoint;

entity get_tfdet() {
    static float once;
    static entity tfdet;

    if (!once) {
        tfdet = find(world, classname, "info_tfdetect");
    }

    return tfdet;
}

static void ThinkAutoId() {

    // read autoid settings every 5 seconds
    if (time > self.owner.autoid_time) {
        self.owner.autoid_type = stof(infokey(self.owner, "ai"));
        self.owner.autoid_time = time + 5;
    }

    // try autoid again in 5 seconds if currently turned off
    if (!self.owner.autoid_type) {
        self.nextthink = time + 5;
        return;
    }

    CF_Identify(self.owner, self.owner.autoid_type);
    self.nextthink = time + 0.1;
};

void () RemoveAutoIdTimer = {
    local entity te = find(world, classname, "aitimer");
    while (te != world) {
        if (te.owner == self)
            dremove(te);
        te = find(te, classname, "aitimer");
    }
};

void RemovePrimedGrenades(entity player) {
    entity* ents;
    int count;
    float removed = FALSE, held = FALSE;

    ents = find_list(classname, "primetimer", EV_STRING, count);
    for (int i = 0; i < count; i++)
        if (ents[i].owner == player) {
            // The death's ghost may still throw it; FO_EndGrenHold removes it.
            if (ents[i].gren_death_hold) {
                held = TRUE;
                continue;
            }
            FO_RetireGrenTimer(ents[i]);
            removed = TRUE;
        }

    // The whole mask, not the two primed bits.  GRENTHROWING outlived this
    // sweep, and it is a refusal, not a state: TeamFortress_ThrowGrenade and
    // PlayerGren_Apply both return the moment they see it, so a player who had
    // latched a throw when the sweep ran could prime again and never throw
    // again -- every grenade sat in their hand until the backstop blew it up,
    // which is the one path that clears the mask.  Not while a grenade is
    // held for the ghost: the mask is its prime, and the throw it may latch.
    if (!held)
        player.tfstate &= ~TFSTATE_GREN_MASK_ALL;

    // Destroyed without detonating, so retire the overhead timer teammates
    // are showing.  Not only the death path: a class change and the teamplay
    // strip both come through here with the player still alive and playing.
    if (removed)
        UpdateClientGrenadeThrown(player);
}

void () RemovePrimeTimers = {
    if (!drop_grenades)
        RemovePrimedGrenades(self);
};

void () RemoveGasTimers = {
    local entity te;

    te = find(world, classname, "gastimer");
    while (te != world) {
        if (te.owner == self)
            dremove(te);
        te = find(te, classname, "gastimer");
    }
};

void () RemoveGrenades = {
    local entity te = find(world, classname, "grenade");
    while (te) {
        if (te.owner == self)
            dremove(te);
        te = find(te, classname, "grenade");
    }
};

void (float inp) TeamFortress_ChangeClass = {
    local entity spot;

    if ((intermission_running != 0) || (intermission_exittime > time))
        return;

    override_mapclasses = CF_GetSetting("omc", "override_mapclasses", "off");
    if (Race_ChangeClass(inp))
        return;
    if (self.playerclass != 0) {
        if ((deathmatch != 3) && (!cb_prematch))
            return;

        if (self.playerclass == inp && !(self.tfstate & TFSTATE_RANDOMPC) && self.nextpc == inp) {
            sprint(self, PRINT_HIGH, "You are already playing as a ");
            TeamFortress_PrintClassName(self, inp, 0);
            return;
        } else if (inp == 10 && (self.tfstate & TFSTATE_RANDOMPC)) {
            sprint(self, PRINT_HIGH, "You are already playing as random player class\n");
            return;
        }

        if(inp > 0) {
            if (TeamFortress_TeamIsCivilian(self.team_no) && self.playerclass == PC_CIVILIAN) {
                sprint(self, PRINT_HIGH, "You cannot change class\n");
                return;
            }
            if (!IsLegalClass(inp) && !override_mapclasses) {
                sprint(self, PRINT_HIGH,
                       "Your team cannot play that class\n");
                TeamFortress_DisplayLegalClasses();
                return;
            }
            if ((spy_off == 1) && (inp == 8)) {
                sprint(self, PRINT_HIGH,
                       "The spy class has been disabled on the server by the administrator\n");
                return;
            }
            if (self.playerclass != inp && CF_ClassIsRestricted(self.team_no, inp)) {
                sprint(self, PRINT_HIGH,
                       "Your team already has enough of that class\n");
                return;
            }
        }

        self.nextpc = inp;
        if (self.health == self.max_health && (self.spawn_time + 10) > time && CloseToSpawnPoint()) {
            self.has_changedclass = 1;
            self.clientkillforce = 0;
            self.clientkillfree = 1;
            self.spawn_at_last_spawn_spot = 1;
            ClientKill();
            self.has_changedclass = 0;
            self.suicide_time = time;
        } else {
            sprint(self, PRINT_HIGH, "After dying, you will return as a ");
            TeamFortress_PrintClassName(self, self.nextpc, 0);
        }
        self.immune_to_check = time + 10;
        return;
    }

    if (teamplay && (self.team_no == 0)) {
        if (toggleflags & TFLAG_AUTOTEAM) {
            if (TeamFortress_TeamPutPlayerInTeam() == 0)
                return;
        } else {
            sprint(self, PRINT_HIGH, "You must join a team first\n");
            return;
        }
    }
    if (self.lives == 0) {
        sprint(self, PRINT_HIGH, "You have no lives left\n");
        return;
    }
    if (!IsLegalClass(inp) && !override_mapclasses && (inp != 11)) {
        sprint(self, PRINT_HIGH,
               "You cannot play that class on this map\n");
        TeamFortress_DisplayLegalClasses();
        return;
    }
    if ((spy_off == 1) && (inp == 8)) {
        sprint(self, PRINT_HIGH,
               "The spy class has been disabled on the server by the administrator\n");
        return;
    }
    if (CF_ClassIsRestricted(self.team_no, inp)) {
        sprint(self, PRINT_HIGH, "Your team has enough of that class\n");
        return;
    }

    // The first life is spawned the way every other one is.  This used to be
    // a spawn of its own -- movetype, solidity, a spot, a model -- that took
    // nothing PutClientInServer sets up after the fact: no death handler, no
    // spawn protection, no duel guard, no telefrag.  New parms, as respawn
    // uses, so the globals another player left behind are not decoded onto
    // this one; the class goes on first so the parms decode leaves it alone.
    self.playerclass = inp;
    self.nextpc = inp;
    if (inp == PC_RANDOM)
        self.tfstate |= TFSTATE_RANDOMPC;
    SetNewParms();
    PutClientInServer();

    spot = find(world, classname, "player");
    while (spot) {
        if ((spot.team_no == self.team_no) && (spot != self)) {
            sprint(spot, PRINT_HIGH, self.netname, " is playing as a ");
            TeamFortress_PrintClassName(spot, self.playerclass,
                                        self.tfstate & TFSTATE_RANDOMPC);
        }
        spot = find(spot, classname, "player");
    }
    Race_ClassChosen(self);
};

void () TeamFortress_DisplayLegalClasses = {
    local float gotone;
    local float ill;

    override_mapclasses = CF_GetSetting("omc", "override_mapclasses", "off");
    sprint(self, PRINT_HIGH, "Legal classes for your team are:\n");
    gotone = 0;
    if(override_mapclasses) {
        ill = -1; //Nothing is illegal unless restricted on server
    } else {
        ill = TeamFortress_TeamGetIllegalClasses(self.team_no);
    }
    if (!(illegalclasses & 1) && !(ill & 1)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Scout");
    }
    if (!(illegalclasses & 2) && !(ill & 2)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Sniper");
    }
    if (!(illegalclasses & 4) && !(ill & 4)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Soldier");
    }
    if (!(illegalclasses & 8) && !(ill & 8)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Demolitions Man");
    }
    if (!(illegalclasses & 16) && !(ill & 16)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Combat Medic");
    }
    if (!(illegalclasses & 32) && !(ill & 32)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Heavy Weapons Guy");
    }
    if (!(illegalclasses & 64) && !(ill & 64)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Pyro");
    }
    if (!(illegalclasses & 256) && !(ill & 256)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Spy");
    }
    if (!(illegalclasses & 512) && !(ill & 512)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "Engineer");
    }
    if (!(illegalclasses & 128) && !(ill & 128)) {
        if (gotone) {
            sprint(self, PRINT_HIGH, ", ");
        }
        gotone = 1;
        sprint(self, PRINT_HIGH, "RandomPC");
    }
    sprint(self, PRINT_HIGH, "\n");
};

void () TeamFortress_Inventory = {
    local entity en;
    local string st;
    local float fl;

    st = TeamFortress_TeamGetColorString(self.team_no);
    sprint(self, PRINT_HIGH, st, " team\n");

    if (self.playerclass == PC_SPY) {
        if (self.undercover_team || self.undercover_skin) {
            sprint(self, PRINT_HIGH, "Disguised as ");
            if (self.undercover_team != 0)
                st = TeamFortress_TeamGetColorString(self.undercover_team);
            sprint(self, PRINT_HIGH, st);
            if (self.undercover_skin != 0)
                st = TeamFortress_GetClassName(self.undercover_skin);
            else
                st = "Spy";
            sprint(self, PRINT_HIGH, " ", st, "\n");
        }
    }

    fl = self.no_grenades_1;
    if (fl > 0) {
        string g1 = strcat(ftos(fl), " ", FO_GrenName(FO_ClassGren(self.playerclass, 0)->id));
        if (fl > 1)
            g1 = strcat(g1, "s");

        g1 = strcat(g1, "\n");
        sprint(self, PRINT_HIGH, g1);
    }

    fl = self.no_grenades_2;
    if (fl > 0) {
        string g2 = strcat(ftos(fl), " ", FO_GrenName(FO_ClassGren(self.playerclass, 1)->id));
        if (fl > 1)
            g2 = strcat(g2, "s");

        g2 = strcat(g2, "\n");
        sprint(self, PRINT_HIGH, g2);
    }

    if (self.tf_items & NIT_SCANNER)
        sprint(self, PRINT_HIGH, "Scanner\n");

    if (FO_HasWeapon(self, WEAP_MEDIKIT))
        sprint(self, PRINT_HIGH, "Medikit\n");

    if (self.ammo_detpack > 0) {
        st = ftos(self.ammo_detpack);
        sprint(self, PRINT_HIGH, st, " detpack");
        if (self.ammo_detpack > 1)
            sprint(self, PRINT_HIGH, "s");
        sprint(self, PRINT_HIGH, "\n");
    }

    if (self.armorvalue > 0)
        TeamFortress_DescribeArmor(self, self.armorclass);

    en = find(world, classname, "item_tfgoal");
    while (en) {
        if (en.owner == self) {
            sprint(self, PRINT_HIGH, en.netname, "\n");
        }
        en = find(en, classname, "item_tfgoal");
    }
};

void (string ps_description, float pf_setting, string ps_last, float pf_bool) CF_PrintSetting = {
    local string st;

    st = strpadr(ps_description, 40);

    if (!pf_bool) {
        st = strcat(st, ftos(pf_setting));
    } else if (pf_setting) {
        st = strcat(st, "on");
    } else {
        st = strcat(st, "off");
    }

    if (strlen(ps_last) > 0) {
        st = strcat(st, " ");
        st = strcat(st, ps_last);
    }

    st = strcat(st, "\n");

    sprint(self, PRINT_HIGH, st);
};

void () TeamFortress_ShowTF = {
    local string st;

    sprint(self, PRINT_HIGH, "\nThis server is running FortressOne ");
    sprint(self, PRINT_HIGH, VER);
    sprint(self, PRINT_HIGH, "\n\n");

    sprint(self, PRINT_HIGH, "== Team Fortress ==\n");
    if (autokick_kills) {
        sprint(self, PRINT_HIGH, "Kick teamkillers                        ");
        sprint(self, PRINT_HIGH, ftos(autokick_kills));
        sprint(self, PRINT_HIGH, " kills / ");
        sprint(self, PRINT_HIGH, ftos(autokick_time));
        sprint(self, PRINT_HIGH, " secs\n");
    } else {
        sprint(self, PRINT_HIGH, "Kick teamkillers                        off\n");
    }

    if (toggleflags & TFLAG_CLASS_PERSIST) {
        sprint(self, PRINT_HIGH, "Class persistence                       on\n");
    } else {
        sprint(self, PRINT_HIGH, "Class persistence                       off\n");
    }

    if (toggleflags & TFLAG_CHEATCHECK) {
        sprint(self, PRINT_HIGH, "Cheat checking                          on\n");
    } else {
        sprint(self, PRINT_HIGH, "Cheat checking                          off\n");
    }

    if (toggleflags & TFLAG_AUTOTEAM) {
        sprint(self, PRINT_HIGH, "Autoteam                                on\n");
    } else {
        sprint(self, PRINT_HIGH, "Autoteam                                off\n");
    }

    sprint(self, PRINT_HIGH, "Respawn delay                           ");
    if (toggleflags & TFLAG_RESPAWNDELAY) {
        st = ftos(Role_None.respawn_delay_time);
    } else {
        st = "off";
    }
    sprint(self, PRINT_HIGH, st);
    if (st != "off") {
        sprint(self, PRINT_HIGH, " seconds");
    }
    sprint(self, PRINT_HIGH, "\n");

    if (toggleflags & TFLAG_TEAMFRAGS) {
        sprint(self, PRINT_HIGH, "Teamfrags                               on\n");
    } else {
        sprint(self, PRINT_HIGH, "Teamfrags                               off\n");
    }

    if (toggleflags & TFLAG_FULLTEAMSCORE) {
        sprint(self, PRINT_HIGH, "Full teamscore                          on\n");
    } else {
        sprint(self, PRINT_HIGH, "Full teamscore                          off\n");
    }

    sprint(self, PRINT_HIGH, "\n== FortressOne Server ==\n");
    CF_PrintSetting("Spawn with full health/armor", spawnfull, "", 1);
    CF_PrintSetting("Stock players with full health/armor", stockfull, "", 1);
    CF_PrintSetting("Stock player on cap", stock_on_cap, "", 1);
    CF_PrintSetting("Stock reloadable clip", stock_reload, "", 1);
    CF_PrintSetting("Old dropflag behaviour", old_dropflag, "", 1);
    CF_PrintSetting("Remember weapon", remember_weapon, "", 1);
    CF_PrintSetting("Pick up discarded ammo", discammo_pickup, "", 1);
    CF_PrintSetting("ID extras", id_extended, "", 1);
    CF_PrintSetting("Old grenades", old_grens, "", 1);
    CF_PrintSetting("Drop grenades on ground", drop_grenades, "", 1);
    CF_PrintSetting("Drop grenades in pack", drop_grenpack, "", 1);
    if (drop_grenpack) {
        CF_PrintSetting("- Grenades type 1", drop_gren1, "", 0);
        CF_PrintSetting("- Grenades type 2", drop_gren2, "", 0);
    }

    CF_PrintSetting("Scout max grenades type 1 (caltrops)", Role_None.gren1_limits[1], "", PC_SCOUT_GRENADE_MAX_1);
    CF_PrintSetting("Sniper max grenades type 1 (normal)", Role_None.gren1_limits[2], "", PC_SNIPER_GRENADE_MAX_1);
    CF_PrintSetting("Soldier max grenades type 1 (normal)", Role_None.gren1_limits[3], "", PC_SOLDIER_GRENADE_MAX_1);
    CF_PrintSetting("Demoman max grenades type 1 (normal)", Role_None.gren1_limits[4], "", PC_DEMOMAN_GRENADE_MAX_1);
    CF_PrintSetting("Medic max grenades type 1 (normal)", Role_None.gren1_limits[5], "", PC_MEDIC_GRENADE_MAX_1);
    CF_PrintSetting("Heavy Weapons max grenades type 1 (normal)", Role_None.gren1_limits[6], "", PC_HVYWEAP_GRENADE_MAX_1);
    CF_PrintSetting("Pyro max grenades type 1 (normal)", Role_None.gren1_limits[7], "", PC_PYRO_GRENADE_MAX_1);
    CF_PrintSetting("Spy max grenades type 1 (normal)", Role_None.gren1_limits[8], "", PC_SPY_GRENADE_MAX_1);
    CF_PrintSetting("Engineer max grenades type 1 (normal)", Role_None.gren1_limits[9], "", PC_ENGINEER_GRENADE_MAX_1);

    CF_PrintSetting("Scout max grenades type 2 (concussion)", Role_None.gren2_limits[1], "", PC_SCOUT_GRENADE_MAX_2);
    CF_PrintSetting("Sniper max grenades type 2 (flare)", Role_None.gren2_limits[2], "", PC_SNIPER_GRENADE_MAX_2);
    CF_PrintSetting("Soldier max grenades type 2 (nail/shock)", Role_None.gren2_limits[3], "", PC_SOLDIER_GRENADE_MAX_2);
    CF_PrintSetting("Demoman max grenades type 2 (mirv)", Role_None.gren2_limits[4], "", PC_DEMOMAN_GRENADE_MAX_2);
    CF_PrintSetting("Medic max grenades type 2 (concussion)", Role_None.gren2_limits[5], "", PC_MEDIC_GRENADE_MAX_2);
    CF_PrintSetting("Heavy Weapons max grenades type 2 (mirv)", Role_None.gren2_limits[6], "", PC_HVYWEAP_GRENADE_MAX_2);
    CF_PrintSetting("Pyro max grenades type 2 (napalm)", Role_None.gren2_limits[7], "", PC_PYRO_GRENADE_MAX_2);
    CF_PrintSetting("Spy max grenades type 2 (gas)", Role_None.gren2_limits[8], "", PC_SPY_GRENADE_MAX_2);
    CF_PrintSetting("Engineer max grenades type 2 (emp)", Role_None.gren2_limits[9], "", PC_ENGINEER_GRENADE_MAX_2);
    CF_PrintSetting("Distance based cuss", distance_based_cuss_duration, "", 1);
    sprint(self, PRINT_HIGH, "Concussion effect lasts ");
    sprint(self, PRINT_HIGH, ftos(cussgrentime));
    sprint(self, PRINT_HIGH, " seconds");

    sprint(self, PRINT_HIGH, "\n== Scout ==\n");
    CF_PrintSetting("Scout dash ability", scoutdash, "", 1);

    sprint(self, PRINT_HIGH, "\n== Sniper ==\n");
    CF_PrintSetting("Old sniper rifle range", old_sniperrange, "", 1);

    sprint(self, PRINT_HIGH, "\n== Medic ==\n");
    CF_PrintSetting("Medic immune to concussion grenade", medicnocuss, "", 1);

    sprint(self, PRINT_HIGH, "\n== Demolitions Man ==\n");
    if (Role_None.detpipe_limit > 0) {
        CF_PrintSetting("Pipebomb limit (per demoman)", Role_None.detpipe_limit, "", 0);
    } else if (Role_None.detpipe_limit == 0) {
        sprint(self, PRINT_HIGH, "Pipebomb limit (per demoman):           0 (disallow)\n");
    } else {
        sprint(self, PRINT_HIGH, "Pipebomb limit (per demoman):           unlimited\n");
    }
    if (detpipe_limit_world > 0) {
        CF_PrintSetting("Pipebomb limit (team)", detpipe_limit_world, "", 0);
    } else if (detpipe_limit_world == 0) {
        sprint(self, PRINT_HIGH, "Pipebomb limit (team):                  0 (disallow)\n");
    } else {
        sprint(self, PRINT_HIGH, "Pipebomb limit (team):                  unlimited\n");
    }
    CF_PrintSetting("Pipebomb cooldown time", tf_config.pipe_cooldown, "", 0.5);

    sprint(self, PRINT_HIGH, "\n== Combat Medic ==\n");
    CF_PrintSetting("Medic aura ability", medicaura, "", 1);
    CF_PrintSetting("Old bioweapon damage", old_sniperrange, "", 1);

    sprint(self, PRINT_HIGH, "\n== Heavy Weapons Guy ==\n");
    CF_PrintSetting("Assault Cannon lock ability", cannon_lock, "", 1);
    CF_PrintSetting("Allow Assault Cannon in air", cannon_air, "", 1);
    if (!cannon_movespin) {
        CF_PrintSetting("Allow Assault Cannon while moving", cannon_move, "", 1);
    }
    CF_PrintSetting("Spin Assault Cannon while moving", cannon_movespin, "", 1);
    if (cannon_movespin == 0) {
        sprint(self, PRINT_HIGH, "Assault Cannon accuracy:                CF style\n");
    } else if (cannon_movespin == 1) {
        sprint(self, PRINT_HIGH, "Assault Cannon accuracy:                TF 2.8 style\n");
    } else {
        sprint(self, PRINT_HIGH, "Assault Cannon accuracy:                TF 2.9 style\n");
    }

    sprint(self, PRINT_HIGH, "\n== Pyro ==\n");
    CF_PrintSetting("Flamethrower knockback", flame_knockback, "", 1);

    sprint(self, PRINT_HIGH, "\n== Engineer ==\n");
    CF_PrintSetting("Old spanner behaviour", old_spanner, "", 1);
    CF_PrintSetting("Old dispenser behaviour", old_dispenser, "", 1);

    sprint(self, PRINT_HIGH, "\n== Spy ==\n");
    CF_PrintSetting("Allow feign death while airborne", feign_air, "", 1);
    CF_PrintSetting("Drop feign backpack", feign_pack, "", 1);
    CF_PrintSetting("Print feign death message", feign_msg, "", 1);
    CF_PrintSetting("Override Map Class Limits", override_mapclasses, "", 0);
    CF_PrintSetting("EMP Blocked By Walls", walls_block_emp, "", 0);

    if (server_faithful) {
        sprint(self, PRINT_HIGH, "\nThis server is running faithful Team Fortress settings.\n");
    } else if (server_default) {
        sprint(self, PRINT_HIGH, "\nThis server is running default FortressOne Server settings.\n");
    }
    else if (server_huetf) {
        sprint(self, PRINT_HIGH, "\nThis server is running HueTF FortressOne Server settings.\n");
    }
};

void () NormalGrenadeTouch = {
    if (other == self.owner)
        return;

    FO_Sound(self, CHAN_WEAPON, "weapons/bounce.wav", 1, ATTN_NORM);
    if (self.velocity == '0 0 0')
        self.avelocity = '0 0 0';
};

static struct stg_table_entry {
    int id;
    void() touch;
    void() think;
    float no_expiry;
};

// Which think and touch each type gets.  Shorter than fo_grenades: it stops at
// GREN_CALTROP, so MIRVLET, RED, PIPE and NONE are past its end as well as
// below its start.
stg_table_entry stg_table[] = {
    { GREN_NORMAL,  NormalGrenadeTouch,     FO_T_GrenExplode},
    { GREN_CONC,    ConcussionGrenadeTouch, FO_T_GrenExplode},
    { GREN_NAIL,    NailGrenadeTouch,       NailGrenadeExplode},
    { GREN_SHOCK,   ShockGrenadeTouch,      ShockGrenadeExplode, TRUE},
    { GREN_BURST,   BurstGrenadeTouch,      BurstGrenadeExplode},
    { GREN_MIRV,    MirvGrenadeTouch,       MirvGrenadeExplode},
    { GREN_NAPALM,  NapalmGrenadeTouch,     NapalmGrenadeExplode1, TRUE},
    { GREN_FLARE,   FlareGrenadeTouch,      FlareGrenadeExplode},
    { GREN_GAS,     GasGrenadeTouch,        GasGrenadeExplode1, TRUE},
    { GREN_EMP,     EMPGrenadeTouch,        EMPGrenadeExplode},
    { GREN_FLASH,   FlashGrenadeTouch,      FlashGrenadeExplode},
    { GREN_CALTROP, CanisterTouch,          ScatterCaltrops},
};

// The only way to reach stg_table.  A grenade's type lives in a field on an
// entity, and an entity can be recycled, half-initialised or retired out from
// under whoever is still holding it -- last night's crash was a zeroed
// gren_type indexing at minus a hundred, and it came back tonight.  So the
// index is checked rather than assumed, and an out-of-range type is refused
// rather than quietly turned into a normal grenade: a grenade that should not
// exist is better not spawned than spawned as something else.
static stg_table_entry* FO_GrenStg(int gren_type) {
    if (gren_type < GREN_FIRST || gren_type > GREN_CALTROP) {
        PRINT_ONCE("bad gren_type [%d] for stg_table, tell newby\n", (float)gren_type);
        return __NULL__;
    }
    return &stg_table[gren_type - GREN_FIRST];
}

// How long a grenade's own think yields to the command-driven blast.
//
// The chain reaches the due at the world instant the think would fire, so
// without a yield the think wins every time.  One server frame of yield is not
// enough at any frame rate: the command that claims the blast is the first
// whose clock reaches the due, which is up to a command length past it, and it
// then waits for a server frame to run.  So the yield has to cover a command
// plus a frame, and a frame alone is already short by the difference between
// SERVER_FRAME_DT and the command length -- 0.013 ms at 13 ms commands, before
// the wait is counted.  Measured with 13 ms commands throughout: the think beat
// the claiming command by 1.8 ms and took a held grenade in three, back on the
// sampled anchor with reach adrift.
//
// Costs nothing when a command does claim it, because then the grenade is gone
// before the think runs.  When none does the holder has stopped sending
// commands, and the blast is late by this instead of by a frame.
float GrenBlastGrace(entity owner) {
    return SERVER_FRAME_DT + bound(SERVER_FRAME_DT, owner.cmd_len, 0.034);
}

// Everything the player carries while a grenade is primed.  Both the throw and
// the refusal in FO_ThrowGrenade drop all of it, so the two cannot clear
// different halves: primed_gren_exp is what the client's HUD reads, and a throw
// that clears tfstate without it leaves the grenade drawn in hand forever.
void FO_ClearPrimedGren(entity user) {
    user.tfstate &= ~TFSTATE_GREN_MASK_ALL;
    user.primed_gren_exp = 0;
    user.last_prime = 0;
    user.grenade_timer = world;
}

// Dropping a timer and retiring the prime that owns it are one operation.  They
// used to be separate, and the routes that did only half of it left
// grenade_timer pointing at a removed entity with PRIMED still set -- which is
// how the throw path came to be handed a timer that is not a grenade any more.
// Paths that cleared the player first land here with grenade_timer already
// world, so this is a plain removal for them.
void FO_RetireGrenTimer(entity timer) {
    if (timer.owner.grenade_timer == timer)
        FO_ClearPrimedGren(timer.owner);
    dremove(timer);
}

void (entity timer, float via) FO_SpawnThrownGrenade = {
    local entity user = timer.owner;
    // Before the clears below take it.  A thrown grenade goes off at the same
    // instant a held one would -- heat, which is last_prime + GREN_FUSE on the
    // thrower's own clock -- so its blast can come off a command the same way.
    float blast_due_cmd = user.last_prime ? user.last_prime + GREN_FUSE : 0;

    FO_ClearPrimedGren(user);
    user.last_throw = time;

    // Which command the throw lands on.  via=0 is the release itself, inside
    // the command that carried it; via=1 is a release latched during the prime
    // window, spawned by the first command past it (FO_ReleaseLatched) or, if
    // the holder's commands stop, by the timer's think.
    rj_trace("S: gren-thrown t=%.3f via=%.0f seq=%.0f clk=%.4f heat=%.4f org=%v\n",
             time, via, user.cmd_sequence, user.cmd_clock, timer.heat, user.origin);
    user.rj_cmd_trace_until = RealTime() + 0.16;

    UpdateClientGrenadeThrown(user);

    KickPlayer(-1, user);
    entity proj = FOProj_Create(FPP_HANDGRENADE);
    proj.owner = user;
    proj.movetype = MOVETYPE_BOUNCE;
    proj.solid = SOLID_BBOX;
    proj.classname = "grenade";
    makevectors(user.v_angle);
    if (user.deadflag) {
        if (timer.weapon == GREN_NORMAL)
            proj.velocity = '0 0 200';
        else
            return;
    } else if (user.v_angle_x) {
        // The client predicts this throw, so the jitter comes from the shared
        // PRNG in the same order PP_CreateProjectile draws it -- up, then
        // right; the expression W_FireGrenade already uses.  crandom() here
        // made the two arcs disagree and, worse, left the client's PRNG_WEAP
        // stream two draws ahead of ours on every throw.  Drawn from the
        // thrower's stream explicitly: the latched release lands here from the
        // timer's think, where self is the timer.
        entity held_prng = self;
        self = user;
        proj.velocity = (v_forward * 600) +
            (200 + shared_crandom(PRNG_WEAP) * 10) * v_up +
            (shared_crandom(PRNG_WEAP) * 10 * v_right);
        self = held_prng;
    } else {
        proj.velocity = v_forward * 600;
        proj.velocity_z = 200;
    }
    proj.angles = vectoangles(proj.velocity);
    proj.think = SUB_Null;
    // Grace, so the command-driven blast gets first refusal.
    proj.nextthink = timer.heat +
                     (blast_due_cmd ? GrenBlastGrace(user) : SERVER_FRAME_DT);

    int gtype = timer.fpp.gren_type;
    FO_GrenInfo* gdesc = FO_GrenDesc(gtype);
    stg_table_entry* ste = FO_GrenStg(gtype);
    if (!ste) {
        // The timer we were handed is not a grenade any more.  Throwing
        // whatever it has become is worse than throwing nothing.
        dremove(proj);
        return;
    }

    proj.fpp.gren_type = gtype;
    if (!ste->no_expiry) {
        proj.fpp.expires_at = timer.heat;
    }

    // Only a grenade whose fuse ends in FO_T_GrenExplode has a blast for a
    // command to claim, because that is the function PlayerGren_Blast calls.
    // Every other type in stg_table has its own think -- flash, nail, shock,
    // burst, mirv, napalm, flare, gas, EMP, caltrop -- and running the shared
    // blast for one of those hands FO_GrenGetExp a type it has no entry for
    // and takes the server down.  Observed on staging with a flash grenade.
    if (ste->think != FO_T_GrenExplode)
        blast_due_cmd = 0;
    proj.blast_cmd_due = blast_due_cmd;

    // On the list only if there is a blast for a command to claim.  The list
    // exists for nothing else, and anything that goes on it without a due is
    // never taken off.
    if (blast_due_cmd) {
        proj.gren_next = user.held_gren;
        user.held_gren = proj;
    }
    proj.skin = gdesc->skin;
    proj.touch = ste->touch;
    proj.think = ste->think;

    setorigin(proj, user.origin);
    FOProj_Finalize(proj);
}

// A grenade primed at the death, with drop_grenades off.  The death used to
// remove it on the spot, but the client goes on predicting itself alive until
// the snapshot with the death reaches it, and a throw it made meanwhile it has
// already shown leaving its hand.  That command is run as the ghost
// (Ghost_RunCommand) and found nothing to throw.  So the death holds the timer
// for as long as a ghost can run: the throw goes out from where the ghost is,
// and whatever is still held when the window closes is removed, as the death
// would have removed it.  Nothing held goes off in the hand: the corpse has no
// hand, and with drop_grenades off it never had a grenade to drop.
void FO_HoldGrenAtDeath() {
    entity t = self.grenade_timer;
    if (drop_grenades || !t || t.classname != "primetimer" || t.owner != self)
        return;
    t.gren_death_hold = Ghost_HoldUntil(self);
}

// The window is over: the client knows it is dead.
void FO_EndGrenHold(entity p) {
    entity t = p.grenade_timer;
    if (!t || t.classname != "primetimer" || t.owner != p || !t.gren_death_hold)
        return;
    FO_RetireGrenTimer(t);
    UpdateClientGrenadeThrown(p);
}

// The last moment a throw is taken rather than refused: a tenth before the
// blast, its command-clock due when it has one (FO_ThrowGrenade, and the
// release of a latched one).
float FO_GrenThrowEdge(entity timer) {
    return (timer.blast_cmd_due ? timer.blast_cmd_due : timer.heat) - 0.1;
}

// A throw latched during the prime window, released by the first command past
// it, judged on the command clock as the client judges it (CanThrowGrenade):
// the command the client shows its copy on.  The timer's think runs in the
// world's frame, a frame or more from that command, so it only polls while the
// holder's commands run.  The death ghost's commands release a grenade held
// for them the same way; past the late edge the throw is refused as
// FO_ThrowGrenade refuses it -- and refused means kept, so the window's end
// removes it.
void FO_ReleaseLatched() {
    entity t = self.grenade_timer;
    if (!t || t.classname != "primetimer" || t.weapon == GREN_CALTROP)
        return;
    if (!(self.tfstate & TFSTATE_GRENTHROWING) || !self.last_prime)
        return;
    if (time < self.last_prime + 0.8)
        return;   // still the prime window: stays latched
    if (time > FO_GrenThrowEdge(t)) {
        self.tfstate &= ~TFSTATE_GRENTHROWING;
        return;
    }
    FO_SpawnThrownGrenade(t, 1);
    FO_RetireGrenTimer(t);
}

void (float inp) TeamFortress_PrimeThrowGrenade = {
    if (self.tfstate & TFSTATE_GREN_MASK_PRIMED) {
        if (!IsFeigned(self))
                TeamFortress_ThrowGrenade();
    } else {
        TeamFortress_PrimeGrenade(inp, TRUE);
    }

    if (FO_ClassGren(self.playerclass, inp - 1)->id == GREN_CALTROP)
        TeamFortress_ThrowGrenade();
}

void () FO_GrenadeThink;

// is_player defines whether this originated from the player or server.
void TeamFortress_PrimeGrenade(float inp, float is_player) {
    if (self.tfstate & TFSTATE_GREN_MASK_PRIMED)
        return;

    // Not from the death ghost.  A grenade it primed would be armed in the
    // hand of a corpse, or of the next life if the respawn came first, where
    // its timer went off unannounced.  It may still throw one that was primed
    // alive and has outlived the death.
    if (ghost_command)
        return;

    if (no_fire_mode)
        return;

    FO_GrenInfo* gdesc = FO_PlayerGren(self, inp - 1);

    if (gdesc->id == GREN_NONE)
        return;

    float *numg = (inp == 1) ? &self.no_grenades_1 : &self.no_grenades_2;
    string gs = FO_GrenName(gdesc->id);

    if (*numg > 0) {
        self.has_throwngren = TRUE;
        *numg -= 1;
        if (gdesc->id == GREN_FLARE) {
            newmis = spawn();
            newmis.owner = self;
            newmis.movetype = MOVETYPE_TOSS;
            newmis.solid = SOLID_BBOX;
            newmis.classname = "grenade";
            newmis.fpp.gren_type = GREN_FLARE;
            makevectors(self.v_angle);
            if (self.v_angle_x) {
                newmis.velocity = v_forward * 1200 + v_up * 200;
            } else {
                newmis.velocity = v_forward * 1200;
                newmis.velocity_z = 75;
            }
            newmis.angles = vectoangles(newmis.velocity);
            newmis.weapon = self.team_no;
            newmis.think = FlareGrenadeExplode;
            newmis.nextthink = time + 0.8;
            newmis.touch = FlareGrenadeTouch;
            newmis.skin = 1;
            newmis.mdl = "flare";
            FO_SetModel(newmis, "progs/flare.mdl");
            setsize(newmis, '0 0 0', '0 0 0');
            setorigin(newmis, self.origin);
            return;
        } if (gdesc->id == GREN_CALTROP) {
            sprint(self, PRINT_HIGH, "Opening ", gs, "...\n");
        } else {
            sprint(self, PRINT_HIGH, gs, " primed, 3 seconds...\n");
        }
    } else {
        sprint(self, PRINT_HIGH, "No ", gs, "s left\n");
        return;
    }

    self.tfstate |= (inp == 1) ? TFSTATE_GREN1_PRIMED : TFSTATE_GREN2_PRIMED;

    entity tGrenade = spawn();
    tGrenade.owner = self;
    tGrenade.weapon = gdesc->id;
    tGrenade.fpp.gren_type = gdesc->id;

    tGrenade.classname = "primetimer";
    if (inp == 1)
        tGrenade.impulse = TF_GRENADE_1;
    else if (inp == 2)
        tGrenade.impulse = TF_GRENADE_2;

    float time_base = max(remote_time(), self.last_throw);
    tGrenade.nextthink = time_base + 0.8;
    if (gdesc->id == GREN_CALTROP)
        tGrenade.heat = time_base + 0.5 + 0.5;
    else {
        tGrenade.heat = time_base + GREN_FUSE;   // world; last_prime + GREN_FUSE is the same instant on the chain

        self.primed_gren_type = gdesc->id;
        self.primed_gren_exp = tGrenade.heat;
        UpdateClientGrenadePrimed(self, gdesc->id, tGrenade.heat);
    }

    tGrenade.think = FO_GrenadeThink;
    self.grenade_timer = tGrenade;

    // The prime, on this player's own clock.  It was stored as world time while
    // the only thing reading it -- the client's throw window -- compares it
    // against the chain, so that window has been evaluated a skew out of step
    // on the two sides all along.  Nearly three seconds wide with margins at
    // both ends, so nothing was visibly wrong, but it is the same category
    // error as the fuse and this is the same fix.
    //
    // Same instant, not the same number: time_base carries the ping correction
    // that starts the fuse when the player pressed rather than when we saw it,
    // and dropping that would shorten a high-ping player's grenade.  Inside the
    // warp `time` is the command clock and RealTime() the world time under it,
    // so their difference is this player's skew.
    //
    // Both sides now hold one anchor for the whole grenade: the creation at
    // +3.8 and the blast at +3.9 fall out of it with nothing sent per grenade
    // and no offset sampled at either end.
    self.last_prime = time_base + (time - RealTime());

    // heat, expressed on that same clock, for the throw window: the refusal in
    // FO_ThrowGrenade is judged inside the command warp, where `time` is the
    // chain, and testing the world instant there refused a skew early -- the
    // same category error as above, on the reading side.
    tGrenade.blast_cmd_due = tGrenade.heat + (self.last_prime - time_base);
}

// How long the timer waits past the fuse for the release before detonating the
// grenade itself, and how often it looks.  Half a second is sized against what
// it covers rather than tuned: a holder whose commands are running is released
// within a command or two, so this never fires for them, and what has to fit
// under it is a gap in the command stream.
const float GREN_BACKSTOP_WAIT = 0.5;
const float GREN_BACKSTOP_POLL = 0.05;

// A held grenade goes off at last_prime + 3.8 on the holder's own clock -- an
// anchor both sides hold and neither converts.  Materialising it from the
// timer's think instead put it on whichever command the server happened to be
// on when world time reached the fuse, one or two commands from the one the
// client picks, and the holder's travel between those is the whole of the gap
// between the two copies.
//
// Runs from PlayerPostThink inside the command warp, so `time` here is the
// command clock the fuse is stamped on.
// Debug: drop an explosion on a player from above, after a warning, so the
// third-party push path can be exercised on demand instead of waited for.
//
// Owned by a stand-in rather than by the player, because the two paths are not
// the same one.  A player's own blast anchors on their own command and the
// catch-up never runs -- that case is covered.  What is unmeasured is somebody
// else's blast, where the due is a converted instant and the victim's chain can
// have leapt past it, and that needs an owner who is not the victim.
//
// Straight down: the horizontal arrangement makes no difference to the clocks,
// and a vertical drop into open air is the same shot every time.
void FO_DebugDropOn(entity targ, string kind, float lead) {
    entity bot = spawn();
    bot.classname = "knockbot";
    bot.netname = "debug";
    bot.team_no = 0;
    bot.solid = SOLID_NOT;
    bot.movetype = MOVETYPE_NONE;
    setorigin(bot, targ.origin + '0 0 8');
    bot.think = SUB_Remove;
    bot.nextthink = time + 10;

    // Alternating between aimed at the player and beside them, because the two
    // are different code paths and both need numbers.  A direct hit is the case
    // the client now collides for itself; an adjacent one is the pure radius
    // push that has to keep working.
    //
    // Alternating rather than random: an even split without having to fire
    // enough of them for chance to even out, and consecutive shots pair up so
    // the two paths can be read against each other under the same conditions.
    //
    // Adjacent means beside where they are *going*.  A fixed offset closes up
    // over the lead -- they walk into it -- and the blasts came out as close as
    // twenty-nine units, which is a direct hit in all but name.  Perpendicular
    // to their travel holds the gap while they keep moving.
    //
    // Direct leads them instead: straight down through where they will be when
    // it arrives, which is what someone aiming would do, and connects far more
    // often than dropping on where they were.
    static float alt;
    float direct = FALSE;
    if (kind == "rocket")
        direct = (alt = !alt);
    vector flat = targ.velocity_x * '1 0 0' + targ.velocity_y * '0 1 0';
    vector at;
    if (direct) {
        at = targ.origin + flat * lead;
    } else {
        vector side = vlen(flat) > 1
                      ? normalize(targ.velocity_y * '1 0 0' - targ.velocity_x * '0 1 0')
                      : '1 0 0';
        at = targ.origin + side * 64;
    }

    // Warn first.  Both go out now; only the blast waits.
    sprint(targ, PRINT_HIGH, strcat("knockme: ", kind, " incoming\n"));
    stuffcmd(targ, "bf\n");
    targ.rj_cmd_trace_until = RealTime() + lead + 0.4;
    targ.rj_trace_until = time + lead + 0.4;
    rj_trace("S: knockme kind=%s mode=%s t=%.4f lead=%.0fms seq=%.0f clk=%.5f org=%v\n",
             kind, direct ? "direct" : "adjacent", time, lead * 1000,
             targ.cmd_sequence, targ.cmd_clock, targ.origin);

    entity proj;
    if (kind == "gren") {
        int gtype = GREN_NORMAL;
        FO_GrenInfo* gdesc = FO_GrenDesc(gtype);
        stg_table_entry* ste = FO_GrenStg(gtype);

        proj = FOProj_Create(FPP_HANDGRENADE);
        proj.owner = bot;
        proj.movetype = MOVETYPE_BOUNCE;
        proj.solid = SOLID_BBOX;
        proj.classname = "grenade";
        proj.velocity = '0 0 -64';
        proj.fpp.gren_type = gtype;
        proj.fpp.expires_at = time + lead;
        proj.skin = gdesc->skin;
        proj.avelocity = gdesc->avelocity;
        proj.touch = ste->touch;
        proj.think = ste->think;
        proj.nextthink = proj.fpp.expires_at;
        setmodel(proj, gdesc->model);
        setorigin(proj, at + '0 0 24');
        proj.dimension_hit = DIM_ALL & ~DIM_PLAYER;   // a grenade is never the direct case
    } else {
        float speed = FPP_Get(FPP_ROCKET)->speed;

        proj = FOProj_Create(FPP_ROCKET);
        proj.owner = bot;
        proj.movetype = MOVETYPE_FLYMISSILE;
        proj.solid = SOLID_BBOX;
        proj.classname = "proj_rocket";
        proj.velocity = '0 0 -1' * speed;
        proj.angles = vectoangles(proj.velocity);
        proj.touch = T_MissileTouch;
        proj.voided = 0;
        proj.weapon = DMSG_ROCKETL;
        proj.think = SUB_Remove;
        proj.nextthink = time + 5;
        // Far enough up that the fall takes the lead we promised.
        setorigin(proj, at + '0 0 1' * (speed * lead));
        // Adjacent shots pass through players.  Without that, a near miss that
        // clipped them read as a radius push on one side and a direct hit on
        // the other, and the tool manufactured the error it was looking for.
        proj.dimension_hit = direct ? DIM_ALL : (DIM_ALL & ~DIM_PLAYER);
    }
    FOProj_Finalize(proj);
}

static float gren_release_fuse;    // RJ_TRACE
static vector gren_release_org;
static float gren_release_have_org;

// The blast of a held grenade, on the command whose clock reaches it.  The
// grenade's own think is still armed and still correct; this simply gets there
// first, from inside a command, which is what makes the push reachable.
void PlayerGren_Blast() {
    // A list, not a slot.  Holding one grenade while a thrown one is still in
    // the air is ordinary play, and both want a blast off a command -- sharing
    // one field meant the second overwrote the first, one of them lost its
    // command release, and the two sides exploded different grenades on the
    // same command: sources twenty-seven units apart and unrelated pushes.
    // Walking the list prunes it.  An entry whose grenade is gone used to be
    // walked past and left in place, and a removed entity is a slot waiting to
    // be recycled: when it comes back as a new grenade it is linked at the head
    // while still linked further down, which is a cycle and a runaway loop for
    // whoever walks it next.  That is how a leak here takes the server down
    // rather than merely growing.
    //
    // An expiry as well as a due, and a think this blast can actually stand in
    // for.  The blast runs FO_T_GrenExplode in the clock the think would have
    // had; a grenade with no expiry has no such clock, and one whose think is
    // something else entirely -- a flash, a nail, a caltrop -- has no business
    // being exploded by the shared evaluator, which has no entry for its type
    // and asserts.
    entity g = self.held_gren, prev = world, found = world;
    while (g) {
        entity next = g.gren_next;

        if (g.classname != "grenade") {
            if (prev)
                prev.gren_next = next;
            else
                self.held_gren = next;
            g.gren_next = world;
            g = next;
            continue;
        }

        if (g.blast_cmd_due && g.fpp.expires_at &&
            (g.think == FO_T_GrenExplode || g.think == GL_FuseExplode) &&
            time >= g.blast_cmd_due) {
            found = g;
            break;
        }

        prev = g;
        g = next;
    }

    g = found;
    if (!g)
        return;

    entity held = self;
    float held_time = time, held_real = cmd_real_time;

    if (prev)
        prev.gren_next = g.gren_next;
    else
        self.held_gren = g.gren_next;
    self = g;
    // In the clock its think would have had, so everything the blast stamps --
    // the due it defers to, the effect it sends -- is the number it always was.
    // The command we are standing in survives the warp on the holder's own
    // cmd_clock, which is where Knock_Defer reads it.
    time = g.fpp.expires_at;
    cmd_real_time = 0;
    // Commands run before projectile physics. Finish its flight to the fuse
    // before using its blast point, as the client's expiry simulation does.
    Phys_Advance(g, g.fpp.expires_at, PHYSF_CONSUME_ALL);
    rj_trace("S: gren-blast t=%.4f cmd=%.4f seq=%.0f\n",
             time, g.blast_cmd_due, held.cmd_sequence);
    if (!g.voided)
        FO_T_GrenExplode();
    time = held_time;
    cmd_real_time = held_real;
    self = held;
}

void PlayerGren_Apply() {
    entity t = self.grenade_timer;
    if (!t || !self.last_prime || !self.primed_gren_exp)
        return;
    if (time < self.last_prime + GREN_FUSE)
        return;
    // Not a timer something else already retired: grenade_timer outlives a few
    // of those routes and a dangling one reads gren_type 0, which indexes
    // stg_table below its start and takes the server down.
    if (t.classname != "primetimer" || !t.fpp.gren_type)
        return;
    if (self.tfstate & TFSTATE_GRENTHROWING)
        return;   // a throw is latched; the throw path owns this timer
    if (t.weapon == GREN_CALTROP)
        return;   // caltrops keep their own schedule

    entity held = self;
    float held_time = time, held_real = cmd_real_time;
    gren_release_fuse = self.last_prime + GREN_FUSE;

    // Where the holder was when the fuse actually went, not where this command
    // left them: the grenade falls from here for a hundred milliseconds, so a
    // command of travel is a real error in the trajectory rather than a label.
    float over = bound(0, time - gren_release_fuse, input_timelength);
    gren_release_org = self.origin - self.velocity * over;
    gren_release_have_org = TRUE;

    // Everything TeamFortress_ExplodePerson stamps comes out of `time` -- the
    // expiry, created_at, the static projection -- and those have to stay
    // paired with each other and with the world instant the client measures
    // from.  Getting one onto the command clock and leaving the rest behind is
    // what moved the blast two commands the first time this was tried.  So run
    // it in exactly the clock the think would have.
    self = t;
    time = t.heat;
    cmd_real_time = 0;
    TeamFortress_ExplodePerson();   // clears the fuse fields and the timer
    time = held_time;
    cmd_real_time = held_real;
    gren_release_have_org = FALSE;
    // The deadline too: it is this release's, and ExplodePerson reads it on
    // every route in, so left set it gave the next backstop blast -- anyone's
    // -- a blast_cmd_due from a fuse that was not theirs.
    gren_release_fuse = 0;
    self = held;
    FO_RetireGrenTimer(t);
}

void () FO_GrenadeThink = {
    local entity user = self.owner;

    // Held by the death for its ghost (FO_HoldGrenAtDeath): the ghost's own
    // commands release or refuse it, so here it only waits -- and goes when the
    // window does, without a blast, as the death would have taken it.
    if (self.gren_death_hold && (user.deadflag || user.has_disconnected)) {
        if (!user.has_disconnected && RealTime() <= self.gren_death_hold) {
            self.nextthink = time + GREN_BACKSTOP_POLL;
            return;
        }
        UpdateClientGrenadeThrown(user);
        FO_RetireGrenTimer(self);
        return;
    }

    // Claim: These cases do not exist for FO; to be removed once proven true.
    if (user.deadflag || user.has_disconnected) {
        dprint("BUG: saw deadflag / disconnected in PreciseGrenadePrimed\n");
        // Dropped without exploding, so retire the overhead timer -- teammates
        // would otherwise keep counting down to an explosion that never comes.
        UpdateClientGrenadeThrown(user);
        FO_RetireGrenTimer(self);
        return;
    }

    // Until the grenade's expiry this timer polls: a throw latched in the prime
    // window (GRENTHROWING) is released by the holder's next command past 0.8s,
    // and by the timer only if those commands stop.  At expiry it goes off in
    // the hand.  A throw before then removes the timer.
    if (time < self.heat) {
        // A latched throw is the command's to release (FO_ReleaseLatched), while
        // the holder's commands run; this waits, and spawns it only if they stop.
        float window = self.heat - GREN_FUSE + 0.8;
        if ((user.tfstate & TFSTATE_GRENTHROWING) && self.weapon != GREN_CALTROP &&
            user.last_prime && user.cmd_clock && time < window + GREN_BACKSTOP_WAIT) {
            self.nextthink = time + GREN_BACKSTOP_POLL;
        } else if (user.tfstate & TFSTATE_GRENTHROWING) {  // Latched throw case.
            FO_SpawnThrownGrenade(self, 1);   // latched during the prime window
            FO_RetireGrenTimer(self);
        } else {
            // If this fires, we never threw.
            self.nextthink = self.heat;
        }
    } else {
        // The release owns this for a holder whose commands are running.
        // Bounded: cmd_clock is not cleared when a holder stops sending, so an
        // unbounded wait would leave a lagged-out player holding a grenade that
        // never went off.  It says so if it ever fires, because a backstop
        // carrying normal play is a bug in the thing it backs.
        if (self.weapon != GREN_CALTROP && self.owner.last_prime &&
            self.owner.cmd_clock && !self.owner.has_disconnected &&
            time < self.heat + GREN_BACKSTOP_WAIT) {
            self.nextthink = time + GREN_BACKSTOP_POLL;
            return;
        }
        if (self.owner.last_prime)
            rj_trace("S: gren-backstop t=%.4f heat=%.4f late=%.0fms\n",
                     time, self.heat, (time - self.heat) * 1000);
        if (self.weapon != GREN_CALTROP)
            TeamFortress_ExplodePerson();
        FO_RetireGrenTimer(self);
    }
}

void () FO_ThrowGrenade = {
    entity timer = self.grenade_timer;

    // The same guard PlayerGren_Apply has, and this path never got it.
    // grenade_timer outlives several of the routes that retire a timer, and a
    // dangling one reads gren_type 0 -- which is what has been indexing
    // stg_table below its start.  The held path was taught to check; the throw
    // path was not, and a throw is the more common way to get here.
    //
    // Cleared as well as refused: a stale handle that stays put is retried on
    // every throw for the rest of the life.
    if (!timer || timer.classname != "primetimer" || !timer.fpp.gren_type) {
        // Refusing the throw is right -- we have no idea what this is any more
        // -- but the refusal has to look like a throw to the player, or the
        // prime is never retired: tfstate alone left primed_gren_exp set, so
        // the HUD went on drawing the grenade and the overhead timer went on
        // counting, and the next prime was refused because PRIMED was stale.
        PRINT_ONCE("gren throw on a dead timer: player[%s] cls[%s] type[%d], tell newby\n",
                   self.netname, timer.classname, (float)timer.fpp.gren_type);
        FO_ClearPrimedGren(self);
        UpdateClientGrenadeThrown(self);
        return;
    }

    // The late edge, on the clock the test runs on.  `time` here is the
    // thrower's chain, and heat is a world instant; comparing them directly
    // refused up to a couple of commands the client -- which tests chain
    // against chain in CanThrowGrenade -- still predicts, so a late throw
    // showed the grenade leaving the hand and then blowing up in it.
    // blast_cmd_due is heat on the chain, stamped at the prime.
    float throwtime = time;

    // We do not allow throwing within the 0.8s, or the last 0.1s.  The former
    // is a priming time, the latter is so that client side knockback will be
    // able to reliably predict whether a grenade was held (e.g. gren jump) or
    // thrown up to ~200ms ping.
    //
    // The prime window on the chain too, where last_prime is the prime: the
    // test FO_ReleaseLatched and the client (CanThrowGrenade) apply.  Whether
    // the timer's think has reached 0.8 is the same instant on the world
    // clock, a skew and a frame from it, and a throw pressed between the two
    // went out here a command before the one the client holds it for.  A
    // caltrop canister is the timer's own to release.
    float early = timer.nextthink < timer.heat;
    if (timer.weapon != GREN_CALTROP && self.last_prime)
        early = (throwtime < self.last_prime + 0.8);
    float late = throwtime > FO_GrenThrowEdge(timer);
    if (IsClownMode(CLOWN_SPAM_GRENADES) || (!early && !late)) {
        FO_SpawnThrownGrenade(timer, 0);   // the release itself
        FO_RetireGrenTimer(timer);
    } else if (early) {
        // GRENTHROWING stays set: the first command past 0.8 releases it
        // (FO_ReleaseLatched).  The timer polls for a latch only from its
        // think at 0.8, so one made after that think sets it polling again.
        if (timer.nextthink >= timer.heat)
            timer.nextthink = RealTime() + GREN_BACKSTOP_POLL;
    } else {
        // Refused, and it goes off in the hand.  Not a latch: PlayerGren_Apply
        // returns on GRENTHROWING, so leaving it set handed the held blast to
        // the timer's backstop, half a second after its fuse.  The client
        // predicts the held blast on time (its WP_ExplodeGren tests only the
        // primed bits), so the delay was ours alone.
        self.tfstate &= ~TFSTATE_GRENTHROWING;
    }
}

void () TeamFortress_ThrowGrenade = {
    if ((self.tfstate & TFSTATE_GREN_MASK_PRIMED == 0) ||
        (self.tfstate & TFSTATE_GRENTHROWING))
        return;

    self.tfstate |= TFSTATE_GRENTHROWING;
    FO_ThrowGrenade();
};

float (float pc) IsLegalClass = {
    local float bit;
    bit = 0;

    if ((spy_off == TRUE) && (pc == PC_SPY))
        return (FALSE);

    if (pc == PC_SCOUT)
        bit = TF_ILL_SCOUT;
    else if (pc == PC_SNIPER)
        bit = TF_ILL_SNIPER;
    else if (pc == PC_SOLDIER)
        bit = TF_ILL_SOLDIER;
    else if (pc == PC_DEMOMAN)
        bit = TF_ILL_DEMOMAN;
    else if (pc == PC_MEDIC)
        bit = TF_ILL_MEDIC;
    else if (pc == PC_HVYWEAP)
        bit = TF_ILL_HVYWEP;
    else if (pc == PC_PYRO)
        bit = TF_ILL_PYRO;
    else if (pc == PC_SPY)
        bit = TF_ILL_SPY;
    else if (pc == PC_ENGINEER)
        bit = TF_ILL_ENGINEER;
    else if (pc == PC_RANDOM)
        bit = TF_ILL_RANDOMPC;

    override_mapclasses = CF_GetSetting("omc", "override_mapclasses", "off");
    if ((illegalclasses & bit) ||
        (TeamFortress_TeamGetIllegalClasses(self.team_no) & bit && !override_mapclasses))
        return (FALSE);

    return (TRUE);
};

static void SetMaxSpeed(entity p, float speed) {
    p.csqc_maxspeed = speed;
    if (p.playerclass != PC_UNDEFINED)
        p.maxspeed = PC_SCOUT_MAXSPEED;
    else
        p.maxspeed = SPEC_MAXSPEED;
}

void (entity p) TeamFortress_SetSpeed = {
    string sp;
    float tf;
    entity te;

    if (p.tfstate & TFSTATE_CANT_MOVE) {
        p.velocity = '0 0 0';
        SetMaxSpeed(p, 0);
        return;
    }

    if (p.playerclass == PC_UNDEFINED) {
        // Typically this hits spectators and then spec movetype --> maxspeed
        // actually ignored.
        SetMaxSpeed(p, SPEC_MAXSPEED);
        stuffcmd(p, "cl_movespeedkey 1;cl_backspeed 500; cl_forwardspeed 500; cl_sidespeed 500;cl_upspeed 500;\n");
        return;
    }

    float new_max = Class_MaxSpeed(p.playerclass);

    tf = 0;
    te = find(world, classname, "item_tfgoal");
    while ((te != world) && (tf == 0)) {
        if (te.owner == p) {
            if (te.goal_activation & TFGI_SLOW) {
                tf = 1;
                new_max /= 2;
            }
        }
        te = find(te, classname, "item_tfgoal");
    }

    if (p.tfstate & TFSTATE_TRANQUILISED)
        new_max /= 2;

    if (p.leg_damage)
        new_max *= (10 - min(p.leg_damage, 6)) / 10;

    if (p.tfstate & TFSTATE_AIMING)
        new_max = min(new_max, 80);

    SetMaxSpeed(p, new_max);
}

void () TeamFortress_SetHealth = {
    if (self.playerclass == PC_SCOUT) {
        if (old_hp_armor)
            self.max_health = 75;
        else
            self.max_health = PC_SCOUT_MAXHEALTH;
    } else if (self.playerclass == PC_SNIPER) {
        if (old_hp_armor)
            self.max_health = 90;
        else
            self.max_health = PC_SNIPER_MAXHEALTH;
    } else if (self.playerclass == PC_SOLDIER) {
        if (old_hp_armor)
            self.max_health = 100;
        else
            self.max_health = PC_SOLDIER_MAXHEALTH;
    } else if (self.playerclass == PC_DEMOMAN) {
        if (old_hp_armor)
            self.max_health = 90;
        else
            self.max_health = PC_DEMOMAN_MAXHEALTH;
    } else if (self.playerclass == PC_MEDIC) {
        if (old_hp_armor)
            self.max_health = 90;
        else
            self.max_health = PC_MEDIC_MAXHEALTH;
    } else if (self.playerclass == PC_HVYWEAP) {
        if (old_hp_armor)
            self.max_health = 100;
        else
            self.max_health = PC_HVYWEAP_MAXHEALTH;
    } else if (self.playerclass == PC_PYRO) {
        if (old_hp_armor)
            self.max_health = 100;
        else
            self.max_health = PC_PYRO_MAXHEALTH;
    } else if (self.playerclass == PC_CIVILIAN) {
        if (old_hp_armor)
            self.max_health = 50;
        else
            self.max_health = PC_CIVILIAN_MAXHEALTH;
    } else if (self.playerclass == PC_SPY) {
        if (old_hp_armor)
            self.max_health = 90;
        else
            self.max_health = PC_SPY_MAXHEALTH;
    } else if (self.playerclass == PC_ENGINEER) {
        if (old_hp_armor)
            self.max_health = 80;
        else
            self.max_health = PC_ENGINEER_MAXHEALTH;
    } else {
        self.max_health = 0;
        self.takedamage = DAMAGE_NO;
    }
    self.health = self.max_health;
};

string (float tn) TeamFortress_GetColorSkin = {
    string s;
    s = "";
    switch (tn)
    {
        case 1:
            s = "blue";
            break;
        case 2:
            s = "red";
            break;
        case 3:
            s = "yell";
            break;
        case 4:
            s = "gren";
            break;
    }

    return s;
}

string(float tn, float pc) TeamFortress_GetSkin =
{
    local string skin = "base";

    string col;
    col = TeamFortress_GetColorSkin(tn);

    switch (pc)
    {
        case 1:
            skin = strcat(col, "_sco");
            break;
        case 2:
            skin = strcat(col, "_sni");
            break;
        case 3:
            skin = strcat(col, "_sol");
            break;
        case 4:
            skin = strcat(col, "_dem");
            break;
        case 5:
            skin = strcat(col, "_med");
            break;
        case 6:
            skin = strcat(col, "_hwg");
            break;
        case 7:
            skin = strcat(col, "_pyr");
            break;
        case 8:
            skin = strcat(col, "_spy");
            break;
        case 9:
            skin = strcat(col, "_eng");
            break;
        case 11:
            skin = strcat(col, "_civ");
            break;

    }
    return skin;
};

void (entity p) TeamFortress_SetSkin = {
    local string st;

    p.immune_to_check = time + 10;
    
    if (p.playerclass == PC_SPY || p.last_playerclass == PC_SPY)
    {
        if (!p.is_undercover)
        {
            stuffcmd(p, "skin ");
            st = TeamFortress_GetSkin(p.team_no, p.playerclass);
            stuffcmd(p, st);
            stuffcmd(p, "\n");
            // please fix mvd recording
            forceinfokey(p, "skin", st);
        }
        Spy_SetClientSkins(p);
    }
    else
    {
        p.skin = p.playerclass;
    
        if (p.skin != 0) {
            stuffcmd(p, "skin ");
            st = TeamFortress_GetSkin(p.team_no, p.playerclass);
            stuffcmd(p, st);
            stuffcmd(p, "\n");

            // please fix mvd recording
            forceinfokey(p, "skin", st);
        } 
        else
        {
            stuffcmd(p, "skin base\n");
        }
    }
};

void Pug_ApplyClassOverrides(entity p);   // ssqc/pug.qc

void () TeamFortress_SetEquipment = {
    local entity te;
    local string st;
    local float kept_items;

    if (self.classname != "player")
        return;

    Team_Role * role = GetTeamRole(self.team_no);
    
    kept_items = self.tf_items & (IT_KEY1 | IT_KEY2);

    if (!remember_weapon || self.last_playerclass != self.playerclass ||
        (self.tfstate & TFSTATE_RANDOMPC)) {
        self.current_slot = SlotMelee;
        self.last_slot = SlotNull;
    }

    self.tf_items = 0;
    if (self.playerclass != PC_SCOUT) {
        self.tf_items_flags = 0;
        self.ScannerOn = 0;
    }

    self.armorclass = 0;
    self.impulse = 0;

    self.undercover_skin = 0;
    if (self.undercover_team != 0) {
        self.immune_to_check = time + 10;
        self.undercover_team = 0;
        stuffcmd(self, "color ");
        st = ftos(TeamFortress_TeamGetColor(self.team_no) - 1);
        stuffcmd(self, st);
        stuffcmd(self, "\n");
    }
    self.is_building = Eng_NotBuilding;
    self.is_detpacking = 0;
    self.special_next = 0;
    self.is_undercover = SPY_NO_DISGUISE;
    self.next_feign_time = 0;
    self.is_unabletospy = 0;
    self.disguise_skin = 0;
    self.disguise_team = 0;
    self.detpack_left = 0;
    self.fragstreak = 0;
    self.menu_time = 0;
    self.nopickup = world;

    self.ammo_medikit = 0;
    self.maxammo_medikit = 0;
    self.ammo_detpack = 0;
    self.maxammo_detpack = 0;
    self.armor_allowed = 0;
    self.maxarmor = 0;
    self.respawn_time = 0;
    self.heat = 0;
    self.tfstate &= (TFSTATE_RELOADING | TFSTATE_FEIGNED);

    if (self.team_no == 0)
        self.lives = -1;

    if (self.playerclass == PC_SCOUT) {
        if (spawnfull) {
            self.ammo_rockets = PC_SCOUT_MAXAMMO_ROCKET;
            self.ammo_nails = PC_SCOUT_MAXAMMO_NAIL;
            self.ammo_shells = PC_SCOUT_MAXAMMO_SHOT;
            self.ammo_cells = PC_SCOUT_MAXAMMO_CELL;
            self.armortype = PC_SCOUT_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[1];
            self.no_grenades_2 = role.gren2_limits[1];
            if (old_hp_armor)
                self.armorvalue = 50;
            else
                self.armorvalue = PC_SCOUT_MAXARMOR;
        } else {
            self.ammo_rockets = PC_SCOUT_INITAMMO_ROCKET;
            self.ammo_nails = PC_SCOUT_INITAMMO_NAIL;
            self.ammo_shells = PC_SCOUT_INITAMMO_SHOT;
            self.ammo_cells = PC_SCOUT_INITAMMO_CELL;
            self.armortype = PC_SCOUT_INITARMORTYPE;
            self.no_grenades_1 = min(PC_SCOUT_GRENADE_INIT_1,role.gren1_limits[1]);
            self.no_grenades_2 = min(PC_SCOUT_GRENADE_INIT_2,role.gren2_limits[1]);

            if (old_hp_armor)
                self.armorvalue = 25;
            else
                self.armorvalue = PC_SCOUT_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 1;
        self.need_rockets = 0;
        self.need_cells = 0;

        self.maxammo_rockets = PC_SCOUT_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_SCOUT_MAXAMMO_NAIL;
        self.maxammo_shells = PC_SCOUT_MAXAMMO_SHOT;
        self.maxammo_cells = PC_SCOUT_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[1];
        self.max_grenades_2 = role.gren2_limits[1];

        self.tf_items = PC_SCOUT_TF_ITEMS;

        if (self.tf_items_flags <= 0)
            self.tf_items_flags = self.tf_items_flags | NIT_SCANNER_ENEMY;

        self.armorclass = self.armorclass | 0;
        self.armor_allowed = PC_SCOUT_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 50;
        else
            self.maxarmor = PC_SCOUT_MAXARMOR;
    } else if (self.playerclass == PC_SNIPER) {
        if (spawnfull) {
            self.ammo_rockets = PC_SNIPER_MAXAMMO_ROCKET;
            self.ammo_nails = PC_SNIPER_MAXAMMO_NAIL;
            self.ammo_shells = PC_SNIPER_MAXAMMO_SHOT;
            self.ammo_cells = PC_SNIPER_MAXAMMO_CELL;
            self.armortype = PC_SNIPER_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[2];
            self.no_grenades_2 = role.gren2_limits[2];
            if (old_hp_armor)
                self.armorvalue = 50;
            else
                self.armorvalue = PC_SNIPER_MAXARMOR;
        } else {
            self.ammo_rockets = PC_SNIPER_INITAMMO_ROCKET;
            self.ammo_nails = PC_SNIPER_INITAMMO_NAIL;
            self.ammo_shells = PC_SNIPER_INITAMMO_SHOT;
            self.ammo_cells = PC_SNIPER_INITAMMO_CELL;
            self.armortype = PC_SNIPER_INITARMORTYPE;
            self.no_grenades_1 = min(PC_SNIPER_GRENADE_INIT_1,role.gren1_limits[2]);
            self.no_grenades_2 = min(PC_SNIPER_GRENADE_INIT_2,role.gren2_limits[2]);
            if (old_hp_armor)
                self.armorvalue = 0;
            else
                self.armorvalue = PC_SNIPER_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 1;
        self.need_rockets = 0;
        self.need_cells = 0;

        self.maxammo_rockets = PC_SNIPER_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_SNIPER_MAXAMMO_NAIL;
        self.maxammo_shells = PC_SNIPER_MAXAMMO_SHOT;
        self.maxammo_cells = PC_SNIPER_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[2];
        self.max_grenades_2 = role.gren2_limits[2];

        self.tf_items = PC_SNIPER_TF_ITEMS;

        self.armorclass = self.armorclass | PC_SNIPER_INITARMORCLASS;
        self.armor_allowed = PC_SNIPER_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 50;
        else
            self.maxarmor = PC_SNIPER_MAXARMOR;
    } else if (self.playerclass == PC_SOLDIER) {
        if (spawnfull) {
            self.ammo_rockets = PC_SOLDIER_MAXAMMO_ROCKET;
            self.ammo_nails = PC_SOLDIER_MAXAMMO_NAIL;
            self.ammo_shells = PC_SOLDIER_MAXAMMO_SHOT;
            self.ammo_cells = PC_SOLDIER_MAXAMMO_CELL;
            self.armortype = PC_SOLDIER_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[3];
            self.no_grenades_2 = role.gren2_limits[3];
            if (old_hp_armor)
                self.armorvalue = 200;
            else
                self.armorvalue = PC_SOLDIER_MAXARMOR;
        } else {
            self.ammo_rockets = PC_SOLDIER_INITAMMO_ROCKET;
            self.ammo_nails = PC_SOLDIER_INITAMMO_NAIL;
            self.ammo_shells = PC_SOLDIER_INITAMMO_SHOT;
            self.ammo_cells = PC_SOLDIER_INITAMMO_CELL;
            self.armortype = PC_SOLDIER_INITARMORTYPE;
            self.no_grenades_1 = min(PC_SOLDIER_GRENADE_INIT_1,role.gren1_limits[3]);
            self.no_grenades_2 = min(PC_SOLDIER_GRENADE_INIT_2,role.gren2_limits[3]);
            if (old_hp_armor)
                self.armorvalue = 100;
            else
                self.armorvalue = PC_SOLDIER_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 0;
        self.need_rockets = 1;
        self.need_cells = 0;

        self.maxammo_rockets = PC_SOLDIER_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_SOLDIER_MAXAMMO_NAIL;
        self.maxammo_shells = PC_SOLDIER_MAXAMMO_SHOT;
        self.maxammo_cells = PC_SOLDIER_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[3];
        self.max_grenades_2 = role.gren2_limits[3];

        self.tf_items = PC_SOLDIER_TF_ITEMS;

        self.armorclass = self.armorclass | PC_SOLDIER_INITARMORCLASS;
        self.armor_allowed = PC_SOLDIER_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 200;
        else
            self.maxarmor = PC_SOLDIER_MAXARMOR;
    } else if (self.playerclass == PC_DEMOMAN) {
        if (spawnfull) {
            self.ammo_rockets = PC_DEMOMAN_MAXAMMO_ROCKET;
            self.ammo_nails = PC_DEMOMAN_MAXAMMO_NAIL;
            self.ammo_shells = PC_DEMOMAN_MAXAMMO_SHOT;
            self.ammo_cells = PC_DEMOMAN_MAXAMMO_CELL;
            self.armortype = PC_DEMOMAN_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[4];
            self.no_grenades_2 = role.gren2_limits[4];
            if (old_hp_armor)
                self.armorvalue = 120;
            else
                self.armorvalue = PC_DEMOMAN_MAXARMOR;
        } else {
            self.ammo_rockets = PC_DEMOMAN_INITAMMO_ROCKET;
            self.ammo_nails = PC_DEMOMAN_INITAMMO_NAIL;
            self.ammo_shells = PC_DEMOMAN_INITAMMO_SHOT;
            self.ammo_cells = PC_DEMOMAN_INITAMMO_CELL;
            self.armortype = PC_DEMOMAN_INITARMORTYPE;
            self.no_grenades_1 = min(PC_DEMOMAN_GRENADE_INIT_1,role.gren1_limits[4]);
            self.no_grenades_2 = min(PC_DEMOMAN_GRENADE_INIT_2,role.gren2_limits[4]);
            if (old_hp_armor)
                self.armorvalue = 50;
            else
                self.armorvalue = PC_DEMOMAN_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 0;
        self.need_rockets = 1;
        self.need_cells = 0;

        self.maxammo_rockets = PC_DEMOMAN_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_DEMOMAN_MAXAMMO_NAIL;
        self.maxammo_shells = PC_DEMOMAN_MAXAMMO_SHOT;
        self.maxammo_cells = PC_DEMOMAN_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[4];
        self.max_grenades_2 = role.gren2_limits[4];

        self.tf_items = PC_DEMOMAN_TF_ITEMS;

        self.ammo_detpack = PC_DEMOMAN_INITAMMO_DETPACK;
        self.maxammo_detpack = PC_DEMOMAN_MAXAMMO_DETPACK;

        self.armorclass = self.armorclass | PC_DEMOMAN_INITARMORCLASS;
        self.armor_allowed = PC_DEMOMAN_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 120;
        else
            self.maxarmor = PC_DEMOMAN_MAXARMOR;
    } else if (self.playerclass == PC_MEDIC) {
        if (spawnfull) {
            self.ammo_rockets = PC_MEDIC_MAXAMMO_ROCKET;
            self.ammo_nails = PC_MEDIC_MAXAMMO_NAIL;
            self.ammo_shells = PC_MEDIC_MAXAMMO_SHOT;
            self.ammo_cells = PC_MEDIC_MAXAMMO_CELL;
            self.armortype = PC_MEDIC_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[5];
            self.no_grenades_2 = role.gren2_limits[5];
            if (old_hp_armor)
                self.armorvalue = 100;
            else
                self.armorvalue = PC_MEDIC_MAXARMOR;
        } else {
            self.ammo_rockets = PC_MEDIC_INITAMMO_ROCKET;
            self.ammo_nails = PC_MEDIC_INITAMMO_NAIL;
            self.ammo_shells = PC_MEDIC_INITAMMO_SHOT;
            self.ammo_cells = PC_MEDIC_INITAMMO_CELL;
            self.armortype = PC_MEDIC_INITARMORTYPE;
            self.no_grenades_1 = min(PC_MEDIC_GRENADE_INIT_1,role.gren1_limits[5]);
            self.no_grenades_2 = min(PC_MEDIC_GRENADE_INIT_2,role.gren2_limits[5]);
            if (old_hp_armor)
                self.armorvalue = 50;
            else
                self.armorvalue = PC_MEDIC_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 1;
        self.need_rockets = 0;
        self.need_cells = 0;

        self.maxammo_rockets = PC_MEDIC_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_MEDIC_MAXAMMO_NAIL;
        self.maxammo_shells = PC_MEDIC_MAXAMMO_SHOT;
        self.maxammo_cells = PC_MEDIC_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[5];
        self.max_grenades_2 = role.gren2_limits[5];

        self.tf_items = PC_MEDIC_TF_ITEMS;

        self.armorclass = self.armorclass | PC_MEDIC_INITARMORCLASS;
        self.armor_allowed = PC_MEDIC_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 100;
        else
            self.maxarmor = PC_MEDIC_MAXARMOR;

        self.ammo_medikit = PC_MEDIC_INITAMMO_MEDIKIT;
        self.maxammo_medikit = PC_MEDIC_MAXAMMO_MEDIKIT;

        te = spawn();
        te.nextthink = time + PC_MEDIC_REGEN_TIME;
        te.think = CF_Medic_Regenerate;
        te.owner = self;
        te.classname = "timer";

        te = spawn();
        te.nextthink = time + PC_MEDIC_CELL_REGEN_TIME;
        te.think = CF_Medic_RegenerateCells;
        te.owner = self;
        te.classname = "timer";

        te = spawn();
        te.nextthink = time + PC_MEDIC_AURA_HEAL_TIME;
        te.think = CF_Medic_AuraFindPlayers;
        te.owner = self;
        te.classname = "timer";
    } else if (self.playerclass == PC_HVYWEAP) {
        if (spawnfull) {
            self.ammo_rockets = PC_HVYWEAP_MAXAMMO_ROCKET;
            self.ammo_nails = PC_HVYWEAP_MAXAMMO_NAIL;
            self.ammo_shells = PC_HVYWEAP_MAXAMMO_SHOT;
            self.ammo_cells = PC_HVYWEAP_MAXAMMO_CELL;
            self.armortype = PC_HVYWEAP_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[6];
            self.no_grenades_2 = role.gren2_limits[6];

            if (old_hp_armor) {
                self.armorvalue = 300;
            } else {
                self.armorvalue = max_armor_hwguy;
            }

        } else {
            self.ammo_rockets = PC_HVYWEAP_INITAMMO_ROCKET;
            self.ammo_nails = PC_HVYWEAP_INITAMMO_NAIL;
            self.ammo_shells = PC_HVYWEAP_INITAMMO_SHOT;
            self.ammo_cells = PC_HVYWEAP_INITAMMO_CELL;
            self.armortype = PC_HVYWEAP_INITARMORTYPE;
            self.no_grenades_1 = min(PC_HVYWEAP_GRENADE_INIT_1,role.gren1_limits[6]);
            self.no_grenades_2 = min(PC_HVYWEAP_GRENADE_INIT_2,role.gren2_limits[6]);

            if (old_hp_armor)
                self.armorvalue = 150;
            else
                self.armorvalue = PC_HVYWEAP_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 0;
        self.need_rockets = 0;
        self.need_cells = 1;

        self.maxammo_rockets = PC_HVYWEAP_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_HVYWEAP_MAXAMMO_NAIL;
        self.maxammo_shells = PC_HVYWEAP_MAXAMMO_SHOT;
        self.maxammo_cells = PC_HVYWEAP_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[6];
        self.max_grenades_2 = role.gren2_limits[6];

        self.armorclass = self.armorclass | PC_HVYWEAP_INITARMORCLASS;
        self.armor_allowed = PC_HVYWEAP_MAXARMORTYPE;

        if (old_hp_armor) {
            self.maxarmor = 300;
        } else {
            self.maxarmor = max_armor_hwguy;
        }

    } else if (self.playerclass == PC_PYRO) {
        if (spawnfull) {
            self.ammo_rockets = PC_PYRO_MAXAMMO_ROCKET;
            self.ammo_nails = PC_PYRO_MAXAMMO_NAIL;
            self.ammo_shells = PC_PYRO_MAXAMMO_SHOT;
            self.ammo_cells = PC_PYRO_MAXAMMO_CELL;
            self.armortype = PC_PYRO_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[7];
            self.no_grenades_2 = role.gren2_limits[7];
            if (old_hp_armor)
                self.armorvalue = 150;
            else
                self.armorvalue = PC_PYRO_MAXARMOR;
        } else {
            self.ammo_rockets = PC_PYRO_INITAMMO_ROCKET;
            self.ammo_nails = PC_PYRO_INITAMMO_NAIL;
            self.ammo_shells = PC_PYRO_INITAMMO_SHOT;
            self.ammo_cells = PC_PYRO_INITAMMO_CELL;
            self.armortype = PC_PYRO_INITARMORTYPE;
            self.no_grenades_1 = min(PC_PYRO_GRENADE_INIT_1,role.gren1_limits[7]);
            self.no_grenades_2 = min(PC_PYRO_GRENADE_INIT_2,role.gren2_limits[7]);
            if (old_hp_armor)
                self.armorvalue = 50;
            else
                self.armorvalue = PC_PYRO_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 0;
        self.need_rockets = 1;
        self.need_cells = 1;

        self.maxammo_rockets = PC_PYRO_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_PYRO_MAXAMMO_NAIL;
        self.maxammo_shells = PC_PYRO_MAXAMMO_SHOT;
        self.maxammo_cells = PC_PYRO_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[7];
        self.max_grenades_2 = role.gren2_limits[7];

        self.armorclass = self.armorclass | PC_PYRO_INITARMORCLASS;
        self.armor_allowed = PC_PYRO_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 150;
        else
            self.maxarmor = PC_PYRO_MAXARMOR;
    } else if (self.playerclass == PC_CIVILIAN) {
        if (spawnfull) {
            self.ammo_rockets = PC_CIVILIAN_MAXAMMO_ROCKET;
            self.ammo_nails = PC_CIVILIAN_MAXAMMO_NAIL;
            self.ammo_shells = PC_CIVILIAN_MAXAMMO_SHOT;
            self.ammo_cells = PC_CIVILIAN_MAXAMMO_CELL;
            self.armortype = PC_CIVILIAN_MAXARMORTYPE;
            self.no_grenades_1 = PC_CIVILIAN_GRENADE_MAX_1;
            self.no_grenades_2 = PC_CIVILIAN_GRENADE_MAX_2;
            if (old_hp_armor)
                self.armorvalue = 0;
            else
                self.armorvalue = PC_CIVILIAN_MAXARMOR;
        } else {
            self.ammo_rockets = PC_CIVILIAN_INITAMMO_ROCKET;
            self.ammo_nails = PC_CIVILIAN_INITAMMO_NAIL;
            self.ammo_shells = PC_CIVILIAN_INITAMMO_SHOT;
            self.ammo_cells = PC_CIVILIAN_INITAMMO_CELL;
            self.armortype = PC_CIVILIAN_INITARMORTYPE;
            self.no_grenades_1 = PC_CIVILIAN_GRENADE_INIT_1;
            self.no_grenades_2 = PC_CIVILIAN_GRENADE_INIT_2;
            if (old_hp_armor)
                self.armorvalue = 0;
            else
                self.armorvalue = PC_CIVILIAN_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 0;
        self.need_nails = 0;
        self.need_rockets = 0;
        self.need_cells = 0;

        self.maxammo_rockets = PC_CIVILIAN_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_CIVILIAN_MAXAMMO_NAIL;
        self.maxammo_shells = PC_CIVILIAN_MAXAMMO_SHOT;
        self.maxammo_cells = PC_CIVILIAN_MAXAMMO_CELL;
        self.max_grenades_1 = PC_CIVILIAN_GRENADE_MAX_1;
        self.max_grenades_2 = PC_CIVILIAN_GRENADE_MAX_2;

        self.tf_items = PC_CIVILIAN_TF_ITEMS;

        self.armorclass = self.armorclass | PC_CIVILIAN_INITARMORCLASS;
        self.armor_allowed = PC_CIVILIAN_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 0;
        else
            self.maxarmor = PC_CIVILIAN_MAXARMOR;
    } else if (self.playerclass == PC_SPY) {
        if (spawnfull) {
            self.ammo_rockets = PC_SPY_MAXAMMO_ROCKET;
            self.ammo_nails = PC_SPY_MAXAMMO_NAIL;
            self.ammo_shells = PC_SPY_MAXAMMO_SHOT;
            self.ammo_cells = PC_SPY_MAXAMMO_CELL;
            self.armortype = PC_SPY_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[8];
            self.no_grenades_2 = role.gren2_limits[8];

            if (old_hp_armor)
                self.armorvalue = 100;
            else
                self.armorvalue = PC_SPY_MAXARMOR;
        } else {
            self.ammo_rockets = PC_SPY_INITAMMO_ROCKET;
            self.ammo_nails = PC_SPY_INITAMMO_NAIL;
            self.ammo_shells = PC_SPY_INITAMMO_SHOT;
            self.ammo_cells = PC_SPY_INITAMMO_CELL;
            self.armortype = PC_SPY_INITARMORTYPE;
            self.no_grenades_1 = min(PC_SPY_GRENADE_INIT_1,role.gren1_limits[8]);
            self.no_grenades_2 = min(PC_SPY_GRENADE_INIT_2,role.gren2_limits[8]);

            if (old_hp_armor)
                self.armorvalue = 25;
            else
                self.armorvalue = PC_SPY_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 1;
        self.need_rockets = 0;
        self.need_cells = 0;

        self.maxammo_rockets = PC_SPY_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_SPY_MAXAMMO_NAIL;
        self.maxammo_shells = PC_SPY_MAXAMMO_SHOT;
        self.maxammo_cells = PC_SPY_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[8];
        self.max_grenades_2 = role.gren2_limits[8];
        
        self.tf_items = PC_SPY_TF_ITEMS;

        self.armorclass = self.armorclass | PC_SPY_INITARMORCLASS;
        self.armor_allowed = PC_SPY_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 100;
        else
            self.maxarmor = PC_SPY_MAXARMOR;

    } else if (self.playerclass == PC_ENGINEER) {
        if (spawnfull) {
            self.ammo_rockets = PC_ENGINEER_MAXAMMO_ROCKET;
            self.ammo_nails = PC_ENGINEER_MAXAMMO_NAIL;
            self.ammo_shells = PC_ENGINEER_MAXAMMO_SHOT;
            self.ammo_cells = PC_ENGINEER_MAXAMMO_CELL;
            self.armortype = PC_ENGINEER_MAXARMORTYPE;
            self.no_grenades_1 = role.gren1_limits[9];
            self.no_grenades_2 = role.gren2_limits[9];

            if (old_hp_armor)
                self.armorvalue = 50;
            else
                self.armorvalue = PC_ENGINEER_MAXARMOR;
        } else {
            self.ammo_rockets = PC_ENGINEER_INITAMMO_ROCKET;
            self.ammo_nails = PC_ENGINEER_INITAMMO_NAIL;
            self.ammo_shells = PC_ENGINEER_INITAMMO_SHOT;
            self.ammo_cells = PC_ENGINEER_INITAMMO_CELL;
            self.armortype = PC_ENGINEER_INITARMORTYPE;
            self.no_grenades_1 = min(PC_ENGINEER_GRENADE_INIT_1,role.gren1_limits[9]);
            self.no_grenades_2 = min(PC_ENGINEER_GRENADE_INIT_2,role.gren2_limits[9]);
            if (old_hp_armor)
                self.armorvalue = 25;
            else
                self.armorvalue = PC_ENGINEER_INITARMOR;
        }

        // dispenser needs
        self.need_shells = 1;
        self.need_nails = 1;
        self.need_rockets = 1;
        self.need_cells = 1;

        self.maxammo_rockets = PC_ENGINEER_MAXAMMO_ROCKET;
        self.maxammo_nails = PC_ENGINEER_MAXAMMO_NAIL;
        self.maxammo_shells = PC_ENGINEER_MAXAMMO_SHOT;
        self.maxammo_cells = PC_ENGINEER_MAXAMMO_CELL;
        self.max_grenades_1 = role.gren1_limits[9];
        self.max_grenades_2 = role.gren2_limits[9];

        self.tf_items = PC_ENGINEER_TF_ITEMS;

        self.armorclass = self.armorclass | PC_ENGINEER_INITARMORCLASS;
        self.armor_allowed = PC_ENGINEER_MAXARMORTYPE;
        if (old_hp_armor)
            self.maxarmor = 50;
        else
            self.maxarmor = PC_ENGINEER_MAXARMOR;

    } else if (self.playerclass == PC_UNDEFINED) {
        self.ammo_rockets = 0;
        self.ammo_nails = 0;
        self.ammo_shells = 0;
        self.ammo_cells = 0;

        self.no_grenades_1 = 0;
        self.no_grenades_2 = 0;
        self.max_grenades_1 = 0;
        self.max_grenades_2 = 0;

        self.armorclass = 0;
        self.armortype = 0;
        self.armorvalue = 0;
        self.weapon = 0;
        self.current_slot = SlotNull;

        self.flags = FL_CLIENT | FL_NOTARGET;
        self.waterlevel = 3;
        self.takedamage = DAMAGE_NO;
        self.solid = SOLID_NOT;
        self.movetype = MOVETYPE_NOCLIP;

        self.model = string_null;
        self.mdl = string_null;
        self.modelindex = 0;
        self.weaponmodel = string_null;
        modelindex_player = 0;

        setmodel(self, string_null);
    }
    if(duelmode && !duel_all_grens) {
        //unless duel_all_grens is set, remove all secondary grens except emps
        if(self.playerclass != PC_ENGINEER) {
            self.no_grenades_2 = 0;
        }
    }

    if (self.armortype >= 0.8)
        self.items = self.items | IT_ARMOR3;
    else if (self.armortype >= 0.6)
        self.items = self.items | IT_ARMOR2;
    else if (self.armortype >= 0.3)
        self.items = self.items | IT_ARMOR1;

    if (self.last_playerclass != self.playerclass)
        W_ChangeToBestWeapon();

    // After the class defaults above, so the pug table wins.  No-op otherwise.
    Pug_ApplyClassOverrides(self);

    W_UpdateCurrentWeapon(self);
    self.last_playerclass = self.playerclass;
};

float (entity Retriever, float AmmoType) TeamFortress_GetMaxAmmo = {
    if (AmmoType == IT_SHELLS)
        return Retriever.maxammo_shells;
    else if (AmmoType == IT_NAILS)
        return Retriever.maxammo_nails;
    else if (AmmoType == IT_CELLS)
        return Retriever.maxammo_cells;
    else if (AmmoType == IT_ROCKETS)
        return Retriever.maxammo_rockets;
    else if (AmmoType == WEAP_MEDIKIT)
        return Retriever.maxammo_medikit;
    else if (AmmoType == WEAP_DETPACK)
        return Retriever.maxammo_detpack;

    dprint("Error in TeamFortress_GetMaxAmmo()\n");
    dprint("Invalid ammo type passed.\n");
    return (0);
};

float (entity Retriever, float WeaponType) TeamFortress_CanGetWeapon = {
    if (Retriever.items & WeaponType)
        return TRUE;

    return FALSE;
};

void (entity Player, float Armorclass) TeamFortress_DescribeArmor = {
    if (Armorclass == 0)
        return;

    if (Armorclass & AT_SAVEFIRE)
        sprint(Player, PRINT_HIGH, "Asbestos ");
    if (Armorclass & AT_SAVENAIL)
        sprint(Player, PRINT_HIGH, "Wooden ");
    if (Armorclass & AT_SAVEEXPLOSION)
        sprint(Player, PRINT_HIGH, "Blast ");
    if (Armorclass & AT_SAVEELECTRICITY)
        sprint(Player, PRINT_HIGH, "Shockproof ");
    if (Armorclass & AT_SAVESHOT)
        sprint(Player, PRINT_HIGH, "Kevlar ");

    sprint(Player, PRINT_HIGH, "armor\n");
};

void (entity Retriever, entity Items) TeamFortress_AddBackpackItems = {
    return;
};

string(float pc) TeamFortress_GetClassName =
{
    if (pc == PC_SCOUT)
        return "Scout";
    else if (pc == PC_SNIPER)
        return "Sniper";
    else if (pc == PC_SOLDIER)
        return "Soldier";
    else if (pc == PC_DEMOMAN)
        return "Demolitions Man";
    else if (pc == PC_MEDIC)
        return "Combat Medic";
    else if (pc == PC_HVYWEAP)
        return "Heavy Weapons Guy";
    else if (pc == PC_PYRO)
        return "Pyro";
    else if (pc == PC_SPY)
        return "Spy";
    else if (pc == PC_ENGINEER)
        return "Engineer";
    else if (pc == PC_CIVILIAN)
        return "Civilian";
    else if (pc == PC_UNDEFINED)
        return "Observer";
    else if (pc == PC_RANDOM)
        return "Random Playerclass";

    return "Unknown";
};

void (entity Viewer, float pc, float rpc) TeamFortress_PrintClassName = {
    local string st;

    st = TeamFortress_GetClassName(pc);
    sprint(Viewer, PRINT_HIGH, st);

    if (rpc != 0)
        sprint(Viewer, PRINT_HIGH, " (random)");

    sprint(Viewer, PRINT_HIGH, "\n");
};

void () TeamFortress_StartTimers = {
    local entity timer;

    // start autoid timer
    timer = spawn();
    timer.nextthink = time + 0.3;
    timer.think = ThinkAutoId;
    timer.owner = self;
    timer.classname = "aitimer";
}

void () TeamFortress_RemoveTimers = {
    local entity te;

    self.leg_damage = 0;
    self.is_undercover = SPY_NO_DISGUISE;
    RemoveConc(self);

    if (self.is_building && engineer_move) {
        TeamFortress_EngineerBuildStop();
    }

    self.is_building = Eng_NotBuilding;
    self.building = world;
    if (self.tfstate & TFSTATE_AIMING) {
        self.tfstate &= ~TFSTATE_AIMING;
        self.heat = 0;
    }
    if (self.tfstate & TFSTATE_INFECTED)
        self.tfstate = self.tfstate - (self.tfstate & TFSTATE_INFECTED);
    if (self.tfstate & TFSTATE_HALLUCINATING)
        self.tfstate =
            self.tfstate - (self.tfstate & TFSTATE_HALLUCINATING);

    te = find(world, classname, "timer");
    while (te != world) {
        if (te.owner == self) {
            dremove(te);
            te = find(world, classname, "timer");
        } else
            te = find(te, classname, "timer");
    }

    RemoveAutoIdTimer();
    RemovePrimeTimers();
    self.StatusGrenTime = 0;
    Status_Refresh(self);

    te = find(world, classname, "item_tfgoal");
    while (te) {
        if (te.owner == self) {
            if (!(te.goal_activation & TFGI_KEEP) ||
                (self.has_disconnected == 1)) {
                tfgoalitem_RemoveFromPlayer(te, self, 0);
            }
            if (CTF_Map == 1) {
                if (te.goal_no == 1) {
                    bprint(PRINT_HIGH, self.netname,
                           Q" \stook\s the \sblue\s flag!\n");
                } else if (te.goal_no == 2) {
                    bprint(PRINT_HIGH, self.netname,
                           Q" \stook\s the \sred\s flag!\n");
                }
            }
        }
        te = find(te, classname, "item_tfgoal");
    }

    te = find(world, classname, "detpack");
    while (te) {
        if ((te.is_disarming) && (te.enemy == self))
            te.is_disarming = FALSE;
        te = find(te, classname, "detpack");
    }

    TeamFortress_DetonatePipebombs(1);
    if (self.has_disconnected == 1) {
        te = find(world, classname, "grenade");
        while (te) {
            if ((te.owner == self) && (te.model == "progs/caltrop.mdl")) {
                dremove(te);
                te = find(world, classname, "grenade");
            } else
                te = find(te, classname, "grenade");
        }
    }
    if (old_grens == 1) {
        stuffcmd(self, "v_cshift; wait; bf\n");
        self.FlashTime = 0;
    }
    self.item_list = 0;
    Menu_Close(self);
    self.impulse = 0;
};

void (float Suicided) TeamFortress_SetupRespawn = {
    local float restime;
    local string db;

    if (self.respawn_time > time)
        return;

    if (toggleflags & TFLAG_RESPAWNDELAY)
        restime = GetTeamRole(self.team_no).respawn_delay_time;
    else
        restime = 0;

    if (!cb_prematch && !votemode) {
        if (Suicided) {
            if (self.lives > 0)
                self.lives = self.lives - 1;

            if (!allowpracspawns)
                restime = restime + 5;
        }
    }

    if (cb_prematch) {
        if (self.lives > 0)
            self.lives = self.lives - 1;

        if (self.lives != -1) {
            if (self.lives == 0) {
                sprint(self, PRINT_HIGH,
                       "No lives left, returning to observer mode\n");
                self.playerclass = PC_UNDEFINED;
                self.tfstate =
                    self.tfstate - (self.tfstate & TFSTATE_RANDOMPC);
                self.movetype = MOVETYPE_NOCLIP;
                self.solid = SOLID_NOT;

                self.model = "";
                self.mdl = "";
                self.velocity = '0 0 0';
                self.avelocity = '0 0 0';

                self.enemy = world;
                setmodel(self, "");
                return;
            }
            if (self.lives == 1)
                sprint(self, PRINT_HIGH, "Last life\n");
            else {
                db = ftos(self.lives);
                sprint(self, PRINT_HIGH, db, " lives left\n");
            }
        }
    }
    self.respawn_time = time + restime;
    if (restime > 3 && !duelmode) {
        db = ftos(restime);
        sprint(self, PRINT_HIGH, db, " seconds till respawn\n");
    }
};

void () TeamFortress_CheckClassStats = {
    // Check armor
    if (self.armortype > self.armor_allowed)
        self.armortype = self.armor_allowed;
    if (self.armorvalue > self.maxarmor)
        self.armorvalue = self.maxarmor;
    if (self.armortype < 0)
        self.armortype = 0;
    if (self.armorvalue < 0)
        self.armorvalue = 0;

    // Check ammo
    if (self.ammo_shells > TeamFortress_GetMaxAmmo(self, IT_SHELLS))
        self.ammo_shells = TeamFortress_GetMaxAmmo(self, IT_SHELLS);
    if (self.ammo_shells < 0)
        self.ammo_shells = 0;
    if (self.ammo_nails > TeamFortress_GetMaxAmmo(self, IT_NAILS))
        self.ammo_nails = TeamFortress_GetMaxAmmo(self, IT_NAILS);
    if (self.ammo_nails < 0)
        self.ammo_nails = 0;
    if (self.ammo_rockets > TeamFortress_GetMaxAmmo(self, IT_ROCKETS))
        self.ammo_rockets = TeamFortress_GetMaxAmmo(self, IT_ROCKETS);
    if (self.ammo_rockets < 0)
        self.ammo_rockets = 0;
    if (self.ammo_cells > TeamFortress_GetMaxAmmo(self, IT_CELLS))
        self.ammo_cells = TeamFortress_GetMaxAmmo(self, IT_CELLS);
    if (self.ammo_cells < 0)
        self.ammo_cells = 0;
    if (self.ammo_medikit > TeamFortress_GetMaxAmmo(self, WEAP_MEDIKIT))
        self.ammo_medikit = TeamFortress_GetMaxAmmo(self, WEAP_MEDIKIT);
    if (self.ammo_medikit < 0)
        self.ammo_medikit = 0;
    if (self.ammo_detpack > TeamFortress_GetMaxAmmo(self, WEAP_DETPACK))
        self.ammo_detpack = TeamFortress_GetMaxAmmo(self, WEAP_DETPACK);
    if (self.ammo_detpack < 0)
        self.ammo_detpack = 0;

    // Check Grenades
    if (self.no_grenades_1 < 0)
        self.no_grenades_1 = 0;
    if (self.no_grenades_2 < 0)
        self.no_grenades_2 = 0;

    // Check health
    if ((self.health > self.max_health) && !(self.items & IT_SUPERHEALTH))
        TF_T_Damage(self, world, world, self.max_health - self.health, 0,
                    TF_TD_NOSOUND);
    if (self.health < 0)
        T_Heal(self, self.health - self.health, 0);

    // Update armor picture
    self.items =
        self.items - (self.items & (IT_ARMOR1 | IT_ARMOR2 | IT_ARMOR3));
    if (self.armortype >= 0.8)
        self.items = self.items | IT_ARMOR3;
    else if (self.armortype >= 0.6)
        self.items = self.items | IT_ARMOR2;
    else if (self.armortype >= 0.3)
        self.items = self.items | IT_ARMOR1;
};

void (float type, float ammo) TeamFortress_DropAmmo = {
    //local float ammo;
    //ammo = 0;

    if (type == 1) {
        if(!ammo) ammo = DROP_SHELLS;
        if (self.ammo_shells < ammo) {
            if (self.playerclass == PC_ENGINEER) {
                if ((self.ammo_cells / AMMO_COST_SHELLS) >=
                    (ammo - self.ammo_shells)) {
                    sprint(self, PRINT_HIGH, "You make some shells\n");
                    self.ammo_cells =
                        self.ammo_cells - (ammo -
                                           self.ammo_shells) *
                        AMMO_COST_SHELLS;
                    self.ammo_shells = ammo;
                }
            }
            if (self.ammo_shells < ammo)
                return;
        }
        self.ammo_shells = self.ammo_shells - ammo;
    } else if (type == 2) {
        if(!ammo) ammo = DROP_NAILS;
        if (self.ammo_nails < ammo) {
            if (self.playerclass == PC_ENGINEER) {
                if ((self.ammo_cells / AMMO_COST_NAILS) >=
                    (ammo - self.ammo_nails)) {
                    sprint(self, PRINT_HIGH, "You make some nails\n");
                    self.ammo_cells =
                        self.ammo_cells - (ammo -
                                           self.ammo_nails) *
                        AMMO_COST_NAILS;
                    self.ammo_nails = ammo;
                }
            }
            if (self.ammo_nails < ammo)
                return;
        }
        self.ammo_nails = self.ammo_nails - ammo;
    } else if (type == 3) {
        if(!ammo) ammo = DROP_ROCKETS;
        if (self.ammo_rockets < ammo) {
            if (self.playerclass == PC_ENGINEER) {
                if ((self.ammo_cells / AMMO_COST_ROCKETS) >=
                    (ammo - self.ammo_rockets)) {
                    sprint(self, PRINT_HIGH, "You make some rockets\n");
                    self.ammo_cells =
                        self.ammo_cells - (ammo -
                                           self.ammo_rockets) *
                        AMMO_COST_ROCKETS;
                    self.ammo_rockets = ammo;
                }
            }
            if (self.ammo_rockets < ammo)
                return;
        }
        self.ammo_rockets = self.ammo_rockets - ammo;
    } else if (type == 4) {
        if(!ammo) ammo = DROP_CELLS;
        if (self.ammo_cells < ammo) {
            if (self.playerclass == PC_ENGINEER) {
                if ((self.ammo_cells / AMMO_COST_CELLS) >=
                    (ammo - self.ammo_cells)) {
                    sprint(self, PRINT_HIGH, "You make some cells\n");
                    self.ammo_cells =
                        self.ammo_cells - (ammo -
                                           self.ammo_cells) *
                        AMMO_COST_CELLS;
                    self.ammo_cells = ammo;
                }
            }
            if (self.ammo_cells < ammo)
                return;
        }
        self.ammo_cells = self.ammo_cells - ammo;
    }
    newmis = spawn();
    newmis.aflag = ammo;
    newmis.weapon = type;
    if (newmis.weapon == 1)
        newmis.ammo_shells = ammo;
    else if (newmis.weapon == 2)
        newmis.ammo_nails = ammo;
    else if (newmis.weapon == 3)
        newmis.ammo_rockets = ammo;
    else if (newmis.weapon == 4)
        newmis.ammo_cells = ammo;
    newmis.dropped_by = self;
    newmis.dropped_at = time;
    newmis.movetype = 6;
    newmis.solid = 1;
    newmis.classname = "ammobox";
    newmis.team_no = self.team_no;
    makevectors(self.v_angle);
    if (self.v_angle_x) {
        newmis.velocity = v_forward * 400 + v_up * 200;
    } else {
        newmis.velocity = v_forward * 400;
        newmis.velocity_z = 200;
    }
    newmis.avelocity = '0 300 0';
    setsize(newmis, '-16 -16 0', '16 16 56');
    setorigin(newmis, self.origin);
    newmis.nextthink = time + 30;
    newmis.think = SUB_Remove;
    newmis.touch = TeamFortress_AmmoboxTouch;
    newmis.skin = type - 1;

    FO_SetModel(newmis, "progs/ammobox.mdl");
};

void () TeamFortress_AmmoboxTouch = {
    local float took;
    local string quantity;

    took = 0;
    if ((other == self.dropped_by) && (time < (self.dropped_at + 2)))
        return;
    if ((other.tfstate & TFSTATE_CANT_MOVE) || (other.tfstate & TFSTATE_AIMING))
        return;
    if (other.classname != "player")
        return;
    if (other.health <= 0)
        return;
    if (other.nopickup == self)
        return;

    if (self.weapon == 0) {
        if (discammo_pickup) {
            other.ammo_shells = other.ammo_shells + self.ammo_shells;
            other.ammo_nails = other.ammo_nails + self.ammo_nails;
            other.ammo_rockets = other.ammo_rockets + self.ammo_rockets;
            other.ammo_cells = other.ammo_cells + self.ammo_cells;
            dremove(self);
            bound_other_ammo(other);
            FO_Sound(other, CHAN_AUTO, "weapons/lock4.wav", 1, 1);
            stuffcmd(other, "bf\n");
            self = other;
            return;
        } else if ((other.playerclass == PC_SCOUT)
                    || (other.playerclass == PC_ENGINEER)) {
            if (!(self.ammo_shells + self.ammo_nails + self.ammo_cells)) {
                other.nopickup = self;
                return;
            }
            other.ammo_shells = other.ammo_shells + self.ammo_shells;
            self.ammo_shells = 0;
            other.ammo_nails = other.ammo_nails + self.ammo_nails;
            self.ammo_nails = 0;
            other.ammo_cells = other.ammo_cells + self.ammo_cells;
            self.ammo_cells = 0;
        } else if ((other.playerclass == PC_SNIPER)
                    || (other.playerclass == PC_SPY)
                    || (other.playerclass == PC_MEDIC)) {
            if (!(self.ammo_shells + self.ammo_nails)) {
                other.nopickup = self;
                return;
            }
            other.ammo_shells = other.ammo_shells + self.ammo_shells;
            self.ammo_shells = 0;
            other.ammo_nails = other.ammo_nails + self.ammo_nails;
            self.ammo_nails = 0;
        } else if ((other.playerclass == PC_SOLDIER)
                    || (other.playerclass == PC_DEMOMAN)) {
            if (!(self.ammo_shells + self.ammo_rockets)) {
                other.nopickup = self;
                return;
            }
            other.ammo_shells = other.ammo_shells + self.ammo_shells;
            self.ammo_shells = 0;
            other.ammo_rockets = other.ammo_rockets + self.ammo_rockets;
            self.ammo_rockets = 0;
        } else if (other.playerclass == PC_HVYWEAP) {
            if (!(self.ammo_shells + self.ammo_cells)) {
                other.nopickup = self;
                return;
            }
            other.ammo_shells = other.ammo_shells + self.ammo_shells;
            self.ammo_shells = 0;
            other.ammo_cells = other.ammo_cells + self.ammo_cells;
            self.ammo_cells = 0;
        } else if (other.playerclass == PC_PYRO) {
            if (!(self.ammo_shells + self.ammo_rockets + self.ammo_cells)) {
                other.nopickup = self;
                return;
            }
            other.ammo_shells = other.ammo_shells + self.ammo_shells;
            self.ammo_shells = 0;
            other.ammo_rockets = other.ammo_rockets + self.ammo_rockets;
            self.ammo_rockets = 0;
            other.ammo_cells = other.ammo_cells + self.ammo_cells;
            self.ammo_cells = 0;
        }
        other.nopickup = self;
        if (!(self.ammo_shells + self.ammo_nails + self.ammo_rockets + self.ammo_cells))
            dremove(self);
    } else {
        if (self.weapon == 1) {
            if (other.ammo_shells >= TeamFortress_GetMaxAmmo(other, 256))
                return;
            other.ammo_shells = other.ammo_shells + self.aflag;
            self.netname = "shells";
        } else if (self.weapon == 2) {
            if (other.ammo_nails >= TeamFortress_GetMaxAmmo(other, 512))
                return;
            other.ammo_nails = other.ammo_nails + self.aflag;
            self.netname = "nails";
        } else if (self.weapon == 3) {
            if (other.ammo_rockets >= TeamFortress_GetMaxAmmo(other, 1024))
                return;
            other.ammo_rockets = other.ammo_rockets + self.aflag;
            self.netname = "rockets";
        } else if (self.weapon == 4) {
            if (other.ammo_cells >= TeamFortress_GetMaxAmmo(other, 2048))
                return;
            other.ammo_cells = other.ammo_cells + self.aflag;
            self.netname = "cells";
        }
        quantity = ftos(self.aflag);
        sprint(other, PRINT_LOW, "You picked up ", quantity, " ", self.netname, "\n");
        dremove(self);
    }
    bound_other_ammo(other);
    FO_Sound(other, CHAN_ITEM, "weapons/lock4.wav", 1, 1);
    stuffcmd(other, "bf\n");
    self = other;
};

void () TeamFortress_ExplodePerson = {
    entity te;
    // Taken before the trace below clears it.  Reading it further down left
    // blast_cmd_due at zero and the command-driven blast never ran at all.
    float blast_due_cmd = gren_release_fuse;
    int gtype = self.fpp.gren_type;
    FO_GrenInfo* gdesc = FO_GrenDesc(gtype);

    // Which command a held grenade materialises on.  Both sides anchor it to
    // the same instant -- heat, sent to the client as primed_gren_exp -- but
    // the client spawns it on the command whose chain clock reaches that
    // instant and we spawn it from a think, in the physics phase between two
    // commands.  One command of the holder's travel is the whole of the gap
    // between the two copies.
    // org is where it is actually placed -- stepped back to the fuse instant --
    // so it can be read against the client's line rather than against a
    // different quantity that happens to look similar.
    rj_trace("S: gren-held t=%.3f seq=%.0f clk=%.4f fuse=%.4f org=%v\n",
             time, self.owner.cmd_sequence, self.owner.cmd_clock, gren_release_fuse,
             gren_release_have_org ? gren_release_org : self.owner.origin);
    self.owner.rj_cmd_trace_until = RealTime() + 0.16;

    self.owner.tfstate &= ~TFSTATE_GREN_MASK_ALL;
    // Both routes fire at the same world instant, so which wins is decided by
    // whether this player's packet arrived before physics -- and both winning
    // is double damage.  Whoever gets here owns it.
    self.owner.primed_gren_exp = 0;
    self.owner.last_prime = 0;
    self.owner.grenade_timer = world;
    KickPlayer(-2, self.owner);

    entity proj = FOProj_Create(FPP_HANDGRENADE);
    proj.movetype = MOVETYPE_BOUNCE;
    proj.solid = SOLID_BBOX;
    proj.classname = "grenade";
    proj.team_no = self.owner.team_no;
    proj.owner = self.owner;
    proj.velocity = '0 0 0';
    proj.angles = vectoangles(proj.velocity);
    proj.think = SUB_Null;
    float expires = time + 0.1;  // Server generated, no client time here.
    // Grace, so the command-driven blast gets first refusal.
    //
    // blast_cmd_due is expires_at plus this player's skew, and the chain
    // reaches that value at world time expires_at -- the very instant this
    // think fires.  But the chain only moves at command boundaries, so the
    // first command at or past the due runs at expires_at or later and the
    // think beats it: five held grenades in six blew up from here rather than
    // from a command, which is the whole point of the exercise missed.
    proj.nextthink = expires +
                     (blast_due_cmd ? GrenBlastGrace(self.owner) : SERVER_FRAME_DT);

    if (self.weapon == GREN_FLARE) {
        sprint(self.owner, PRINT_HIGH, "Flare lit\n");
        te = spawn();
        te.touch = SUB_Null;
        te.think = RemoveFlare;
        te.nextthink = time + 25;
        te.owner = self.owner;
        te.solid = 0;
        self.owner.effects = self.owner.effects | EF_BRIGHTLIGHT;
        dremove(self);
        dremove(proj);
        return;
    }

    stg_table_entry* ste = FO_GrenStg(gtype);
    if (!ste) {
        dremove(proj);
        return;
    }

    proj.fpp.gren_type = gtype;
    proj.fpp.flags |= FPF_NO_REWIND;
    proj.fpp.expires_at = expires;
    proj.skin = gdesc->skin;
    proj.avelocity = gdesc->avelocity;
    proj.touch = ste->touch;
    proj.think = ste->think;
    // The blast, on the holder's own clock.  Its think stays armed as the
    // backstop, but a command gets there first -- and that is the point: a
    // knock queued from a think is racing the chain, which can have leapt past
    // the due in a burst before the entry exists.  Queued from inside a command
    // the due is one lead beyond the clock we are standing on, so the command
    // the client picks cannot already have run.
    // Same rule as the thrown path: the command-driven blast runs
    // FO_T_GrenExplode, so only a grenade whose own think is that may be
    // claimed by it.
    if (ste->think != FO_T_GrenExplode)
        blast_due_cmd = 0;
    proj.blast_cmd_due = blast_due_cmd ? blast_due_cmd + 0.1 : 0;
    if (proj.blast_cmd_due) {
        proj.gren_next = self.owner.held_gren;
        self.owner.held_gren = proj;
    }

    setorigin(proj, gren_release_have_org ? gren_release_org : self.owner.origin);
    FOProj_Finalize(proj);

    if ((self.owner.playerclass == PC_SCOUT) && (self.weapon != 10))
        bprint(PRINT_MEDIUM, "No ", self.owner.netname,
                ", swallowing the grenade isn't very effective!\n");
    else if (self.owner.playerclass == PC_SNIPER)
        bprint(PRINT_MEDIUM, "Well ", self.owner.netname,
                ", don't quit your day job!\n");
    else if (self.owner.playerclass == PC_SOLDIER)
        bprint(PRINT_MEDIUM, "Ummm, ", self.owner.netname,
                ", you're supposed to THROW the grenade!\n");
    else if (self.owner.playerclass == PC_DEMOMAN)
        bprint(PRINT_MEDIUM, "Ack! ", self.owner.netname,
                "! The grenade is your friend for another reason!\n");
    else if (self.owner.playerclass == PC_MEDIC) {
        bprint(PRINT_MEDIUM, "No ", self.owner.netname,
                "! Assist your own suicide some other time!\n");
    }
    else if (self.owner.playerclass == PC_HVYWEAP)
        bprint(PRINT_MEDIUM, "Hey ", self.owner.netname,
                ", you're not THAT heavy!\n");
    else if (self.owner.playerclass == PC_PYRO)
        bprint(PRINT_MEDIUM, "Yes ", self.owner.netname,
                ", the grenade does explode on '3'!\n");
    else if (self.owner.playerclass == PC_SPY)
        bprint(PRINT_MEDIUM, "You do realize ", self.owner.netname,
                ", you can blow your cover in easier ways!\n");
    else if (self.owner.playerclass == PC_ENGINEER)
        bprint(PRINT_MEDIUM, "Hey ", self.owner.netname,
                ", study grenade dynamics on your own time!\n");
    else
        bprint(PRINT_MEDIUM, "No ", self.owner.netname,
                ", throw the grenade, not the pin!\n");

    dremove(self);
};

void () TeamFortress_DisplayDetectionItems = {
    local entity tfdet;
    local entity te;
    te = world;

    tfdet = find(world, classname, "info_tfdetect");
    if (!tfdet)
        return;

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

        if (te)
        {
            sprint(self, PRINT_HIGH, strcat(GetItemStatus(self, te, t), "\n"));
        }
        else
        {
            sprint(self, PRINT_HIGH, "Item is missing\n");
        }
    }
};

void (string halias, float himpulse1, float himpulse2) TeamFortress_Alias = {
    local string imp;

    stuffcmd(self, "alias ");
    stuffcmd(self, halias);
    stuffcmd(self, " \"impulse ");
    imp = ftos(himpulse1);
    stuffcmd(self, imp);

    if (himpulse2 != 0) {
        stuffcmd(self, ";wait; impulse ");
        imp = ftos(himpulse2);
        stuffcmd(self, imp);
    }
    stuffcmd(self, "\"\n");
};

void (string halias, string commands) TeamFortress_AliasString = {
    stuffcmd(self, "alias ");
    stuffcmd(self, halias);
    stuffcmd(self, " \"");
    stuffcmd(self, commands);
    stuffcmd(self, "\"\n");
};

void () TeamFortress_CheckforCheats = {
    local float tf;
    local float pf;
    local vector vplf;
    local vector vf;

    self.nextthink = time + 2;
    if (self.owner.immune_to_check > time)
        return;
    if (self.owner.deadflag)
        return;
    if (!(self.owner.flags & 512) || (self.velocity_z != 0))
        return;

    vplf = self.owner.velocity;
    makevectors(self.owner.angles);
    vf = v_forward;
    vf_z = 0;
    vf = normalize(vf);
    tf = vplf_x * vf_x + vplf_y * vf_y;
    pf = self.owner.maxspeed + 100;

    if ((self.owner.tfstate & TFSTATE_CANT_MOVE) && (tf > 20)) {
        self.nextthink = time + 0.5;
        self.owner.cheat_level = self.owner.cheat_level + 600;
    }
    if (tf > pf) {
        pf = pf + 100;
        if (tf > pf) {
            self.nextthink = time + 2;
            self.owner.cheat_level = self.owner.cheat_level + 300;
        } else {
            self.nextthink = time + 3;
            self.owner.cheat_level = self.owner.cheat_level + 150;
        }
        TeamFortress_SetSpeed(self.owner);
    }
    if (self.owner.cheat_level > 1200) {
        self.owner.cheat_level = 0;
        bprint(PRINT_MEDIUM, self.owner.netname,
                " has been kicked for cheating\n");
        sprint(self.owner, PRINT_HIGH,
               "You have been kicked for cheating, because of your speed\n");
        KickCheater(self.owner);
    }
};

void () PlayerObserverMode = {
    Menu_Close(self);
    self.impulse = 0;
    self.playerclass = PC_UNDEFINED;
    self.lives = 0;
    self.team_no = -1;

    self.flags = FL_CLIENT | FL_NOTARGET | FL_ONGROUND;
    self.waterlevel = 3;
    self.takedamage = DAMAGE_NO;
    self.solid = SOLID_NOT;
    self.spawn_passthrough = FALSE;
    self.movetype = MOVETYPE_NOCLIP;

    sprint(self, PRINT_HIGH, "Observer mode\n");
    CenterPrint(self, "\n");
    stuffcmd(self, "cl_rollangle 0\n");
};

float (vector veca, vector vecb) crossproducttf = {
    local float result;

    result = veca_x * vecb_y - vecb_x * veca_y;
    return (result);
};

void (entity pl, float fr) TF_AddFrags = {
    local entity e;

    if ((intermission_running != 0) || (intermission_exittime > time))
        return;

    pl.real_frags = pl.real_frags + fr;
    if (fr == 1)
        pl.fragstreak = pl.fragstreak + 1;

    if (!pl.team_no)
        return;

    if (toggleflags & TFLAG_FULLTEAMSCORE) {
        if (pl.team_no == 1)
            team1score = team1score + fr;
        else if (pl.team_no == 2)
            team2score = team2score + fr;
        else if (pl.team_no == 3)
            team3score = team3score + fr;
        else if (pl.team_no == 4)
            team4score = team4score + fr;
        UpdateAllClientsTeamScores(); //Update scoreboard for indi frags
    }

    if (pl.team_no == 1)
        team1frags = team1frags + fr;
    else if (pl.team_no == 2)
        team2frags = team2frags + fr;
    else if (pl.team_no == 3)
        team3frags = team3frags + fr;
    else if (pl.team_no == 4)
        team4frags = team4frags + fr;

    if (toggleflags & TFLAG_FULLTEAMSCORE) {
        e = find(world, classname, "player");
        while (e) {
            if (e.team_no == pl.team_no)
                e.frags = TeamFortress_TeamGetScore(e.team_no);
            e = find(e, classname, "player");
        }
    } else if (!(toggleflags & TFLAG_TEAMFRAGS))
        pl.frags = pl.real_frags;
};

void (entity p) TeamFortress_ExecMapScript = {
    local float st = FO_GetUserSetting(p, "em", "exec_map", "off");

    if (st) {
        stuffcmd(p, "exec maps/default.cfg\n");
        stuffcmd(p, "exec maps/");
        stuffcmd(p, mapname);
        stuffcmd(p, ".cfg\n");
    }
};

void (entity p) KickCheater = {
    stuffcmd(p, "disconnect\n");
    p.has_disconnected = 1;
    p.touch = SUB_Null;
    p.health = 0;
    p.solid = SOLID_NOT;
    p.tfstate |= TFSTATE_CANT_MOVE;
    TeamFortress_RemoveTimers();
};

void (entity p) BanCheater = {
    stuffcmd(p, "disconnect\n");
};
