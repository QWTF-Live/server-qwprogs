// Race mode's HUD panels (race-design.md 13): splits, board and card, in the
// panel system so they can be moved and scaled like the rest.  Their
// contents change with the run clock, so they are drawn every frame after
// the render cache (Race_DrawPanels, from Hud_UpdateView), not from it; in
// the editor or with fo_hud_cache 0 they draw in place like any panel.

vector (FO_Hud_Panel* panel) getPanelPosition;
vector (FO_Hud_Panel* panel) getPanelFillSize;
void Hud_DrawPanel(FO_Hud_Panel* panel);

float race_hud_direct;          // inside Race_DrawPanels
float race_cl_board_hold;       // +race_board held
float race_cl_board_until;      // shown until, after an asked reply

void Race_BoardShow(float seconds) {
    race_cl_board_until = time + seconds;
}

// The cache's own pass draws nothing of these: Race_DrawPanels does.
static float RaceHud_Skip(FO_Hud_Panel* panel) {
    if (hud_render_cache.enabled && !race_hud_direct)
        return TRUE;
    if (fo_hud_editor) {
        hud_panel(panel.id, getPanelPosition(panel), getPanelFillSize(panel), 0.3, panel.Display);
        return FALSE;
    }
    return !panel.Display || !Race_Active() || race_view_on;
}

static float RaceHud_Scale(FO_Hud_Panel* panel) {
    return panel.TextScale ? panel.TextScale : panel.Scale;
}

static void RaceHud_Right(vector p, string s, vector sz, vector col, float a) {
    drawstring(p - [stringwidth(s, FALSE, sz), 0], s, sz, col, a, 0);
}

static vector RaceHud_DeltaColour(float ms) {
    return ms < 0 ? '0.3 0.85 0.4' : (ms > 0 ? '0.95 0.35 0.3' : '0.85 0.85 0.85');
}

// ---------------------------------------------------------------- splits
// Per checkpoint: the run's split, its delta to the reference (8.7), and
// small deltas to each other ghost shown, in its colour.
void(PanelID panelid, string text) drawRaceSplits = {
    FO_Hud_Panel* panel = getHudPanel(panelid);
    if (RaceHud_Skip(panel))
        return;
    vector pos = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    float ts = RaceHud_Scale(panel);
    float phase = Race_ViewPhase();
    float ncp = race_cl_ncp;
    if (!fo_hud_editor && (ncp < 1 || Race_Showcase() || (phase == RACE_NONE && !race_cl_nsplit)))
        return;
    if (fo_hud_editor && ncp < 1)
        ncp = 3;

    vector sz = '8 8' * ts, ssz = '6 6' * ts;
    float lh = 11 * ts;
    float ref = Race_RefRow();
    string head = ref >= 0 ? strcat("vs ", Race_RowLabel(ref)) : "splits";

    // The other ghosts shown: podium places with a ghost, and the PB.
    float oth[4], no = 0;
    for (float r = 1; r <= 3; r++) {
        float row = Race_PodiumRow(r);
        if (row >= 0 && row != ref && race_cl_slots[r - 1] > 0)
            oth[no++] = row;
    }
    if (ref != RCR_PB && rcr_pb_us && race_cl_slots[RACE_SLOT_PB] > 0)
        oth[no++] = RCR_PB;

    // Sized to what it draws, against the panel's right edge, the same
    // padding either side: the reference column only once a row has one, the
    // others' deltas as wide as the widest row of them.
    float pad = 4 * ts, numw = 14 * ts, gap = 6 * ts;
    float timew = stringwidth("0:00.000", FALSE, sz);
    float refw = 0, othw = 0;
    for (float j = 0; j < ncp; j++) {
        float tk = (j < race_cl_nsplit);
        int rj = Race_RowSplit(ref, j);
        if (rj)
            refw = max(refw, stringwidth(tk ? Race_FormatDelta((race_cl_splits[j] - rj) / 1000)
                                            : Race_FormatUs(rj), FALSE, sz));
        float ow_row = 0;
        for (float q = 0; q < no && tk; q++) {
            int oj = Race_RowSplit(oth[q], j);
            if (oj)
                ow_row += 3 * ts + stringwidth(Race_FormatDelta((race_cl_splits[j] - oj) / 1000), FALSE, ssz);
        }
        othw = max(othw, ow_row);
    }
    float cw = numw + timew;
    if (refw)
        cw += gap + refw;
    if (othw)
        cw += 1 * ts + othw;
    cw = max(cw, stringwidth(head, FALSE, sz));
    float bw = min(size_x, cw + 2 * pad);
    float x0 = pos_x + size_x - bw;
    float xend = x0 + bw - pad;

    drawfill([x0, pos_y], [bw, lh * (ncp + 1) + 4 * ts], '0 0 0', 0.35, 0);
    drawstring([x0 + pad, pos_y + 2 * ts], head, sz, ref >= 0 ? Race_RowColour(ref) : MENU_TEXT_2, 1, 0);

    float next = Race_NextCP();
    float now_ms = Race_ViewMs();
    for (float i = 0; i < ncp; i++) {
        float y = pos_y + lh * (i + 1) + 2 * ts;
        float x = x0 + pad;
        float taken = (i < race_cl_nsplit);
        vector col = taken ? MENU_TEXT_1 : MENU_TEXT_2;
        drawstring([x, y], sprintf("%d", i + 1), sz, col, 1, 0);
        int mine = 0;
        if (taken)
            mine = race_cl_splits[i];
        string st = "";
        if (taken)
            st = Race_FormatUs(mine);
        else if (i == next && phase == RACE_RUNNING)
            st = Race_FormatMs(now_ms);
        drawstring([x + numw, y], st, sz, col, taken ? 1 : 0.6, 0);
        float rx = min(x + numw + timew + (refw ? gap + refw : 0), xend);
        int rs = Race_RowSplit(ref, i);
        if (taken && rs) {
            float d = (mine - rs) / 1000;
            RaceHud_Right([rx, y], Race_FormatDelta(d), sz, RaceHud_DeltaColour(d), 1);
        } else if (rs) {
            RaceHud_Right([rx, y], Race_FormatUs(rs), sz, Race_RowColour(ref), 0.5);
        }
        float ox = rx + 4 * ts;
        for (float k = 0; k < no && taken; k++) {
            int os = Race_RowSplit(oth[k], i);
            if (!os)
                continue;
            string od = Race_FormatDelta((mine - os) / 1000);
            float ow = stringwidth(od, FALSE, ssz);
            if (ox + ow > xend)
                break;      // as many as fit; widen the panel for more
            drawstring([ox, y + 1 * ts], od, ssz, Race_RowColour(oth[k]), 0.9, 0);
            ox += ow + 3 * ts;
        }
    }
};

// ---------------------------------------------------------------- board
// The top ten for the course and class: the podium in its colours, the
// viewer's row marked, their PB below when it is not in the top ten.  Shown
// while +race_board is held and for a while after `top10` or `raceboard`.
void(PanelID panelid, string text) drawRaceBoard = {
    FO_Hud_Panel* panel = getHudPanel(panelid);
    if (RaceHud_Skip(panel))
        return;
    if (!fo_hud_editor && !race_cl_board_hold && time > race_cl_board_until)
        return;
    vector pos = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    float ts = RaceHud_Scale(panel);
    vector sz = '8 8' * ts;
    float lh = 11 * ts;
    float rows = max(rcb_n, 1) + 2 + ((rcb_pb_us[0] && !rcb_pb_rank[0]) ? 1 : 0);
    drawfill(pos, [size_x, lh * rows + 6 * ts], '0 0 0', 0.55, 0);
    string cname = (rcb_course < race_cl_ncourses) ? rcc_name[rcb_course] : race_cl_course;
    string head = sprintf("%s  %s", cname, rcb_class ? ClassToString(rcb_class) : "");
    drawstring(pos + [4, 3] * ts, head, sz, MENU_TEXT_1, 1, 0);
    float y = pos_y + lh + 5 * ts;
    if (!rcb_n)
        drawstring([pos_x + 4 * ts, y], "No times yet.", sz, MENU_TEXT_2, 1, 0);
    // (A conditional over an int array element crashes the vendored fteqcc.)
    int best = 0;
    if (rcb_n)
        best = rcb_us[0];
    for (float i = 0; i < rcb_n; i++) {
        vector col = Race_RankColour(rcb_rank[i]);
        if (rcb_flags[i] & RACE_RF_MINE)
            drawfill([pos_x + 2 * ts, y - 1 * ts], [size_x - 4 * ts, lh], RACE_COL_PB, 0.18, 0);
        drawstring([pos_x + 4 * ts, y], sprintf("%2d", rcb_rank[i]), sz, col, 1, 0);
        drawstring([pos_x + 26 * ts, y], rcb_name[i], sz, col, 1, 0);
        RaceHud_Right([pos_x + size_x - 56 * ts, y], Race_FormatUs(rcb_us[i]), sz, col, 1);
        if (i > 0)
            RaceHud_Right([pos_x + size_x - 4 * ts, y], Race_FormatDelta((rcb_us[i] - best) / 1000), sz,
                          MENU_TEXT_2, 1);
        y += lh;
    }
    if (rcb_pb_us[0] && !rcb_pb_rank[0]) {
        drawstring([pos_x + 4 * ts, y], "you", sz, RACE_COL_PB, 1, 0);
        RaceHud_Right([pos_x + size_x - 56 * ts, y], Race_FormatUs(rcb_pb_us[0]), sz, RACE_COL_PB, 1);
        if (best)
            RaceHud_Right([pos_x + size_x - 4 * ts, y], Race_FormatDelta((rcb_pb_us[0] - best) / 1000), sz,
                          MENU_TEXT_2, 1);
        y += lh;
    }
};

// ---------------------------------------------------------------- card
// The end of a run: time, rank, the deltas to the PB and the record, the
// split table against the reference; provisional until the web app's
// verdict.  `race` dismisses it, and the next run's release.
static string RaceCard_Verdict() {
    if (!(rcd_flags & RACE_CARD_RANKED))
        return strcat("unranked: ", rcd_why);
    if (!(rcd_flags & RACE_CARD_CLAIMED))
        return "ranked, not a PB";
    if (!rcd_verdict)
        return "provisional";
    switch (rcd_status) {
        case RACE_ACK_ACCEPTED:
            string s = "accepted";
            if (rcd_vrecord)
                s = strcat(s, ", new record");
            else if (rcd_vpb)
                s = strcat(s, ", new PB");
            if (rcd_vrank)
                s = strcat(s, sprintf(", rank %d", rcd_vrank));
            return s;
        case RACE_ACK_DUPLICATE:
            return "already recorded";
    }
    return strcat("rejected: ", rcd_reason);
}

void(PanelID panelid, string text) drawRaceCard = {
    FO_Hud_Panel* panel = getHudPanel(panelid);
    if (RaceHud_Skip(panel))
        return;
    if (!fo_hud_editor && !rcd_on)
        return;
    vector pos = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    float ts = RaceHud_Scale(panel);
    vector sz = '8 8' * ts, big = '16 16' * ts;
    float lh = 11 * ts;
    float ref = Race_RefRow();
    float ns = rcd_ns;
    float h = 4 * ts + lh + big_y + 4 * ts + lh * 2 + lh * (ns ? ns + 1 : 0) + lh + 4 * ts;
    drawfill(pos, [size_x, h], '0 0 0', 0.6, 0);
    float x = pos_x + 6 * ts, y = pos_y + 4 * ts;
    drawstring([x, y], sprintf("%s  %s", rcd_racer, rcd_class ? ClassToString(rcd_class) : ""), sz,
               MENU_TEXT_1, 1, 0);
    y += lh;
    vector tcol = (rcd_flags & RACE_CARD_RECORD) ? RACE_COL_GOLD : ((rcd_flags & RACE_CARD_PB) ? RACE_COL_PB : MENU_TEXT_1);
    drawstring([x, y], Race_FormatUs(rcd_us), big, tcol, 1, 0);
    // The web app's rank once it has answered, the server's own until then.
    float rank = (rcd_verdict && rcd_vrank) ? rcd_vrank : rcd_rank;
    string rk = rank ? sprintf("rank %d", rank) : "";
    RaceHud_Right([pos_x + size_x - 6 * ts, y + 4 * ts], rk, sz, tcol, 1);
    y += big_y + 4 * ts;

    // Against the PB and the record, as they were before this run.
    int prev_pb = rcd_verdict ? rcd_vprev_pb : rcd_prev_pb;
    int rec = rcd_verdict ? rcd_vprev_record : rcd_record;
    if (prev_pb) {
        float dp = (rcd_us - prev_pb) / 1000;
        drawstring([x, y], "PB", sz, RACE_COL_PB, 1, 0);
        drawstring([x + 30 * ts, y], Race_FormatUs(prev_pb), sz, MENU_TEXT_2, 1, 0);
        RaceHud_Right([pos_x + size_x - 6 * ts, y], Race_FormatDelta(dp), sz, RaceHud_DeltaColour(dp), 1);
    } else {
        drawstring([x, y], "PB", sz, RACE_COL_PB, 1, 0);
        drawstring([x + 30 * ts, y], "first time", sz, MENU_TEXT_2, 1, 0);
    }
    y += lh;
    drawstring([x, y], "record", sz, RACE_COL_GOLD, 1, 0);
    if (rec) {
        float dr = (rcd_us - rec) / 1000;
        drawstring([x + 50 * ts, y], Race_FormatUs(rec), sz, MENU_TEXT_2, 1, 0);
        RaceHud_Right([pos_x + size_x - 6 * ts, y], Race_FormatDelta(dr), sz, RaceHud_DeltaColour(dr), 1);
    } else {
        drawstring([x + 50 * ts, y], "none", sz, MENU_TEXT_2, 1, 0);
    }
    y += lh;

    if (ns) {
        drawstring([x, y], ref >= 0 ? strcat("splits vs ", Race_RowLabel(ref)) : "splits", sz,
                   ref >= 0 ? Race_RowColour(ref) : MENU_TEXT_2, 0.9, 0);
        y += lh;
        for (float i = 0; i < ns; i++) {
            drawstring([x, y], sprintf("%d", i + 1), sz, MENU_TEXT_2, 1, 0);
            drawstring([x + 18 * ts, y], Race_FormatUs(rcd_split[i]), sz, MENU_TEXT_1, 1, 0);
            int rs = Race_RowSplit(ref, i);
            if (rs) {
                drawstring([x + 90 * ts, y], Race_FormatUs(rs), sz, MENU_TEXT_2, 0.7, 0);
                float d = (rcd_split[i] - rs) / 1000;
                RaceHud_Right([pos_x + size_x - 6 * ts, y], Race_FormatDelta(d), sz, RaceHud_DeltaColour(d), 1);
            }
            y += lh;
        }
    }
    vector vcol = (!rcd_verdict && (rcd_flags & RACE_CARD_CLAIMED)) ? '1 0.85 0.3' : MENU_TEXT_2;
    if (rcd_verdict && rcd_status == RACE_ACK_REJECTED)
        vcol = '0.95 0.35 0.3';
    drawstring([x, y], RaceCard_Verdict(), sz, vcol, 1, 0);
};

// After the render cache: the race panels, every frame.
// ---------------------------------------------------------------- podium
// A small standing box: the racer's PB and the board's top three, each a time
// with its name smaller below, from the board pushed at the reset (the one
// the run is compared with).  Defaults to the screen's left edge, at the top.
static void RacePodium_Row(vector p, float ts, string mark, vector col,
                           string tm, string name, float dim) {
    vector tsz = '8 8' * ts, nsz = '6 6' * ts;
    float a = dim ? 0.45 : 1;
    drawfill(p, [2 * ts, 17 * ts], col, 0.9 * a, 0);
    drawstring(p + [6 * ts, 1 * ts], mark, tsz, col, a, 0);
    float tx = p_x + 26 * ts;
    drawstring([tx, p_y + 1 * ts], tm, tsz, dim ? '0.6 0.6 0.6' : '1 1 1', a, 0);
    drawstring([tx, p_y + 10 * ts], name, nsz, col * 0.6 + '0.35 0.35 0.35', 0.85 * a, 0);
}

void(PanelID panelid, string text) drawRacePodium = {
    FO_Hud_Panel* panel = getHudPanel(panelid);
    if (RaceHud_Skip(panel))
        return;
    float ed = fo_hud_editor;
    if (!ed && (!rcr_have || race_view_on))
        return;
    vector pos = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    float ts = RaceHud_Scale(panel);
    float rh = 20 * ts;
    vector box = [size_x, 6 * ts + 4 * rh];

    drawfill(pos, box, '0.20 0.21 0.23', 0.62, 0);
    drawfill(pos, [box_x, 1 * ts], RACE_COL_GOLD, 0.5, 0);
    drawfill(pos + [0, box_y - 1 * ts], [box_x, 1 * ts], '1 1 1', 0.08, 0);

    vector p = pos + [3 * ts, 3 * ts];
    // The racer's PB: the viewer's own when they race.
    if (ed || (rcr_pb_us && race_cl_racer != ""))
        RacePodium_Row(p, ts, "PB", RACE_COL_PB, ed ? "0:42.137" : Race_FormatUs(rcr_pb_us),
                       ed ? "you" : race_cl_racer, FALSE);
    else
        RacePodium_Row(p, ts, "PB", RACE_COL_PB, "--:--.---", race_cl_racer, TRUE);
    for (float r = 1; r <= 3; r++) {
        p_y += rh;
        float row = Race_PodiumRow(r);
        vector col = Race_SlotColour(r - 1);
        string mark = ftos(r);
        if (ed)
            RacePodium_Row(p, ts, mark, col, sprintf("0:%d.%03d", 38 + r, 120 * r), "player", FALSE);
        else if (row < 0)
            RacePodium_Row(p, ts, mark, col, "--:--.---", "", TRUE);
        else
            RacePodium_Row(p, ts, mark, col, Race_FormatUs(rcr_us[row]), rcr_name[row], FALSE);
    }
};

void Race_DrawPanels(float width, float height) {
    if (!Race_Active() || showingscores)
        return;
    race_hud_direct = TRUE;
    sui_begin(width, height);
    Hud_DrawPanel(getHudPanel(HUDP_RACE_SPLITS));
    Hud_DrawPanel(getHudPanel(HUDP_RACE_BOARD));
    Hud_DrawPanel(getHudPanel(HUDP_RACE_CARD));
    Hud_DrawPanel(getHudPanel(HUDP_RACE_PODIUM));
    sui_end();
    race_hud_direct = FALSE;
}

// +race_board / -race_board: the board while the key is held, fresh.
float Race_ConsoleCommand(string c) {
    switch (c) {
        case "+race_board":
            if (!race_cl_board_hold)
                localcmd("cmd raceboard\n");
            race_cl_board_hold = TRUE;
            return TRUE;
        case "-race_board":
            race_cl_board_hold = FALSE;
            race_cl_board_until = 0;
            return TRUE;
    }
    return FALSE;
}
