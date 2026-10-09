// Client half of the movement prediction journal.
//
// While predicting, the client records what each input frame did: the inputs
// it ran, where they left it, and what happened along the way.  The server
// records the same for the command with that sequence and sends it back
// (it sends them to whoever sets fopm_debug).  When one arrives the two are
// lined up and anything
// that disagrees is reported with both sides' events, so a mispredict can be
// read off rather than guessed at.
//
// fopm_debug 1 reports divergences, 2 reports every matched frame.

DEFCVAR_FLOAT(fopmd_poserr, 1);    // units of position before a frame counts
DEFCVAR_FLOAT(fopmd_velerr, 8);    // units/sec of velocity before a frame counts
DEFCVAR_FLOAT(fopmd_context, 6);   // frames of run-up printed with a divergence
// A velocity difference in the air is never corrected by anything: once the two
// sides disagree they stay that way, so a steady error says only that something
// went wrong earlier.  These catch the frame it went wrong on, by watching how
// much the difference itself moved rather than how big it is.
DEFCVAR_FLOAT(fopmd_posstep, 0.05);
DEFCVAR_FLOAT(fopmd_velstep, 0.5);

static const float PMD_NJOURNAL = 64;

struct PMD_Entry {
    float used;   // a zeroed entry would otherwise answer for sequence 0
    float seq;
    vector pre_org;   // where this command's move started
    vector org, vel;
    // Preserve the earliest movement simulation too. Later replays can learn
    // about a push and overwrite the error before its server record arrives.
    // This includes cache construction before weapon actions have run.
    vector first_org, first_vel;
    float first_onground, first_waterlevel, first_msec;
    // The first replay after weapon actions, including any push they created.
    // Cache construction and PM_SyncTo run movement before those actions.
    float action_used;
    vector action_org, action_vel;
    float action_onground, action_waterlevel, action_msec;
    float onground, waterlevel;
    float buttons, msec;
    vector move;
    float events;
    vector impulse;      // velocity the events added this frame
    float dmg;           // the damage behind it
    float spawn_gen;     // which life this frame belongs to
    // filled in when the server's record for this sequence arrives
    // Which replay pass wrote this entry, and what it had fired by then.  Two
    // entries are only comparable if they came from the same pass: a push
    // applied at one command shows in the next command's velocity, so an entry
    // written before that push existed and one written after describe
    // different worlds without either being wrong.
    float wrote_ccf, wrote_sig;

    float matched, bad, sv_dpos, sv_dvel, sv_events;
};

static PMD_Entry pmd_journal[PMD_NJOURNAL];

// Keep journal indexing in one helper. The size is a power of two.
static PMD_Entry* PMD_EntryFor(float seq) {
    return &pmd_journal[(int)seq & (int)(PMD_NJOURNAL - 1)];
}
static float pmd_events;        // accumulating for the frame being predicted
static vector pmd_impulse;
static float pmd_dmg;
// The error pass replays the same frames from older states, with nudges that
// have since expired, purely to measure itself.  Those runs must not land in
// the journal or they overwrite the prediction that was actually shown.
float pmd_norecord;

// Totals since the last reset, and the worst frame seen.
static float pmd_matched, pmd_bad, pmd_worstpos, pmd_worstvel, pmd_worstseq;
static const float PMD_NEVENT = 16;   // room for every PMDE_ bit
static float pmd_cause[PMD_NEVENT];      // bad frames carrying each server event bit
static float pmd_saw[PMD_NEVENT];        // every frame carrying it, so a clean run can
                                // still show what it exercised
static float pmd_causeless;     // bad frames the server blamed on nothing
static float pmd_seen;          // said so once, when the first record matched
// The steady state, which is what most frames are: the small differences that
// never trip a threshold but decide things like which frame a landing falls on.
static float pmd_sumpos, pmd_maxpos, pmd_sumvel, pmd_maxvel;
static float pmd_stepdiff, pmd_summsec, pmd_maxmsec;
static float pmd_firstbad, pmd_firstpos, pmd_firstvel;
static float pmd_actionmatched, pmd_actionmissing, pmd_actionbad;
static float pmd_actionpos, pmd_actionvel;

// The completed command boundary actually used to start the pending camera
// move. This is captured only by PM_UpdateView, after weapon prediction, and
// committed after renderscene. Cache and error replays never write it.
// The pending command's endpoint and final eye are kept alongside it, but
// cannot be compared to a completed server command: its inputs can still change.
struct PMD_View {
    float used, seq, spawn_gen;
    vector org, vel;
    float onground, waterlevel, riding;
    vector pending_org, pending_vel, eye;
    float pending_msec;
};
static PMD_View pmd_views[PMD_NJOURNAL];
static PMD_View pmd_view;
float pmd_viewpass;
static float pmd_viewmatched, pmd_viewbad, pmd_viewpos, pmd_viewvel;
static float pmd_viewmissing, pmd_viewrides, pmd_viewframes;

static PMD_View* PMD_ViewFor(float seq) {
    return &pmd_views[(int)seq & (int)(PMD_NJOURNAL - 1)];
}

void PMD_BeginView() {
    pmd_view.used = FALSE;
    pmd_viewpass = CVARF(fopm_debug) != 0;
}

void PMD_ViewBase(float seq, vector org, vector vel, float onground,
                  float waterlevel, float riding) {
    if (!pmd_viewpass || pmd_norecord || seq <= pstate_server.seq)
        return;   // no prediction before the acknowledged state
    pmd_view.used = TRUE;
    pmd_view.seq = seq;
    pmd_view.spawn_gen = game_state.spawn_gen;
    pmd_view.org = org;
    pmd_view.vel = vel;
    pmd_view.onground = onground;
    pmd_view.waterlevel = waterlevel;
    pmd_view.riding = riding;
}

void PMD_EndView(vector org, vector vel, float msec) {
    // Movement for this view runs after WP_ClientThink. Retain its journal
    // endpoints even when a cached boundary does not get a new PMD_Record.
    // Unlike the view base, this covers every completed command in the replay.
    if (pmd_viewpass && !pmd_norecord) {
        float begin = max(pstate_server.seq + 1, clientcommandframe - PMD_NJOURNAL);
        for (float seq = begin; seq < clientcommandframe; seq++) {
            PMD_Entry* e = PMD_EntryFor(seq);
            if (!e->used || e->seq != seq || e->spawn_gen != game_state.spawn_gen ||
                e->action_used)
                continue;
            e->action_org = e->org;
            e->action_vel = e->vel;
            e->action_onground = e->onground;
            e->action_waterlevel = e->waterlevel;
            e->action_msec = e->msec;
            e->action_used = TRUE;
        }
    }
    pmd_viewpass = FALSE;
    if (!pmd_view.used)
        return;
    pmd_view.pending_org = org;
    pmd_view.pending_vel = vel;
    pmd_view.pending_msec = msec;
}

void PMD_RenderView() {
    if (!pmd_view.used || !CVARF(fopm_debug))
        return;
    pmd_view.eye = getviewprop(VF_ORIGIN);
    pmd_viewframes++;
    PMD_View* v = PMD_ViewFor(pmd_view.seq);
    if (!v->used || v->seq != pmd_view.seq || v->spawn_gen != pmd_view.spawn_gen)
        *v = pmd_view;   // preserve the first view even if later replays improve it
    pmd_view.used = FALSE;
}

static void PMD_MatchView(float seq, vector org, vector vel, float onground,
                          float waterlevel, float spawn_gen) {
    PMD_View* v = PMD_ViewFor(seq);
    if (!v->used || v->seq != seq || v->spawn_gen != spawn_gen) {
        // Only the completed command used by a render receives a view base;
        // intervening commands normally have no render sample to compare.
        pmd_viewmissing++;
        return;
    }
    // The camera base includes pusher carry; the server journal is before
    // that frame's pusher physics. These positions are not at the same phase.
    if (v->riding) {
        pmd_viewrides++;
        return;
    }
    float pos = vlen(v->org - org), speed = vlen(v->vel - vel);
    float bad = !(pos <= CVARF(fopmd_poserr)) || !(speed <= CVARF(fopmd_velerr)) ||
        v->onground != onground || v->waterlevel != waterlevel;
    pmd_viewmatched++;
    pmd_viewbad += bad;
    pmd_viewpos = max(pmd_viewpos, pos);
    pmd_viewvel = max(pmd_viewvel, speed);
    if (bad && CVARF(fopm_debug)) {
        printf("pmd view %i MISS dpos=%.3f dvel=%.2f base=%v vel=%v\n",
               (int)seq, pos, speed, v->org, v->vel);
        printf("    pending seq=%i %.0fms org=%v vel=%v eye=%v\n",
               (int)(seq + 1), v->pending_msec, v->pending_org, v->pending_vel, v->eye);
    }
}

string PMD_EventNames(float bits) {
    string s = "";
    if (bits & PMDE_JUMP)     s = strcat(s, "jump ");
    if (bits & PMDE_LAND)     s = strcat(s, "land ");
    if (bits & PMDE_WATER)    s = strcat(s, "water ");
    if (bits & PMDE_KNOCK)    s = strcat(s, "knock ");
    if (bits & PMDE_DAMAGE)   s = strcat(s, "damage ");
    if (bits & PMDE_TELEPORT) s = strcat(s, "teleport ");
    if (bits & PMDE_CONC)     s = strcat(s, "conc ");
    if (bits & PMDE_SPEED)    s = strcat(s, "speed ");
    if (bits & PMDE_PUSH)     s = strcat(s, "push ");
    return s == "" ? "-" : s;
}

// From the prediction, as each frame is run.
void PMD_Event(float bit) {
    pmd_events |= bit;
}

// An explosion push, as the prediction applies it.
void PMD_Knock(vector impulse, float dmg) {
    pmd_events |= PMDE_KNOCK;
    pmd_impulse += impulse;
    pmd_dmg = dmg;
}

void PMD_Record(float seq, vector pre_org, vector org, vector vel, float onground,
                float waterlevel, float nudge_sig) {
    if (pmd_norecord) {
        pmd_events = 0;
        pmd_impulse = '0 0 0';
        pmd_dmg = 0;
        return;
    }
    // The state transitions are read back off the previous frame rather than
    // reported as they happen: they are detected once per client frame, well
    // after the frames they belong to have been replayed.
    PMD_Entry* prev = PMD_EntryFor(seq - 1);
    if (prev->used && prev->seq == seq - 1) {
        if (prev->onground && !onground)
            pmd_events |= PMDE_JUMP;
        if (!prev->onground && onground)
            pmd_events |= PMDE_LAND;
        if (prev->waterlevel != waterlevel)
            pmd_events |= PMDE_WATER;
    }

    PMD_Entry* e = PMD_EntryFor(seq);
    if (!e->used || e->seq != seq || e->spawn_gen != game_state.spawn_gen) {
        e->first_org = org;
        e->first_vel = vel;
        e->first_onground = onground;
        e->first_waterlevel = waterlevel;
        e->first_msec = input_timelength * 1000;
        e->action_used = FALSE;
    }
    e->used = TRUE;
    e->seq = seq;
    e->pre_org = pre_org;
    e->org = org;
    e->vel = vel;
    e->onground = onground;
    e->waterlevel = waterlevel;
    e->buttons = input_buttons;
    e->msec = input_timelength * 1000;
    e->move = input_movevalues;
    e->events = pmd_events;
    e->impulse = pmd_impulse;
    e->dmg = pmd_dmg;
    e->spawn_gen = game_state.spawn_gen;
    e->wrote_ccf = clientcommandframe;
    e->wrote_sig = nudge_sig;
    e->matched = e->bad = e->sv_dpos = e->sv_dvel = e->sv_events = 0;
    pmd_events = 0;
    pmd_impulse = '0 0 0';
    pmd_dmg = 0;
}

// One line of run-up: what we predicted for that frame and how it compared.
static void PMD_Context(float seq) {
    if (seq < 0)
        return;   // asked for run-up from before the first frame of the session
    PMD_Entry* e = PMD_EntryFor(seq);
    if (!e->used || e->seq != seq)
        return;
    printf("    %i %s d=%.2f/%.1f og=%i wl=%i",
           (int)seq, e->matched ? (e->bad ? "MISS" : "ok  ") : "....",
           e->sv_dpos, e->sv_dvel, (int)e->onground, (int)e->waterlevel);
    printf(" in=%i %v %.0fms cl=%s sv=%s\n",
           (int)e->buttons, e->move, e->msec,
           PMD_EventNames(e->events), PMD_EventNames(e->sv_events));
}

void PMD_Reset() {
    pmd_matched = pmd_bad = 0;
    pmd_firstbad = pmd_firstpos = pmd_firstvel = 0;
    pmd_actionmatched = pmd_actionmissing = pmd_actionbad = 0;
    pmd_actionpos = pmd_actionvel = 0;
    for (float k = 0; k < PMD_NJOURNAL; k++)
        PMD_EntryFor(k)->action_used = FALSE;
    pmd_viewmatched = pmd_viewbad = pmd_viewpos = pmd_viewvel = 0;
    pmd_viewmissing = pmd_viewrides = pmd_viewframes = 0;
    pmd_view.used = FALSE;
    for (float j = 0; j < PMD_NJOURNAL; j++)
        PMD_ViewFor(j)->used = FALSE;
    pmd_worstpos = pmd_worstvel = pmd_worstseq = 0;
    pmd_causeless = 0;
    pmd_sumpos = pmd_maxpos = pmd_sumvel = pmd_maxvel = 0;
    pmd_stepdiff = pmd_summsec = pmd_maxmsec = 0;
    for (float i = 0; i < PMD_NEVENT; i++)
        pmd_cause[i] = pmd_saw[i] = 0;
}

// One of the server's records has arrived.
void PMD_ServerRecord(float seq, vector pre_org, vector org, vector vel, float onground,
                      float waterlevel, float events, vector impulse, float dmg,
                      float spawn_gen, float msec) {
    PMD_MatchView(seq, org, vel, onground, waterlevel, spawn_gen);
    PMD_Entry* e = PMD_EntryFor(seq);
    if (!e->used || e->seq != seq)
        return;   // predicted too long ago, or never predicted
    if (e->spawn_gen != spawn_gen)
        return;   // the two records are of different lives, not a mispredict

    vector dp = e->org - org;
    vector dv = e->vel - vel;
    float pos = vlen(dp), vel_d = vlen(dv);
    // NaN errors must fail too: a greater-than comparison silently accepts them.
    float bad = !(pos <= CVARF(fopmd_poserr)) || !(vel_d <= CVARF(fopmd_velerr)) ||
                e->onground != onground || e->waterlevel != waterlevel;

    // Integrating the same inputs over different steps is the one difference
    // that makes and unmakes itself every frame without ever accumulating.
    float dmsec = e->msec - msec;
    if (!(fabs(dmsec) <= 0.01))
        bad = TRUE;

    // How much of this frame's difference is new.  A frame that introduces one
    // is where the fault is; the frames after it are carrying it.
    PMD_Entry* before = PMD_EntryFor(seq - 1);
    float onset = FALSE;
    if (before->used && before->seq == seq - 1 && before->matched &&
        before->spawn_gen == spawn_gen) {
        if (fabs(pos - before->sv_dpos) > CVARF(fopmd_posstep) ||
            fabs(vel_d - before->sv_dvel) > CVARF(fopmd_velstep))
            onset = TRUE;
    }
    if (onset)
        bad = TRUE;

    e->matched = TRUE;
    e->bad = bad;
    e->sv_dpos = pos;
    e->sv_dvel = vel_d;
    e->sv_events = events;

    float first_pos = vlen(e->first_org - org);
    float first_vel = vlen(e->first_vel - vel);
    if (!(first_pos <= CVARF(fopmd_poserr)) || !(first_vel <= CVARF(fopmd_velerr)) ||
        e->first_onground != onground || e->first_waterlevel != waterlevel ||
        !(fabs(e->first_msec - msec) <= 0.01))
        pmd_firstbad++;
    pmd_firstpos = max(pmd_firstpos, first_pos);
    pmd_firstvel = max(pmd_firstvel, first_vel);
    if (e->action_used) {
        float action_pos = vlen(e->action_org - org);
        float action_vel = vlen(e->action_vel - vel);
        float action_bad = !(action_pos <= CVARF(fopmd_poserr)) ||
            !(action_vel <= CVARF(fopmd_velerr)) ||
            e->action_onground != onground || e->action_waterlevel != waterlevel ||
            !(fabs(e->action_msec - msec) <= 0.01);
        pmd_actionmatched++;
        pmd_actionbad += action_bad;
        pmd_actionpos = max(pmd_actionpos, action_pos);
        pmd_actionvel = max(pmd_actionvel, action_vel);
        if (action_bad && CVARF(fopm_debug))
            printf("pmd after weapons %i MISS dpos=%.3f dvel=%.2f ground=%g/%g water=%g/%g\n",
                   (int)seq, action_pos, action_vel, e->action_onground, onground,
                   e->action_waterlevel, waterlevel);
    } else {
        pmd_actionmissing++;
    }
    pmd_matched++;
    if (!pmd_seen && CVARF(fopm_debug)) {
        pmd_seen = TRUE;
        printf("pmd: matching server records, from seq %i\n", (int)seq);
    }
    pmd_sumpos += pos;
    pmd_sumvel += vel_d;
    if (pos > pmd_maxpos) pmd_maxpos = pos;
    if (vel_d > pmd_maxvel) pmd_maxvel = vel_d;
    pmd_summsec += fabs(dmsec);
    if (fabs(dmsec) > pmd_maxmsec) pmd_maxmsec = fabs(dmsec);
    if (fabs(dmsec) > 0.01) pmd_stepdiff++;
    for (float i = 0; i < PMD_NEVENT; i++)
        if (events & (1 << i))
            pmd_saw[i]++;

    if (bad) {
        pmd_bad++;
        if (pos > pmd_worstpos) {
            pmd_worstpos = pos;
            pmd_worstvel = vel_d;
            pmd_worstseq = seq;
        }
        if (!events)
            pmd_causeless++;
        else
            for (float i = 0; i < PMD_NEVENT; i++)
                if (events & (1 << i))
                    pmd_cause[i]++;
    }

    if (!CVARF(fopm_debug))
        return;
    if (!bad && CVARF(fopm_debug) < 2)
        return;

    printf("pmd %i %s dpos=%.3f %v dvel=%.2f %v\n", (int)seq,
           !bad ? "ok" : (onset ? "ONSET" : "MISS"), pos, dp, vel_d, dv);
    printf("    cl org=%v vel=%v og=%i wl=%i ev=%s\n",
           e->org, e->vel, (int)e->onground, (int)e->waterlevel, PMD_EventNames(e->events));
    printf("    sv org=%v vel=%v og=%i wl=%i ev=%s\n",
           org, vel, (int)onground, (int)waterlevel, PMD_EventNames(events));
    // Where the move started against where it ended.  A divergence already
    // present on the way in is carried state -- onground, groundentity, a
    // previous frame's snap; one that appears only on the way out is this
    // command's own trace resolving differently.
    {
        vector dpre = e->pre_org - pre_org;
        printf("    pre cl=%v sv=%v dpre=%.3f %v\n",
               e->pre_org, pre_org, vlen(dpre), dpre);
    }
    if (fabs(dmsec) > 0.001)
        printf("    step cl=%.4fms sv=%.4fms d=%.4f\n", e->msec, msec, dmsec);
    if (e->impulse != '0 0 0' || impulse != '0 0 0')
        printf("    push cl=%v dmg=%.1f | sv=%v dmg=%.1f\n",
               e->impulse, e->dmg, impulse, dmg);

    // When this entry was written and what had fired by then, against the same
    // for the command before it.  A divergence with no event on either side is
    // either a real mispredict or two entries written in passes that did not
    // carry the same pushes; these two numbers are the difference.
    {
        PMD_Entry* pe = PMD_EntryFor(seq - 1);
        if (pe->used && pe->seq == seq - 1)
            printf("    pass this=[ccf=%i sig=%i] prev=[ccf=%i sig=%i]\n",
                   (int)e->wrote_ccf, (int)e->wrote_sig,
                   (int)pe->wrote_ccf, (int)pe->wrote_sig);
        else
            printf("    pass this=[ccf=%i sig=%i]\n",
                   (int)e->wrote_ccf, (int)e->wrote_sig);
    }

    // The run-up, but only at the start of a run of bad frames: once it has
    // gone wrong the following frames are usually the same divergence being
    // carried forward, and their context is the frames already printed.
    PMD_Entry* prev = PMD_EntryFor(seq - 1);
    if (bad && !(prev->used && prev->seq == seq - 1 && prev->matched && prev->bad)) {
        float n = CVARF(fopmd_context);
        if (n > PMD_NJOURNAL - 2)
            n = PMD_NJOURNAL - 2;
        for (float i = n; i >= 1; i--)
            PMD_Context(seq - i);
        PMD_Context(seq);
    }
}

void PMD_Dump() {
    if (!pmd_matched) {
        printf("pmd: nothing matched yet (needs fopm_debug, and a server that sends them)\n");
        return;
    }
    printf("pmd: %i frames, %i missed (%.1f%%), worst %.2fu at seq %i (vel %.1f)\n",
           (int)pmd_matched, (int)pmd_bad, 100 * pmd_bad / pmd_matched,
           pmd_worstpos, (int)pmd_worstseq, pmd_worstvel);
    printf("  steady state: pos mean %.3fu max %.3fu | vel mean %.2f max %.2f\n",
           pmd_sumpos / pmd_matched, pmd_maxpos, pmd_sumvel / pmd_matched, pmd_maxvel);
    printf("  first movement replay: %i frames over thresholds | pos max %.3fu | vel max %.2f\n",
           (int)pmd_firstbad, pmd_firstpos, pmd_firstvel);
    printf("  first after weapons: %i matched, %i over thresholds | pos max %.3fu | vel max %.2f\n",
           (int)pmd_actionmatched, (int)pmd_actionbad, pmd_actionpos, pmd_actionvel);
    printf("  after-weapons coverage: %i matched commands had no retained sample\n",
           (int)pmd_actionmissing);
    printf("  first view base: %i matched, %i over thresholds | pos max %.3fu | vel max %.2f\n",
           (int)pmd_viewmatched, (int)pmd_viewbad, pmd_viewpos, pmd_viewvel);
    printf("  view coverage: %i render samples, %i commands with no retained render sample, %i pusher records excluded\n",
           (int)pmd_viewframes, (int)pmd_viewmissing, (int)pmd_viewrides);
    printf("  step: mean %.4fms max %.4fms, %i frames over 0.01ms\n",
           pmd_summsec / pmd_matched, pmd_maxmsec, (int)pmd_stepdiff);
    string seen = "";
    for (float i = 0; i < PMD_NEVENT; i++)
        if (pmd_saw[i])
            seen = strcat(seen, PMD_EventNames(1 << i), ftos(pmd_saw[i]), "  ");
    printf("  events seen: %s\n", seen == "" ? "none" : seen);

    if (!pmd_bad)
        return;
    printf("  missed frames by what the server did that frame:\n");
    for (float i = 0; i < PMD_NEVENT; i++)
        if (pmd_cause[i])
            printf("    %-10s %i\n", PMD_EventNames(1 << i), (int)pmd_cause[i]);
    if (pmd_causeless)
        printf("    %-10s %i\n", "(nothing)", (int)pmd_causeless);
}
