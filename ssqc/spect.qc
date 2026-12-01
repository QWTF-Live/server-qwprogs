// Spectator functions
// Added Aug11'97 by Zoid <zoid@idsoftware.com>
//
// These functions are called from the server if they exist.
// Note that Spectators only have one think since they movement code doesn't
// track them much.  Impulse commands work as usual, but don't call
// the regular ImpulseCommand handler in weapons.qc since Spectators don't
// have any weapons and things can explode.
//
//   --- Zoid.

void () SpectatorDisconnect;
void () SpectatorImpulseCommand;
void () SpectatorThink;
void FO_RefreshUserSettings(entity p);
void Race_SpectatorConnect();

// In a pug, a duel or race mode you are on a team or you are a spectator; pub
// keeps the legacy teamless player.  Connecting without a team
// spectates, and choosing a team from spectator joins and sets it in one step
// (changeteam); a bare `join` opens the team menu rather than making a player
// with no team.  A team refused after the join puts them back.
//
// Not where the engine could not bring you back: `join` refuses on a server
// with a player password and `observe` on one with a spectator password.
// Those keep the teamless player.  So does a client without join/observe
// (qwbot): the engine refuses its observe.  In race mode the one team is the
// racer's: `cmd race` and Select Team join it from spectator; unracing leaves
// the racer waiting, teamless, until the next map spawns them as a spectator.
//
// The engine locks join/observe for 2 s after either.  The fork's 4b903cd5d
// lets the mod's own skip it; without it a team picked within 2 s of being
// moved to spectator is refused with "Please wait", and a refused team leaves
// the player teamless rather than back in spectator.
float race_view;        // ssqc/raceghost.qc

float Spec_Supported(entity p) {
    if (!(PugGame() || duelmode || race_mode))
        return FALSE;   // pub keeps its teamless players
    // The web race viewer's own server: its one client is the page, which
    // pauses it.  The engine releases a pause when no client is a player.
    if (race_view)
        return FALSE;
    return !(infokeyf(world, "needpass") & 3);
}

// maxspectators bounds the move as well as a spectator connecting.  Past it
// the engine would tell each of the rest "all spectator slots full": they stay
// teamless instead.
static float Spec_HasRoom() {
    float n = 0;
    for (entity e = find(world, classname, "observer"); e; e = find(e, classname, "observer"))
        n++;
    return n < cvar("maxspectators");
}

// From a timer rather than from PutClientInServer: observe despawns the player
// and runs SpectatorConnect on the same edict before it returns.
static void Spec_ObserveThink() {
    entity t = self;    // the observe leaves self on the player
    entity p = t.owner;

    if (p.classname == "player" && !p.team_no && p.netname != "" &&
        !intermission_running && Spec_HasRoom()) {
        p.spec_auto = TRUE;
        clientcommand(p, "observe");
        p.spec_auto = FALSE;
    }
    self = t;
    remove(t);
}

// The end of PutClientInServer.  Only the spawn that follows ClientConnect:
// that covers connecting, every map change and a join, while a respawn keeps
// whatever its player is.  The roster's auto-team has already run by then,
// and a join's team is set before the timer fires.
void Spec_AfterSpawn() {
    if (!self.spec_on_spawn)
        return;
    self.spec_on_spawn = FALSE;
    if (self.team_no || !Spec_Supported(self))
        return;

    entity t = spawn();
    t.classname = "spec_timer";
    t.owner = self;
    t.think = Spec_ObserveThink;
    t.nextthink = time + 0.05;
}

void () SpectatorConnect = {
    SetDimensions(TRUE);

    local string st;

    self.connect_time = time;
    self.playerclass = PC_UNDEFINED;
    self.classname = "observer";
    self.flags = 8;
    self.is_spectator = 1;
    // pmove_status lists observers too: their cached userinfo must be current.
    FO_RefreshUserSettings(self);
    Race_SpectatorConnect();


    st = infokey(self, "em");
    if (st == string_null)
        st = infokey(self, "exec_map");

    if (st == "on") {
        stuffcmd(self, "exec mapdefault.cfg\n");
        stuffcmd(self, "exec spectator.cfg\n");
        stuffcmd(self, "exec ");
        stuffcmd(self, mapname);
        stuffcmd(self, ".cfg\n");
    }
    self.motd = 0;
    InitAllStatuses(self);
    ClientsFlagUpdate(self);
    UpdateClientMOTD(self);
    UpdateClientTeamScores(self);
    UpdateClientPrematch(self, !cb_prematch);
    UpdateClient_VoteMap_AddAll(self);

    TeamFortress_StartTimers();
    TeamFortress_RemovePracticeSpawn(self);
    TeamFortress_SetSpeed(self);

    forceinfokey(self, "dupe", "0");

    TFL_CheckLogin(string_null);  // Must be after is_spectator
};

void () SpectatorDisconnect = {
    RemoveAutoIdTimer();
};

void () SpectatorImpulseCommand = {
    if (self.impulse == 1) {
        self.goalentity =
            find(self.goalentity, classname, "info_player_deathmatch");
        if (self.goalentity == world) {
            self.goalentity =
                find(self.goalentity, classname, "info_player_deathmatch");
        } else {
            setorigin(self, self.goalentity.origin);
            self.angles = self.goalentity.angles;
            self.fixangle = TRUE;
        }
    } else if (self.impulse == TF_ID)

        CF_Identify(self, self.autoid_type);

    else if (self.impulse == TF_HELP_MAP)

        TeamFortress_HelpMap();

    else if (self.impulse == TF_STATUS_QUERY)

        TeamFortress_StatusQuery();

    else if (self.impulse == TF_TEAM_SCORES)

        TeamFortress_TeamShowScores(0);

    if(self.menu_input == Vote_Menu_Map_Input && self.impulse >= 1 && self.impulse <= 10) {
        Menu_Input(self.impulse);
    }

    if (!self.is_admin) {
        self.impulse = 0;
        return;
    }

    if (self.impulse == TF_ADMIN_CEASEFIRE)
        Admin_CeaseFire();
    else if (self.impulse == TF_ADMIN_COUNTPLAYERS)
        Admin_CountPlayers();
    else if (self.impulse == TF_ADMIN_CYCLEDEAL)
        Admin_CycleDeal();
    else if ((self.impulse == TF_ADMIN_KICK) && (self.admin_mode == 1))
        Admin_DoKick();
    else if ((self.impulse == TF_ADMIN_BAN) && (self.admin_mode == 1))
        Admin_DoBan();
    else if ((self.impulse == TF_ADMIN_NEXT) && (self.admin_mode == 1))
        Admin_CycleDeal();
    else if (self.impulse == TF_ADMIN_LISTIPS)
        Admin_ListIPs();
    else if (self.impulse == TF_ADMIN_CLANMODE)
        ClanMode();
    else if (self.impulse == TF_ADMIN_QUADMODE)
        QuadMode();
    else if (self.impulse == TF_ADMIN_DUELMODE)
        DuelMode();
    else if (self.impulse == TF_ADMIN_ADMINMENU) {
        self.current_menu_page = 1;
        Menu_Admin();
    }
    else if (self.impulse == TF_ADMIN_FORCESTARTMATCH)
        StartTimer();
    else if (self.impulse == TF_ADMIN_READYSTATUS)
        Broadcast_Players_NotReady();
    
    else if (self.impulse > 0 && self.impulse <= 10) {
        Menu_Input(self.impulse);
    }
    
    self.impulse = 0;
};

void () SpectatorThink = {
    self.playerclass = 0;
    self.afflicted = 0;
    self.teamafflicted = 0;
    self.damagegiven = 0;
    self.damagetaken = 0;
    self.kills = 0;
    self.deaths = 0;
    self.caps = 0;
    self.touches = 0;

    // The round baselines have to go with them.  base_* is subtracted from the
    // counters above to produce per-round figures, so leaving it behind would
    // report negative stats for anyone who spectates part-way through a round
    // and comes back.
    self.base_damagegiven = 0;
    self.base_damagetaken = 0;
    self.base_kills = 0;
    self.base_deaths = 0;
    self.base_caps = 0;
    self.base_touches = 0;
    self.base_afflicted = 0;
    self.base_teamafflicted = 0;
    self.team_no = 0;
    UpdateScoreboardInfo(self);

    if (self.impulse)
        SpectatorImpulseCommand();

    HandleStatusString(self);
    if (time >= self.StatusRefreshTime)
        RefreshStatusBar(self);

    Predict_Update(FALSE);
    PlayerPeriodicThink(FALSE);
};
