void () player_run;

void () TeamFortress_DisplayDetectionItems;
float (vector veca, vector vecb) crossproducttf;

void (vector org, float damage) SpawnBlood;

void () SuperDamageSound;

void (Slot slot) W_ChangeWeaponSlot;
void () W_ChangeToBestWeapon;
void () W_PrintWeaponMessage;

void () button_fire;

void (entity pl, float fr) TF_AddFrags;

void () DropGoalItems;

void () TeamFortress_DisplayLegalClasses;

void () TeamFortress_ShowTF;

void TeamFortress_PrimeGrenade(float inp, float is_player);
void () TeamFortress_ThrowGrenade;
void (float inp) TeamFortress_PrimeThrowGrenade;

void () PipebombTouch;

void () SniperSight_Create;

void (float zoom_to) Sniper_Zoom;

void () Help_Show;
void () TeamFortress_Inventory;
void () TeamFortress_SaveMe;
void (entity pe_player, float f_type) CF_Identify;
void () TeamFortress_ReloadNext;
void () Sniper_ZoomToggle;
void (float zoom_in) Sniper_ZoomAdjust;
void () TeamFortress_StatusQuery;
void () CF_Scout_Dash;
void () CF_Spy_DisguiseStop;
void Scout_ToggleScanner(float toggle_mask);
void () TeamFortress_DetpackMenu;
void () CF_Medic_AuraToggle;
void () FO_Airblast;
void () TeamFortress_EngineerBuild;
void () TeamFortress_EngineerBuildStop;
void () TeamFortress_Scan;
void () TeamFortress_Discard;
void () TeamFortress_Discard_DropAmmo;
void (float issilent) FO_Spy_FeignCmd;
void () FO_Engineer_ToggleDispenser;
void () FO_Engineer_ToggleSentry;
void TeamFortress_QueuedDetpipe();
float TeamFortress_DetonatePipebombs(float force);
void (float timer) TeamFortress_ToggleDetpack;
void (float timer) TeamFortress_SetDetpack;
void () TeamFortress_DetpackStop;
void (entity e) TeamFortress_PlacePracticeSpawn;
void (entity e) TeamFortress_RemovePracticeSpawn;
void () DropKey;
void () RemoveFlare;
void () ScannerSwitch;
float () FO_CheckForReload;

void (float all) TeamFortress_TeamShowScores;
void (entity Player) TeamFortress_TeamShowMemberClasses;

void () Admin_CountPlayers;
void () Admin_CycleDeal;
void () Admin_DoKick;
void () Admin_DoBan;
void () Admin_CeaseFire;
void () Admin_UpdateServer;
void () Admin_ListIPs;

void () fadetoblack;
void () fadefromblack;
void () fadetowhite;
void () fadefromwhite;

void (entity disp) Engineer_UseDispenser;
void (entity gun) Engineer_UseSentryGun;

void () TeamFortress_HelpMap;
void () TeamFortress_NailGrenInfo;

void () BioInfection_Decay;
void () BioInfection_MonsterDecay;

float (float weap) W_GetSlot;
float (float weap) W_OldGetSlot;
void () W_FireFlame;
void W_FireIncendiaryCannon(vector org, vector angles);
void () W_FireTranq;
void () W_FireRailgun;
void () W_FireImpeller;

void () HallucinationTimer;
void () TranquiliserTimer;

void () TeamFortress_CTF_FlagInfo;
void () ClanMode;
void () QuadMode;
void () PlayerReady;
void Pug_PlayerReady();
void Pug_PlayerNotReady();
void () PlayerNotReady;
void () Broadcast_Players_NotReady;
void () StartTimer;

void () ToggleInvincibility;

float () GetMaxWeaponInput;
float () IsUsingOldImpulses;

void (entity pl) W_UpdateCurrentWeapon;

void (entity ent, float num) SetFlameCount;

void () W_Precache = {
    precache_sound("weapons/r_exp3.wav");
    precache_sound("weapons/rocket1i.wav");
    precache_sound("weapons/sgun1.wav");
    precache_sound("weapons/guncock.wav");
    precache_sound("weapons/ric1.wav");
    precache_sound("weapons/ric2.wav");
    precache_sound("weapons/ric3.wav");
    precache_sound("weapons/spike2.wav");
    precache_sound("weapons/tink1.wav");
    precache_sound("weapons/grenade.wav");
    precache_sound("weapons/bounce.wav");
    precache_sound("weapons/shotgn2.wav");
    precache_sound("wizard/wattack.wav");
    precache_sound("items/r_item1.wav");
    precache_sound("items/r_item2.wav");
    precache_model("progs/flame2.mdl");
    precache_sound("ambience/fire1.wav");
    precache_model2("progs/v_spike.mdl");
    precache_sound("hknight/hit.wav");
    precache_sound("weapons/detpack.wav");
    precache_sound("weapons/turrset.wav");
    precache_sound("weapons/turrspot.wav");
    precache_sound("weapons/turridle.wav");
    precache_sound("weapons/sniper.wav");
    precache_sound("weapons/flmfire2.wav");
    precache_sound("weapons/flmgrexp.wav");
    precache_sound("misc/vapeur2.wav");
    precache_sound("weapons/asscan1.wav");
    precache_sound("weapons/asscan2.wav");
    precache_sound("weapons/asscan3.wav");
    precache_sound("weapons/asscan4.wav");
    precache_sound("weapons/railgun.wav");
    precache_sound("weapons/dartgun.wav");
    precache_sound("misc/hitsound.wav");
    precache_sound("misc/hitsoundcrit.wav");
    precache_sound("misc/hitsoundteam.wav");
    precache_sound("weapons/flashgrenburst.wav");
    precache_sound("misc/killsound.wav");
    precache_sound("misc/killsoundteam.wav");
};

float () crandom = {
    return (2 * (random() - 0.5));
};

void (float att_delay) Attack_Finished = {
    if (self.tfstate & TFSTATE_TRANQUILISED)
        att_delay *= 2;

    self.attack_finished = time + att_delay;
};

float* W_ammo_to_p(entity player, AmmoType ammo_type) {
    switch (ammo_type) {
        case AMMO_SHELLS: return &player.ammo_shells;
        case AMMO_CELLS: return &player.ammo_cells;
        case AMMO_NAILS: return &player.ammo_nails;
        case AMMO_ROCKETS:  return &player.ammo_rockets;
        default:
        case AMMO_NONE:
                        return __NULL__;
    }
    return __NULL__;
}

float W_ConsumeAmmoIfPossible(float ammo_type, float amount) {
    float *ammo = W_ammo_to_p(self, ammo_type);

    if (*ammo < amount)
        return FALSE;
    *ammo -= amount;
    return TRUE;
}


int () W_FireAxe = {
    local vector source;
    local vector org;
    local vector def;

    makevectors(self.v_angle);
    source = self.origin + '0 0 16';
    traceline(source, source + v_forward * 64, FALSE, self);
    if (trace_fraction == 1)
        return FALSE;

    org = trace_endpos - v_forward * 4;
    if (trace_ent.takedamage) {
        trace_ent.axhitme = 1;
        SpawnBlood(org, 20);

        deathmsg = DMSG_AXE;
        TF_T_Damage(trace_ent, self, self, 20, TF_TD_NOTTEAM, TF_TD_OTHER);
        return TRUE;
    } else {                    // hit wall
        FO_Sound(self, CHAN_WEAPON, "player/axhit2.wav", 1, ATTN_NORM);
        WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
        WriteByte(MSG_MULTICAST, TE_GUNSHOT);
        WriteByte(MSG_MULTICAST, 3);
        WriteCoord(MSG_MULTICAST, org_x);
        WriteCoord(MSG_MULTICAST, org_y);
        WriteCoord(MSG_MULTICAST, org_z);
        multicast(org, MULTICAST_PVS);
        return TRUE;
    }
};

int () W_FireKnife = {
    local vector source;
    local vector org;
    local vector def;

    makevectors(self.v_angle);
    source = self.origin + '0 0 16';
    traceline(source, source + v_forward * 64, FALSE, self);

    if (trace_fraction == 1)
        return FALSE;

    org = trace_endpos - v_forward * 4;
    if (trace_ent.takedamage) {
        trace_ent.axhitme = 1;
        SpawnBlood(org, 20);

        // TODO: Rework knife bloodying

        // Check direction of Attack
        makevectors(trace_ent.v_angle);
        def = v_right;
        makevectors(self.v_angle);

        // Backstab
        if (crossproducttf(def, v_forward) > 0) {
            deathmsg = DMSG_BACKSTAB;
            TF_T_Damage(trace_ent, self, self, 120,
                    TF_TD_NOTTEAM | TF_TD_IGNOREARMOR,
                    TF_TD_OTHER);
        } else {
            deathmsg = DMSG_KNIFE;
            TF_T_Damage(trace_ent, self, self, 40, TF_TD_NOTTEAM,
                    TF_TD_OTHER);
        }

        return TRUE;
    } else {                    // hit wall
        FO_Sound(self, CHAN_WEAPON, "player/axhit2.wav", 1, ATTN_NORM);
        WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
        WriteByte(MSG_MULTICAST, TE_GUNSHOT);
        WriteByte(MSG_MULTICAST, 3);
        WriteCoord(MSG_MULTICAST, org_x);
        WriteCoord(MSG_MULTICAST, org_y);
        WriteCoord(MSG_MULTICAST, org_z);
        multicast(org, MULTICAST_PVS);

        return TRUE;
    }
};

int () W_FireSpanner = {
    local vector source;
    local vector org;
    local float healam;
    local entity te;

    makevectors(self.v_angle);
    source = self.origin + '0 0 16';
    traceline(source, source + v_forward * 64, FALSE, self);

    if (trace_fraction == 1)
        return FALSE;

    org = trace_endpos - v_forward * 4;

    // It may be a trigger that can be activated by the engineer's spanner
    if (trace_ent.goal_activation & TFGA_SPANNER) {
        if (Activated(trace_ent, self)) {
            DoResults(trace_ent, self, TRUE);

            if (trace_ent.classname == "func_button") {
                trace_ent.enemy = self;
                other = self;
                self = trace_ent;
                self.dont_do_triggerwork = TRUE;
                button_fire();
                self = other;
            }
        } else if (trace_ent.else_goal != 0) {
            te = Findgoal(trace_ent.else_goal);
            if (te)
                AttemptToActivate(te, self, trace_ent);
        } else {
            FO_Sound(self, CHAN_WEAPON, "player/axhit2.wav", 1, ATTN_NORM);
            WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
            WriteByte(MSG_MULTICAST, TE_GUNSHOT);
            WriteByte(MSG_MULTICAST, 3);
            WriteCoord(MSG_MULTICAST, org_x);
            WriteCoord(MSG_MULTICAST, org_y);
            WriteCoord(MSG_MULTICAST, org_z);
            multicast(org, MULTICAST_PVS);
        }
        return TRUE;
    }

    if (trace_ent.takedamage) {
        if (trace_ent.classname == "building_dispenser") {
            Engineer_UseDispenser(trace_ent);
            return TRUE;

        } else if (trace_ent.classname == "building_sentrygun") {
            Engineer_UseSentryGun(trace_ent);
            return TRUE;

        } else if (trace_ent.classname == "building_sentrygun_base") {
            if (trace_ent.oldenemy)
                Engineer_UseSentryGun(trace_ent.oldenemy);
            return TRUE;

        } else if (trace_ent.classname == "player") {
            if ((((trace_ent.team_no == self.team_no) && (self.team_no != 0)) && teamplay) || coop) {

                healam = WEAP_SPANNER_REPAIR;

                if (self.ammo_cells < healam)
                    healam = self.ammo_cells;

                if (trace_ent.armortype == 0)
                    return TRUE;

                if ((trace_ent.maxarmor - trace_ent.armorvalue) < (healam * 4))
                    healam = ceil((trace_ent.maxarmor - trace_ent.armorvalue) / 4);

                if (healam > 0) {
                    trace_ent.armorvalue = trace_ent.armorvalue + healam * 4;

                    if (trace_ent.armorvalue > trace_ent.maxarmor)
                        trace_ent.armorvalue = trace_ent.maxarmor;

                    self.ammo_cells = self.ammo_cells - healam;

                    FO_Sound(trace_ent, CHAN_WEAPON, "items/r_item1.wav", 1, ATTN_NORM);

                    WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
                    WriteByte(MSG_MULTICAST, TE_GUNSHOT);
                    WriteByte(MSG_MULTICAST, 3);
                    WriteCoord(MSG_MULTICAST, org_x);
                    WriteCoord(MSG_MULTICAST, org_y);
                    WriteCoord(MSG_MULTICAST, org_z);
                    multicast(org, MULTICAST_PVS);
                }

                return TRUE;
            }

            trace_ent.axhitme = 1;
            SpawnBlood(org, 20);
            deathmsg = DMSG_SPANNER;
            TF_T_Damage(trace_ent, self, self, 20, TF_TD_NOTTEAM, TF_TD_OTHER);
        } else {
            TF_T_Damage(trace_ent, self, self, 20, TF_TD_NOTTEAM, TF_TD_OTHER);
        }
        return TRUE;
    } else {
        FO_Sound(self, CHAN_WEAPON, "player/axhit2.wav", 1, ATTN_NORM);
        WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
        WriteByte(MSG_MULTICAST, TE_GUNSHOT);
        WriteByte(MSG_MULTICAST, 3);
        WriteCoord(MSG_MULTICAST, org_x);
        WriteCoord(MSG_MULTICAST, org_y);
        WriteCoord(MSG_MULTICAST, org_z);
        multicast(org, MULTICAST_PVS);
        return TRUE;
    }
};

void RemoveConc(entity player, float remove_timer = TRUE);
entity FindConcTimer(entity player);

int () W_FireMedikit = {
    local vector source;
    local vector org;
    local float healam;
    local entity te;
    local entity BioInfection;

    source = self.origin + '0 0 16';
    traceline(source, (source + (v_forward * 64)), 0, self);

    if (trace_fraction == 1)
        return FALSE;

    org = trace_endpos - v_forward * 4;

    if (trace_ent.takedamage) {
        if (trace_ent.classname == "player") {

            if (((trace_ent.team_no == self.team_no) &&
                 (self.team_no != 0)) || coop) {

                healam = 200;
                if (trace_ent.tfstate & TFSTATE_CONC) {
                    SpawnBlood(org, 20);

                    bprint(PRINT_MEDIUM, self.netname, " cured ",
                           trace_ent.netname, "'s concussion\n");

                    entity te = FindConcTimer(trace_ent);
                    if (te.team_no != self.team_no)
                        TF_AddFrags(self, 1);

                    RemoveConc(trace_ent);
                }

                if (trace_ent.tfstate & TFSTATE_HALLUCINATING) {

                    te = find(world, classname, "timer");
                    while (((te.owner != trace_ent) ||
                            (te.think != HallucinationTimer)) &&
                           (te != world))
                        te = find(te, classname, "timer");

                    if (te != world) {

                        trace_ent.tfstate =
                            trace_ent.tfstate -
                            (trace_ent.tfstate & TFSTATE_HALLUCINATING);
                        SpawnBlood(org, 20);

                        bprint(PRINT_MEDIUM, self.netname, " healed ",
                               trace_ent.netname,
                               " of his hallucinations\n");

                        if (old_grens == TRUE)
                            stuffcmd(trace_ent, "v_cshift; wait; bf\n");

                        if (te.team_no != self.team_no)
                            TF_AddFrags(self, 1);

                        dremove(te);
                    } else
                        dprint
                            ("Warning: Error in Hallucination Timer logic.\n");
                }
                if (trace_ent.tfstate & TFSTATE_TRANQUILISED) {

                    te = find(world, classname, "timer");
                    while (((te.owner != trace_ent) ||
                            (te.think != TranquiliserTimer)) &&
                           (te != world))
                        te = find(te, classname, "timer");

                    if (te != world) {

                        trace_ent.tfstate &= ~TFSTATE_TRANQUILISED;
                        SpawnBlood(org, 20);

                        bprint(PRINT_MEDIUM, self.netname, " healed ",
                               trace_ent.netname, "'s tranquilisation\n");

                        if (te.team_no != self.team_no)
                            TF_AddFrags(self, 1);

                        dremove(te);
                    } else
                        dprint
                            ("Warning: Error in Tranquilisation Timer logic.\n");
                }
                if (trace_ent.FlashTime > 0) {

                    te = find(world, netname, "flashtimer");
                    while (((te.owner != trace_ent) ||
                            (te.classname != "timer")) && (te != world))
                        te = find(te, netname, "flashtimer");

                    if (te != world) {

                        trace_ent.FlashTime = 0;
                        SpawnBlood(org, 20);

                        bprint(PRINT_MEDIUM, self.netname, " cured ",
                               trace_ent.netname, "'s blindness\n");

                        if (te.team_no != self.team_no)
                            TF_AddFrags(self, 1);

                        dremove(te);
                    } else {
                        dprint("Warning: Error in Flash Timer logic.\n");
                        trace_ent.FlashTime = 0;
                    }
                }
                if (trace_ent.tfstate & TFSTATE_INFECTED) {

                    healam = rint(trace_ent.health / 2);
                    trace_ent.tfstate =
                        trace_ent.tfstate -
                        (trace_ent.tfstate & TFSTATE_INFECTED);
                    deathmsg = DMSG_MEDIKIT;
                    T_Damage(trace_ent, self, self, healam);
                    SpawnBlood(org, 30);

                    if (self.classname == "player") {

                        bprint(PRINT_MEDIUM, self.netname, " cured ",
                               trace_ent.netname, "'s infection\n");

                        if (trace_ent.infection_team_no != self.team_no)
                            TF_AddFrags(self, 1);
                    }
                    return TRUE;
                }
                if (trace_ent.numflames > 0) {

                    FO_Sound(trace_ent, CHAN_WEAPON, "items/r_item1.wav", 1,
                          ATTN_NORM);
                    SetFlameCount(trace_ent, 0);

                    if (self.classname == "player") {
                        bprint(PRINT_MEDIUM, self.netname, " put out ",
                               trace_ent.netname, "'s fire.\n");
                    }
                    return TRUE;
                }
                if (trace_ent.health < (trace_ent.max_health + 50)) {

                    if (self.ammo_cells >= ceil(PC_MEDIC_MAXAMMO_CELL / 2)) {
                        healam = trace_ent.max_health - trace_ent.health + 50;
                        self.ammo_cells = 0;
                        if (trace_ent.saveme_time <= (time - PC_MEDIC_SAVEME_GRACE))
                            self.regen_cooldown = time + PC_MEDIC_CELL_REGEN_CD;
                        FO_Sound(trace_ent, CHAN_ITEM, "items/r_item2.wav", 1, ATTN_NORM);
                    }
                    else {
                        healam = min(10, ((trace_ent.max_health + 50) - trace_ent.health));
                        self.ammo_cells = self.ammo_cells - min(self.ammo_cells, ceil((PC_MEDIC_MAXAMMO_CELL / 20)));
                        FO_Sound(trace_ent, CHAN_WEAPON, "items/r_item1.wav", 1, ATTN_NORM);
                    }

                    Status_Refresh(self);
                    T_Heal(trace_ent, healam, 1);

                    if (trace_ent.health > trace_ent.max_health) {
                        if (!(trace_ent.items & IT_SUPERHEALTH)) {
                            trace_ent.items = trace_ent.items | IT_SUPERHEALTH;
                            newmis = spawn();
                            newmis.nextthink = time + 5;
                            newmis.think = item_megahealth_rot;
                            newmis.owner = trace_ent;
                        }
                    }
                }
            } else {
                // musn't be on their team, so we infect them
                trace_ent.axhitme = 1;
                SpawnBlood(org, 20);
                deathmsg = DMSG_BIOWEAPON_ATT;
                T_Damage(trace_ent, self, self, 10);

                if (trace_ent.playerclass == PC_MEDIC)
                    return TRUE;
                if (cb_prematch)
                    return TRUE;
                if (trace_ent.tfstate & TFSTATE_INFECTED)
                    return TRUE;

                trace_ent.tfstate = trace_ent.tfstate | TFSTATE_INFECTED;
                BioInfection = spawn();
                BioInfection.classname = "timer";
                BioInfection.owner = trace_ent;
                BioInfection.nextthink = time + 1;
                BioInfection.think = BioInfection_Decay;
                BioInfection.enemy = self;
                LogEventAffliction(self, trace_ent, TFSTATE_INFECTED);
                trace_ent.infection_team_no = self.team_no;
            }
        } else {
            TF_T_Damage(trace_ent, self, self, 20, TF_TD_NOTTEAM, TF_TD_OTHER);
        }
        return TRUE;

    } else {
        // hit wall
        FO_Sound(self, CHAN_WEAPON, "player/axhit2.wav", 1, ATTN_NORM);
        WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
        WriteByte(MSG_MULTICAST, TE_GUNSHOT);
        WriteByte(MSG_MULTICAST, 3);
        WriteCoord(MSG_MULTICAST, org_x);
        WriteCoord(MSG_MULTICAST, org_y);
        WriteCoord(MSG_MULTICAST, org_z);
        multicast(org, MULTICAST_PVS);
        return TRUE;
    }
};

vector () wall_velocity =
{
    local vector vel;

    vel = normalize(self.velocity);
    vel =
        normalize(vel + v_up * (random() - 0.5) +
                  v_right * (random() - 0.5));
    vel = vel + 2 * trace_plane_normal;
    vel = vel * 200;
    return (vel);
};

void (vector org, vector vel) SpawnMeatSpray = {
    local entity missile;

    missile = spawn();
    missile.owner = self;
    missile.movetype = MOVETYPE_BOUNCE;
    missile.solid = SOLID_NOT;
    makevectors(self.angles);
    missile.velocity = vel;
    missile.velocity_z = missile.velocity_z + 250 + 50 * random();
    missile.avelocity = '3000 1000 2000';
    missile.nextthink = time + 1;
    missile.think = SUB_Remove;
    FO_SetModel(missile, "progs/zom_gib.mdl");
    setsize(missile, '0 0 0', '0 0 0');
    setorigin(missile, org);
};

void (vector org, float damage) SpawnBlood = {
    WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
    WriteByte(MSG_MULTICAST, TE_BLOOD);
    WriteByte(MSG_MULTICAST, 1);
    WriteCoord(MSG_MULTICAST, org_x);
    WriteCoord(MSG_MULTICAST, org_y);
    WriteCoord(MSG_MULTICAST, org_z);
    multicast(org, MULTICAST_PVS);
};

void (float damage) spawn_touchblood = {
    local vector vel;

    vel = wall_velocity() * 0.2;
    SpawnBlood(self.origin + vel * 0.01, damage);

};

void (vector org, vector vel) SpawnChunk = {
    particle(org, vel * 0.02, 0, 10);
};

entity multi_ent;
float multi_damage;
vector blood_org;
float blood_count;
vector puff_org;
float puff_count;

void () ClearMultiDamage = {
    multi_ent = world;
    multi_damage = 0;
    blood_count = 0;
    puff_count = 0;
};

void () ApplyMultiDamage = {
    if (!multi_ent)
        return;

    TF_T_Damage(multi_ent, self, self, multi_damage, TF_TD_NOTTEAM,
                TF_TD_SHOT);
};

void (entity hit, float damage) AddMultiDamage = {
    if (!hit)
        return;

    if (hit != multi_ent) {
        ApplyMultiDamage();
        multi_damage = damage;
        multi_ent = hit;
    } else
        multi_damage = multi_damage + damage;
};

void () Multi_Finish = {
    if (puff_count) {
        WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
        WriteByte(MSG_MULTICAST, TE_GUNSHOT);
        WriteByte(MSG_MULTICAST, puff_count);
        WriteCoord(MSG_MULTICAST, puff_org_x);
        WriteCoord(MSG_MULTICAST, puff_org_y);
        WriteCoord(MSG_MULTICAST, puff_org_z);
        multicast(puff_org, MULTICAST_PVS);
    }
    if (blood_count) {
        WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
        WriteByte(MSG_MULTICAST, TE_BLOOD);
        WriteByte(MSG_MULTICAST, blood_count);
        WriteCoord(MSG_MULTICAST, blood_org_x);
        WriteCoord(MSG_MULTICAST, blood_org_y);
        WriteCoord(MSG_MULTICAST, blood_org_z);
        multicast(puff_org, MULTICAST_PVS);
    }
};

void (float damage, vector dir) TraceAttack = {
    local vector vel;
    local vector org;

    vel = normalize(dir + v_up * crandom() + v_right * crandom());
    vel = vel + 2 * trace_plane_normal;
    vel = vel * 200;
    org = trace_endpos - dir * 4;
    if (trace_ent.takedamage) {

        blood_count = blood_count + 1;
        blood_org = org;
        AddMultiDamage(trace_ent, damage);

    } else
        puff_count = puff_count + 1;
};

void (float shotcount, vector dir, vector spread) FireBullets = {
    local vector direction;
    local vector src;

    makevectors(self.v_angle);

    src = self.origin + v_forward * 10;
    src_z = self.absmin_z + self.size_z * 0.7;

    ClearMultiDamage();

    traceline(src, src + dir * 2048, MOVE_LAGGED, self);
    puff_org = trace_endpos - dir * 4;

    while (shotcount > 0) {

        direction =
            dir + crandom() * spread_x * v_right +
            crandom() * spread_y * v_up;

        traceline(src, (src + (direction * 2048)), MOVE_LAGGED, self);
        if (trace_fraction != 1) {
            if (FO_CurrentWeapon() != WEAP_ASSAULT_CANNON)
                TraceAttack(4, direction);
            else
                TraceAttack(8, direction);
        }
        shotcount = shotcount - 1;

        if (FO_CurrentWeapon() == WEAP_ASSAULT_CANNON) {
            puff_org = trace_endpos + direction;
            Multi_Finish();
        }
    }
    ApplyMultiDamage();
    if (FO_CurrentWeapon() != WEAP_ASSAULT_CANNON)
        Multi_Finish();
};

void () W_FireShotgun = {
    local vector dir;

    Pred_Sound(SND_SG);

    KickPlayer(-2, self);
    self.ammo_shells = self.ammo_shells - 1;
    dir = v_forward;
    deathmsg = DMSG_SHOTGUN;
    FireBullets(6, dir, '0.04 0.04 0');
};

void () W_FireSuperShotgun = {
    local vector dir;

    if (self.ammo_shells == 1) {
        W_FireShotgun();
        return;
    }
    Pred_Sound(SND_SSG);

    KickPlayer(-4, self);
    self.ammo_shells = self.ammo_shells - 2;
    dir = v_forward;
    deathmsg = DMSG_SSHOTGUN;
    FireBullets(14, dir, '0.14 0.08 0');
};

void (vector direction, float damage) FireSniperBullet = {
    local vector src;

    makevectors(self.v_angle);
    src = self.origin + v_forward * 10;
    src_z = self.absmin_z + self.size_z * 0.7;
    ClearMultiDamage();

    KickPlayer(-3, self);

    traceline(src, src + direction * 4096, MOVE_LAGGED, self);
    if (trace_fraction != 1)
        TraceAttack(damage, direction);

    FireBullets(1, direction, '0 0 0');

    ApplyMultiDamage();
};

void () W_FireSniperRifle = {
    local vector dir;
    local vector src;
    local float dam_mult;
    local float zdif;
    local float use_this;
    local float x;
    local vector f;
    local vector g;
    local vector h;
    dir = '0 0 0';

    Pred_Sound(SND_SNIPER_RIFLE);
    KickPlayer(-2, self);
    self.ammo_shells = self.ammo_shells - 1;

    makevectors(self.v_angle);
    src = self.origin + v_forward * 10;
    src_z = self.absmin_z + self.size_z * 0.7;

    KickPlayer(-4, self);

    dir = v_forward;
    float range = old_sniperrange ? 3072 : 9192;  // Super arbitrary but ok.
    traceline(src, src + dir * range, MOVE_LAGGED, self);

    deathmsg = DMSG_SNIPERRIFLE;
    dam_mult = 1;
    if (trace_fraction < 1 && trace_ent && trace_ent.classname == "player") {
        f = trace_endpos - src;

        g_x = trace_endpos_x;
        g_y = trace_endpos_y;
        g_z = 0;

        h_x = trace_ent.origin_x;
        h_y = trace_ent.origin_y;
        h_z = 0;

        x = vlen(g - h);
        f = (normalize(f) * x) + trace_endpos;

        zdif = f_z - trace_ent.origin_z;
        deathmsg = DMSG_SNIPERRIFLE;

        trace_ent.head_shot_vector = '0 0 0';
        if (zdif < 0) {

            dam_mult = 0.5;
            trace_ent.leg_damage = trace_ent.leg_damage + 1;
            TeamFortress_SetSpeed(trace_ent);
            deathmsg = DMSG_SNIPERLEGSHOT;
            TF_T_Damage(trace_ent, self, self, self.heat * dam_mult, TF_TD_NOTTEAM,
                    TF_TD_SHOT);

            if (trace_ent.health > 0) {
                sprint(trace_ent, PRINT_LOW, "Leg injury!\n");
                sprint(self, PRINT_MEDIUM,
                        "Leg shot - that'll slow him down!\n");
            }
            return;

        } else if (zdif > 20) {

            dam_mult = 2;
            stuffcmd(trace_ent, "bf\n");
            trace_ent.head_shot_vector =
                trace_ent.origin - self.origin;
            deathmsg = DMSG_SNIPERHEADSHOT;
            TF_T_Damage(trace_ent, self, self, (self.heat * dam_mult),
                    TF_TD_NOTTEAM, TF_TD_SHOT);

            if (trace_ent.health > 0) {
                sprint(trace_ent, PRINT_LOW, "Head injury!\n");
                sprint(self, PRINT_MEDIUM,
                        "Head shot - that's gotta hurt!\n");
            }

        } else {
            deathmsg = DMSG_SNIPERRIFLE;
        }
    }

    if (trace_fraction < 1) {
        ClearMultiDamage();
        TraceAttack(self.heat * dam_mult, dir);
        ApplyMultiDamage();
    } else {
        FireBullets(1, dir, '0 0 0');
    }
};

void () W_FireAutoRifle = {
    local vector dir;

    FO_Sound(self, CHAN_WEAPON, "weapons/sniper.wav", 1, ATTN_NORM);

    KickPlayer(-1, self);
    self.ammo_shells = self.ammo_shells - 1;
    makevectors(self.v_angle);
    dir = v_forward;
    deathmsg = DMSG_AUTORIFLE;
    FireSniperBullet(dir, 8);
};

void () W_FireAssaultCannon = {
    FO_WeapState ws;
    FO_FillCurrentWeapState(&ws);

    *ws->clip_fired += 1;
    *ws->ammo_remaining -= (ws->wi)->ammo_per_shot;

    KickPlayer(-4, self);

    deathmsg = DMSG_ASSAULTCANNON;

    WeapPred_FireAssCan(self.v_angle, 5, '0.04 0.04 0');

    LogEventAttack(self);
};

void (entity pe_flame) CF_ExtinguishFlame = {
    local float rn;

    rn = random();
    if (rn < 0.5) {
        FO_Sound(pe_flame, CHAN_VOICE, "misc/water1.wav", 1, ATTN_NORM);
    } else {
        FO_Sound(pe_flame, CHAN_VOICE, "misc/water2.wav", 1, ATTN_NORM);
    }
    dremove(pe_flame);
};

void () s_explode1 =[0, s_explode2] {
    if (!server_faithful && self.classname == "flamerflame") {
        if (pointcontents(self.origin) < -1) {
            CF_ExtinguishFlame(self);
        }
    }
};

void () s_explode2 =[1, s_explode3] {
    if (!server_faithful && self.classname == "flamerflame") {
        if (pointcontents(self.origin) < -1) {
            CF_ExtinguishFlame(self);
        }
    }
};

void () s_explode3 =[2, s_explode4] {
    if (!server_faithful && self.classname == "flamerflame") {
        if (pointcontents(self.origin) < -1) {
            CF_ExtinguishFlame(self);
        }
    }
};

void () s_explode4 =[3, s_explode5] {
    if (!server_faithful && self.classname == "flamerflame") {
        if (pointcontents(self.origin) < -1) {
            CF_ExtinguishFlame(self);
        }
    }
};

void () s_explode5 =[4, s_explode6] {
    if (!server_faithful && self.classname == "flamerflame") {
        if (pointcontents(self.origin) < -1) {
            CF_ExtinguishFlame(self);
        }
    }
};

void () s_explode6 =[5, SUB_Remove] {
    if (!server_faithful && self.classname == "flamerflame") {
        if (pointcontents(self.origin) < -1) {
            CF_ExtinguishFlame(self);
        }
    }
};

void () BecomeExplosion = {
    dremove(self);
};

// The shooter's own push from a forwarded projectile is deferred to the
// command issued the rocket's travel time after the fire command, since that
// is where the shooter's own simulation has the explosion.  It is applied from
// the shooter's PlayerPostThink, after that command's move, which is the order
// the client applies its nudge in.  A think would fire between commands and
// land before or after the move depending on packet phase.
static void Knock_Unlink(entity e) {
    entity o = e.owner, k = o.pending_knock, prev = world;
    while (k) {
        if (k == e) {
            if (prev)
                prev.knock_next = k.knock_next;
            else
                o.pending_knock = k.knock_next;
            break;
        }
        prev = k;
        k = k.knock_next;
    }
    e.knock_next = world;
}

static void Knock_CatchUp(entity targ, vector knock, float back, float mine);

static void Antilag_Knock(entity e) {
    entity o = e.owner;
    vector vbefore = o.velocity;
    vector pmd_before = o.pmd_impulse;
    Knock_Unlink(e);
    T_RadiusDamage(e, e.owner, e.heat, __NULL__, __NULL__, e.owner);
    rj_trace("S: knock t=%.3f due=%.3f late=%.1fms org=%v vel=%v -> %v og=%.0f\n",
             time, e.forward_knock, (time - e.forward_knock) * 1000, o.origin, vbefore, o.velocity,
             (float)!!(o.flags & FL_ONGROUND));
    // Everything between these two reads is meant to be the shared evaluator
    // and nothing else, so the velocity the player ends with is the one we
    // traced and the client computed.  The three cases where it was not were
    // all the blast killing its own shooter: PlayerDie adds random() * 300 of
    // upward z and GibPlayer replaces the velocity outright, both after the
    // movetype has left MOVETYPE_WALK.  Neither is a push and neither is
    // predictable, so skip a player the push has just killed and keep the
    // report for a live one.
    vector unaccounted = o.velocity - vbefore - (o.pmd_impulse - pmd_before);
    if (o.movetype == MOVETYPE_WALK && vlen(unaccounted) > 1)
        rj_trace("S: knock-extra t=%.3f by=%v wl=%.0f og=%.0f mt=%.0f tfs=%.0f\n",
                 time, unaccounted, o.waterlevel, (float)!!(o.flags & FL_ONGROUND),
                 o.movetype, o.tfstate);
    Knock_CatchUp(o, o.velocity - vbefore, max(time - e.forward_knock, 0), TRUE);
    o.rj_trace_until = time + 0.4;
    dremove(e);
}

// A blast the world schedules -- a grenade fuse, a conc -- goes off in the
// server's physics phase, between two commands.  Which command runs next is
// down to when the player's packet happens to arrive, so the push landed a
// frame either side of where the client predicted it about half the time, and
// the view lurched when the correction came back.
//
// Hold it until the command whose clock has reached the moment the blast was
// due instead.  Both sides can name that command from the fuse time alone,
// which is already replicated, so neither has to guess and neither can be
// thrown off by the network.  This is what the shooter's own rocket push has
// always done, and it is why rocket jumps agreed and grenade jumps did not.
//
// Held over: the push, and for a conc the launch.  Not the health damage,
// which stays where the blast found you, and not the filter that retires the
// client's copy of the push -- that is added when the blast goes off, as it
// always was, and the couple of frames the nudge is held for cover the wait.
void T_Knock_Expire();

.int knock_order;
.entity knock_source; // identity only; the source may be removed before naming
// The source's identity as the order notice first carried it, so the notice
// can be sent again after the projectile is gone.
.float knock_src_set, knock_src_birth, knock_src_fseq, knock_src_fpp, knock_src_cmd_due;
.entity knock_src_owner;
static int next_knock_order;

// Every knock notice travels unreliably.  Each is due at the command after
// the one in flight, give or take KNOCK_LEAD, and a QW server only replies to
// a client packet, after running its commands: a reliable copy, held behind
// another in flight or resent after a loss, arrives no sooner than a snapshot
// that already acknowledges the due command -- where it is in the state, and
// the reader drops the notice as stale.  Meanwhile the copies queued on the one
// reliable message in flight, delaying everything else on it.  Lost with the
// datagram, a notice is lost with the snapshot that came with it, which the
// next one replaces.  Notices written in one frame share that datagram, so an
// order and the held blast that relies on it arrive or are lost together.

// Whether the client predicts this kind of knock at all -- its own, or another
// player's (pm_knock_self, pm_knock_other) -- which is what its reader tests
// before using a notice.  Judged by who fired the source, as the reader
// judges KF_SELF; by a resend the source may be gone, so the identity captured
// on the first send stands in for it.
static float Knock_Wanted(entity k, entity source) {
    if (!ClientPred_Enabled(k.owner, CSQC_PMOVE))
        return FALSE;
    entity by = k.knock_src_set ? k.knock_src_owner : source.owner;
    return ClientPred_Enabled(k.owner, by == k.owner ? CSQC_KNOCK_SELF : CSQC_KNOCK_OTHER);
}

// Order belongs to the queued effect, not its projectile's spawn or packet
// arrival. Send it immediately; an impact can remove the projectile before
// its next entity update. The pending list itself keeps its existing LIFO.
void Knock_SendOrder(entity k, entity source) {
    if (!source)
        return;
    // The knock's identity, whether or not this client wants to hear of it.
    if (!k.knock_src_set) {
        k.knock_src_set = TRUE;
        k.knock_src_birth = source.created_at;
        k.knock_src_owner = source.owner;
        k.knock_src_fseq = source.fire_seq;
        k.knock_src_fpp = source.fpp.index;
        k.knock_src_cmd_due = source.blast_cmd_due;
    }
    if (!Knock_Wanted(k, source))
        return;
    msg_entity = k.owner;
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_PM_KNOCK_ORDER);
    WriteInt(MSG_MULTICAST, k.knock_order);
    WriteEntity(MSG_MULTICAST, source);
    WriteFloat(MSG_MULTICAST, k.knock_src_birth);
    WriteEntity(MSG_MULTICAST, k.knock_src_owner);
    WriteFloat(MSG_MULTICAST, k.knock_src_fseq);
    WriteByte(MSG_MULTICAST, k.knock_src_fpp);
    WriteFloat(MSG_MULTICAST, k.knock_src_cmd_due);
    WriteByte(MSG_MULTICAST, k.knock_kind == KK_BLAST);
    if (k.knock_kind == KK_BLAST) {
        WriteShort(MSG_MULTICAST, k.knock_flags);
        WriteFloat(MSG_MULTICAST, k.knock_ratio);
        WriteFloat(MSG_MULTICAST, k.knock_spawn_gen);
    }
    multicast('0 0 0', MULTICAST_ONE_NOSPECS);
}

// A queued blast must survive its projectile disappearing before the client
// schedules a nudge, or being absent from its entity stream altogether. Carry
// the launch type and actual schedule; damage blasts also supply their scaling.
// A sentry's rocket, flown by the engine on no clock the client shares, is
// known to the client by this alone.
void Knock_SendBlast(entity k, entity source) {
    if (!source || !Knock_Wanted(k, source))
        return;
    k.knock_source = source;
    msg_entity = k.owner;
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_PM_HELD_BLAST);
    WriteInt(MSG_MULTICAST, k.knock_order);
    WriteEntity(MSG_MULTICAST, source);
    float bounce = k.knock_kind == KK_BOUNCE;
    WriteByte(MSG_MULTICAST, bounce ? KNOCK_BOUNCE : KNOCK_RADIUS);
    WriteShort(MSG_MULTICAST, bounce ? (k.enemy == k.owner ? KF_SELF : 0)
                                  : k.knock_flags);
    WriteFloat(MSG_MULTICAST, k.forward_knock);
    WriteFloat(MSG_MULTICAST, k.knock_cmd_due);
    WriteFloat(MSG_MULTICAST, k.knock_queued_seq);
    WriteFloat(MSG_MULTICAST, k.knock_spawn_gen);
    WriteFloat(MSG_MULTICAST, k.heat);
    WriteFloat(MSG_MULTICAST, k.knock_ratio);
    WriteFloat(MSG_MULTICAST, k.origin_x);
    WriteFloat(MSG_MULTICAST, k.origin_y);
    WriteFloat(MSG_MULTICAST, k.origin_z);
    multicast('0 0 0', MULTICAST_ONE_NOSPECS);
}

// A native contact outside a command changes velocity before the next move.
// Contacts within a command are already in that command's predict snapshot;
// announcing those as another pre-move impulse would apply them twice.
// The existing packet describes a native impulse, independent of its source.
// Due at the very next command, so above all it must not wait behind the
// reliable stream; the reader rejects duplicates and acknowledged or
// stale-life hits.
void Knock_SendSentryHit(entity targ, entity source, vector impulse, float moment) {
    if (!source || targ.pm_in_command ||
        !ClientPred_Enabled(targ, CSQC_PMOVE))
        return;
    float nail = FALSE;
    if (source.fpp.index == FPP_NAIL || source.fpp.index == FPP_SUPER_NAIL)
        if (source.weapon == DMSG_NAILGUN || source.weapon == DMSG_SNAILGUN)
            nail = TRUE;
    if (source.weapon != DMSG_SENTRYGUN_ROCKET && !nail)
        return;
    // Every hit is another's knock, and the reader drops them all unless the
    // client predicts those (PM_KnockOther): do not send what it will discard.
    if (!ClientPred_Enabled(targ, CSQC_KNOCK_OTHER))
        return;
    msg_entity = targ;
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_PM_SENTRY_HIT);
    WriteInt(MSG_MULTICAST, ++next_knock_order);
    WriteEntity(MSG_MULTICAST, source);
    WriteFloat(MSG_MULTICAST, targ.cmd_sequence + 1);
    WriteFloat(MSG_MULTICAST, targ.spawn_gen);
    WriteFloat(MSG_MULTICAST, moment);
    WriteFloat(MSG_MULTICAST, impulse_x);
    WriteFloat(MSG_MULTICAST, impulse_y);
    WriteFloat(MSG_MULTICAST, impulse_z);
    multicast('0 0 0', MULTICAST_ONE_NOSPECS);
}

// The due time on this player's own command clock, which is the clock their
// PlayerPostThink runs on and the one their client predicts against.
entity Knock_Defer(entity targ, vector src, float kind) {
    if (!blast_due || targ.classname != "player")
        return world;

    entity k = spawn();
    setorigin(k, src);
    setsize(k, '0 0 0', '0 0 0');
    k.classname = "pending_knock";
    k.knock_kind = kind;
    k.owner = targ;
    k.knock_queued_seq = targ.cmd_sequence;
    k.knock_spawn_gen = targ.spawn_gen;
    k.enemy = blast_proj ? blast_proj.owner : world;   // whose blast: self or other
    k.heat = blast_base;
    // Their reading of the explosion clock plus how long the blast took to
    // arrive: a base both of us hold identically and a duration both of us
    // measure the same way, so neither converts anything.  Without a reading
    // -- a blast the server raised on its own, or a player who was not here
    // when the projectile appeared -- fall back to moving the world time
    // across, which is the case still exposed to our clocks drifting apart.
    float base = blast_proj ? Proj_CmdBase(blast_proj, targ) : 0;

    // For the holder's own blast, anchor on the command that reaches the due.
    //
    // base and blast_delay are sampled at the projectile's creation and the due
    // is read at the blast, so anything that moves in between -- the skew
    // wandering, the release overshooting its command -- lands in reach.  It
    // measured between -3 and +17 ms, and a command of a 770 u/s push
    // integrated over the replay is seventy units however near the miss was.
    //
    // The anchor is the first command whose clock reaches last_prime +
    // GREN_FUSE (+ 0.1 held), which both sides derive from the same shared
    // number by identical arithmetic.  reach is then exactly KNOCK_LEAD, the
    // command the due falls in has not run, and the two sides compute the same
    // value to the bit -- so there is no boundary for a tie to sit on either.
    //
    // Only for the holder: another viewer has no prime to anchor to, and this
    // clock is not theirs.
    //
    // Usually a command fired the blast and we are standing in it, so the
    // answer is here.  When the think's backstop got there first the chain has
    // not reached the due yet and the command that will claim it does not
    // exist -- so carry the due and let PlayerKnock_Apply resolve it on the
    // command that does, which is exactly what the client does with it.
    float cmd_due = (blast_proj && blast_proj.owner == targ)
                        ? blast_proj.blast_cmd_due : 0;
    if (cmd_due && targ.cmd_clock >= cmd_due)
        k.forward_knock = targ.cmd_clock + KNOCK_LEAD;
    else if (cmd_due) {
        k.knock_cmd_due = cmd_due;
        k.forward_knock = cmd_due + KNOCK_LEAD;   // provisional
    } else
        k.forward_knock = (base ? base + blast_delay
                                : blast_due + targ.cmd_clock_skew) + KNOCK_LEAD;

    // Which anchor this one used, and where the target's chain already was when
    // we queued it.  Those two answer the question the knock lines cannot: a
    // mismatch is a tie only if both sides had the command available, and if
    // cmd_clock is already past forward_knock here then the command the client
    // will choose has run and nothing downstream can reach it.
    string anchor = "world";
    if (cmd_due)
        anchor = k.knock_cmd_due ? "cmd?" : "cmd";
    else if (base)
        anchor = "base";
    rj_trace("S: knock-defer kind=%.0f anchor=%s fk=%.5f", kind, anchor, k.forward_knock);
    rj_trace(" base=%.5f delay=%.4f due=%.5f skew=%+.2fms", base, blast_delay, blast_due,
             targ.cmd_clock_skew * 1000);
    rj_trace(" at seq=%.0f clk=%.5f reach=%.2fms\n", targ.cmd_sequence, targ.cmd_clock,
             (k.forward_knock - targ.cmd_clock) * 1000);
    k.knock_next = targ.pending_knock;
    targ.pending_knock = k;
    k.knock_order = ++next_knock_order;
    if (kind != KK_BLAST)
        Knock_SendOrder(k, blast_proj);
    if (kind == KK_BOUNCE)
        Knock_SendBlast(k, blast_proj);
    k.think = T_Knock_Expire;
    k.nextthink = RealTime() + 1;   // backstop: they stopped sending commands
    return k;
}

// Re-run at the due command, against the position that command left them in,
// which is the position the client's own prediction has reached there too.
// The displacement a push should already have accumulated, when we are
// applying it later than the command it was due on.
//
// The lagged lookup in Knock_Org fixes the *inputs* to a late push -- range,
// falloff, direction, all measured where the target was at the due command, so
// the vector is the one the client computed.  It cannot fix *when* the push is
// applied.  The client added it at the due command and has carried it ever
// since; we are adding it k commands later to a state that never had it, and
// from here the two integrate different trajectories.  That gap is the
// correction the target feels: at 856 u/s and three commands late, a little
// over thirty units, and it lands on the one player in the blast who can feel
// it.
//
// The exact fix would be to rewind the target to the due command, push, and
// re-run their commands -- what the client does every frame.  We cannot: those
// commands are committed, they fired weapons from positions that would move,
// and other players' antilag has already resolved against that history.  So
// take the first-order stand-in.  The push vector is already right; all that is
// missing is the travel, so add it in one traced step.
//
// Wrong by what a straight step gets wrong over a few commands -- gravity is
// additive and cancels, so what is left is air control and friction acting on a
// boosted velocity rather than an unboosted one.  A few units against the
// thirty it recovers.
//
// behind is the same quantity Knock_Org steps the position back by, so the
// command this lands on is the command the push was measured at.
const float KNOCK_CATCHUP_MAX = 96;

static void Knock_CatchUp(entity targ, vector knock, float back, float mine) {
    float duration = Knock_CommandLength(targ);
    if (duration <= 0 || back < duration)
        return;   // inside the command the push was due on: nothing to make up
    // Only for a victim who has already applied the push: the step makes up
    // the travel between their prediction and this late release.  A client
    // that predicts no push of this kind -- pm_knock_other is off by default
    // -- would get the push late and a jump on top of it.  Which kinds they
    // predict rides in fo_wpp_status.
    if (!ClientPred_Enabled(targ, mine ? CSQC_KNOCK_SELF : CSQC_KNOCK_OTHER))
        return;
    if (targ.movetype != MOVETYPE_WALK)
        return;   // dead, gibbed, spectating: not a trajectory anyone predicted
    // PreThink clears velocity during a movement pause, so the replay has
    // no missed travel to make up. PostThink's time is the command clock;
    // the pause gate, like PreThink, uses the world clock.
    if (RealTime() < targ.pausetime || cease_fire == 1)
        return;

    // A few commands, no more.  Past that the two sides are not late with
    // respect to each other, they disagree about when the push was due, and
    // stepping the whole way compounds the disagreement instead of closing it:
    // a rocket whose due was 120 ms out took 54 units in the wrong direction
    // before the anchor it came from was fixed.  Genuine lateness is a burst,
    // which is a handful of commands.
    float behind = min(floor(back / duration), 3) * duration;
    vector step = knock * behind;
    if (vlen(step) > KNOCK_CATCHUP_MAX)
        step = normalize(step) * KNOCK_CATCHUP_MAX;

    tracebox(targ.origin, targ.mins, targ.maxs, targ.origin + step, MOVE_NORMAL, targ);
    if (trace_startsolid)
        return;

    rj_trace("S: knock-catchup t=%.4f behind=%.1fms step=%v moved=%.2f frac=%.2f\n",
             time, behind * 1000, step, vlen(trace_endpos - targ.origin), trace_fraction);
    setorigin(targ, trace_endpos);
}

static void Blast_Knock(entity e) {
    entity targ = e.owner;
    KnockBlast b;
    b.type = KNOCK_RADIUS;
    b.src = e.origin;
    b.base = e.heat;
    b.flags = e.knock_flags;
    b.back = max(time - e.forward_knock, 0);   // measure at the due instant

    float points = Knock_Points(&b, targ);
    Knock_Unlink(e);
    if (points) {
        // The blast-time pass already took armour and team rules off the
        // damage; carry that as a ratio so the falloff can be redone from
        // where this command left them and arrive by the same route.
        float moment = Class_ScaleMoment(targ.playerclass, points * e.knock_ratio);
        vector knock = Knock_Velocity(&b, targ, moment);
        targ.velocity += knock;
        PMD_Knock(targ, knock, moment);
        Knock_Trace(&b, targ, targ.cmd_sequence, targ.cmd_clock, e.forward_knock, moment, knock, 0, targ.cmd_sequence);
        Knock_CatchUp(targ, knock, b.back, e.enemy == targ);
    }
    dremove(e);
}

// The conc's launch assigns velocity outright rather than adding to it, so its
// direction is the whole of the effect and has to come from the position the
// server and the client agree on.
static void Bounce_Knock(entity e) {
    entity targ = e.owner;
    KnockBlast b;
    b.type = KNOCK_BOUNCE;
    b.src = e.origin;
    b.base = e.heat;
    b.flags = 0;
    b.back = max(time - e.forward_knock, 0);   // measure at the due instant

    float points = Knock_Points(&b, targ);
    Knock_Unlink(e);
    if (points) {
        vector before = targ.velocity;
        targ.velocity = Knock_Velocity(&b, targ, points);
        PMD_Knock(targ, targ.velocity - before, points);
        Knock_Trace(&b, targ, targ.cmd_sequence, targ.cmd_clock, e.forward_knock,
                    points, targ.velocity - before, 0, targ.cmd_sequence);
        Knock_CatchUp(targ, targ.velocity - before, b.back, e.enemy == targ);
        NB_ConcCapAction(targ, targ.playerclass, &targ.tfstate,
                         time, &targ.conc_cap_time, kLaunch);
    }
    dremove(e);
}

// Backstop: the owner left before the due time.
void T_Knock_Expire() {
    Knock_Unlink(self);
    dremove(self);
}

// From PlayerPostThink: apply every pending knock whose due time this command has reached.
void PlayerKnock_Apply() {
    entity k = self.pending_knock, next;
    entity held_self = self;
    while (k) {
        next = k.knock_next;
        // The command the due falls on, named now that we are standing in it.
        // Same rule the client applies to the same number.
        if (k.knock_cmd_due && time >= k.knock_cmd_due) {
            k.forward_knock = time + KNOCK_LEAD;
            k.knock_cmd_due = 0;
            // The provisional notice may have been lost, or may arrive after
            // the naming command was acknowledged: send the final anchor, and
            // its order with it, so the held blast never arrives without the
            // order it takes the source's identity from.
            if (k.knock_kind == KK_BLAST || k.knock_kind == KK_BOUNCE) {
                Knock_SendOrder(k, k.knock_source);
                Knock_SendBlast(k, k.knock_source);
            }
        }
        if (time >= k.forward_knock) {
            self = k;
            switch (k.knock_kind) {
                case KK_BLAST:  Blast_Knock(k);   break;
                case KK_BOUNCE: Bounce_Knock(k);  break;
                default:        Antilag_Knock(k); break;
            }
            self = held_self;
        }
        k = next;
    }
}

// The shooter's own push is due at the fire command's clock plus the
// projectile's travel, where the shooter's own simulation has the explosion.
// Travel is the projectile's physics clock at impact minus its clock after the
// static projection: exact for bounces as well as straight flight, and the
// same quantity the client computes for its predicted copy.  Applies whether
// the impact fell inside the initial forward or later in flight; in the
// latter case the due time is simply ahead of now by what the forward
// removed.  A touch the engine delivers outside the integrator (a player
// walking into the projectile) has no impact clock and uses real time.  A due
// time within a server frame of the fire lands on the fire command itself
// during initial forwarding. Later impacts use full travel plus at least one
// firing command of lead, since physics finds them after the command drain.
float AntilagKnock(entity e, float dmg) {
    e.forward_knock = -1;
    if (!RewindFlagEnabled(REWIND_FORWARD_PROJ_SELFKNOCK))
        return FALSE;
    if (e.owner.classname != "player" || !e.fire_cmd_time)
        return FALSE;

    entity knock_e = spawn();

    setorigin(knock_e, e.origin);
    setsize(knock_e, '0 0 0', '0 0 0');
    knock_e.owner = e.owner;
    knock_e.knock_queued_seq = e.owner.cmd_sequence;
    knock_e.knock_spawn_gen = e.owner.spawn_gen;
    knock_e.classname = e.classname;
    knock_e.oldenemy = other;
    knock_e.heat = dmg;
    knock_e.filter_ent = e;

    float impact_at = e.impact_phys_time ? e.impact_phys_time : RealTime();
    float ttime = max(impact_at - e.s_time, 0);

    if (ttime > SERVER_FRAME_DT)
        e.forward_knock = e.fire_cmd_time + ttime;
    else
        e.forward_knock = e.fire_cmd_time;   // on the fire command itself
    // A later physics impact is discovered after this frame's commands.
    // Leave the next command room to consume it without catch-up travel.
    // Initial forwarding has no first_phys_time yet and keeps the fire rule,
    // up to the end the client also holds (Forward_Projectile).
    if (e.first_phys_time || (e.phys_forward_end && impact_at > e.phys_forward_end))
        e.forward_knock = e.fire_cmd_time + ttime + max(KNOCK_LEAD, e.self_knock_lead);
    knock_e.forward_knock = e.forward_knock;
    e.knock_org = e.origin;   // before the visual pullback below

    // The same two columns the grenade path prints, for the same reason: a
    // mismatch is a tie the client can still win only if the command the due
    // falls in has not run yet.  This path has never printed them, so its
    // exposure to a burst is unmeasured -- and it is a different exposure.  A
    // rocket jump can be fired, flown, detonated and the trajectory bent inside
    // one round trip, so the due is a command clock the server has not been
    // sent yet; reach is then simply the travel and nothing can overtake it.
    // What is worth watching is the impact that lands late in flight, past what
    // the forward projection covered, where the chain has had time to reach the
    // due on its own.  ahead says which of the two this was: how far past world
    // time -- in this player's own clock -- the due sits.
    rj_trace("S: impact t=%.3f org=%v ttime=%.1fms due=%.4f fire=%.4f fwd=%.0fms",
             time, e.origin, ttime * 1000, e.forward_knock, e.fire_cmd_time, e.antilag_ms);
    rj_trace(" at seq=%.0f clk=%.5f reach=%.2fms ahead=%.2fms\n",
             e.owner.cmd_sequence, e.owner.cmd_clock,
             (e.forward_knock - e.owner.cmd_clock) * 1000,
             (e.forward_knock - (RealTime() + e.owner.cmd_clock_skew)) * 1000);
    knock_e.knock_next = e.owner.pending_knock;
    e.owner.pending_knock = knock_e;
    knock_e.knock_order = ++next_knock_order;
    Knock_SendOrder(knock_e, e);
    knock_e.think = T_Knock_Expire;
    knock_e.nextthink = knock_e.forward_knock + 1;

    return TRUE;
}

void () T_MissileTouch = {
    local float damg;

    if (self.voided)
        return;
    self.voided = 1;

    damg = 92 + random() * 20;

    deathmsg = self.weapon;

    if (other.health) {
        // Hurt them for the roll, shove them for the constant.
        knock_damage = KNOCK_DIRECT_DMG;
        TF_T_Damage(other, self, self.owner, damg, TF_TD_NOTTEAM,
                    TF_TD_OTHER);
    }

    float dmg = (self.owner.classname == "building_sentrygun") ? 150 : 92;
    entity ignore_self = AntilagKnock(self, dmg) ? self.owner : __NULL__;
    vector ovel = self.owner.velocity;

    // Everyone else's push is held for the command their explosion clock
    // reaches, the same way the shooter's own is.  The flight time is measured
    // from the projectile's own clock, which both sides run from the same
    // start, so it is a duration rather than an instant.
    float impact_at = self.impact_phys_time ? self.impact_phys_time : RealTime();
    blast_due = impact_at;
    // From where the client starts its copy, not from where we started ours.
    // s_time is the instant before the static projection; what they were sent
    // is the instant after, and measuring the flight between the two ends made
    // our delay ten to fifteen milliseconds longer than theirs -- most of a
    // command, on a push matched by command.
    blast_delay = max(impact_at - (self.first_phys_time ? self.first_phys_time
                                                        : self.s_time), 0);
    blast_proj = self;
    blast_base = dmg;
    T_RadiusDamage(self, self.owner, dmg, other, ignore_self);
    blast_due = 0;
    blast_delay = 0;
    blast_proj = world;
    {
        rj_trace("S: touch t=%.3f own=%s org=%v deferred=%.0f fwd=%.0fms\n",
                 time, self.owner.classname, self.origin, (float)(ignore_self != __NULL__), self.antilag_ms);
        if (!ignore_self && self.owner.velocity != ovel) {
            rj_trace("S: knock t=%.3f due=%.3f late=0.0ms org=%v vel=%v -> %v og=%.0f\n",
                     time, time, self.owner.origin, ovel, self.owner.velocity,
                     (float)!!(self.owner.flags & FL_ONGROUND));
            self.owner.rj_trace_until = time + 0.4;
        }
    }

    self.origin = self.origin - 8 * normalize(self.velocity);

    WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
    WriteByte(MSG_MULTICAST, TE_EXPLOSION);
    WriteCoord(MSG_MULTICAST, self.origin_x);
    WriteCoord(MSG_MULTICAST, self.origin_y);
    WriteCoord(MSG_MULTICAST, self.origin_z);
    multicast(self.origin, MULTICAST_PHS);

    dremove_sent(self);
};

void W_FireRocket(vector org, vector v_ang) = {
    entity proj = FOProj_Create(FPP_ROCKET);
    proj.owner = self;
    proj.movetype = MOVETYPE_FLYMISSILE;
    proj.solid = SOLID_BBOX;

    makevectors(v_ang);
    proj.velocity = v_forward * FPP_Get(FPP_ROCKET)->speed;
    proj.angles = vectoangles(proj.velocity);

    proj.touch = T_MissileTouch;
    proj.voided = 0;

    proj.nextthink = time + 5;
    proj.think = SUB_Remove;

    proj.weapon = DMSG_ROCKETL;
    proj.classname = "proj_rocket";
    proj.origin = org + v_forward * 8 + '0 0 16';

    FOProj_Finalize(proj);

    KickPlayer(-2, self);
};

void (entity from, float damage) LightningHit = {
    WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
    WriteByte(MSG_MULTICAST, TE_LIGHTNINGBLOOD);
    WriteCoord(MSG_MULTICAST, trace_endpos_x);
    WriteCoord(MSG_MULTICAST, trace_endpos_y);
    WriteCoord(MSG_MULTICAST, trace_endpos_z);
    multicast(trace_endpos, MULTICAST_PVS);

    TF_T_Damage(trace_ent, from, from, damage, TF_TD_NOTTEAM,
                TF_TD_ELECTRICITY);
};

void (vector p1, vector p2, entity from, float damage) LightningDamage = {
    local entity e1;
    local entity e2;
    local vector f;

    f = p2 - p1;
    normalize(f);
    f_x = 0 - f_y;
    f_y = f_x;
    f_z = 0;
    f = f * 16;
    e2 = world;
    e1 = world;

    traceline(p1, p2, 0, self);
    if (trace_ent.takedamage) {

        LightningHit(from, damage);
        if (self.classname == "player")
            if (other.classname == "player")
                trace_ent.velocity_z = trace_ent.velocity_z + 400;
    }
    e1 = trace_ent;
    traceline(p1 + f, p2 + f, 0, self);
    if ((trace_ent != e1) && trace_ent.takedamage)
        LightningHit(from, damage);

    e2 = trace_ent;
    traceline((p1 - f), (p2 - f), 0, self);
    if (((trace_ent != e1) && (trace_ent != e2)) && trace_ent.takedamage)
        LightningHit(from, damage);
};

void () W_FireLightning = {
    local vector org;
    local float cells;

    if (self.ammo_cells < 1) {
        W_ChangeToBestWeapon();
        return;
    }
    if (self.waterlevel > 1) {
        cells = self.ammo_cells;
        self.ammo_cells = 0;
        W_UpdateCurrentWeapon(self);
        deathmsg = DMSG_LIGHTNING;
        T_RadiusDamage(self, self, 35 * cells, world);
        return;
    }
    if (self.t_width < time) {
        FO_Sound(self, CHAN_WEAPON, "weapons/lhit.wav", 1, ATTN_NORM);
        self.t_width = time + 0.6;
    }
    KickPlayer(-2, self);

    self.ammo_cells = self.ammo_cells - 1;

    org = self.origin + '0 0 16';
    traceline(org, org + v_forward * 600, 1, self);

    WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
    WriteByte(MSG_MULTICAST, TE_LIGHTNING2);
    WriteEntity(MSG_MULTICAST, self);
    WriteCoord(MSG_MULTICAST, org_x);
    WriteCoord(MSG_MULTICAST, org_y);
    WriteCoord(MSG_MULTICAST, org_z);
    WriteCoord(MSG_MULTICAST, trace_endpos_x);
    WriteCoord(MSG_MULTICAST, trace_endpos_y);
    WriteCoord(MSG_MULTICAST, trace_endpos_z);
    multicast(org, MULTICAST_PHS);

    LightningDamage(self.origin, trace_endpos + v_forward * 4, self, 30);
};

void RenderExplosion(vector origin) {
    WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
    WriteByte(MSG_MULTICAST, TE_EXPLOSION);
    WriteCoord(MSG_MULTICAST, origin_x);
    WriteCoord(MSG_MULTICAST, origin_y);
    WriteCoord(MSG_MULTICAST, origin_z);
    multicast(origin, MULTICAST_PHS);
}
void T_RadiusBounce(entity inflictor, entity attacker, float bounce,
                    entity ignore);

// REQUIRES: e.gren_type is set and supported by FO_GrenGetExp
void FO_GrenExplode(entity e) {
    FO_GrenExp exp;
    ASSERTF_TRUE(FO_GrenGetExp(e.fpp.gren_type, exp));

    deathmsg = exp.deathmsg;
    // Where it came to rest.  The client's copy bounces on its own and settles
    // a little apart from ours, and the whole push direction reads from this.
    e.knock_org = e.origin;
    // The fuse time the client predicted this explosion from, so both sides
    // hang the push on the same command.
    blast_due = e.fpp.expires_at;
    blast_delay = max(e.fpp.expires_at - e.created_at, 0);   // what was left of the fuse
    blast_proj = e;
    blast_base = exp.dmg;

    // findradius still gathers at server-now.  Everything measured after the
    // gather -- falloff, direction, reach -- is taken at each victim's own
    // command edge instead, per player, which one rewind of the whole world
    // could only approximate.  What is left is a target near the very edge of
    // the radius being gathered on a different basis from the one it is then
    // measured on; the rewind that used to sit here traded that for a single
    // instant wrong for everyone but the one it was computed from.
    if (exp.type == KNOCK_RADIUS)
        T_RadiusDamage(self, self.owner, exp.dmg, world);
    else if (exp.type == KNOCK_BOUNCE)
        T_RadiusBounce(self, self.owner, exp.dmg, world);

    blast_due = 0;
    blast_delay = 0;
    blast_proj = world;

    RenderExplosion(e.origin);
}

void FO_T_GrenExplode() {
    FO_GrenExplode(self);
    dremove_sent(self);   // carries knock_org out before it goes
}

void () GrenadeExplode = {
    local entity te;
    float use_antilag = FALSE;

    if (self.voided)
        return;
    self.voided = 1;

    if (self.owner.has_disconnected != 1) {
        deathmsg = self.weapon;
        T_RadiusDamage(self, self.owner, 120, world);
    }

    if (self.no_active_nail_grens != 0) {

        self.no_active_nail_grens = 0;
        self.owner.no_active_nail_grens =
            self.owner.no_active_nail_grens - 1;

        te = find(world, classname, "grenade");
        while (te) {
            if ((te.owner == self.owner) && (te.no_active_nail_grens > 0))
                te.no_active_nail_grens = te.no_active_nail_grens - 1;
            te = find(te, classname, "grenade");
        }
    }

    RenderExplosion(self.origin);
    dremove(self);
};

// The grenade launcher's fuse.  Through the shared grenade blast, so the firer's
// command can claim it on its due as it does a thrown grenade's
// (PlayerGren_Blast), and the client predicts the push from the same fuse.  A
// disconnected owner's still does no damage, as GrenadeExplode has it.
void () GL_FuseExplode = {
    if (self.owner.has_disconnected == 1) {
        RenderExplosion(self.origin);
        dremove(self);
        return;
    }
    FO_T_GrenExplode();
};

void () GrenadeTouch = {
    if (other == self.owner)
        return;

    if (other.takedamage == DAMAGE_AIM) {
        GrenadeExplode();
        return;
    }
    FO_Sound(self, CHAN_WEAPON, "weapons/bounce.wav", 1, ATTN_NORM);

    if (self.velocity == '0 0 0')
        self.avelocity = '0 0 0';
};

void () ExplodeOldestPipebomb = {
    local entity pipe;
    local entity oldest = world;
    local float numpipes = 0;
    local float numpipes_total = 0;
    local float detpipe_limit = rint(GetTeamRole(self.team_no)->detpipe_limit);
    Team_Role * r = GetTeamRole(self.team_no);
    
    pipe = find(world, classname, "pipebomb");
    while (pipe != world) {
        if (pipe.owner == self) {
            numpipes = numpipes + 1;
            if (oldest == world || oldest.nextthink > pipe.nextthink)
                oldest = pipe;
        }
        if (pipe.owner.team_no == self.team_no)
            numpipes_total = numpipes_total + 1;
        pipe = find(pipe, classname, "pipebomb");
    }

    if (((numpipes >= detpipe_limit && detpipe_limit >= 0)
                || (numpipes_total >= detpipe_limit_world && detpipe_limit_world >= 0))
                && oldest != world) {
        oldest.nextthink = time + 0.5;
    }
};

float GrenBlastGrace(entity owner);   // tfort.qc
void W_FireGrenade(vector org, vector v_ang) {
    Pred_Sound(SND_GREN);
    KickPlayer(-2, self);

    entity proj = FOProj_Create(FPP_GRENADE);
    proj.voided = 0;
    proj.owner = self;
    proj.movetype = MOVETYPE_BOUNCE;
    proj.solid = SOLID_BBOX;
    if (FO_CurrentWeapon() == WEAP_GRENADE_LAUNCHER || cb_prematch) {
        proj.weapon = 5;
        proj.classname = "grenade";
        proj.touch = GrenadeTouch;
        proj.fpp.gren_type = GREN_RED;
        // The fuse, as a thrown hand grenade has it (FO_SpawnThrownGrenade).
        // Without an expiry the client had no blast to predict and every push
        // of the firer's own grenade came back as a correction.  The think
        // compares world time against it, so it is a world instant (the same
        // number the think always used); the same instant on the firer's chain
        // is the due the command that reaches it claims the blast on, and the
        // think waits a grace past the fuse for that command.  Fired outside a
        // command there is no chain, and it goes off on the fuse as before.
        proj.fpp.expires_at = time + 2.5;
        proj.think = GL_FuseExplode;
        proj.nextthink = proj.fpp.expires_at;
        if (cmd_real_time && self.classname == "player") {
            proj.blast_cmd_due = proj.fpp.expires_at + (time - RealTime());
            proj.gren_next = self.held_gren;
            self.held_gren = proj;
            proj.nextthink += GrenBlastGrace(self);
        }
    } else {
        self.pipecooldown = time + tf_config.pipe_cooldown;
        ExplodeOldestPipebomb();
        proj.classname = "pipebomb";
        proj.touch = PipebombTouch;
        proj.nextthink = time + 120;
        proj.weapon = 11;
        proj.team_no = self.team_no;
        proj.fpp.gren_type = GREN_PIPE;
        proj.think = GrenadeExplode;
    }
    makevectors(v_ang);
    if (self.v_angle_x) {
        proj.velocity = (v_forward * 600) +
            (200 + shared_crandom(PRNG_WEAP) * 10) * v_up +
            (shared_crandom(PRNG_WEAP) * 10 * v_right);
    } else {
        proj.velocity = v_forward * 600;
        proj.velocity_z = 200;
    }
    proj.angles = vectoangles(proj.velocity);
    setorigin(proj, org);

    FOProj_Finalize(proj);
};

void () spike_touch;
void () superspike_touch;

entity (int fpp_type, vector offset) W_FireNail = {
    entity proj = FOProj_Create(fpp_type);
    proj.voided = 0;
    proj.owner = self;
    proj.movetype = MOVETYPE_FLYMISSILE;
    proj.solid = SOLID_BBOX;

    proj.angles = vectoangles(v_forward);
    proj.classname = "spike";
    proj.think = SUB_Remove;
    proj.nextthink = time + 6;
    setorigin(proj, self.origin + offset + '0 0 16');

    proj.velocity = v_forward * FPP_Get(fpp_type)->speed;

    if (fpp_type == FPP_NAIL) {
        proj.weapon = DMSG_NAILGUN;
        proj.touch = spike_touch;
    } else { // fpp_type == FPP_SUPER_NAIL
        proj.weapon = DMSG_SNAILGUN;
        proj.touch = superspike_touch;
    }

    FOProj_Finalize(proj);

    return proj;
};

void (float ox) W_FireSpikes = {
    FO_WeapState ws;
    FO_FillCurrentWeapState(&ws);
    FO_WeapInfo* wi = ws.wi;

    makevectors(self.v_angle);

    if (!ws->ammo_remaining || *ws->ammo_remaining < wi->ammo_per_shot) {
        W_ChangeToBestWeapon();
        return;
    }

    *ws->ammo_remaining -= wi->ammo_per_shot;
    if (wi->needs_reload)
        *ws->clip_fired += wi->ammo_per_shot;

    if (wi->weapon == WEAP_NAILGUN)
        W_FireNail(FPP_NAIL, v_right * ox);
    else
        W_FireNail(FPP_SUPER_NAIL, '0 0 0');

    LogEventAttack(self);
    KickPlayer(-3, self);
    Attack_Finished(wi->attack_time);
};

void () t_climb = {

	if (time < self.heat)
		return;
		
	self.heat = time + 0.1;

	if (other.classname != "player")
	return;

	if (spurs_enabled == 0)
	return;

	if (other.items & IT_KEY1 && spurs_flag == 0 )
	return;
	    
	if (other.items & IT_KEY2 && spurs_flag == 0 )
	return;

	if(other == self.owner || spurs_enabled == 3 || ((self.owner.team_no == other.team_no) && spurs_enabled == 2))
		{
			if (self.origin_z > other.origin_z){
				other.velocity_z = spurs_boost;

			}
			
		if(spurs_consume)
			dremove(self);
		}

};

void (entity e) ConvertToSpurs =
{
	e.origin = self.origin + ( normalize(self.velocity) * -5);
	e.movetype = MOVETYPE_NONE;
	e.velocity = '0 0 0';
	e.solid = SOLID_TRIGGER;
	e.touch = t_climb;
	e.think = SUB_Remove;
	e.nextthink = time + spurs_duration;
	e.heat = time;
};

void () spike_touch = {
    if (self.voided)
        return;
    self.voided = 1;

    if (other.solid == SOLID_TRIGGER)
        return;

    if (other.takedamage) {
        spawn_touchblood(9);
        deathmsg = self.weapon;
        if (self.owner.classname == "grenade") {
            TF_T_Damage(other, self, self.owner.owner, 9, TF_TD_NOTTEAM,
                        TF_TD_NAIL);
        } else {
            TF_T_Damage(other, self, self.owner, ng_damage, TF_TD_NOTTEAM,
                    TF_TD_NAIL);
        }

        dremove_sent(self);
    } else {
        WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
        if (self.classname == "wizspike")
            WriteByte(MSG_MULTICAST, TE_WIZSPIKE);
        else if (self.classname == "knightspike")
            WriteByte(MSG_MULTICAST, TE_KNIGHTSPIKE);
        else
            WriteByte(MSG_MULTICAST, TE_SPIKE);
        WriteCoord(MSG_MULTICAST, self.origin_x);
        WriteCoord(MSG_MULTICAST, self.origin_y);
        WriteCoord(MSG_MULTICAST, self.origin_z);
        multicast(self.origin, MULTICAST_PHS);

        if(other.classname == "worldspawn" && spurs_enabled > 0) {
            if(self.owner.playerclass == PC_SCOUT && spurs_scout == 1 ||
               self.owner.playerclass == PC_SPY && spurs_spy == 1) {
                ConvertToSpurs(self);
                return;
            }
        }

        dremove_sent(self);
   }
};

void () superspike_touch = {
    local float ndmg;

    if (self.voided)
        return;
    self.voided = 1;

    if (other == self.owner)
        return;

    if (other.solid == SOLID_TRIGGER)
        return;

    if (other.takedamage) {
        spawn_touchblood(18);
        deathmsg = self.weapon;
        if (deathmsg == DMSG_GREN_NAIL || deathmsg == DMSG_GREN_BURST) {
            ndmg = 40;
        }
        else {
            ndmg = sng_damage;
        }

        if (self.owner.classname == "grenade")
            TF_T_Damage(other, self, self.owner.owner, ndmg, TF_TD_NOTTEAM,
                        TF_TD_NAIL);
        else
            TF_T_Damage(other, self, self.owner, ndmg, TF_TD_NOTTEAM,
                        TF_TD_NAIL);
    } else {
        WriteByte(MSG_MULTICAST, SVC_TEMPENTITY);
        WriteByte(MSG_MULTICAST, TE_SUPERSPIKE);
        WriteCoord(MSG_MULTICAST, self.origin_x);
        WriteCoord(MSG_MULTICAST, self.origin_y);
        WriteCoord(MSG_MULTICAST, self.origin_z);
        multicast(self.origin, MULTICAST_PHS);
    }
    dremove_sent(self);
};

void W_UpdateWeaponModel(entity pl) {
    FO_WeapState ws;
    FO_FillWeapState(pl, pl.current_slot, &ws);
    FO_WeapInfo* wi = ws.wi;

    // Interruptible, the weapon reloads after every shot and can still fire.
    float hidden = ReloadInterrupt() ? TFSTATE_NO_WEAPON :
                                       (TFSTATE_RELOADING | TFSTATE_NO_WEAPON);
    if (pl.tfstate & hidden == 0)
        pl.weaponmodel = (wi->models)->model;
    else
        pl.weaponmodel = "";
}

void (entity pl) W_UpdateCurrentWeapon = {
    entity oldself;

    if ((pl.health <= 0) || IsSlotNull(pl.current_slot))
        return;

    FO_WeapState ws;
    FO_FillWeapState(pl, pl.current_slot, &ws);
    FO_WeapInfo* wi = ws.wi;

    pl.items &= ~(IT_SHELLS | IT_NAILS | IT_ROCKETS | IT_CELLS);
    // TODO: Shouldn't this always be union?  Carrying prior behavior for now.
    pl.items |= (wi->items)->ammo_mask;
    pl.weapon = (wi->items)->it_weapon;

    W_UpdateWeaponModel(pl);
    pl.weaponframe = 0;

    // refresh engineer build menu when ammo updated
    if (!Menu_Engineer_Refresh(pl) && pl.menu_input == Menu_Drop_Input) {
        oldself = self;
        self = pl;
        Menu_Drop();
        self = oldself;
    }
};

Slot W_BestWeaponSlot()  {
    FO_WeapState ws;
    for (float i = 1; i <= TF_NUM_SLOTS; i++) {
        Slot slot = MakeSlot(i);
        FO_FillWeapState(self, slot, &ws);
        FO_WeapInfo* wi = ws->wi;

        // We don't need to handle out of ammo medi/spanner here because of
        // fallback below.
        if (ws.weapon != WEAP_NONE &&
            (wi->ammo_type == AMMO_NONE || (*ws.ammo_remaining >= wi->ammo_per_shot)))
            return slot;
    }
    return SlotMelee;
};

void () W_ChangeToBestWeapon = {
    W_ChangeWeaponSlot(W_BestWeaponSlot());
}

void () player_axe1;
void () player_axeb1;
void () player_spanner1;
void () player_knife1;
void () player_knifeb1;
void () player_shot1;
void () player_nail1;
void () player_light1;
void () player_rocket1;
void () player_autorifle1;

void () player_asscan_up1;

void () player_medikit1;
void () player_medikitb1;

float AssCanTryBeginFire();

void () W_Attack = {
    FO_WeapState ws;
    FO_FillCurrentWeapState(&ws);
    FO_WeapInfo* wi = ws->wi;

    if (self.has_disconnected == TRUE)
        return;

    if (self.tfstate & TFSTATE_NO_WEAPON)
        return;

    if (no_fire_mode)
        return;

    // Interruptible, a loaded shot ends the reload; an empty clip does nothing.
    if (self.tfstate & TFSTATE_RELOADING && !FO_StopReload(TRUE))
        return;

    // Out of ammo?
    if (wi->ammo_type != AMMO_NONE &&
        *ws->ammo_remaining < wi->ammo_per_shot) {
        W_ChangeToBestWeapon();
        return;
    }

    // Fired into forced reload?
    if (FO_CheckForReload())
        return;

    if ((self.is_undercover || (self.undercover_team != 0)) ||
        (self.undercover_skin != 0))
        Spy_RemoveDisguise(self);

    makevectors(self.v_angle);
    self.show_hostile = time + 1;

    if (ws.weapon == WEAP_AXE) {
        Pred_Sound(SND_AXE);
        if (shared_prng(PRNG_WEAP) < 0.5)
            player_axe1();
        else
            player_axeb1();
    } else if (ws.weapon == WEAP_KNIFE) {
        Pred_Sound(SND_AXE);
        if (shared_prng(PRNG_WEAP) < 0.5)
            player_knife1();
        else
            player_knifeb1();
    } else if (ws.weapon == WEAP_SPANNER) {
        Pred_Sound(SND_AXE);
        player_spanner1();
    } else if (ws.weapon == WEAP_SHOTGUN) {
        player_shot1();
        W_FireShotgun();
    } else if (ws.weapon == WEAP_SUPER_SHOTGUN) {
        player_shot1();
        W_FireSuperShotgun();
    } else if (ws.weapon == WEAP_NAILGUN) {
        player_nail1();
    } else if (ws.weapon == WEAP_SUPER_NAILGUN) {
        player_nail1();
    } else if (ws.weapon == WEAP_GRENADE_LAUNCHER) {
        player_rocket1();
        self.ammo_rockets = self.ammo_rockets - 1;
        W_FireGrenade(self.origin, self.v_angle);
    } else if (ws.weapon == WEAP_PIPE_LAUNCHER) {
        player_rocket1();
        self.ammo_rockets = self.ammo_rockets - 1;
        // Not from the death ghost: the death already detonated the pipes,
        // and one laid after it lies there unexplained.  The shot is still
        // taken, so the ghost's cycle and ammo stay in step with what the
        // client predicted; the client's own copy of the pipe expires unclaimed.
        if (!ghost_command)
            W_FireGrenade(self.origin, self.v_angle);
    } else if (ws.weapon == WEAP_ROCKET_LAUNCHER) {
        player_rocket1();
        self.ammo_rockets = self.ammo_rockets - 1;
        W_FireRocket(self.origin, self.v_angle);
    } else if (ws.weapon == WEAP_LIGHTNING) {
        player_light1();
        FO_Sound(self, CHAN_AUTO, "weapons/lstart.wav", 1, ATTN_NORM);
    } else if (ws.weapon == WEAP_SNIPER_RIFLE) {
        if (self.flags & FL_ONGROUND) {
            player_shot1();
            W_FireSniperRifle();
        }
    } else if (ws.weapon == WEAP_AUTO_RIFLE) {
        player_autorifle1();
        W_FireAutoRifle();
    } else if (ws.weapon == WEAP_ASSAULT_CANNON) {
        self.immune_to_check = time + 5;
        if (!AssCanTryBeginFire())
            W_ChangeToBestWeapon();
    } else if (ws.weapon == WEAP_FLAMETHROWER) {
        player_flamethrower1();
        W_FireFlame();
        if (self.waterlevel > 2)
            Attack_Finished(1);
        else
            Attack_Finished(0.15);
    } else if (ws.weapon == WEAP_INCENDIARY) {
        if (self.ammo_rockets >= 3) {
            player_rocket1();
            self.ammo_rockets = self.ammo_rockets - 3;
            W_FireIncendiaryCannon(self.origin, self.v_angle);
        } else if (time >= self.antispam_incendiary_cannon) {
            sprint(self, PRINT_HIGH, "Not enough ammo\n");
            self.antispam_incendiary_cannon = time + 3;
        }
    } else if (ws.weapon == WEAP_MEDIKIT) {
        Pred_Sound(SND_AXE);
        if (shared_prng(PRNG_WEAP) < 0.5)
            player_medikit1();
        else
            player_medikitb1();
    } else if (ws.weapon == WEAP_TRANQ) {
        player_shot1();
        W_FireTranq();
    } else if (ws.weapon == WEAP_RAILGUN) {
        player_shot1();
        W_FireRailgun();
    } else if (ws.weapon == WEAP_IMPELLER) {
        if (time < self.special_next)
            return;

        player_shot1();
        W_FireImpeller();
    }

    if (!wi->fire_in_anim) {
        Attack_Finished(wi->attack_time);
        if (wi->needs_reload) {
            *ws->clip_fired += wi->ammo_per_shot;
            FO_CheckForReload();
        }
    }

    //These weapons have to log each projectile launched/bullet fired
    // TODO: probably equivalent to fire_in_anim...
    if (ws.weapon != WEAP_ASSAULT_CANNON || ws.weapon != WEAP_NAILGUN ||
        ws.weapon != WEAP_SUPER_NAILGUN)
        LogEventAttack(self);
};

// An interruptible reload holds nothing up: W_Attack fires through it.
float WeaponReady() {
    float not_ready = ReloadInterrupt() ? TFSTATE_NO_WEAPON :
                                          (TFSTATE_RELOADING | TFSTATE_NO_WEAPON);
    if (time >= self.attack_finished && !(self.tfstate & not_ready))
        return TRUE;

    return FALSE;
}

void () W_PrintWeaponMessage = {
    switch (FO_CurrentWeapon())
    {
        case WEAP_GRENADE_LAUNCHER:
            sprint(self, PRINT_MEDIUM, "Normal grenade mode\n");
            break;
        case WEAP_PIPE_LAUNCHER:
            if (cb_prematch)
                sprint(self, PRINT_MEDIUM, "Pipebomb mode not available in prematch\n");
            else
                sprint(self, PRINT_MEDIUM, "Pipebomb mode\n");
            break;
        case WEAP_SNIPER_RIFLE:
            sprint(self, PRINT_MEDIUM, "Sniper rifle ready\n");
            break;
        case WEAP_AUTO_RIFLE:
            sprint(self, PRINT_MEDIUM, "Sniper rifle on fully automatic mode\n");
            break;
    }
};

float (float weap) W_GetSlot = {
    local float cf_pyro_impulses = self.setting_cfpi;
    if (weap == WEAP_ROCKET_LAUNCHER
                || weap == WEAP_SUPER_NAILGUN
                || weap == WEAP_SNIPER_RIFLE
                || (!cf_pyro_impulses && weap == WEAP_INCENDIARY)
                || (cf_pyro_impulses && weap == WEAP_FLAMETHROWER)
                || weap == WEAP_TRANQ
                || weap == WEAP_RAILGUN
                || weap == WEAP_ASSAULT_CANNON) {
        return 1;
    } else if (weap == WEAP_SUPER_SHOTGUN
                || weap == WEAP_AUTO_RIFLE
                || (!cf_pyro_impulses && weap == WEAP_FLAMETHROWER)
                || (cf_pyro_impulses && weap == WEAP_INCENDIARY)) {
        return 2;
    } else if (weap == WEAP_SHOTGUN) {
        if (self.playerclass == PC_SCOUT)
            return 2;
        else
            return 3;
    } else if (weap == WEAP_NAILGUN) {
        if (self.playerclass == PC_SCOUT)
            return 1;
        else
            return 3;
    }
    return 0;
};

float (float weap) W_OldGetSlot = {
    if (weap == WEAP_AXE
            || weap == WEAP_KNIFE
            || weap == WEAP_MEDIKIT
            || weap == WEAP_SPANNER)
        return 1;
    else if (weap == WEAP_SHOTGUN
                || weap == WEAP_SNIPER_RIFLE
                || weap == WEAP_TRANQ
                || weap == WEAP_RAILGUN)
        return 2;
    else if (weap == WEAP_SUPER_SHOTGUN
                || weap == WEAP_AUTO_RIFLE)
        return 3;
    else if (weap == WEAP_NAILGUN)
        return 4;
    else if (weap == WEAP_SUPER_NAILGUN
                || weap == WEAP_FLAMETHROWER)
        return 5;
    else if (weap == WEAP_FLAMETHROWER)
        return 6;
    else if (weap == WEAP_ROCKET_LAUNCHER                
                || weap == WEAP_ASSAULT_CANNON
                || weap == WEAP_INCENDIARY)
        return 7;
    else if (weap == WEAP_GRENADE_LAUNCHER)
        return 6;
    else if (weap == WEAP_PIPE_LAUNCHER)
        return 7;

    return 0;
};

void W_ChangeWeaponSlot(Slot slot) {
    if (self.playerclass == 0)
        return;

    if (IsSlotNull(slot))
        slot = SlotMelee;  // Make Nulls noticeable...

    FO_WeapState ws;
    FO_FillWeapState(self, slot, &ws);
    if (ws.weapon == WEAP_NONE || !FO_WeapAvailable(ws.weapon))
        return;

    // queue next weapon if queue is not empty or has changed
    if (IsSlotNull(self.queue_slot) || !IsSameSlot(slot, self.queue_slot))
        self.queue_slot = slot;

    // halt if weapon is not ready to be fired
    if (!WeaponReady())
        return;

    self.queue_slot = SlotNull;

    // We still allow swapping to medikit/spanner with no ammo.
    if (*ws->ammo_remaining == 0 && !IsSlotMelee(slot)) {
        sprint(self, PRINT_HIGH, "Not enough ammo\n");
        return;
    }

    if (IsSameSlot(slot, self.current_slot))
        return;

    // The reload in progress is the weapon in hand's: it stops with it.
    FO_StopReload(FALSE);

    self.last_slot = self.current_slot;
    self.current_slot = slot;

    W_UpdateCurrentWeapon(self);
    W_PrintWeaponMessage();
};

void W_ChangeQueuedWeaponIfReady() {
    if (!IsSlotNull(self.queue_slot) && WeaponReady())
        W_ChangeWeaponSlot(self.queue_slot);
}

void W_ChangeWeaponLast() {
    // Clearing queued counts as swap to whatever was pre-queued.
    if (!IsSlotNull(self.queue_slot))
        self.queue_slot = SlotNull;
    else if (!IsSlotNull(self.last_slot))
        W_ChangeWeaponSlot(self.last_slot);
};

void W_ChangeWeaponNext() {
    Slot slot = IsSlotNull(self.current_slot) ? SlotMelee : self.current_slot;
    W_ChangeWeaponSlot(FO_FindPrevNextWeaponSlot(self.playerclass, slot, FALSE));
}

void W_ChangeWeaponPrev() {
    Slot slot = IsSlotNull(self.current_slot) ? SlotMelee : self.current_slot;
    W_ChangeWeaponSlot(FO_FindPrevNextWeaponSlot(self.playerclass, slot, TRUE));
}

static struct {
    int special1;
    int special2;
} special_impulses[] = {
    {0, 0},
    {TF_DASH, TF_SCAN},
    {TF_ZOOMTOGGLE, 0},
    {0, 0},
    {TF_PB_DETONATE, TF_DETPACK_5},
    {TF_MEDIC_AURA_TOGGLE, 0},
    {TF_HVYWEAP_LOCK_TOGGLE, 0},
    {TF_AIRBLAST, 0},
    {TF_SPY_FEIGN, TF_DISGUISE_LAST_SPAWNED},
    {TF_ENGINEER_TOGGLEDISPENSER, TF_ENGINEER_TOGGLESENTRY},
};

static int ImpulseAllowed(int impulse) {
    switch (impulse) {  // Always allowed
        case TF_SHOWTF:
        case TF_CLASSHELP:
        case TF_SHOWLEGALCLASSES:
        case TF_CHANGEPC_SCOUT:
        case TF_CHANGEPC_SNIPER:
        case TF_CHANGEPC_SOLDIER:
        case TF_CHANGEPC_DEMOMAN:
        case TF_CHANGEPC_MEDIC:
        case TF_CHANGEPC_HVYWEAP:
        case TF_CHANGEPC_PYRO:
        case TF_CHANGEPC_SPY:
        case TF_CHANGEPC_ENGINEER:
        case TF_CHANGEPC_RANDOM:
        case TF_CHANGETEAM:
        case TF_CHANGECLASS:
        case TF_HELP_MAP:
        case TF_NAILGREN_INFO:
        case TF_STATUS_QUERY:
        case TF_TEAM_1:
        case TF_TEAM_2:
        case TF_TEAM_3:
        case TF_TEAM_4:
        case TF_TEAM_SCORES:
        case TF_TEAM_CLASSES:
        case TF_PLAYER_READY:
        case TF_PLAYER_NOT_READY:
            return TRUE;  // Always allowed
    }

    if (cease_fire || self.deadflag || self.playerclass == 0)
        return FALSE;

    // Prematch takes nothing away: warming up is the match's own game, plus
    // the invulnerability toggle.
    if (cb_prematch && impulse == TF_PREMATCH_INVULN)
        return TRUE;

    if (IsFeigned(self)) {
        // Only impulses below allowed
        switch (impulse) {
            case TF_SPECIAL_SKILL1:
            case TF_SPECIAL_SKILL2:
            case TF_MEDIC_HELPME:
            case TF_SPY_FEIGN:
            case TF_SPY_FEIGN_SILENT:
            case TF_SPY_UNFEIGN:
            case TF_GRENADE_1:
            case TF_GRENADE_2:
            case TF_GRENADE_PT_1:
            case TF_GRENADE_PT_2:
                break;
            default:
                return FALSE;
        }
    }

    // Race (share/race.qc): nothing acts during the countdown hold.
    if (self.race_phase == RACE_HOLD && Race_ActionImpulse(impulse))
        return FALSE;

    if (self.tfstate & TFSTATE_NO_WEAPON) {
        // Impulses below blocked, others allowed
        switch (impulse) {
            case TF_WEAPNEXT:
            case TF_WEAPPREV:
            case TF_RELOAD:
            case TF_RELOAD_SLOT1:
            case TF_RELOAD_SLOT2:
            case TF_RELOAD_SLOT3:
            case TF_RELOAD_NEXT:
            case TF_DETPACK_5:
            case TF_DETPACK_20:
            case TF_DETPACK_50:
            case TF_DROP_AMMO:
                return FALSE;
        }
    }

    // Final filter
    switch (impulse) {
        case TF_PREMATCH_INVULN:
            return FALSE;  // Only allowed in prematch, above

        case TF_DASH:
        case TF_SCAN:
        case TF_SCAN_ENEMY:
        case TF_SCAN_FRIENDLY:
        case TF_SCAN_SOUND:
            return self.playerclass == PC_SCOUT;

        case TF_SPY_SPY:
        case TF_SPY_FEIGN:
        case TF_SPY_FEIGN_SILENT:
        case TF_SPY_UNFEIGN:
        case TF_DISGUISE_RESET:
        case TF_DISGUISE_SCOUT:
        case TF_DISGUISE_SNIPER:
        case TF_DISGUISE_SOLDIER:
        case TF_DISGUISE_DEMOMAN:
        case TF_DISGUISE_MEDIC:
        case TF_DISGUISE_HWGUY:
        case TF_DISGUISE_PYRO:
        case TF_DISGUISE_ENGINEER:
        case TF_DISGUISE_BLUE:
        case TF_DISGUISE_RED:
        case TF_DISGUISE_YELLOW:
        case TF_DISGUISE_GREEN:
        case TF_DISGUISE_ENEMY:
        case TF_DISGUISE_LAST:
        case TF_DISGUISE_LAST_SPAWNED:
            return self.playerclass == PC_SPY;

        case TF_ENGINEER_BUILD:
        case TF_ENGINEER_DETSENTRY:
        case TF_ENGINEER_DETDISP:
        case TF_ENGINEER_TOGGLEDISPENSER:
        case TF_ENGINEER_TOGGLESENTRY:
            return self.playerclass == PC_ENGINEER;

        case TF_AIRBLAST:
            return self.playerclass == PC_PYRO;

        case TF_HVYWEAP_LOCK_TOGGLE:
            return self.playerclass == PC_HVYWEAP;

        case TF_DEMOMAN_DETPACK:
        case TF_DETPACK:
        case TF_DETPACK_5:
        case TF_DETPACK_20:
        case TF_DETPACK_50:
            return self.playerclass == PC_DEMOMAN;

        case TF_ADMIN_CEASEFIRE:
        case TF_ADMIN_COUNTPLAYERS:
        case TF_ADMIN_CYCLEDEAL:
        case TF_ADMIN_KICK:
        case TF_ADMIN_BAN:
        case TF_ADMIN_NEXT:
        case TF_ADMIN_LISTIPS:
        case TF_ADMIN_CLANMODE:
        case TF_ADMIN_QUADMODE:
        case TF_ADMIN_DUELMODE:
        case TF_ADMIN_ADMINMENU:
        case TF_ADMIN_FORCESTARTMATCH:
        case TF_ADMIN_READYSTATUS:
            return self.is_admin;

        default:
            return TRUE;
    }
}

void ExecImpulseCommand(int impulse, int arg = 0) {
    if (impulse == TF_SPECIAL_SKILL1) {
        if (cb_prematch)
            impulse = TF_PREMATCH_INVULN;
        else
            impulse = special_impulses[self.playerclass].special1;
    } else if (impulse == TF_SPECIAL_SKILL2) {
        impulse = special_impulses[self.playerclass].special2;
    }

    if (!impulse || !ImpulseAllowed(impulse))
        return;

    switch (impulse) {
        case TF_SHOWTF:
            TeamFortress_ShowTF(); break;
        case TF_CLASSHELP:
            Help_Show(); break;
        case TF_SHOWLEGALCLASSES:
            TeamFortress_DisplayLegalClasses(); break;
        case TF_CHANGEPC_SCOUT:
            TeamFortress_ChangeClass(PC_SCOUT); break;
        case TF_CHANGEPC_SNIPER:
            TeamFortress_ChangeClass(PC_SNIPER); break;
        case TF_CHANGEPC_SOLDIER:
            TeamFortress_ChangeClass(PC_SOLDIER); break;
        case TF_CHANGEPC_DEMOMAN:
            TeamFortress_ChangeClass(PC_DEMOMAN); break;
        case TF_CHANGEPC_MEDIC:
            TeamFortress_ChangeClass(PC_MEDIC); break;
        case TF_CHANGEPC_HVYWEAP:
            TeamFortress_ChangeClass(PC_HVYWEAP); break;
        case TF_CHANGEPC_PYRO:
            TeamFortress_ChangeClass(PC_PYRO); break;
        case TF_CHANGEPC_SPY:
            TeamFortress_ChangeClass(PC_SPY); break;
        case TF_CHANGEPC_ENGINEER:
            TeamFortress_ChangeClass(PC_ENGINEER); break;
        case TF_CHANGEPC_RANDOM:
            TeamFortress_ChangeClass(PC_RANDOM); break;
        case TF_CHANGETEAM:
            if (self.playerclass != 0 && deathmatch == 3 && !cb_prematch)
                Menu_Team(0);
            break;
        case TF_CHANGECLASS:
            if (self.playerclass != 0 && deathmatch == 3 && !cb_prematch)
                Menu_Class(0);
            break;
        case TF_HELP_MAP:
            TeamFortress_HelpMap(); break;
        case TF_NAILGREN_INFO:
            TeamFortress_NailGrenInfo(); break;
        case TF_STATUS_QUERY:
            TeamFortress_StatusQuery(); break;
        case TF_TEAM_1:
            if (number_of_teams > 0)
                TeamFortress_TeamSet(1);
            break;
        case TF_TEAM_2:
            if (number_of_teams > 1)
                TeamFortress_TeamSet(2);
            break;
        case TF_TEAM_3:
            if (number_of_teams > 2)
                TeamFortress_TeamSet(3);
            break;
        case TF_TEAM_4:
            if (number_of_teams > 3)
                TeamFortress_TeamSet(4);
            break;
        case TF_TEAM_SCORES:
            TeamFortress_TeamShowScores(0); break;
        case TF_TEAM_CLASSES:
            TeamFortress_TeamShowMemberClasses(self); break;
        case TF_PLAYER_READY:
            if (pugmode)
                Pug_PlayerReady();
            else if (clanbattle == 1) {
                if (!cb_prematch)
                    sprint (self, 2, "Match already in progress...\n");
                else
                    PlayerReady();
            }
            break;
        case TF_PLAYER_NOT_READY:
            if (pugmode)
                Pug_PlayerNotReady();
            else if (clanbattle == 1) {
                if (!cb_prematch)
                    sprint (self, 2, "Match already in progress...\n");
                else
                    PlayerNotReady();
            }
            break;
        case TF_PREMATCH_INVULN:
            ToggleInvincibility(); break;
        case TF_GRENADE_1:
            TeamFortress_PrimeGrenade(1, TRUE); break;
        case TF_GRENADE_2:
            TeamFortress_PrimeGrenade(2, TRUE); break;
        case TF_GRENADE_T:
            TeamFortress_ThrowGrenade(); break;
        case TF_GRENADE_PT_1:
            TeamFortress_PrimeThrowGrenade(1); break;
        case TF_GRENADE_PT_2:
            TeamFortress_PrimeThrowGrenade(2); break;
        case TF_WEAPLAST:
            W_ChangeWeaponLast(); break;
        case TF_TOGGLEVOTE:
            Vote_ToggleMenu(self); break;
        case TF_WEAPNEXT:
            W_ChangeWeaponNext(); break;
        case TF_WEAPPREV:
            W_ChangeWeaponPrev(); break;
        case TF_RELOAD:
            FO_ReloadSlot(self.current_slot, FALSE); break;
        case TF_RELOAD_SLOT1:
            FO_ReloadSlot(MakeSlot(1), FALSE); break;
        case TF_RELOAD_SLOT2:
            FO_ReloadSlot(MakeSlot(2), FALSE); break;
        case TF_RELOAD_SLOT3:
            FO_ReloadSlot(MakeSlot(3), FALSE); break;
        case TF_RELOAD_NEXT:
            TeamFortress_ReloadNext(); break;
        case TF_DETPACK:
            TeamFortress_SetDetpack(arg); break;
        case TF_DETPACK_5:
            TeamFortress_SetDetpack(5); break;
        case TF_DETPACK_20:
            TeamFortress_SetDetpack(20); break;
        case TF_DETPACK_50:
            TeamFortress_SetDetpack(50); break;
        case TF_DROP_AMMO:
            Menu_Drop(); break;
        case TF_PRACSPAWN_PLACE:
            TeamFortress_PlacePracticeSpawn(self); break;
        case TF_PRACSPAWN_REMOVE:
            TeamFortress_RemovePracticeSpawn(self); break;
        case TF_INVENTORY:
            TeamFortress_Inventory(); break;
        case TF_MEDIC_HELPME:
            TeamFortress_SaveMe(); break;
        case TF_ID:
            CF_Identify(self, 1); break;
        case TF_ID_TEAM:
            CF_Identify(self, 2); break;
        case TF_ID_ENEMY:
            CF_Identify(self, 3); break;
        case TF_DROPFLAG:
            DropGoalItems(); break;
        case TF_DISCARD:
            TeamFortress_Discard(); break;
        case TF_DISCARD_DROP_AMMO:
            TeamFortress_Discard_DropAmmo(); break;
        case TF_SCAN:
            ScannerSwitch(); break;
        case TF_SCAN_SOUND:
            Scout_ToggleScanner(NIT_SCANNER_SOUND); break;
        case TF_SCAN_ENEMY:
            Scout_ToggleScanner(NIT_SCANNER_ENEMY); break;
        case TF_SCAN_FRIENDLY:
            Scout_ToggleScanner(NIT_SCANNER_FRIENDLY); break;
        case TF_DASH:
            CF_Scout_Dash(); break;
        case TF_PB_DETONATE:
            TeamFortress_DetonatePipebombs(0); break;
        case TF_DETPACK_STOP:
            TeamFortress_DetpackStop(); break;
        case TF_MEDIC_AURA_TOGGLE:
            CF_Medic_AuraToggle(); break;
        case TF_HVYWEAP_LOCK_TOGGLE:
            self.tfstate ^= TFSTATE_LOCK;
            break;
        case TF_AIRBLAST:
            FO_Airblast(); break;
        case TF_ENGINEER_BUILD:
            TeamFortress_EngineerBuild(); break;
        case TF_ENGINEER_DETSENTRY:
            DestroyBuilding(self, "building_sentrygun", TRUE); break;
        case TF_ENGINEER_DETDISP:
            DestroyBuilding(self, "building_dispenser", TRUE); break;
        case TF_ENGINEER_TOGGLEDISPENSER:
            FO_Engineer_ToggleDispenser(); break;
        case TF_ENGINEER_TOGGLESENTRY:
            FO_Engineer_ToggleSentry(); break;
        case TF_SPY_SPY:
            Menu_Spy_Skin(); break;
        case TF_SPY_FEIGN:
            FO_Spy_FeignCmd(0); break;
        case TF_SPY_FEIGN_SILENT:
            FO_Spy_FeignCmd(1); break;
        case TF_SPY_UNFEIGN:
            FO_Spy_Unfeign(); break;
        case TF_DISGUISE_RESET:
            CF_Spy_ChangeSkin(self, 8, TRUE);
            CF_Spy_ChangeColor(self, self.team_no, TRUE);
            break;
        case TF_DISGUISE_SCOUT:
            CF_Spy_ChangeSkin(self, 1, TRUE); break;
        case TF_DISGUISE_SNIPER:
            CF_Spy_ChangeSkin(self, 2, TRUE); break;
        case TF_DISGUISE_SOLDIER:
            CF_Spy_ChangeSkin(self, 3, TRUE); break;
        case TF_DISGUISE_DEMOMAN:
            CF_Spy_ChangeSkin(self, 4, TRUE); break;
        case TF_DISGUISE_MEDIC:
            CF_Spy_ChangeSkin(self, 5, TRUE); break;
        case TF_DISGUISE_HWGUY:
            CF_Spy_ChangeSkin(self, 6, TRUE); break;
        case TF_DISGUISE_PYRO:
            CF_Spy_ChangeSkin(self, 7, TRUE); break;
        case TF_DISGUISE_ENGINEER:
            CF_Spy_ChangeSkin(self, 9, TRUE); break;
        case TF_DISGUISE_BLUE:
            CF_Spy_ChangeColor(self, 1, TRUE); break;
        case TF_DISGUISE_RED:
            CF_Spy_ChangeColor(self, 2, TRUE); break;
        case TF_DISGUISE_YELLOW:
            CF_Spy_ChangeColor(self, 3, TRUE); break;
        case TF_DISGUISE_GREEN:
            CF_Spy_ChangeColor(self, 4, TRUE); break;
        case TF_DISGUISE_ENEMY:
            if (number_of_teams > 2)
                Menu_Spy_Color();
            else if (self.team_no == 1)
                CF_Spy_ChangeColor(self, 2, TRUE);
            else
                CF_Spy_ChangeColor(self, 1, TRUE);
            break;
        case TF_DISGUISE_LAST:
            FO_Spy_DisguiseLast(self, TRUE); break;
        case TF_DISGUISE_LAST_SPAWNED:
            FO_Spy_DisguiseLastSpawned(self, TRUE); break;
        case TF_DEMOMAN_DETPACK:
            TeamFortress_DetpackMenu(); break;
        case FLAG_INFO:
            if (CTF_Map == 1)
                TeamFortress_CTF_FlagInfo();
            else
                TeamFortress_DisplayDetectionItems();
            break;
        case TF_DISPLAYLOCATION:
            display_location(); break;


        case TF_ADMIN_CEASEFIRE:
            Admin_CeaseFire();
        case TF_ADMIN_COUNTPLAYERS:
            Admin_CountPlayers();
        case TF_ADMIN_CYCLEDEAL:
            Admin_CycleDeal();
        case TF_ADMIN_KICK:
            if (self.admin_mode == 1)
                Admin_DoKick();
            break;
        case TF_ADMIN_BAN:
            if (self.admin_mode == 1)
                Admin_DoBan();
            break;
        case TF_ADMIN_NEXT:
           if (self.admin_mode == 1)
               Admin_CycleDeal();
           break;
        case TF_ADMIN_LISTIPS:
           Admin_ListIPs(); break;
        case TF_ADMIN_CLANMODE:
           ClanMode(); break;
        case TF_ADMIN_QUADMODE:
           QuadMode(); break;
        case TF_ADMIN_DUELMODE:
            DuelMode(); break;
        case TF_ADMIN_ADMINMENU:
            self.current_menu_page = 1;
            Menu_Admin();
            break;
        case TF_ADMIN_FORCESTARTMATCH:
            StartTimer(); break;
        case TF_ADMIN_READYSTATUS:
            Broadcast_Players_NotReady(); break;
        default:
            sprint(self, PRINT_HIGH, "Unrecognized impulse: ", itos(impulse), "\n");
    }
}

// Handles self.impulse --> Exec
void ImpulseCommands() {
    if (self.impulse == TF_DETPACK)
        self.last_impulse = self.impulse;
    else if (self.last_impulse == TF_DETPACK)
        ExecImpulseCommand(TF_DETPACK, self.impulse);
    else
        ExecImpulseCommand(self.impulse);

    self.impulse = 0;
}

void () ButtonFrame = {
    float changed_buttons = input_buttons ^ self.oldbuttons;
    self.oldbuttons = input_buttons;

    float keydowns = changed_buttons & input_buttons;
    float keyups = changed_buttons & ~input_buttons;

    if (input_buttons & BUTTON_SPECIAL1) {
        if (cb_prematch) {
                if (keydowns & BUTTON_SPECIAL1)
                    ExecImpulseCommand(TF_SPECIAL_SKILL1);
        } else {
            switch (self.playerclass) {
                case PC_SCOUT:
                case PC_DEMOMAN:
                case PC_PYRO:
                    ExecImpulseCommand(TF_SPECIAL_SKILL1);
                    break;
                case PC_MEDIC:
                case PC_HVYWEAP:
                case PC_SPY:
                case PC_ENGINEER:
                    if (keydowns & BUTTON_SPECIAL1)
                        ExecImpulseCommand(TF_SPECIAL_SKILL1);
                    break;
            }
        }
    }

    if (keyups & BUTTON_SPECIAL1) {
        switch (self.playerclass) {
            case PC_SPY:
                if (FO_GetUserSetting(self, "hold_feign", "hf", "off"))
                    FO_Spy_Unfeign();
                break;
        }
    }

    if (input_buttons & BUTTON_SPECIAL2) {
        switch (self.playerclass) {
            case PC_SCOUT:
            case PC_DEMOMAN:
            case PC_SPY:
            case PC_ENGINEER:
                if (keydowns & BUTTON_SPECIAL2)
                    ExecImpulseCommand(TF_SPECIAL_SKILL2);
                break;
        }
    }

    if (keyups & BUTTON_SPECIAL2) {
        switch (self.playerclass) {
            case PC_DEMOMAN:
                ExecImpulseCommand(TF_DETPACK_STOP);
                break;
        }
    }

    float hold_grens = IsHoldGrenades();
    if (keydowns & BUTTON_GRENADE1)
        ExecImpulseCommand(hold_grens ? TF_GRENADE_1 : TF_GRENADE_PT_1);
    if (keydowns & BUTTON_GRENADE2)
        ExecImpulseCommand(hold_grens ? TF_GRENADE_2 : TF_GRENADE_PT_2);
    if ((keyups & (BUTTON_GRENADE1 | BUTTON_GRENADE2)) && hold_grens)
        ExecImpulseCommand(TF_GRENADE_T);

    if (input_buttons & BUTTON_DROPFLAG)
        DropGoalItems();
}

void () W_WeaponFrame = {
    TeamFortress_QueuedDetpipe();

    if (self.menu_input) {
        if (self.impulse > 0 && self.impulse <= 10) {
            Menu_Input(self.impulse);
            return;
        }
    }

    // The legacy text class menu, for old impulse 5 binds; a second impulse 5
    // is its [5] above.  `cmd menu` and the menu aliases are the csqc one.
    if (self.impulse == TF_CLASSMENU && self.playerclass != PC_MEDIC && !ghost_command) {
        menu_legacy = TRUE;
        switch (self.playerclass) {
            case PC_ENGINEER: Menu_Engineer(self); break;
            case PC_SCOUT: Menu_Scout(); break;
            case PC_SPY: Menu_Spy(self); break;
            case PC_DEMOMAN: TeamFortress_DetpackMenu(); break;
        }
        menu_legacy = FALSE;
        // Take down a csqc menu, so the two are never up together.
        if (self.menu_input)
            UpdateClientMenu_Close(self);

        self.impulse = 0;
        return;
    }

    if (self.impulse == TF_WEAPLAST && self.is_undercover != SPY_DISGUISING) {
        W_ChangeWeaponLast();
        self.impulse = 0;
    }

    // slot 1-4 (or 1-7) binds
    if (self.impulse >= 1 && self.impulse <= GetMaxWeaponInput() ||
        self.impulse >= TF_SLOT1 && self.impulse <= TF_SLOT4) {
        Slot slot = FO_SlotByInput(self.playerclass, self.impulse);
        if (!IsSlotNull(slot))
            W_ChangeWeaponSlot(slot);
        self.impulse = 0;
    }
    W_ChangeQueuedWeaponIfReady();

    if (self.impulse == TF_CHANGETEAM) {
        Menu_Team(0);
        self.impulse = 0;
        return;
    } else if (self.impulse == TF_CHANGECLASS) {
        Menu_Class(0);
        self.impulse = 0;
        return;
    }
    if (intermission_running)
        return;

    // hwguy assault cannon special
    if (self.playerclass == PC_HVYWEAP) {
        if (cannon_lock &&
                ((self.impulse == TF_LOCKON) ||
                 (self.impulse == TF_LOCKOFF) ||
                 (self.impulse == TF_HVYWEAP_LOCK_TOGGLE))) {
            if (self.impulse == TF_LOCKON)
                self.tfstate = self.tfstate | TFSTATE_LOCK;
            else if (self.impulse == TF_LOCKOFF)
                self.tfstate = self.tfstate - (self.tfstate & TFSTATE_LOCK);
            else if (self.impulse == TF_HVYWEAP_LOCK_TOGGLE)
                self.tfstate ^= TFSTATE_LOCK;
            self.impulse = 0;
            return;
        }
    }

    if (self.playerclass == PC_SNIPER) {
        if (self.impulse == TF_SPECIAL_SKILL1 || self.impulse == TF_ZOOMTOGGLE) {
            Sniper_ZoomToggle();
            self.impulse = 0;
            return;
        } else if (self.impulse == TF_ZOOMIN || (self.is_zooming && self.impulse == TF_WEAPPREV)) {
            Sniper_ZoomAdjust(1);
            self.impulse = 0;
            return;
        } else if (self.impulse == TF_ZOOMOUT || (self.is_zooming && self.impulse == TF_WEAPNEXT)) {
            Sniper_ZoomAdjust(0);
            self.impulse = 0;
            return;
        }
    }

    // Whitelist of commands that can be used even when reloading
    // Note: ImpulseCommands will clear impulse so we can continue processing
    switch (self.impulse)
    {
        case TF_SPECIAL_SKILL1:
        case TF_SPECIAL_SKILL2:
        case TF_PB_DETONATE:
        case TF_MEDIC_HELPME:
        case TF_DASH:
        case TF_DISCARD:
        case TF_DROPFLAG:
        case TF_CHANGEPC_SCOUT:
        case TF_CHANGEPC_SNIPER:
        case TF_CHANGEPC_SOLDIER:
        case TF_CHANGEPC_DEMOMAN:
        case TF_CHANGEPC_MEDIC:
        case TF_CHANGEPC_HVYWEAP:
        case TF_CHANGEPC_PYRO:
        case TF_CHANGEPC_SPY:
        case TF_CHANGEPC_ENGINEER:
        case TF_CHANGEPC_RANDOM:
        case TF_INVENTORY:
        case FLAG_INFO:
        case TF_SPY_FEIGN:
        case TF_SPY_UNFEIGN:
        case TF_SPY_FEIGN_SILENT:
        case TF_PLAYER_READY:
        case TF_PLAYER_NOT_READY:
        case TF_GRENADE_1:
        case TF_GRENADE_2:
        case TF_GRENADE_T:
        case TF_GRENADE_PT_1:
        case TF_GRENADE_PT_2:
            ImpulseCommands();
            break;
        case TF_DEMOMAN_DETPACK:
        case TF_DETPACK:
        case TF_DETPACK_STOP:
        case TF_DETPACK_5:
        case TF_DETPACK_20:
        case TF_DETPACK_50:
            // allows setting detpack while reloading on toggle, defaults to off
            if (detpack_when_reloading)
                ImpulseCommands();
            break;
    }

    if (!WeaponReady())
        return;

    if (self.impulse != 0 && self.has_disconnected == 0)
        ImpulseCommands();
    if (cease_fire)
        return;

    if (self.button0) {
        if (FO_CurrentWeapon() == WEAP_SNIPER_RIFLE) {
            if (self.tfstate & TFSTATE_AIMING == 0) {
                vector tv = self.velocity;
                tv_z = 0;
                if (vlen(tv) <= 50) {
                    SniperSight_Create();
                    self.heat = 50;
                    self.tfstate |= TFSTATE_AIMING;
                }
            }
        } else if (FO_CurrentWeapon() == WEAP_ASSAULT_CANNON) {
            if (self.flags & FL_ONGROUND || cannon_air) {
                SuperDamageSound();
                W_Attack();
            } else if (self.antispam_cannon_air < time) {
                sprint(self, PRINT_MEDIUM, "You cannot fire the assault cannon without your feet on the ground...\n");
                self.antispam_cannon_air = time + 3;
            }
        } else {
            SuperDamageSound();
            W_Attack();
        }
    } else if (self.tfstate & TFSTATE_AIMING) {
        W_Attack();
        self.tfstate &= ~TFSTATE_AIMING;
        self.heat = 0;
    }
};

void () SuperDamageSound = {
    if (self.super_damage_finished > time) {
        if (self.super_sound < time) {
            self.super_sound = time + 1;
            FO_Sound(self, CHAN_BODY, "items/damage3.wav", 1, ATTN_NORM);
        }
    }
    return;
};

void () ToggleInvincibility = {
    if(self.pstate & PSTATE_INVINCIBLE) {
        self.items &= ~IT_INVULNERABILITY;
        self.invincible_time = 0;
        self.invincible_finished = 0;
        self.pstate &= ~PSTATE_INVINCIBLE;
        self.effects &= ~(EF_RED | EF_DIMLIGHT | EF_BRIGHTLIGHT);
    } else {
        self.items |= IT_INVULNERABILITY;
        self.invincible_time = 1;
        self.pstate |= PSTATE_INVINCIBLE;
        self.invincible_finished = time + 666;
    }
};
