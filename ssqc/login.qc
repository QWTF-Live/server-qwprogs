void Admin_PrimeLevel(entity player);

float TFL_IsLoggedIn() {
    return self.tfl_id != "";
}

// Whether p has to sign in before joining a team, for the client's menus.  A
// message to p alone rather than a stat: a spectator's stats are whoever they
// track, and spectator is where these players wait.  Sent on change, and once
// a map, since CSQC starts afresh with each.
.float tfl_need_login_sent;     // what was last sent, plus one; 0 never

void TFL_UpdateNeedLogin(entity p) {
    float want = (login_required && p.tfl_id == "");
    if (p.tfl_need_login_sent == want + 1)
        return;
    p.tfl_need_login_sent = want + 1;
    msg_entity = p;
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_NEED_LOGIN);
    WriteByte(MSG_MULTICAST, want);
    multicast('0 0 0', MULTICAST_ONE_R_NOSPECS);
}

void TFL_SendLogin() {
    static const float kMaxTries = 3;

    if (!self.tfl_need_login)
        return;

    if (self.tfl_num_login_tries >= kMaxTries) {
        self.tfl_need_login = FALSE;
        return;
    }

    if (time < self.tfl_next_login_try)
        return;

    self.tfl_num_login_tries++;
    self.tfl_next_login_try = time + 2;

    WEB_MigrateLoginRequest(self);
}

static void TFL_StartTryMigrate(string fo_login, string fo_token) {
    self.tfl_need_login = TRUE;
    self.tfl_num_login_tries = 0;

    self.old_fo_login = fo_login;
    self.old_fo_token = fo_token;

    TFL_SendLogin();
}

// The web app mints the same digest (Player#login_token) with the same secret.
static string MakeLoginCookie(string username, string id, string foid) {
    string dig = digest_hex("SHA1", TFL_Secret(), username, id, foid);
    return substring(dig, 0, 10);
}

void TFL_TestLogin(string token) {
    printf("VERIFY: %s\n", token);
    tokenizebyseparator(token, ":");
    string username = argv(0);
    string id = argv(1);
    string foid = argv(2);
    string dig = argv(3);
    printf("UN: %s ID: %s FOID: %s DIG: %s\n", username, id, foid, dig);

    if (strlen(dig) != 10) {
        printf("Digest wrong length\n");
        return;
    } else {
        string cookie = MakeLoginCookie(username, id, foid);
        printf("DIG: %s COOKIE: %s MATCH: %d\n", dig, cookie, (dig == cookie));
        return;
    }
}

// *tfl_token carries a login across map changes as user:id:digest, the digest
// salted per server process: the salt is made on first use and kept in
// localinfo, which survives a map change.
string tfl_salt;  // this map's copy: localinfo is set by a command, next frame

static string TFL_Salt() {
    if (tfl_salt == "")
        tfl_salt = infokey(world, "tfl_salt");
    if (tfl_salt == "") {
        tfl_salt = digest_hex("SHA1", ftos(random()), ftos(random()), ftos(random()),
                              strftime(FALSE, "%Y%m%d%H%M%S"));
        localcmd("localinfo tfl_salt ", tfl_salt, "\n");
    }
    return tfl_salt;
}

static string TFL_SessionCookie(string username, string id) {
    return substring(digest_hex("SHA1", TFL_Salt(), username, id), 0, 10);
}

// restore: the token is the player's own *tfl_token, which only the server
// sets, so the session form is accepted too -- and a full token, as servers
// before this one stored.  A token handed in any other way must be a full one.
static float TFL_ValidateLogin(string token, float flags = 0, float restore = FALSE) {
    float n = tokenizebyseparator(token, ":");
    string username = argv(0);
    string id = argv(1);
    string dig;

    // A full token is user:id:foid:digest.  The foid takes part only in the
    // digest the web signed; nothing here uses it.
    if (n == 3 && restore) {
        dig = argv(2);
        if (dig != TFL_SessionCookie(username, id))
            return FALSE;
    } else {
        string foid = argv(2);
        dig = argv(3);
        if (flags & kCheckLoginDbg) dprint(sprintf(" VAL: %s = %s/%s/%s [%s]\n",
                    token, id, foid, dig, MakeLoginCookie(username, id, foid)));
        if (strlen(dig) != 10 || dig != MakeLoginCookie(username, id, foid))
            return FALSE;
    }

    if (flags & kCheckLoginDbg) dprint(sprintf(" VAL SUCCESS: %s\n", token));

    self.tfl_username = username;
    self.tfl_id = id;
    self.tfl_raw_token = token;  // Checked on LOGIN_REQUEST response

    forceinfokey(self, "*tfl_token", sprintf("%s:%s:%s", username, id,
                                             TFL_SessionCookie(username, id)));

    switch (username) {
        case "newby":
        case "rev6thecarn":
        case "basic6371":
        case "bone":
            forceinfokey(self, "tdat" , "1");
    }

    Admin_PrimeLevel(self);
    TFL_UpdateNeedLogin(self);

    return TRUE;
}

void TFL_AutoTeam();

float TFL_CheckLogin(string token, float flags = 0) {
    float is_web_check = flags & kCheckLoginFromWeb;
    TFL_UpdateNeedLogin(self);  // connect comes through here, on every map
    if (TFL_IsLoggedIn() && !is_web_check)
        return TRUE;

    if (flags & kCheckLoginDbg) dprint(sprintf("CHECKLOGIN 1: %s\n", token));
    float restore = (token == string_null);
    if (restore)
        token = infokey(self, "*tfl_token");
    if (flags & kCheckLoginDbg) dprint(sprintf("CHECKLOGIN 2: %s\n", token));

    if (token != string_null && TFL_ValidateLogin(token, flags, restore)) {
        if (flags & kCheckLoginDbg) dprint(sprintf("CHECKLOGIN PASS: %s\n", token));
        // A restore has only the session form, which the web cannot check;
        // the client sends its saved token again as it connects anyway.
        if (!is_web_check && !restore)
            WEB_CheckLoginRequest(self, token);
        TFL_AutoTeam();
        return TRUE;
    } else {
        if (flags & kCheckLoginDbg) dprint(sprintf("CHECKLOGIN FAIL: %s\n", token));
        if (flags & kCheckLoginFromWeb == 0)
        forceinfokey(self, "*tfl_token", "");
        return FALSE;
    }
}

void TFL_MigrateLoginStart(string fo_token = "") {
    if (fo_token == string_null)
        fo_token = infokey(self, "_fo_token");

    string fo_login = infokey(self, "_qwtfl_login");
    TFL_StartTryMigrate(fo_login, fo_token);
}

void TFL_ClearLogin(entity player) {
    player.tfl_id = 0;
    player.tfl_username = 0;
    player.tfl_raw_token = "";
    forceinfokey(player,"*tfl_token", "");
    TFL_UpdateNeedLogin(player);
}
