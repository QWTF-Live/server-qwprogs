float (float tno) TeamFortress_TeamSet;
float (float tno) TeamFortress_TeamGetColor;
void (entity p) SetTeamName;
void (entity pl) Menu_Close;

void (float tno) playerSetTeam = {
	local string st;
	TeamFortress_TeamSet(tno);
	// Race mode's join (Race_TeamJoin) decides the team: blue or nothing.
	if (race_mode)
		return;
	self.team_no = tno;
	stuffcmd(self, "color ");
	st = ftos(TeamFortress_TeamGetColor (tno) - 1);
	stuffcmd(self, st);
	stuffcmd(self, "\n");
	SetTeamName(self);
};

float () PlayerCount = {
	local entity te;
	local float tmp = 0;

	te = find(world, classname, "player");
	while (te != world) {
		tmp = tmp + 1;
		te = find(te, classname, "player");
	}
	return tmp;
};

float () SpectatorCount = {
	local entity te;
	local float tmp = 0;

	te = find(world, classname, "observer");
	while (te != world) {
		tmp = tmp + 1;
		te = find(te, classname, "observer");
	}
	return tmp;
};

void () nextCaptain = {
	local entity te;

	te = find(world, classname, "player");
	while (te != world) {
		if (te.captain == 4)
			te.captain = 3;
		else if (te.captain == 3)
			te.captain = 2;
		else if (te.captain == 2) {
			te.captain = 1;
			stuffcmd(te,"reload\n"); // Required to send one impulse in order to show menu
		} else if (te.captain == 1)
			te.captain = number_of_teams;
		te = find(te, classname, "player");
	}
};

void () disableCaptain = {
	captainmode = 0;
	bprint(2, "\x10\sCaptain Mode\s\x11\s:\s Captain Mode Disabled!\n");	
};

void () randomizeCaptains = {
	local entity te;
	local float tmp = 0;
	local float teamno = 0;
	local float capteam[4] = {0, 0, 0, 0};

	if (race_mode)
		return;
	te = find(world, classname, "player");
	while (te != world) {
		if (te.captain == 9 && tmp < number_of_teams) {
			do {
				teamno = floor((random() * number_of_teams));
			} while (capteam[teamno] == 1);
			capteam[teamno] = 1;
			te.captain = teamno + 1;
			if (te.captain == 1)
				stuffcmd(te, "reload\n");
			tmp = tmp + 1;
		}
		te = find(te, classname, "player");
	}
};

void () randomizeTeams = {
	local entity te, temp;
	local float tmp = 0;
	local float teamno = 0;
	local float randteam[4] = {0, 0, 0, 0};

	// Race mode has one team, the racer's.
	if (race_mode) {
		sprint(self, PRINT_HIGH, "There are no teams to randomise in race mode.\n");
		return;
	}
	te = find(world, classname, "player");
	while (te != world) {
		if (tmp >= number_of_teams) {
			tmp = 0;
			randteam[0] = 0;
			randteam[1] = 0;
			randteam[2] = 0;
			randteam[3] = 0;
		}
		if (tmp < number_of_teams) {
			do {
				teamno = floor((random() * number_of_teams));
			} while (randteam[teamno] == 1);

			randteam[teamno] = 1;
			temp = self;
			self = te;
			playerSetTeam(teamno + 1);
			self = temp;
			tmp = tmp + 1;
		}                
		te = find(te, classname, "player");
	}
};

string (string text) clearString = {
	local float i;
	string specialChars[60] = {"�", "", "","","","","","","","	","","","","","","","","","",""," ","?","","‚","ƒ","„","…","†","‡","ˆ","‰","Š","‹","Œ","","Ž","","","‘","œ","Å","Å“","","ž","Ÿ", "<", ">", "|", ":", "*", "?", "\\", "/", "\"", "&", "~", "`", ",", " ", "."};
	text = strconv(1,1,1,text);
	text = strireplace("__", "_", text);
	for (i = 0; i < 58; i++) {
		text = strireplace(specialChars[i], "", text);
	}

	return text;
}

void () EndGameThink = {
	local string m = mapname;
	if(vote_result != string_null && vote_result != "") {
		m = vote_result;
	} else if(nextmap != string_null && nextmap != "") {
		m = nextmap;
	}
	localcmd("changelevel ");
	localcmd(m);
	localcmd("\n");
	dremove(self);
}

void TFL_ClearAutoTeam();

void () MapEndSequence = {
	local entity player;
	local entity maprestarttimer;
	player = find (world, classname, "player");	
	while (player) 
	{
		// player, not self.  self at map end is whoever happened to be current
		// -- the admin who typed the command, or a player in the intermission
		// path -- so one entity's flag decided the record for everybody: either
		// nobody was flushed at all, or players who had already logged a
		// disconnect stint got a mapEnd one on top and their time counted
		// twice.  Pug_LogMatchEnd has the same loop written correctly.
		if (player.playerclass != 0 && player.has_disconnected != 1) {
			local float timeplayed = gametime - player.classtime;
			LogEventChangeClass(player, player.playerclass, 0, timeplayed, CC_MAP_END);
			player.classtime = gametime;
		}
		player = find (player, classname, "player");
	}	
	LogEventTeamScores();
	LogEventGameEnd();

	// Retire the pug roster here rather than leaning on the map change:
	// localinfo survives a restart, so a re-run of the same map would come
	// back with the old teams still locked in.
	TFL_ClearAutoTeam();
	Log_Close();
	canlog = 0;

	maprestarttimer = spawn();
	maprestarttimer.classname = "timer";
	maprestarttimer.netname = "maprestarttimer";
	maprestarttimer.think = EndGameThink;
	maprestarttimer.nextthink = time + map_restart_time;
}
