float GetTextAlignOffset(float pos, float width, float iconsize, string text, float textsize, float align);
float fo_to_sui_aligntment(float fo_align);
vector (FO_Hud_Panel* panel) getPanelPosition;
vector (FO_Hud_Panel* panel) getPanelFillSize;
void Hud_DrawPanelLMP(FO_Hud_Panel*, string, string, float);
void Hud_DrawLMPThreshold(FO_Hud_Panel*, string, float);
FO_Hud_Panel* getHudPanel(PanelID);
void FO_Hud_HidePanel(PanelID id);
void FO_Hud_ShowPanel(PanelID id);

DEFCVAR_FLOAT(fo_hud_noclipicon, 0);

void(PanelID ignored, string text) drawClipSize = {
    string icon = CVARF(fo_hud_noclipicon) ? "" : ICON_CLIPSIZE;
    if (game_state.is_alive || fo_hud_editor)
        Hud_DrawPanelLMP(getHudPanel(HUDP_CLIPSIZE), text, icon, 1);
};

void(PanelID ignored, string text) drawIdentify = {
    Hud_DrawIdentifyPanel(text);
};

void(PanelID ignored, string text) drawTeamScorePanel = {
    Hud_DrawTeamScorePanel();
};

void(PanelID ignored, string text) drawMapMenuPanel = {
    Hud_DrawMapMenuPanel();
};

void(PanelID ignored, string text) drawFlagInfo = {
    Hud_DrawFlagStatusBar();
};

void(PanelID panelid, string text, string icon) drawIconPanel = {
    Hud_DrawPanelLMP(getHudPanel(panelid), text, icon, 1);
};

void(PanelID panelid, string text) drawFragStreakPanel = {
    drawIconPanel(HUDP_FRAGSTREAK, text, ICON_FRAGSTREAK);
};

void(PanelID ignored, string text) drawCapsPanel = {
    drawIconPanel(HUDP_CAPS, text, ICON_CAPS);
};

void(PanelID panelid, string text) drawGren1Panel = {
    float playerclass = WP_PlayerClass();

    if (playerclass < PC_SCOUT || playerclass > PC_ENGINEER)
        return;

    string icon = FO_ClassGren(playerclass, 0)->icon;
    drawIconPanel(HUDP_GREN1, text, icon);
};

void(PanelID ignored, string text) drawGren2Panel = {
    float playerclass = WP_PlayerClass();

    if (playerclass < PC_SCOUT || playerclass > PC_ENGINEER)
        return;

    string icon = FO_ClassGren(playerclass, 1)->icon;
    drawIconPanel(HUDP_GREN2, text, icon);
};

void(PanelID ignored, string text) drawSpecial = {
    if (WP_PlayerClass() || fo_hud_editor)
        Hud_DrawClassInfoPanel(WP_PlayerClass());
};

void(PanelID panelid, string text) drawGrenTimerPanel = {
    float timeleft;
    float timercount = 0;

    FO_Hud_Panel* panel = getHudPanel(panelid);
    float Scale = panel.Scale;
    float TextScale = panel.TextScale;
    FO_Hud_Panel panel2;
    panel2.Position = panel.Position;
    panel2.Scale = panel.Scale;
    panel2.TextScale = panel.TextScale;
    panel2.Display = panel.Display;
    panel2.FillSize = panel.FillSize;

    CsGrenTimer lt = CsGrenTimer::GetLast();
    // We want to render in reverse mod order from the last primed grenade
    // here, that way we'll properly stack timers relative to expiry.
    for (float i = grentimers.length; i > 0; i--) {
        CsGrenTimer gt = grentimers[(lt.index() + i) % grentimers.length];

        if (!gt.active())
            continue;

        timeleft = floor(gt.expiry() - time) + 1;
        if (timeleft < 1)
            continue;

        if (timercount) {
            panel2.Scale = Scale * 0.8;
            panel2.TextScale = TextScale * 0.8;
        }

        // It's technically possible to get a primed message before thrown
        // if things get reordered, but since we can only ever have one
        // grenade primed, we can obscure this by always considering
        // grenades after the first as primed.
        float alpha = (gt.test_flag(FL_GT_THROWN) || timercount) ? 0.3 : 1.0;
        string icon = FO_GrenDesc(gt.grentype())->icon;
        Hud_DrawPanelLMP(&panel2, ftos(timeleft), icon, alpha);
        panel2.Position = panel2.Position +
            [0, panel2.FillSize.y * panel2.Scale];
        timercount++;
    }

    if(fo_hud_editor && !timercount)
        Hud_DrawPanelLMP(getHudPanel(panelid), text, ICON_GREN_NORMAL, 1);
};

void(PanelID panelid, string text) drawFacePanel = {
    if (!CVARF(tf_fte_hud))
        return;

    local float playerclass = WP_PlayerClass(); //we could add different faces per class?

    local string icon = FaceInvisibleInvulnerableIcon.icon;
    
    if(playerclass) {
        local float health = getstatf(STAT_HEALTH);
        if(health > 0) {
            local float items = getstatf(STAT_ITEMS);
            //we should add all the combos :)
            if(items & IT_INVULNERABILITY && items & IT_INVISIBILITY) icon = FaceInvisibleInvulnerableIcon.icon;
            else if(items & IT_INVULNERABILITY) icon = FaceInvulnerableIcon.icon;
            else if(items & IT_INVISIBILITY) icon = FaceInvisibleIcon.icon;
            else if(items & IT_QUAD) icon = FaceQuadIcon.icon;
            else {
                local float index = 0;
                if(health >= 80) index = 0;
                else if(health >= 60) index = 1;
                else if(health >= 40) index = 2;
                else if(health >= 20) index = 3;
                else index = 4;
                
                if(time < painfinished) {
                    index += 5;
                }
                
                icon = FaceIcons[index].icon;
            }
        } else {
            icon = FaceIcons[4].icon;
        }
    }

    drawIconPanel(panelid, text, icon);
};

void(PanelID panelid, string text) drawArmourPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    local float playerclass = WP_PlayerClass();

    local string icon = fo_hud_editor?ArmourIcons[1].icon:"";
    
    if(playerclass) {
        local float items = getstatf(STAT_ITEMS);
        if(items & IT_INVULNERABILITY) icon = ArmourIcons[0].icon;
        else if(items & IT_ARMOR1) icon = ArmourIcons[1].icon;
        else if(items & IT_ARMOR2) icon = ArmourIcons[2].icon;
        else if(items & IT_ARMOR3) icon = ArmourIcons[3].icon;
    }

    if(icon != "") drawIconPanel(panelid, text, icon);
};

void(PanelID panelid, string text) drawAmmoPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    local string icon = fo_hud_editor?AmmoIcons[0].icon:"";
    
    local float items = getstatf(STAT_ITEMS);
    if(items & IT_SHELLS) icon = AmmoIcons[0].icon;
    else if(items & IT_NAILS) icon = AmmoIcons[1].icon;
    else if(items & IT_ROCKETS) icon = AmmoIcons[2].icon;
    else if(items & IT_CELLS) icon = AmmoIcons[3].icon;

    if(icon != "") drawIconPanel(panelid, text, icon);
};

void(PanelID panelid, string text) drawInvIconPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    if(text && text != "") {
        drawIconPanel(panelid, "", text);
    } else if(fo_hud_editor) {
        drawIconPanel(panelid, "", FaceIcons[0].icon);
    }
};
void(PanelID panelid, string text) drawInvShellsPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    drawIconPanel(panelid, text, AmmoIcons[0].icon);
};
void(PanelID panelid, string text) drawInvNailsPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    drawIconPanel(panelid, text, AmmoIcons[1].icon);
};
void(PanelID panelid, string text) drawInvRocketsPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    drawIconPanel(panelid, text, AmmoIcons[2].icon);
};
void(PanelID panelid, string text) drawInvCellsPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    drawIconPanel(panelid, text, AmmoIcons[3].icon);
};

string(float gunnum) getGunIcon = {
    string retval = "";
    if(getstatf(STAT_ITEMS) & gunnum) {
        switch(gunnum) {
            case IT_SHOTGUN:
               retval = "shotgun";
               break;
            case IT_SUPER_SHOTGUN:
               retval = "sshotgun";
               break;
            case IT_NAILGUN:
               retval = "nailgun";
               break;
            case IT_SUPER_NAILGUN:
               retval = "snailgun";
               break;
            case IT_GRENADE_LAUNCHER:
               retval = "rlaunch";
               break;
            case IT_ROCKET_LAUNCHER:
               retval = "srlaunch";
               break;
            case IT_LIGHTNING:
               retval = "lightng";
               break;
        }
        if(retval != "") {
            retval = strcat((getstatf(STAT_ACTIVEWEAPON) == gunnum)?"inv2_":"inv_", retval);
        }
    }
    return retval;
};

void(PanelID panelid, string text, float threshold) drawBigNumberPanel = {
    Hud_DrawLMPThreshold(getHudPanel(panelid), text, threshold);
};

void(PanelID panelid, string text) drawHealthArmourTextPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    drawBigNumberPanel(panelid, text, 26);
};

void(PanelID panelid, string text) drawAmmoTextPanel = {
    if(!CVARF(tf_fte_hud))
        return;

    drawBigNumberPanel(HUDP_AMMO, text, 11);
};

void(PanelID panelid, string text) drawClockPanel = {
    if(!CVARF(tf_fte_hud))
        return;
    // Race mode has its own clock (HUDP_RACETIMER).
    if (Race_Active() && !fo_hud_editor)
        return;

    drawBigNumberPanel(HUDP_GAMECLOCK, text, 0);
};

string clockString() {
    float minutes = time/60;
    float seconds = (float)time - (minutes*60);

    //return strcat(ftos(minutes),":", ftos(seconds));  
    //return "00:00";
    return ftos(rint(time));
};

string gameClockString() {
    float minutes = 0;
    float seconds = 0;
    float timelimit = stof(serverkey("timelimit"));

    float end = getstatf(STAT_ROUND_END);
    if (end < time) {
        if (pengine.next_end_time > time)
            end = pengine.next_end_time;
        else if (web_demo()) {  // Hack: Patch-up, demo player only
           // Time freezes during demo_jump so we can't infer from event, do some
           // awfulness...  Depends on custom gettime..
           float demtime = gettime(6);
           if (demtime < 10)
               end = 10;    // First prematch
           else if (demtime < 610)
               end = 610;   // First end
           else if (demtime < 625)
               end = 625;   // 15s Intermission
           else
               end = 1225;  // End
           end += time - demtime;
       }
    }

    if (!end)
        end = timelimit * 60;

    if (end && end > time) {
        minutes = (end - time)/60;
        seconds = (end - time)%60;
    } else {
        minutes = time/60;
        seconds = time%60;
    }

    string sm = strcat((minutes<10?"0":""),ftos(floor(minutes)));
    string ss = strcat((seconds<10?"0":""),ftos(floor(seconds)));

    return strcat(sm,":",ss);
};

static void(PanelID panelid, string text) doNothing = {};

void(PanelID panelid, string text) drawSimplePanel = {
    if (fo_hud_editor) {
        FO_Hud_Panel* panel = getHudPanel(panelid);
        if(panel && &panel != &NullPanel) {
            if (hud_panel(panelid, getPanelPosition(panel), getPanelFillSize(panel), 0.3, 1)) {
                // click event
            }
        }
    }
}

void(PanelID panelid, string text) drawTextPanel = {
    FO_Hud_Panel* panel = getHudPanel(panelid);

    vector position = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    vector mediumtext = MENU_TEXT_SMALL * panel.Scale;
    local float padding = 4 * panel.Scale;
    local float transparency = 0.3;
    local float lines;
    if (fo_hud_editor) {
        string name = getHudPanel(panelid)->Name;
        HRC_drawstring(
                [GetTextAlignOffset(position.x, size.x, padding, name,
                    mediumtext.x, panel.Orientation),
                padding*2 + position.y],
                name, mediumtext, MENU_TEXT_1, 1, 0
                );
        if (hud_panel(panelid, position, size, transparency, panel.Display)) {
            // click event
        }
    } else {
        if (showingscores || !panel.Display || text == "")
            return;

        lines = tokenizebyseparator(text, "\n");
        string line;
        for (float i = 0; i <= lines; i++) {
            line = argv(i);
            // tokenize doesn't handle newlines very well
            line = strtrim(strreplace("\n", "", line));
            if (strlen(line) > 0) {
                HRC_drawstring(
                        [GetTextAlignOffset(position.x, size.x, padding, line,
                            mediumtext.x, panel.Orientation),
                        position.y + padding + mediumtext.y*i],
                        line, mediumtext, MENU_TEXT_1, 1, 0
                        );
            }
        }
    }
}

// The race clock (race mode only): the run clock large and centred, a status
// line under it, then the +/- against gold with a bar from the centre, green
// to the left when ahead, red to the right when behind, full at 2 s.  Drawn
// every frame (Hud_Draw), not in the HUD's incremental rotation.
void(PanelID panelid, string text) drawRaceClock = {
    FO_Hud_Panel* panel = getHudPanel(panelid);
    vector position = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    float ts = panel.TextScale ? panel.TextScale : panel.Scale;
    vector big = MENU_TEXT_MEDIUM * 2 * ts;
    vector small = MENU_TEXT_SMALL * 1.5 * ts;
    float gap = 2 * ts;

    if (!fo_hud_editor && (showingscores || !panel.Display || !Race_Active()))
        return;
    string main_s = Race_ClockMain();
    string sub_s = Race_ClockSub();
    if (fo_hud_editor) {
        hud_panel(panelid, position, size, 0.3, panel.Display);
        if (main_s == "")
            main_s = "0:00.000";
        if (sub_s == "")
            sub_s = panel.Name;
    }

    float y = position.y;
    if (main_s != "") {
        HRC_drawstring([position.x + (size.x - stringwidth(main_s, 1, big)) / 2, y], main_s, big,
                       Race_ClockColour(), 1, 0);
    }
    y += big.y + gap;
    HRC_drawstring([position.x + (size.x - stringwidth(sub_s, 1, small)) / 2, y], sub_s, small,
                   MENU_TEXT_2, 1, 0);
    y += small.y + gap;

    if (!race_cl_delta_shown)
        return;
    float a = min((time - race_cl_delta_at) / 0.25, 1);
    float ahead = (race_cl_delta_ms < 0);
    vector col = ahead ? '0.3 0.85 0.4' : '0.95 0.3 0.3';
    string d = Race_FormatDelta(race_cl_delta_ms);
    HRC_drawstring([position.x + (size.x - stringwidth(d, 1, small)) / 2, y], d, small, col, a, 0);
    y += small.y + gap;
    float half = size.x / 2;
    float w = max(min(fabs(race_cl_delta_ms) / 2000, 1) * half, 1);
    float bh = 3 * ts;
    HRC_drawfill([position.x, y], [size.x, bh], '0 0 0', 0.35 * a, 0);
    if (ahead)
        HRC_drawfill([position.x + half - w, y], [w, bh], col, 0.9 * a, 0);
    else
        HRC_drawfill([position.x + half, y], [w, bh], col, 0.9 * a, 0);
};

void(PanelID panelid, string text) drawMOTDPanel = {
    FO_Hud_Panel* panel = getHudPanel(panelid);
    
    // No need to render MOTD once expired, nor in the web viewer, whose
    // spectator is sent it on joining and has no team to clear it.
    if ((time > motd_expiry || web_any()) && panel->Display)
        FO_Hud_HidePanel(panel->id);

    vector position = getPanelPosition(panel); //panel.Position;
    vector size = panel.FillSize * panel.Scale;
    
    float textscale = panel.TextScale;
    if(!textscale) {
        textscale = panel.Scale;
    }
    vector mediumtext = MENU_TEXT_SMALL * panel.Scale;
    local float padding = 4 * panel.Scale;
    local float transparency = 0.3;
    local float lines;
    local string tempstr;
    if (fo_hud_editor) {
        if (hud_panel(panelid, position, size, transparency, panel.Display)) {
            // click event
        }
    }


    if ((showingscores || !panel.Display || text == "") && !fo_hud_editor)
        return;

    //if(text && text != "") {
        if((!intermission && time < motd_expiry && !team_no) || fo_hud_editor) {
            sui_push_frame(position, size);
            sui_set_align([fo_to_sui_aligntment(panel.Orientation), SUI_ALIGN_CENTER]);
            local string motd = serverkey("hostname");
            sui_text([0,0], mediumtext*textscale*1.5, motd, MENU_TEXT_4, 1, 0);
            /*
            HRC_drawstring(
                position + [size.x / 2 - stringwidth(motd,1,mediumtext*1.5)/2,padding*2], 
                motd, 
                mediumtext*1.5, 
                MENU_TEXT_4, 
                1, tokenizebyseparator
                0
            );
            */
            if(strlen(SBAR.MOTD) <= 1) {
                motd = "Welcome to QWTF.Live\nlogs.qwtf.live";
            } else {
                motd = SBAR.MOTD;
            }
            lines = tokenizebyseparator(motd, "\n");
            for (float i = 0; i <= lines; i++) {
                tempstr = argv(i);
                // tokenize doesn't handle newlines very well
                tempstr = strreplace("\n", "", tempstr);
                tempstr = strtrim(tempstr);
                if (strlen(tempstr) > 0) {
                    sui_text([0,mediumtext.y*textscale * (i+2)], mediumtext*textscale, tempstr, MENU_TEXT_1, 1, 0);
                    /*
                    HRC_drawstring(
                        position + [size.x / 2 - stringwidth(motd,1,mediumtext)/2,padding*2 + mediumtext.y*(i+2)], 
                        motd, 
                        mediumtext, 
                        MENU_TEXT_1, 
                        1, 
                        0
                    );
                    */
                }
            }
            sui_pop_frame();
        }
    //}
}

void(PanelID panelid, string text) drawGameModePanel = {
    FO_Hud_Panel* panel = getHudPanel(panelid);
    
    vector position = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    vector mediumtext = MENU_TEXT_SMALL * panel.Scale;
    local float padding = 4 * panel.Scale;
    local float transparency = 0.3;
    local float lines;
    local string message = "";
    if (fo_hud_editor) {
        message = "Game Mode";
        if (hud_panel(panelid, position, size, transparency, panel.Display)) {
            // click event
        }
    } else {
        if(showingscores || !panel.Display) {
            return;
        }
        float gamemode = TF_GameMode();
        if(gamemode & GAMEMODE_VOTE) {
            message = "Vote Mode";
        } else {
            if(gamemode & GAMEMODE_PUG) {
                message = "Pug Mode";
            } else if(gamemode & GAMEMODE_DUEL) {
                message = "Duel Mode";
            } else if(gamemode & GAMEMODE_QUAD) {
                message = "Quad Mode";
            } else if(gamemode & GAMEMODE_CLAN) {
                message = "Clan Battle";
            }
            if(prematch && !round_over) {
                message = strcat(message, ": prematch");
            } else {
                //Quad mode only
                if(gamemode & GAMEMODE_QUAD) {
                    if(round_over) {
                        if(prematch) {
                            message = strcat(message, ": match over");
                        } else {
                            message = strcat(message, ": intermission");
                        }
                    } else if(quad_round > 0) {
                        message = strcat(message, ": round ", ftos(quad_rounds_total + 1 - quad_round), "/", ftos(quad_rounds_total));
                    }
                }
            }
        }
    }
    if(message) {
        HRC_drawstring(
            [GetTextAlignOffset(
                position.x, size.x, padding, message, mediumtext.x,
                panel.Orientation), position.y],
            message, mediumtext, MENU_TEXT_1, 1, 0
        );
    }
}

void(PanelID panelid, string text) drawReadyPanel = {
    FO_Hud_Panel* panel = getHudPanel(panelid);

    vector position = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    vector textsize = MENU_TEXT_SMALL * panel.Scale;
    vector textcolour = MENU_TEXT_4;
    local float padding = 4 * panel.Scale;
    local float lines;
    local float pos_aligned;
    local string message = "";
    if (fo_hud_editor) {
        message = "Ready Status";
        if (hud_panel(panelid, position, size, 0.3, panel.Display)) {
            // click event
        }
    } else {
        if(showingscores || !panel.Display) {
            return;
        }
        if (prematch && team_no && WP_PlayerClass() && !SBAR.CountdownStarted &&
              game_state.is_player) {
            float ReadyStatus = getstatf(STAT_FLAGS);
            if(ReadyStatus & PLAYER_READY) {
                message = "Ready";
                textcolour = MENU_TEXT_GREEN;
            } else if(round_over) {
                message = "Change map to continue playing";
            } else {
                textcolour = MENU_TEXT_WARNING;
                tokenize(findkeysforcommand("ready"));
                string keynum = argv(0);

                if(ReadyStatus & LAST_NOT_READY) {
                    local vector alert_text_size = MENU_TEXT_LARGE * panel.Scale;
                    local vector alert_text_position;
                    alert_text_position.y = ScreenSize.y / 3;
                    alert_text_position.x = (ScreenSize.x / 2) - (size.x / 2);
                    local string alert_text_message = "You're last";

                    pos_aligned = GetTextAlignOffset(
                        alert_text_position.x,
                        size.x,
                        padding,
                        alert_text_message,
                        alert_text_size.x,
                        panel.Orientation
                    );

                    HRC_drawstring(
                        [pos_aligned, alert_text_position.y],
                        alert_text_message, alert_text_size, textcolour, 1, 0
                    );

                    position.y = alert_text_position.y + alert_text_size.y + textsize.y;
                    position.x = (ScreenSize.x / 2) - (size.x / 2);

                    if(keynum != "-1") {
                        message = strcat("Press ", keynumtostring(stof(keynum)), " to start");
                    } else {
                        message = "Type 'ready' in the console to start";
                    }
                } else if (ReadyStatus & ENEMY_TEAM_READY) {
                    local vector alert_text_size = MENU_TEXT_MEDIUM * panel.Scale;
                    local vector alert_text_position;
                    alert_text_position.y = ScreenSize.y / 3;
                    alert_text_position.x = (ScreenSize.x / 2) - (size.x / 2);
                    local string alert_text_message = "Enemy team is ready!";

                    pos_aligned = GetTextAlignOffset(
                        alert_text_position.x,
                        size.x,
                        padding,
                        alert_text_message,
                        alert_text_size.x,
                        panel.Orientation
                    );

                    HRC_drawstring(
                        [pos_aligned, alert_text_position.y],
                        alert_text_message, alert_text_size, textcolour, 1, 0
                    );

                    position.y = alert_text_position.y + alert_text_size.y + textsize.y;
                    position.x = (ScreenSize.x / 2) - (size.x / 2);

                    if(keynum != "-1") {
                        message = strcat("Press ", keynumtostring(stof(keynum)), " to ready up");
                    } else {
                        message = "Type 'ready' in the console to ready up";
                    }
                } else {
                    if(keynum != "-1") {
                        message = strcat("Press ", keynumtostring(stof(keynum)), " to ready up");
                    } else {
                        message = "Type 'ready' in the console to ready up";
                    }
                }
            }
        }
    }
    if(message) {
        pos_aligned = GetTextAlignOffset(position.x,size.x,padding,message,textsize.x,panel.Orientation);
        HRC_drawstring(
            [pos_aligned, position.y], message, textsize, textcolour, 1, 0
        );
    }
}

string (float val) AbbreviateNumberToString = {
    val = rint(val);
    if (val < 10000)
        return ftos(rint(val));

    float count = 0;
    while (val >= 1000) {
        val /= 1000;
        count++;
    }

    // Try to (with max density) use up to 4 characters.
    const string abbr = "kmb";
    if (count == 0)
        return ftos(val);
    else if (val < 100)
        return sprintf("%0.1f%c", val, abbr[min(count - 1, 2)]);
    else
        return sprintf("%d%c", val, abbr[min(count - 1, 2)]);
};

static string StrInsert(string a, string b, float pos, float adj) {
    string result = strcat(substring(a, 0, pos), b);
    float rem = strlen(a) - pos - adj + 1;
    if (rem > 0)
        result = strcat(result, substring(a, pos + adj, rem));
    return result;
}

struct Col {
    string c[3];
};

static string DatName(string name, float di) {
    static float pos, next;
    const string noise = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789#$!%";

    name = strdecolorize(name);
    if (time > next) {
        pos++;
        next = time + 0.20;
    }

    float ind = floor(random() * strlen(noise));
    float t = (pos / 3) % strlen(name);

    static string col[3];
    static string dat_col;
    if (dat_col != serverkey("dat_col")) {
        dat_col = serverkey("dat_col");
        tokenizebyseparator(dat_col, " ");
        col[0] = strcat("^x", argv(0));
        col[1] = strcat("^x", argv(1));
        col[2] = strcat("^x", argv(2));
    }
    string bg = "^xddd";

    di = floor(di - 1) % col.length;
    name = StrInsert(name, strcat(col[0],chr2str(noise[ind]), bg), t, 1);
    if (t >= 1)
        name = StrInsert(name, col[1], t - 1, 0);
    if (t >= 2)
        name = StrInsert(name, col[2], t - 2, 0);
    name = strcat(bg, name);
    return name;
}

void (vector position, vector size, string val, vector textcolour, float alpha
    , float flags, string colname) drawShowScoresColumnVal = {
    if (strlen(val) < strlen(colname))
        val = strpad(strlen(colname) * -1, val);
    sui_text(position, size, val, textcolour, 1, 0);
};

enum {
    SCT_BLUE,
    SCT_RED,
    SCT_YELLOW,
    SCT_GREEN,
    SCT_SPECS,
    NUM_SCT,
};

struct FO_ScoreBoardTeam {
    FO_ScoreBoardLine lines[FO_SCOREBOARDLINES_LENGTH];
    int count;
};

struct FO_ScoreBoard {
    FO_ScoreBoardTeam team[NUM_SCT];
};

static FO_ScoreBoard score_board;

DEFCVAR_FLOAT(fo_simple_names, 0);

const float HUD_FIT_GUTTER = 8;
const float HUD_FIT_BOTTOM = 24;

// Centered overlays use their drawn dimensions. Legacy profiles saved an
// absolute X coordinate; explicit center snaps instead supply a relative X.
vector Hud_CenteredPosition(FO_Hud_Panel* panel, vector size, float bottom) {
    vector position = panel.Position;
    float offset = (panel.Snap & HUD_SNAP_CENTER) ? position.x : 0;
    position.x = (ScreenSize.x - size.x) * 0.5 + offset;
    position.x = bound(HUD_FIT_GUTTER, position.x,
                       max(HUD_FIT_GUTTER, ScreenSize.x - size.x - HUD_FIT_GUTTER));
    if (panel.Snap & HUD_SNAP_VCENTER)
        position.y += (ScreenSize.y - size.y) * 0.5;
    if (panel.Snap & HUD_SNAP_BOTTOM)
        position.y += ScreenSize.y - size.y;
    position.y = bound(HUD_FIT_GUTTER, position.y,
                       max(HUD_FIT_GUTTER, ScreenSize.y - size.y - bottom));
    return position;
}

static float ScoreboardColumnWidth(float glyph, float padding) {
    float width = 0;
    for (float i = 0; i < FO_ScoreBoardColumns.length; i++) {
        string column = FO_ScoreBoardColumns[i];
        if (column != "name")
            width += strlen(column) * glyph + padding;
    }
    return width;
}

static vector drawShowScoresTeamPanel(FO_ScoreBoardTeam* team, float width, float scale,
                                       vector team_colour) {
    vector smalltext = MENU_TEXT_SMALL * scale;
    vector position = [0, 0];
    vector size = [width, smalltext.y];
    sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
    sui_fill(position, size, MENU_BG, 1, 0);

    float padding = 4 * scale;
    float icons = 3 * smalltext.x;
    float namespace = width - ScoreboardColumnWidth(smalltext.x, padding) - icons;

    float classspace = strlen("class") * smalltext.x;

    FO_ScoreBoardLine* lines = &team->lines;
    for (float i = 0; i < FO_ScoreBoardColumns.length; i++) {
        string colname = FO_ScoreBoardColumns[i];
        if (lines[i].team_no == TEAM_SPECTATOR || lines[i].team_no == TEAM_OBSERVER) {
            switch (colname) {
                case "class":
                    colname = "type";
                case "ping":
                case "pl":
                case "name":
                    sui_text(position, smalltext, colname, SCOREB_HEADER, .7, 0);
                    break;
            }
        } else {
            sui_text(position, smalltext, colname, SCOREB_HEADER, .7, 0);
        }

        if (colname == "name")
            position_x += namespace;
        else
            position_x += strlen(FO_ScoreBoardColumns[i]) * smalltext.x + padding;
    }

    position = [0, smalltext.y];
    float lineCount = 1;
    for (float i = 0; i < team->count; i++) {
        string name = lines[i].name;
        if (!name)
            continue;

        lineCount++;
        float alpha = 1;
        if (lineCount % 2 == 0)
            alpha = .7;
        else
            alpha = .3;

        vector fill_colour = team_colour;
        if (lines[i].name == getplayerkeyvalue(player_localnum, "name")) {
            alpha = 0.5;
            fill_colour = SCOREB_SELF_BG;
        } else if (lines[i].name == getplayerkeyvalue(player_localentnum - 1, "name")) {
            alpha = 0.5;
            fill_colour = SCOREB_SPECTATED_BG;
        }

        sui_fill(position, size, fill_colour, alpha, 0);

        float col = 0, alpha = 1, flags = 0;
        string val = AbbreviateNumberToString(lines[i].ping);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].pl);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        if (team_no == lines[i].team_no || lines[i].team_no == TEAM_SPECTATOR || lines[i].team_no == TEAM_OBSERVER
            || game_state.is_spectator) {
            string c = lines[i].classtext;
            if (lines[i].team_no != TEAM_SPECTATOR && lines[i].team_no != TEAM_OBSERVER) {
                float cspace = strlen(c) * smalltext.x;
                if (cspace > classspace) {
                    float max = classspace / smalltext.x;
                    // TODO - maybe make this ok with non fixed width fonts one day... we're 90% of the way there
                    c = substring(c, 0, max);
                }
            }

            sui_text(position, smalltext, c, SCOREB_FIELD, 1, 0);
        }

        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        if (lines[i].team_no != TEAM_SPECTATOR && lines[i].team_no != TEAM_OBSERVER) {
            val = AbbreviateNumberToString(lines[i].score);
            drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        }
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        string n = lines[i].name;

        if (stringwidth(n, TRUE, smalltext) >= namespace - padding) {
            n = strdecolorize(n);
            n = substring(n, 0, floor(namespace - padding) / smalltext.x);
        }

        sui_text(position, smalltext, n, SCOREB_NAME, 1, 0);
        position_x += namespace;

        vector iconpos = [width - icons, position_y];
        vector framepos = sui_current_frame_pos();
        if(lines[i].ready) {
            if (FO_ScoreBoardAssets.icon_ready != "")
                sui_pic(iconpos, smalltext, FO_ScoreBoardAssets.icon_ready, '1 1 1', alpha, flags);
            else
                sui_text(iconpos, smalltext, "R", MENU_TEXT_GREEN_FO, 1, 0);
            iconpos_x += smalltext.x;
        }

        if(lines[i].chat & 1) {
            if (FO_ScoreBoardAssets.icon_chat != "") {
                sui_pic(iconpos, smalltext, FO_ScoreBoardAssets.icon_chat, '1 1 1', alpha, flags);
            } else {
                // The fallback is a sprite strip. Clip in the fitted frame.
                drawsetcliparea(iconpos.x + framepos.x, iconpos.y + framepos.y, smalltext.x, smalltext.y);
                sui_pic(iconpos, [smalltext_x * 4,smalltext_y * 256 / 56 ], "textures/chaticons.png", '1 1 1', alpha, flags);
                drawresetcliparea();
            }
            iconpos_x += smalltext.x;
        }

        if(lines[i].chat & 2) {
            if (FO_ScoreBoardAssets.icon_afk != "") {
                sui_pic(iconpos, smalltext, FO_ScoreBoardAssets.icon_afk, '1 1 1', alpha, flags);
            } else {
                drawsetcliparea(iconpos.x + framepos.x, iconpos.y + framepos.y, smalltext.x, smalltext.y);
                sui_pic(iconpos - [smalltext_x,0], [smalltext_x * 4,smalltext_y * 256 / 56 ], "textures/chaticons.png", '1 1 1', alpha, flags);
                drawresetcliparea();
            }
            iconpos_x += smalltext.x;
        }

        if (lines[i].team_no == TEAM_SPECTATOR || lines[i].team_no == TEAM_OBSERVER) {
            position_y += smalltext_y;
            position_x = 0;
            continue;
        }

        val = AbbreviateNumberToString(lines[i].caps);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].touches);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].kills);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].teamkills);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].deaths);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].afflicted);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].teamafflicted);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].damagegiven);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        val = AbbreviateNumberToString(lines[i].damagetaken);
        drawShowScoresColumnVal(position, smalltext, val, SCOREB_FIELD, alpha, flags, FO_ScoreBoardColumns[col]);
        position_x += strlen(FO_ScoreBoardColumns[col++]) * smalltext.x + padding;

        position_x = 0;
        position_y += smalltext_y;
    }

    size_y = smalltext.y * lineCount;
    sui_border_box([0, 0], size, 1, MENU_BORDER, FO_MENU_TRANSPARENCY, 0);
    return position;
};

void drawShowScoresPanel(PanelID panelid, string text) {
    FO_Hud_Panel* panel = getHudPanel(panelid);

    if (!panel.Display && !fo_hud_editor)
        return;

    vector position = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);

    if (fo_hud_editor) {
        if (hud_panel(panelid, position, size, 0.3, panel.Display)) {
            // click event
        }
        return;
    }

    float i;

    for (i = 0; i < NUM_SCT; i++)
        score_board.team[i].count = 0;

    static float next_update, max_num;
    float update = time >= next_update;
    float limit = update ? FO_SCOREBOARDLINES_LENGTH - 1: max_num;

    for (i = 0; i <= limit; i++) {
        float ping = getplayerkeyfloat(i, INFOKEY_P_PING);
        if (!ping)
            continue;

        int orig_team_no, sbl_team_no;
        orig_team_no = sbl_team_no = getplayerkeyfloat(i, SBKEY(TEAM));
        switch (sbl_team_no) {
            case 1: case 2: case 3: case 4:
                sbl_team_no -= 1;  // Maps to SC enum
                break;
            default:
                sbl_team_no = SCT_SPECS;
                break;
        }

        FO_ScoreBoardTeam* team = &score_board.team[sbl_team_no];
        FO_ScoreBoardLine* sbl = &team->lines[team->count++];

        string name = getplayerkeyvalue(i, INFOKEY_P_NAME);
        if (CVARF(fo_simple_names))
            name = strdecolorize(name);
        float di = getplayerkeyfloat(i, "tdat");
        if (di && strstrofs(name, ".dat") > 0)
            name = DatName(name, di);

        if (update)
            max_num = i;
        else if (name == sbl->name)
            continue;

        sbl->name = name;
        sbl->ping = ping;
        sbl->pl = getplayerkeyfloat(i, INFOKEY_P_PACKETLOSS);
        float class = getplayerkeyfloat(i, SBKEY(CLASS));
        sbl->classtext = ClassToString(class);
        sbl->score = getplayerkeyfloat(i, INFOKEY_P_FRAGS);
        sbl->caps = getplayerkeyfloat(i, SBKEY(CAPS));
        sbl->touches = getplayerkeyfloat(i, SBKEY(TOUCHES));
        sbl->kills = getplayerkeyfloat(i, SBKEY(KILLS));
        sbl->teamkills = getplayerkeyfloat(i, SBKEY(TEAMKILLS));
        sbl->deaths = getplayerkeyfloat(i, SBKEY(DEATHS));
        sbl->afflicted = getplayerkeyfloat(i, SBKEY(AFFLICTED));
        sbl->teamafflicted = getplayerkeyfloat(i, SBKEY(TEAMAFFLICTED));
        sbl->damagegiven = getplayerkeyfloat(i, SBKEY(DAMAGEGIVEN));
        sbl->damagetaken = getplayerkeyfloat(i, SBKEY(DAMAGETAKEN));
        sbl->team_no = orig_team_no;
        sbl->ready = getplayerkeyfloat(i, SBKEY(READY));
        sbl->chat = getplayerkeyfloat(i, "chat");

        if (sbl_team_no == SCT_SPECS) {
            float spec = getplayerkeyfloat(i, "*spectator");
            sbl->team_no = (spec == 1) ? TEAM_SPECTATOR : TEAM_OBSERVER;
            sbl->classtext = (spec == 1) ? "Spectator" : "Observer";
        }
    }

    if (update)
        next_update = time + 0.25;


    float scale = max(0.01, panel.Scale);
    float glyph = MENU_TEXT_SMALL.x * scale;
    float width = max(size.x, ScoreboardColumnWidth(glyph, 4 * scale) + 19 * glyph + 4 * scale);
    float height = 2 * MENU_TEXT_SMALL.y * scale;
    for (i = 0; i < NUM_SCT; i++) {
        if (score_board.team[i].count)
            height += (20 + (score_board.team[i].count + 1) * MENU_TEXT_SMALL.y) * scale;
    }
    float available_width = max(1, ScreenSize.x - 2 * HUD_FIT_GUTTER);
    float available_height = max(1, ScreenSize.y - HUD_FIT_GUTTER - HUD_FIT_BOTTOM);
    float fit = min(1, min(available_width / width, available_height / height));
    scale *= fit;
    size = [width, height] * fit;
    position = Hud_CenteredPosition(panel, size, HUD_FIT_BOTTOM);

    sui_push_frame(position, [size.x, 1]);
    sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
    position = [0, 0];
    sui_text(position, MENU_TEXT_SMALL * scale * 2, "Scoreboard", MENU_TEXT_1, 1, 0);

    float sbCount = 0;
    vector yspacer = [0, 20 * scale];
    size.y = MENU_TEXT_SMALL.y * scale;

    for (i = 0; i < NUM_SCT; i++) {
        FO_ScoreBoardTeam* team = &score_board.team[i];
        if (!team->count)
            continue;

        position += yspacer;
        sui_push_frame(position, size);
        position = drawShowScoresTeamPanel(team, size.x, scale, TEXT_TEAM_COLOUR[i]);
        sbCount++;
    }

    /*
    // FIXME
    maybe some colours on some columns to help differentiate them
    If possible, have AFK/msg indicators
    Reset between rounds
    Make a summary one for end of game too
    show who you are on scoreboard
    show who you are speccing
    when player comes in after caps occur, they aren't getting team score

*/

    for (float i = 0; i < sbCount; i++)
        sui_pop_frame();
    sui_pop_frame();
}

void (float show) FO_Show_Scores = {
    showingscores = show;
    getHudPanel(HUDP_SHOWSCORES)->Display = show;
};

struct SpeedBarColors {
    float max_speed;
    float end;
    vector color;
};

static SpeedBarColors speedbar_colors[] = {
    { 300, 0.29, '0.89 0.44 0.28'},
    { 400, 0.42, '0.98 0.65 0.33'},
    { 500, 0.55, '0.97 0.81 0.44'},
    { 750, 0.68, '0.43 0.78 0.75'},
    {1000, 0.81, '0.38 0.78 0.56'},
    {3000, 1.00, '0.61 0.88 0.56'},
};

static const vector HUD_METER_BG = '0.035 0.047 0.059';
static const vector HUD_METER_TRACK = '0.11 0.14 0.17';

static float Hud_MeterFrame(vector pos, vector size) {
    float inset = 0.1 * min(size.x, size.y);
    vector pad = [inset, inset];
    HRC_drawfill(pos, size, '0.34 0.38 0.42', 0.88);
    HRC_drawfill(pos + pad, size - 2 * pad, HUD_METER_BG, 0.97);
    return inset;
}

static void Hud_MeterText(vector pos, vector size, string label, float height_fraction) {
    float glyph = size.y * height_fraction;
    vector font = [glyph, glyph];
    float width = stringwidth(label, 0, font);
    float fit = min(1, size.x * 0.88 / max(1, width));
    font *= fit;
    vector center = [(size.x - width * fit) * 0.5, (size.y - font.y) * 0.5];
    HRC_drawstring(pos + center, label, font, '1 0.99 0.96');
}

static float PlanarSpeed() {
    float ghost = Race_ViewSpeed();   // the view follows a race ghost
    if (ghost >= 0)
        return ghost;
    vector pvel = PM_Vel();
    pvel.z = 0;  // compiler bug: pvel becomes [1 0 0] if this is inlined
    return vlen(pvel);
}

float Hud_UsesNativeWidgets() {
    static float checked, supported;
    if (!checked) {
        supported = checkextension("TFCLIENT_0.1.1");
        checked = TRUE;
    }
    return supported && !fo_hud_editor;
}

void drawSpeedBar(PanelID panelid, string text) {
    FO_Hud_Panel* panel = getHudPanel(HUDP_SPEEDBAR);
    vector fillsize = panel.FillSize * panel.Scale;
    vector position = getPanelPosition(panel);

    if (fo_hud_editor) {
        hud_panel(panel->id, position, fillsize, 0.2, panel.Display);
        return;
    }

    float speed = PlanarSpeed();
    if (Hud_UsesNativeWidgets()) {
        tfclient_drawspeedbar(position, fillsize, speed);
        return;
    }

    float inset = Hud_MeterFrame(position, fillsize);
    vector pad = [inset, inset];
    position += pad;
    fillsize -= 2 * pad;
    float readout = min(fillsize.y * 4.4, fillsize.x * 0.4);
    Hud_MeterText(position, [readout, fillsize.y], ftos((int)speed), 0.82);

    float gap = fillsize.y * 0.12;
    vector track = position + [readout, gap];
    vector tracksize = [fillsize.x - readout, fillsize.y - 2 * gap];
    HRC_drawfill(track, tracksize, HUD_METER_TRACK);

    float start = 0, lower = 0;
    for (int i = 0; i < speedbar_colors.length; i++) {
        SpeedBarColors* cur = &speedbar_colors[i];
        float fraction = min(1, max(0, (speed - lower) / (cur.max_speed - lower)));
        if (fraction > 0)
            HRC_drawfill(track + [tracksize.x * start, 0],
                         [tracksize.x * (cur.end - start) * fraction, tracksize.y], cur.color);
        if (fraction < 1)
            break;
        start = cur.end;
        lower = cur.max_speed;
    }
    float separator = min(fillsize.y * 0.14, tracksize.x * 0.045);
    for (int i = 0; i < speedbar_colors.length - 1; i++) {
        float offset = tracksize.x * speedbar_colors[i].end - separator * 0.5;
        HRC_drawfill(track + [offset, 0], [separator, tracksize.y], HUD_METER_BG);
    }
}

// Reserve the remaining cached draws for the frame, label, track and fill.
static const int HUD_RELOAD_NOTCH_LIMIT = kDrawCacheSize - 5;

void drawReloadProgress(PanelID panelid, string text) {
    FO_Hud_Panel* panel = getHudPanel(HUDP_RELOADPROGRESS);
    vector fillsize = panel.FillSize * panel.Scale;
    vector position = getPanelPosition(panel);

    if (fo_hud_editor &&
        hud_panel(panel->id, position, fillsize, 0.2, panel.Display)) {
        // click event
    }

    if (!game_state.is_alive)
        return;

    float per = WP_ReloadPercent();
    if (per == 1)
        return;

    float interruptible = ReloadInterrupt();
    float readiness = interruptible ? (WP_ReloadCanFire() ? 1 : -1) : 0;
    float notches[HUD_RELOAD_NOTCH_LIMIT];
    int count = 0;
    if (interruptible && WP_CurrentWeapon()->weapon != WEAP_ASSAULT_CANNON) {
        float at;
        for (float j = 1; j <= notches.length && (at = WP_ReloadNotch(j)) >= 0; j++) {
            if (at > 0)
                notches[count++] = at;
        }
    }

    if (Hud_UsesNativeWidgets()) {
        tfclient_drawreloadprogress(position, fillsize, per, readiness, &notches[0], (float)count);
        return;
    }

    float inset = Hud_MeterFrame(position, fillsize);
    vector pad = [inset, inset];
    position += pad;
    fillsize -= 2 * pad;
    float label_height = fillsize.y * 0.58;
    Hud_MeterText(position, [fillsize.x, label_height], "RELOADING", 0.59);

    float track_top = label_height + fillsize.y * 0.1;
    vector track = position + [0, track_top];
    vector tracksize = [fillsize.x, fillsize.y - track_top];
    HRC_drawfill(track, tracksize, HUD_METER_TRACK);
    // Red while an interruptible reload has no shot loaded; otherwise neutral.
    vector color = readiness < 0 ? '0.98 0.36 0.30' : '0.72 0.79 0.84';
    float progress = min(1, max(0, per));
    if (progress > 0)
        HRC_drawfill(track, [tracksize.x * progress, tracksize.y], color);
    // Each shot's tick stands proud of the track and turns gold once that shot
    // has loaded; one draw each, as the panel's cache has room for no more.
    float marker = max(3, rint(tracksize.y * 0.6));
    float proud = max(1, rint(tracksize.y * 0.25));
    for (int i = 0; i < count; i++) {
        float at = notches[i];
        float offset = rint(min(tracksize.x - marker, max(0, tracksize.x * at - marker * 0.5)));
        HRC_drawfill(track + [offset, -proud], [marker, tracksize.y + 2 * proud],
                     at <= progress ? '1 0.78 0.36' : '0.54 0.60 0.65');
    }
}

string getPingPanelText();

var FO_Hud_Panel Hud_Panels[] = {
//  id, Name, Position, FillSize, Scale, TextScale, Display, Orientation,
//  void drawPanel(PanelID panelid, string text, string icon),
//  string getValue(),
//  Style, Snap, Status

    {HUDP_TEAMSCORE, "teamscore", FO_HUD_TEAM_SCORE_NAME,  '0 0',     '72 12',  2,0,1,FO_HUD_INSERT_AFTER, 0, drawTeamScorePanel, {return "";}},
    {HUDP_MAP_MENU, "mapmenu", FO_HUD_MAP_MENU_NAME,      '10 30',   '800 400',1,0,1,FO_HUD_INSERT_MIDDLE, 1, drawMapMenuPanel, {return "";}},
    {HUDP_SHOWSCORES, "showscores", FO_HUD_SHOWSCORES_NAME, '10 100',  '600 200',1,0,1,FO_HUD_INSERT_MIDDLE, 1, drawShowScoresPanel, {return "";}},
    {HUDP_MENU, "menu", "Menu",                       '10 110',  '300 200',1,0,1,0,1, drawSimplePanel, {return "";}},
    {HUDP_MENU_HINT, "menuhint", FO_HUD_MENU_HINT_NAME,    '100 300', '300 24', 1,0,1,0,1, drawTextPanel, {return SBAR.Hint;}},
    {HUDP_CLIPSIZE, "clipsize", FO_HUD_CLIPSIZE_NAME,     '464 455', '26 26',  0.75,0,1,0,0, drawClipSize, { return WP_GetClip(); }},
    {HUDP_RELOADPROGRESS, "reload_progress", "Reload Progress",  '0 0',  '112 18', 1,1,1,0,0, drawReloadProgress, {return "";}, 0, HUD_SNAP_CENTER},
    {HUDP_FRAGSTREAK, "fragstreak", FO_HUD_FRAGSTREAK_NAME, '10 50',   '26 26',  1,0,1,0,0, drawFragStreakPanel, {return ftos(SBAR.FragStreak);}},
    {HUDP_CAPS, "caps", FO_HUD_CAPS_NAME,             '10 80',   '26 26',  1,0,1,0,0, drawCapsPanel, {return ftos(SBAR.Caps);}},
    {HUDP_GREN1, "gren1", FO_HUD_GREN1_NAME,           '10 110',  '26 26',  1,0,1,0,0, drawGren1Panel, {return ftos(WP_GrenCount(1));}},
    {HUDP_GREN2, "gren2", FO_HUD_GREN2_NAME,           '10 140',  '26 26',  1,0,1,0,0, drawGren2Panel, {return ftos(WP_GrenCount(2));}},
    {HUDP_SPECIAL, "playerclass", FO_HUD_SPECIAL_NAME,   '10 170',  '50 26',  1,0,1,0,0, drawSpecial, {return ftos(WP_PlayerClass());}},
    {HUDP_IDENTIFY, "identify", FO_HUD_IDENTIFY_NAME,     '10 200',  '50 26',  1,0,1,FO_HUD_INSERT_MIDDLE, 0, drawIdentify, {return SBAR.Identify;}},
    {HUDP_FLAGINFO, "flaginfo", FO_HUD_FLAGINFO_NAME,     '10 230',  '26 260', 1,0,1,0,0, drawFlagInfo, {return "";}},
    {HUDP_GRENTIMER, "grentimer", FO_HUD_GRENTIMER_NAME,   '100 110', '26 26',  1,0,1,0,0, drawGrenTimerPanel, {return "";}},
    {HUDP_MOTD, "motd", FO_HUD_MOTD_NAME,             '150 100', '100 24', 1,0,1,0,0, drawMOTDPanel, {return SBAR.MOTD;}},
    {HUDP_GAME_MODE, "gamemode", FO_HUD_GAME_MODE_NAME,    '100 140', '100 10', 1,0,1,0,0, drawGameModePanel, {return "";}},
    {HUDP_READY, "ready", FO_HUD_READY_NAME,           '10 100',  '100 10', 2,0,1,FO_HUD_INSERT_MIDDLE, 1, drawReadyPanel, {return SBAR.Hint;}},
    {HUDP_HEALTH, "health", FO_HUD_HEALTH_NAME,         '-22 -2',  '72 24',  1,0,1,0,0, drawHealthArmourTextPanel, {return ftos(Race_HudHealth());}, 0, 34},
    {HUDP_FACE, "face", FO_HUD_FACE_NAME,             '-70 -2',  '24 24',  1,0,1,0,0, drawFacePanel, {return "";}, 0, 34},
    {HUDP_AMMO, "ammo", FO_HUD_AMMO_NAME,             '90 -2',   '72 24',  1,0,1,0,0, drawAmmoTextPanel, {return ftos(WP_CurrentAmmo());}, 0, 34},
    {HUDP_AMMOICON, "ammoicon", FO_HUD_AMMO_ICON_NAME ,   '42 -2',   '24 24',  1,0,1,0,0, drawAmmoPanel, {return "";}, 0, 34},
    {HUDP_ARMOUR, "armour", FO_HUD_ARMOUR_NAME,         '-134 -2', '72 24',  1,0,1,0,0, drawHealthArmourTextPanel, {return ftos(Race_HudArmour());}, 0, 34},
    {HUDP_ARMOURICON, "armouricon", FO_HUD_ARMOUR_ICON_NAME,'-182 -2', '24 24',  1,0,1,0,0, drawArmourPanel, {return "";}, 0, 34},
    {HUDP_INVSHELLS, "invshells", FO_HUD_INV_SHELLS_NAME,  '-2 -244', '24 24',  1,1.4,1,0,0, drawInvShellsPanel, {return ftos(WP_GetAmmo(AMMO_SHELLS));}, 1, 33},
    {HUDP_INVNAILS, "invnails", FO_HUD_INV_NAILS_NAME,    '-2 -220', '24 24',  1,1.4,1,0,0, drawInvNailsPanel, {return ftos(WP_GetAmmo(AMMO_NAILS));}, 1, 33},
    {HUDP_INVROCKETS, "invrockets", FO_HUD_INV_ROCKETS_NAME,'-2 -196', '24 24',  1,1.4,1,0,0, drawInvRocketsPanel, {return ftos(WP_GetAmmo(AMMO_ROCKETS));}, 1, 33},
    {HUDP_INVCELLS, "invcells", FO_HUD_INV_CELLS_NAME,    '-2 -172', '24 24',  1,1.4,1,0,0, drawInvCellsPanel, {return ftos(WP_GetAmmo(AMMO_CELLS));}, 1, 33},
    {HUDP_GAMECLOCK, "gameclock", "Game Clock",            '0 0'   ,  '108 24', 1,0.8,1,0,0, drawClockPanel, {return gameClockString();}, 0, 10},
    {HUDP_QUAD, "quad", "Quad Icon",                  '-200 -30','26 26',  1,1.4,1,0,0, drawInvIconPanel, {return (getstatf(STAT_ITEMS) & IT_QUAD)?"textures/wad/sb_quad":"";}, 0, 36},
    {HUDP_PENT, "pent", "Pentagram Icon",             '-170 -30','26 26',  1,1.4,1,0,0, drawInvIconPanel, {return (getstatf(STAT_ITEMS) & IT_INVULNERABILITY)?"textures/wad/sb_invuln":"";}, 0, 36},
    {HUDP_RING, "ring", "Ring Icon",                  '-140 -30','26 26',  1,1.4,1,0,0, drawInvIconPanel, {return (getstatf(STAT_ITEMS) & IT_INVISIBILITY)?"textures/wad/sb_invis":"";}, 0, 36},
    {HUDP_SUIT, "suit", "Biosuit Icon",               '-110 -30','26 26',  1,1.4,1,0,0, drawInvIconPanel, {return (getstatf(STAT_ITEMS) & IT_SUIT)?"textures/wad/sb_suit":"";}, 0, 36},
    {HUDP_KEY1, "key1", "Silver Key",                 '140 -30', '26 26',  0.6,1.4,1,0,0, drawInvIconPanel, {return (getstatf(STAT_ITEMS) & IT_KEY1)?"textures/wad/sb_key1":"";}, 0, 34},
    {HUDP_KEY2, "key2", "Gold Key",                   '160 -30', '26 26',  0.6,1.4,1,0,0, drawInvIconPanel, {return (getstatf(STAT_ITEMS) & IT_KEY2)?"textures/wad/sb_key2":"";}, 0, 34},
    {HUDP_RUNE1, "rune1", "Earth Rune",                '-200 0',  '26 26',  1,1.4,1,0,0, drawInvIconPanel, {return (getstatbits(STAT_ITEMS,28,4) & 1)?"textures/wad/sb_sigi1":"";}, 0, 34},
    {HUDP_RUNE2, "rune2", "Black Rune",                '-170 0',  '26 26',  1,1.4,1,0,0, drawInvIconPanel, {return (getstatbits(STAT_ITEMS,28,4) & 2)?"textures/wad/sb_sigil2":"";}, 0, 34},
    {HUDP_RUNE3, "rune3", "Hell Rune",                 '-140 0',  '26 26',  1,1.4,1,0,0, drawInvIconPanel, {return (getstatbits(STAT_ITEMS,28,4) & 4)?"textures/wad/sb_sigil3":"";}, 0, 34},
    {HUDP_RUNE4, "rune4", "Elder Rune",                '-110 0',  '26 26',  1,1.4,1,0,0, drawInvIconPanel, {return (getstatbits(STAT_ITEMS,28,4) & 8)?"textures/wad/sb_sigil4":"";}, 0, 34},
    {HUDP_GUN2, "gun2", "Shotgun",                    '-4 -170', '36 24',  0.8,1.4,1,0,0, drawInvIconPanel, {return getGunIcon(IT_SHOTGUN);}, 0, 36},
    {HUDP_GUN3, "gun3", "Super Shotgun",              '-4 -150', '36 24',  0.8,1.4,1,0,0, drawInvIconPanel, {return getGunIcon(IT_SUPER_SHOTGUN);}, 0, 36},
    {HUDP_GUN4, "gun4", "Nailgun",                    '-4 -130', '36 24',  0.8,1.4,1,0,0, drawInvIconPanel, {return getGunIcon(IT_NAILGUN);}, 0, 36},
    {HUDP_GUN5, "gun5", "Super Nailgun",              '-4 -110', '36 24',  0.8,1.4,1,0,0, drawInvIconPanel, {return getGunIcon(IT_SUPER_NAILGUN);}, 0, 36},
    {HUDP_GUN6, "gun6", "Grenade Launcher",           '-4 -90',  '36 24',  0.8,1.4,1,0,0, drawInvIconPanel, {return getGunIcon(IT_GRENADE_LAUNCHER);}, 0, 36},
    {HUDP_GUN7, "gun7", "Rocket Launcher",            '-4 -70',  '36 24',  0.8,1.4,1,0,0, drawInvIconPanel, {return getGunIcon(IT_ROCKET_LAUNCHER);}, 0, 36},
    {HUDP_GUN8, "gun8", "Lighning Gun",               '-4 -50',  '36 24',  0.8,1.4,1,0,0, drawInvIconPanel, {return getGunIcon(IT_LIGHTNING);}, 0, 36},
    {HUDP_SPEED, "speed", "Speed",                     '4 15',    '26 26',  1,1.4,0,0,0, drawTextPanel, {return CVARF(tf_fte_hud) ? ftos((int)PlanarSpeed()) : "";}, 0, 4},
    {HUDP_SPEEDBAR, "speedbar", "Speed Bar",           '4 30',    '176 14',  1,1.4,0,0,0, drawSpeedBar, {return "";}, 0, 4},
    {HUDP_PING, "ping", "Ping",           '4 15',    '120 12',  1,1.4,0,0,0, drawTextPanel, getPingPanelText, 0, HUD_SNAP_TOP_RIGHT},
    {HUDP_DISPCAM, "dispcam", "DispCam",    '10 50',   '150 84', 1,   0,1,0,1, drawSimplePanel, {return "";}, 1},
    {HUDP_RACETIMER, "racetimer", "Race Clock", '0 28',  '220 64', 1,1,1,0,0, drawRaceClock, {return "";}, 0, HUD_SNAP_TOP_CENTER},
    {HUDP_RACE_SPLITS, "racesplits", "Race Splits", '0 28', '300 140', 1,1,1,0,0, drawRaceSplits, {return "";}, 0, HUD_SNAP_TOP_RIGHT},
    {HUDP_RACE_BOARD, "raceboard", "Race Board", '0 -20', '260 150', 1,1,1,0,0, drawRaceBoard, {return "";}, 0, HUD_SNAP_VCENTER_CENTER},
    {HUDP_RACE_CARD, "racecard", "Race Card", '0 40', '240 160', 1,1,1,0,0, drawRaceCard, {return "";}, 0, HUD_SNAP_VCENTER_CENTER},
    {HUDP_RACE_PODIUM, "racepodium", "Race PB and Podium", '0 28', '120 86', 1,1,1,0,0, drawRacePodium, {return "";}, 0, HUD_SNAP_TOP_LEFT},
    {HUDP_CONTROLPOINTS, "controlpoints", "Control Points", '0 72', '240 56', 1,1,1,0,0, drawControlPoints, {return "";}, 0, HUD_SNAP_TOP_CENTER},
    {HUDP_OPTIONS, "hudoptions", FO_HUD_OPTIONS_NAME,    '10 10',   '150 182',1,   0,1,0,1, doNothing, {return "";}, 1},
};

inline FO_Hud_Panel* (PanelID panelid) getHudPanel = {
    /* ASSERTD_NE(panelid, HUDP_INVALID); */
    return &Hud_Panels[panelid - HUDP_FIRST];
};

FO_Hud_Panel* (string save_name) getHudPanelBySaveName = {
    for(float i = HUDP_FIRST; i <= HUDP_LAST; i++) {
        FO_Hud_Panel* panel = getHudPanel(i);
        if (panel->SaveName == save_name)
            return panel;
    }
    return &NullPanel;
};

vector (FO_Hud_Panel* panel, float scale) getScaledPanelPosition = {
    if(panel.Snap == HUD_SNAP_NONE) {
        return panel.Position;
    }
    vector v = panel.Position;
    //if(panel.Snap & HUD_SNAP_LEFT) v.x;
    if(panel.Snap & HUD_SNAP_CENTER) v.x += (ScreenSize.x / 2) - ((panel.FillSize.x * scale) / 2);
    if(panel.Snap & HUD_SNAP_RIGHT) v.x += ScreenSize.x - (panel.FillSize.x * scale);
    //if(panel.Snap & HUD_SNAP_TOP) v.y;
    if(panel.Snap & HUD_SNAP_VCENTER) v.y += (ScreenSize.y / 2) - ((panel.FillSize.y * scale) / 2);
    if(panel.Snap & HUD_SNAP_BOTTOM) v.y += ScreenSize.y - (panel.FillSize.y * scale);
    return v;
}

vector (FO_Hud_Panel* panel) getPanelPosition = {
    if (panel.id == HUDP_MENU_HINT && fo_hud_menu_active && !fo_hud_editor) {
        vector position = Hud_CenteredPosition(panel, panel.FillSize, HUD_FIT_GUTTER);
        position.y = max(0, position.y + menu_hint_y_offset);
        return position;
    }
    return getScaledPanelPosition(panel, panel.Scale);
}

vector (FO_Hud_Panel* panel) getPanelFillSize = {
    return panel.FillSize;
}

vector (FO_Hud_Panel* panel) getScaledPanelFillSize = {
    return panel.FillSize * panel.Scale;
}
