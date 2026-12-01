// Control points: what ssqc/controlpoint.qc sends, and the HUD panel that
// shows it.  Progress travels as a value, a rate and the server time it was
// sent from, so the bar moves smoothly between the few updates a capture
// sends; it changes only when someone steps on or off.

#define CPC_MAX 8

.float cpc_slot;

typedef struct {
    float valid;
    float slot;
    float index;
    float active;
    string name;
    vector org;
    float owner;
    float cap_team;
    float state;
    float shown;
    float cappers;
    float lockmask;
    float progress;
    float rate;
    float stamp;
    float unlock_at;
} CPC_Point;

CPC_Point cpc_pts[CPC_MAX];
static const float cpc_bit[4] = {1, 2, 4, 8};

static struct {
    float valid;
    float mode;         // CPM_* in ssqc/controlpoint.qc: 1 KOTH, 2 stopwatch
    float decided;
    float running;
    float overtime;
    float stamp;
    float rem[4];
    float sw_round;
    float sw_attacker;
    float sw_total;
    float sw_count[2];
    float sw_time[2];
} cpc;

float CPC_Active() {
    return cpc.valid;
}

static void CPC_PointRemoved() {
    cpc_pts[self.cpc_slot].valid = FALSE;
}

void EntUpdate_ControlPoint(float isnew) {
    float sf = readbyte();
    if (sf & CPN_INFO) {
        float slot = readbyte();
        self.cpc_slot = slot;
        self.removefunc = CPC_PointRemoved;
        CPC_Point* p = &cpc_pts[slot];
        p->valid = TRUE;
        p->slot = slot;
        p->index = readbyte();
        p->active = readbyte();
        if (p->name)
            strunzone(p->name);
        p->name = strzone(readstring());
        p->org.x = readcoord();
        p->org.y = readcoord();
        p->org.z = readcoord();
    }
    CPC_Point* q = &cpc_pts[self.cpc_slot];
    if (sf & CPN_OWNER)
        q->owner = readbyte();
    if (sf & CPN_CAP) {
        q->cap_team = readbyte();
        q->state = readbyte();
        q->shown = readbyte();
        q->cappers = readbyte();
        q->lockmask = readbyte();
        q->progress = readfloat();
        q->rate = readfloat();
        q->stamp = readfloat();
        q->unlock_at = readfloat();
    }
}

static void CPC_StateRemoved() {
    cpc.valid = FALSE;
}

void EntUpdate_CPState(float isnew) {
    float sf = readbyte();
    cpc.valid = TRUE;
    self.removefunc = CPC_StateRemoved;
    if (sf & CPG_MODE) {
        cpc.mode = readbyte();
        cpc.decided = readbyte();
    }
    if (sf & CPG_KOTH) {
        cpc.running = readbyte();
        cpc.overtime = readbyte();
        cpc.stamp = readfloat();
        for (float t = 0; t < 4; t++)
            cpc.rem[t] = readfloat();
    }
    if (sf & CPG_STOPWATCH) {
        cpc.sw_round = readbyte();
        cpc.sw_attacker = readbyte();
        cpc.sw_total = readbyte();
        cpc.sw_count[0] = readbyte();
        cpc.sw_count[1] = readbyte();
        cpc.sw_time[0] = readfloat();
        cpc.sw_time[1] = readfloat();
    }
}

static float CPC_Progress(CPC_Point* p) {
    return bound(0, p->progress + p->rate * (time - p->stamp), 1);
}

static string CPC_Clock(float secs) {
    secs = max(0, ceil(secs));
    float m = floor(secs / 60);
    float s = secs - m * 60;
    return strcat(ftos(m), s < 10 ? ":0" : ":", ftos(s));
}

static vector CPC_TeamColour(float t) {
    return (t >= 1 && t <= 4) ? TEXT_TEAM_COLOUR[t - 1] : '0.45 0.45 0.45';
}

// One box per point in play, in point_index order: filled with the owner's
// colour, a bar under it for capture progress in the capturing team's colour,
// a count when more than one is on it, dark while locked to your team.  A
// line under the row: the KOTH clocks, or the stopwatch's mark.
void(PanelID panelid, string text) drawControlPoints = {
    FO_Hud_Panel* panel = getHudPanel(panelid);
    vector pos = getPanelPosition(panel);
    vector size = getPanelFillSize(panel);
    float ts = panel.TextScale ? panel.TextScale : panel.Scale;

    if (!fo_hud_editor && (showingscores || !panel.Display || !cpc.valid))
        return;
    if (fo_hud_editor)
        hud_panel(panelid, pos, size, 0.3, panel.Display);

    float n = 0, i, j;
    for (i = 0; i < CPC_MAX; i++)
        if (cpc_pts[i].valid && cpc_pts[i].active)
            n++;
    if (!n && !fo_hud_editor)
        return;

    float box = 20 * panel.Scale;
    float gap = 6 * panel.Scale;
    float bar = 3 * panel.Scale;
    vector small = MENU_TEXT_SMALL * ts;
    float x = pos.x + (size.x - (n * box + (n - 1) * gap)) / 2;
    float y = pos.y;
    float flash = (time * 4) & 1;

    // Selection by index, emitting as it goes: at most eight points.
    float last = -1;
    for (j = 0; j < n; j++) {
        float best = -1;
        for (i = 0; i < CPC_MAX; i++) {
            CPC_Point* c = &cpc_pts[i];
            if (!c->valid || !c->active)
                continue;
            float key = c->index * CPC_MAX + i;
            if (key <= last)
                continue;
            if (best < 0 || key < cpc_pts[best].index * CPC_MAX + best)
                best = i;
        }
        if (best < 0)
            break;
        CPC_Point* p = &cpc_pts[best];
        last = p->index * CPC_MAX + best;

        vector at = [x, y];
        HRC_drawfill(at, [box, box], CPC_TeamColour(p->owner), 0.85, 0);

        float locked = team_no >= 1 && team_no <= 4 &&
                       (p->lockmask & cpc_bit[team_no - 1]);
        if (locked)
            HRC_drawfill(at, [box, box], '0 0 0', 0.55, 0);

        if (p->state == CPS_BLOCKED && flash) {
            HRC_drawfill(at, [box, bar / 1.5], '1 1 1', 0.9, 0);
            HRC_drawfill(at + [0, box - bar / 1.5], [box, bar / 1.5], '1 1 1', 0.9, 0);
        }

        string label = ftos(p->index + 1);
        if (p->unlock_at > time)
            label = ftos(ceil(p->unlock_at - time));
        HRC_drawstring(at + [(box - stringwidth(label, 1, small)) / 2,
                             (box - small.y) / 2], label, small, '1 1 1', 1, 0);

        float prog = CPC_Progress(p);
        HRC_drawfill(at + [0, box + 1], [box, bar], '0 0 0', 0.5, 0);
        if (prog > 0)
            HRC_drawfill(at + [0, box + 1], [box * prog, bar],
                         CPC_TeamColour(p->cap_team), 1, 0);

        if (p->cappers > 1) {
            string cn = strcat("x", ftos(p->cappers));
            HRC_drawstring(at + [box - stringwidth(cn, 1, small * 0.75),
                                 box + bar + 2], cn, small * 0.75,
                           CPC_TeamColour(p->shown), 1, 0);
        }
        x += box + gap;
    }

    y += box + bar + small.y + 4 * panel.Scale;
    string line = "";

    if (cpc.mode == 1) {
        float lx = 0;
        string parts[4];
        float nt = bound(2, number_of_teams, 4);
        for (float t = 0; t < nt; t++) {
            float rem = cpc.rem[t];
            if (cpc.running == t + 1 && !cpc.decided)
                rem -= time - cpc.stamp;
            parts[t] = CPC_Clock(rem);
        }
        float w = 0;
        for (float t = 0; t < nt; t++)
            w += stringwidth(parts[t], 1, small) + (t ? gap * 2 : 0);
        lx = pos.x + (size.x - w) / 2;
        for (float t = 0; t < nt; t++) {
            float a = cpc.running == t + 1 ? 1 : 0.55;
            HRC_drawstring([lx, y], parts[t], small, TEXT_TEAM_COLOUR[t], a, 0);
            lx += stringwidth(parts[t], 1, small) + gap * 2;
        }
        y += small.y + 2 * panel.Scale;
    } else if (cpc.mode == 2 && cpc.sw_total) {
        float r = cpc.sw_round;
        if (r == 0)
            line = sprintf("Attack: %d of %d", cpc.sw_count[0], cpc.sw_total);
        else if (cpc.sw_count[0] >= cpc.sw_total)
            line = sprintf("%d of %d, to beat %s", cpc.sw_count[1],
                           cpc.sw_total, CPC_Clock(cpc.sw_time[0]));
        else
            line = sprintf("%d of %d, to beat %d", cpc.sw_count[1],
                           cpc.sw_total, cpc.sw_count[0]);
    }

    if (cpc.overtime && !cpc.decided)
        line = "OVERTIME";

    if (line != "") {
        vector col = cpc.overtime ? (flash ? '1 0.3 0.3' : '1 1 1') : '1 1 1';
        HRC_drawstring([pos.x + (size.x - stringwidth(line, 1, small)) / 2, y],
                       line, small, col, 1, 0);
    }
};
