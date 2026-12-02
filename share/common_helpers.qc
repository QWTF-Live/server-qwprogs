string ClassToString(float num)
{
    if (num == 1) return "Scout";
    if (num == 2) return "Sniper";
    if (num == 3) return "Soldier";
    if (num == 4) return "Demoman";
    if (num == 5) return "Medic";
    if (num == 6) return "HWGuy";
    if (num == 7) return "Pyro";
    if (num == 8) return "Spy";
    if (num == 9) return "Engineer";
    if (num == 11) return "Civilian";
    if (num == 13) return "Sentry Gun";
    if (num == 14) return "Goal Item";
    return "";
}

string TeamToString(float num)
{
    if (num == 1) return "Blue";
    if (num == 2) return "Red";
    if (num == 3) return "Yellow";
    if (num == 4) return "Green";
    return " ";
}

void FO_Sound(entity e, float chan, string samp, float vol, float atten);

#ifdef SSQC

// The CSQC_* bits the client advertises in its fo_wpp_status userinfo.  Several
// are asked of every player on every command, so the value is cached
// (FO_RefreshUserSettings, on connect and on setinfo) rather than parsed out of
// the userinfo on each ask.
.float fo_wpp_status;

inline float ClientPred_Enabled(entity client, float pred_flag) {
    return client.fo_wpp_status & pred_flag;
}

#endif

#ifdef CSQC
entity*(vector org, float rad, __out int foundcount, int sort=0) findradius_list = #0:findradius_list;
#endif

// The entities whose box comes within `rad` of `org`.  findradius_list means
// to measure to each box, but clamps the query point's absolute coordinates
// into the box's bounds where it means the point's offset from the entity
// (FTE pr_bgcmd.c; findradius does it right).  Its reach then depends on
// where on the map it is asked: a blast a hundred units under a player high
// on the map missed them.  So gather wide enough to cover that error for any
// box asked about here -- it is at most the box's size -- and measure the box.
// Engines that measure correctly give the same answer, so both VMs agree
// whatever they run on.
#define FINDRADIUS_PAD 128

entity* TF_FindRadius(vector org, float rad, __out int count) {
    int n;
    entity* found = findradius_list(org, rad + FINDRADIUS_PAD, n);
    int k = 0;
    for (int i = 0; i < n; i++) {
        entity e = found[i];
        vector lo = e.origin + e.mins;
        vector hi = e.origin + e.maxs;
        vector d = org - [bound(lo_x, org_x, hi_x), bound(lo_y, org_y, hi_y),
                          bound(lo_z, org_z, hi_z)];
        if (d * d <= rad * rad)
            found[k++] = e;
    }
    count = k;
    return found;
}
