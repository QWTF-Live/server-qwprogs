
void (entity p) BanCheater;
void (string halias, string commands) TeamFortress_AliasString;

void () Admin_CountPlayers = {
    local string st;
    local float nump;

    nump = TeamFortress_GetNoPlayers();
    st = ftos(nump);
    sprint(self, PRINT_HIGH, "Players in game: ", st, "\n");
    if (number_of_teams > 0) {
        nump = TeamFortress_TeamGetNoPlayers(1);
        st = ftos(nump);
        sprint(self, PRINT_HIGH, "Players in blue team: ", st, "\n");
    }
    if (number_of_teams > 1) {
        nump = TeamFortress_TeamGetNoPlayers(2);
        st = ftos(nump);
        sprint(self, PRINT_HIGH, "Players in red team: ", st, "\n");
    }
    if (number_of_teams > 2) {
        nump = TeamFortress_TeamGetNoPlayers(3);
        st = ftos(nump);
        sprint(self, PRINT_HIGH, "Players in yellow team: ", st, "\n");
    }
    if (number_of_teams > 3) {
        nump = TeamFortress_TeamGetNoPlayers(4);
        st = ftos(nump);
        sprint(self, PRINT_HIGH, "Players in green team: ", st, "\n");
    }
};

void () Admin_ListIPs = {
    if (TeamFortress_GetNoPlayers() <= 1) {
        sprint(self, PRINT_HIGH, "No other players in the game\n");
        self.admin_use = world;
        return;
    }
    self.admin_use = find(self.admin_use, classname, "player");
    while (self.admin_use != world) {
        if ((self.admin_use.netname != string_null) &&
            (self.admin_use != self)) {
            self.admin_use.ip = infokey(self.admin_use, "ip");
            sprint(self, PRINT_HIGH, self.admin_use.netname, " (",
                   self.admin_use.ip, ")\n");
        }
        self.admin_use = find(self.admin_use, classname, "player");
    }
    self.admin_use = find(self.admin_use, classname, "observer");
    while (self.admin_use != world) {
        if ((self.admin_use.netname != string_null) &&
            (self.admin_use != self)) {
            self.admin_use.ip = infokey(self.admin_use, "ip");
            sprint(self, PRINT_HIGH, self.admin_use.netname, " (",
                   self.admin_use.ip, ") (SPECTATOR)\n");
        }
        self.admin_use = find(self.admin_use, classname, "observer");
    }
    sprint(self, PRINT_HIGH, "End of player list\n");
    self.admin_use = world;
};

void () Admin_CycleDeal = {
    if (TeamFortress_GetNoPlayers() <= 1) {
        sprint(self, PRINT_HIGH, "No other players in the game\n");
        self.admin_use = world;
        self.admin_mode = 0;
        return;
    }
    if (self.admin_use.classname != "observer") {
        self.admin_use = find(self.admin_use, classname, "player");
        while ((self.admin_use != world) &&
               ((self.admin_use.netname == string_null)
                || (self.admin_use == self))) {
            self.admin_use = find(self.admin_use, classname, "player");
        }
        if (self.admin_use == world) {
            self.admin_use = find(self.admin_use, classname, "observer");
            while ((self.admin_use != world) && ((self.admin_use.netname == string_null) || (self.admin_use == self))) {
                self.admin_use = find(self.admin_use, classname, "observer");
            }
        }
    } 
    else {
        self.admin_use = find(self.admin_use, classname, "observer");
        while ((self.admin_use != world) && ((self.admin_use.netname == string_null) || (self.admin_use == self))) {
            self.admin_use = find(self.admin_use, classname, "observer");
        }
    }
    if (self.admin_use) {
        self.admin_use.ip = infokey(self.admin_use, "ip");
        self.admin_mode = 1;
        sprint(self, PRINT_HIGH, self.admin_use.netname, " (", self.admin_use.ip, ")");
        if (self.admin_use.classname == "observer")
            sprint(self, PRINT_HIGH, " (spectator)");
        sprint(self, PRINT_HIGH, "\n   kick/ban/next?\n");
    } 
    else {
        self.admin_mode = 0;
        sprint(self, PRINT_HIGH, "End of player list\n");
    }
};

void () Admin_DoKick = {
    bprint(PRINT_HIGH, self.admin_use.netname, " was kicked by ", self.netname, "\n");
    KickCheater(self.admin_use);
    self.admin_mode = 0;
    self.admin_use = world;
};

void () Admin_DoBan = {
    bprint(PRINT_HIGH, self.admin_use.netname, " was banned by ", self.netname, "\n");
    BanCheater(self.admin_use);
    self.admin_mode = 0;
    self.admin_use = world;
};

void () Admin_ForceSpectator = {
    bprint(PRINT_HIGH, self.admin_use.netname, " was made spectator by ", self.netname, ". There's probably a good reason for this.\n");
    clientcommand(self.admin_use, "observe");
    self.admin_mode = 0;
    self.admin_use = world;
};

void () CeaseFire_think =
{
    local entity te;
    if (cease_fire == 0) {
        dremove(self);
        return;
    }
    te = find(world, classname, "player");
    while (te) {
        CenterPrint3(te, "CEASE FIRE\nCalled by: ", self.owner.netname, "\n");
        te = find(te, classname, "player");
    }
    self.nextthink = (time + 5);
};

void () Admin_CeaseFire = {
    local entity te;

    if (!cease_fire) {
        if (cb_prematch) {
            StopTimer();
        }
        cease_fire = 1;
        cs_paused = 1;
        bprint(2, "CEASE FIRE\n");
        te = find(world, classname, "player");
        while (te) {
            CenterPrint3(te, "CEASE FIRE\nCalled by: ", self.netname, "\n");
            te.immune_to_check = (time + 5);
            te.tfstate |= TFSTATE_CANT_MOVE;
            te = find(te, classname, "player");
        }
        te = spawn();
        te.owner = self;
        te.classname = "ceasefire";
        te.think = CeaseFire_think;
        te.nextthink = (time + 5);
    }
    else {
        te = find(world, classname, "ceasefire");
        if (te) {
            dremove(te);
        }
        cease_fire = 0;
        cs_paused = 0;
        bprint(2, "RESUME FIRE\n");
        if (cb_prematch) {
            //Make sure you don't just start the countdown on resume when not everyone's readied up
            if (is_countdown || v_ready == TeamFortress_GetNoPlayers () ) {
                StartTimer();
            }
        }
        te = find(world, classname, "player");
        while (te) {
            CenterPrint3(te, "RESUME FIRE\nCalled by: ", self.netname, "\n");
            te.immune_to_check = (time + 5);
            te.tfstate &= ~TFSTATE_CANT_MOVE;
            te = find (te, classname, "player");
        }
    }
};

void () Admin_UpdateServer = {
    bprint(PRINT_HIGH, "Server updating...\n");

    float filehandle;
    filehandle = fopen("upload_ready", FILE_WRITE);
    fclose(filehandle);
};

// Update Server from the admin menu or command also says whether it brought a
// newer csqc. After syncing the progs, the updater writes the *csprogs
// checksum of the csprogs.dat this shard will load at its next map to
// data/csprogs_available; that is compared with the one running now.
void () Admin_UpdateServerCheck_Think = {
    string avail = "";
    filestream fh = fopen("csprogs_available", FILE_READ);
    if (fh >= 0) {
        avail = strtrim(fgets(fh));
        fclose(fh);
    }

    if (avail != "" && avail != "pending") {
        if (avail != infokey(world, "*csprogs"))
            bprint(PRINT_HIGH, "Newer CSQC available, loads on the next map\n");
        else
            bprint(PRINT_HIGH, "CSQC is up to date\n");
        remove(self);
        return;
    }

    if (time > self.attack_finished) {
        bprint(PRINT_HIGH, "No word from the updater on the CSQC\n");
        remove(self);
        return;
    }
    self.nextthink = time + 1;
};

// Call before Admin_UpdateServer: the file is marked pending ahead of the
// request, so an answer left over from an earlier update is never read as
// this one's.
void () Admin_UpdateServerCheck = {
    filestream fh = fopen("csprogs_available", FILE_WRITE);
    if (fh >= 0) {
        fputs(fh, "pending\n");
        fclose(fh);
    }

    entity e = spawn();
    e.classname = "update_check";
    e.think = Admin_UpdateServerCheck_Think;
    e.nextthink = time + 1;
    e.attack_finished = time + 90;   // stats and progs sync first; allow for a slow S3
};

void () Admin_Pause = {
    if (!is_paused) {
        setpause(1);
        NotifyPauseUnpause(TRUE);
        is_paused = 1;
        cs_paused = 1;
        pause_actor = self.netname;
        if (cb_prematch && is_countdown) {
            StopTimer();
            bprint(2, pause_actor, " stops the countdown\n");
            return;
        }
        bprint(2, pause_actor, " paused the game\n");
    }
    else {
        if (cb_prematch) {
            //Make sure you don't just start the countdown on resume when not everyone's readied up
            if (is_countdown || v_ready == TeamFortress_GetNoPlayers () ) {
                StartTimer();
            }
            setpause(0);
            is_paused = 0;
            cs_paused = 0;
            return;
        }
        pause_actor = self.netname;
        if (!unpause_requested) {                        
            bprint(2, pause_actor, " has requested to unpause the game in 5 seconds\n");     
            unpause_requested = 1;
        }
        else {
            bprint(2, pause_actor, " cancels unpause request\n"); 
            unpause_requested = 0;
            unpause_countdown = 0;
            unpause_lastcountnumber = 0;
        }
    }
}

void (entity p) CheckAutoKick = {
    local float rnum;
    local entity te;

    if ((p.teamkills >= autokick_kills) && (autokick_kills != 0)) {
        bprint(PRINT_HIGH, p.netname,
                " was kicked for killing teammates\n");
        sprint(p, PRINT_HIGH, "You were kicked for killing teammates\n");
        KickCheater(p);
    } 
    else if (autokick_kills != 0) {
        if (p.teamkills == (autokick_kills - 1)) {
            sprint(p, PRINT_HIGH,
                   "Kill one more teammate, and you will get kicked out\n");
        }
        rnum = 0;
        te = find(world, classname, "ak_timer");
        while (te) {
            if (te.owner == p) {
                rnum = 1;
                te = world;
            } else
                te = find(te, classname, "ak_timer");
        }
        if (rnum == 0) {
            te = spawn();
            te.classname = "ak_timer";
            te.owner = p;
            te.think = autokick_think;
            te.nextthink = time + autokick_time;
        }
    }
};

