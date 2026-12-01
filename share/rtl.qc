// RTL v1 reading (race-design.md 7.2), shared by the server's ghost reader
// (ssqc/raceghost.qc) and the CSQC race view (csqc/race.qc): one parser for
// both, so a trace means the same thing wherever it is played.
//
// RTL_Parse tokenizes one line and applies a player sample (p, q) to the
// state; every other record is left in argv() for the caller, which knows
// what it wants from it.  Positions stay in the trace's integer units (1/8
// unit, 1/65536 turn) so that summing q differences is exact.

enum {
    RTL_NONE,       // empty, unknown letter or short line: skip it (7.2)
    RTL_SAMPLE,     // p or q: the state holds the new sample
    RTL_SPAWN,      // n <t> <eid> <type> <x> <y> <z> <vx> <vy> <vz> [<gren>]
    RTL_COURSE,     // b <t> <eid> <x> <y> <z> <vx> <vy> <vz>
    RTL_GONE,       // d <t> <eid> <x> <y> <z> <how>
    RTL_END,        // f <t> <result> <reason> <time_us>
    RTL_SPLIT,      // c <t> <cp> <lap> <t_us>
    RTL_NSPLIT,     // C <t> <course> <rev> <cp> <t_us>
    RTL_KEY,        // k <key> <value>
    RTL_TYPE,       // y <type> <name> <motion> <gravity_pct>: also recorded in the state
    RTL_HEADER,     // rtl <version>
    RTL_EVENT,      // e <t> <code> <a> <b>
};

// Event codes (7.2) this tree writes and reads.
const float RTL_EV_HEALTH = 10;     // a health, b armour, as they became at t


const float RTL_MAX_TYPES = 8;
const float RTL_FL_GROUND = 1, RTL_FL_WATER = 2, RTL_FL_DEAD = 4, RTL_FL_DISCONT = 8, RTL_FL_ITEM = 16;
// On the ghost wire only (ssqc/raceghost.qc RG_Send), never in a trace: the
// sample is followed by the health and armour as of it.
const float RTL_FL_WIRE_HEALTH = 128;

typedef struct {
    float t, x, y, z, p, yaw, fl;       // the newest player sample
    float ntypes;
    float ty_trace[RTL_MAX_TYPES];      // a type number as the trace writes it
    float ty_local[RTL_MAX_TYPES];      // ... the FPP_* type of the same name here
    float ty_grav[RTL_MAX_TYPES];       // gravity_pct
    float tokens;                       // argc of the last line
} RTL_State;

void RTL_Reset(RTL_State* s) {
    s->t = s->x = s->y = s->z = s->p = s->yaw = s->fl = 0;
    s->ntypes = 0;
    s->tokens = 0;
}

// The type table maps the trace's numbers to this build's by name, so a
// reader never depends on the enum's numbering (7.2).  Unknown: 0.
static float RTL_TypeByName(string name) {
    for (float ty = FPP_ROCKET; ty <= FPP_ASSAULT_CANNON; ty++)
        if (FPP_Name(ty) == name)
            return ty;
    return 0;
}

// A trace type to this build's FPP type; with no y table, the number as is.
float RTL_LocalType(RTL_State* s, float trace_type) {
    for (float i = 0; i < s->ntypes; i++)
        if (s->ty_trace[i] == trace_type)
            return s->ty_local[i];
    return s->ntypes ? 0 : trace_type;
}

float RTL_GravityPct(RTL_State* s, float trace_type) {
    for (float i = 0; i < s->ntypes; i++)
        if (s->ty_trace[i] == trace_type)
            return s->ty_grav[i];
    return -1;
}

float RTL_Parse(RTL_State* s, string l) {
    float n = tokenize(l);
    s->tokens = n;
    if (n < 1)
        return RTL_NONE;
    string r = argv(0);
    if (r == "q" && n >= 7) {
        s->t += stof(argv(1));
        s->x += stof(argv(2));
        s->y += stof(argv(3));
        s->z += stof(argv(4));
        s->p += stof(argv(5));
        float yaw = s->yaw + stof(argv(6));
        s->yaw = yaw - 65536 * floor(yaw / 65536);
        if (n >= 8)
            s->fl = stof(argv(7));
        return RTL_SAMPLE;
    }
    if (r == "p" && n >= 8) {
        s->t = stof(argv(1));
        s->x = stof(argv(2));
        s->y = stof(argv(3));
        s->z = stof(argv(4));
        s->p = stof(argv(5));
        s->yaw = stof(argv(6));
        s->fl = stof(argv(7));
        return RTL_SAMPLE;
    }
    if (r == "n" && n >= 10)
        return RTL_SPAWN;
    if (r == "b" && n >= 9)
        return RTL_COURSE;
    if (r == "d" && n >= 7)
        return RTL_GONE;
    if (r == "c" && n >= 5)
        return RTL_SPLIT;
    if (r == "C" && n >= 6)
        return RTL_NSPLIT;
    if (r == "f")
        return RTL_END;
    if (r == "k" && n >= 3)
        return RTL_KEY;
    if (r == "y" && n >= 5) {
        if (s->ntypes < RTL_MAX_TYPES) {
            float k = s->ntypes++;
            s->ty_trace[k] = stof(argv(1));
            s->ty_local[k] = RTL_TypeByName(argv(2));
            s->ty_grav[k] = stof(argv(4));
        }
        return RTL_TYPE;
    }
    if (r == "rtl")
        return RTL_HEADER;
    if (r == "e" && n >= 5)
        return RTL_EVENT;
    return RTL_NONE;
}

// The sample's position in world units.
vector RTL_Origin(RTL_State* s) {
    return [s->x, s->y, s->z] * (1 / 8);
}

// Three consecutive tokens as a vector, scaled.
vector RTL_Arg3(float i, float scale) {
    return [stof(argv(i)), stof(argv(i + 1)), stof(argv(i + 2))] * scale;
}
