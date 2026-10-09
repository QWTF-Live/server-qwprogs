// Door prediction: the server's door motion, sent to the client as a schedule.
//
// Player physics on the client collides every command it replays with the one
// copy of a door in the newest snapshot (CL_SetSolidEntities reads only
// cl.validsequence), so no single position the server picks is right for more
// than one of them, and a door is a round trip late to start opening on top of
// that.  A client that predicts doors itself is sent no engine copy of the door
// at all (DoorNet_Customize, ssqc/doorpred.qc) and this instead: where the door
// is, the leg it is on, and when it will close, enough to place it at any
// command's time.  The client collides each command with the door at that
// command's time, starts the door itself on the command its own touch fires it,
// and draws the door where the newest command meets it (csqc/doorpred.qc).
//
// One companion entity per door, not the door itself: an entity with a
// SendEntity reaches every CSQC client only through it, which would take the
// engine copy away from the clients still predicting with the engine.

enumflags {
    DN_STATIC,  // model, bounds, travel, the trigger field
    DN_MOTION,  // where it is and the leg it is on, at a server time
    DN_FIRES,   // per-viewer trigger, movement and brush-touch eligibility; the solid mask
    DN_HELD,    // motion modifier: blocked on its current leg, with hold start
    DN_PUSH,    // motion modifier: this viewer's pending native door impulse
    DN_RESUME,  // motion modifier: the last held frame before this leg resumed
};
const float DN_ALL = DN_STATIC | DN_MOTION | DN_FIRES;

enumflags { DNC_ONGROUND, DNC_HULL };
enumflags { DNP_FIRES, DNP_COLLIDES, DNP_TOUCHES };

.int dn_serial;                 // brush lifetime, independent of reused companion slots
.float dn_modelindex;
.float dn_doornum;              // the door's own entity number
.vector dn_pos1, dn_pos2;       // closed and open
.float dn_speed, dn_wait;
.vector dn_bmin, dn_bmax;       // the door's bounds about its origin
.vector dn_fmin, dn_fmax;       // the trigger field, absolute and as linked (grown a unit)

.float dn_tref;                 // server time the motion state holds at
.float dn_state;                // STATE_*
.vector dn_org;                 // where the door is at dn_tref
.vector dn_from, dn_dest;       // the leg it is on: start and end
.float dn_elapsed, dn_rem;      // seconds of the leg run and left at dn_tref
.float dn_close;                // a door at the top: server time it starts down, 0 if never
.float dn_fieldready;           // server time the field will fire again (its debounce)
.float dn_held;                 // a native block stopped its clock on this leg
// The actual last held sample, retained through this resumption until a new
// leg or block replaces it. Local elapsed/remaining time describe its leg.
.float dn_resume_tref, dn_resume_hold_t, dn_resume_state;
.vector dn_resume_org, dn_resume_from, dn_resume_dest;
.float dn_resume_elapsed, dn_resume_rem;
.float dn_hold_t;               // world time the current hold began
.float dn_push_seq, dn_push_gen, dn_push_onground;
.vector dn_push;                // accumulated native impulse before dn_push_seq
.vector dn_push_mins, dn_push_maxs;  // current native hull at the notification

.float dn_fires;                // this client's touch opens it
.float dn_cseq, dn_cgen;        // last command and life preceding snapshot policy
.int dn_solid_mask;            // native brush dimensions for non-movement traces
.float dn_policy_t;            // world time of the published raw mask
.float dn_collides;             // native movement dimensions include this brush
.float dn_touches;              // native brush touch dimensions permit its callback

// A pusher's think runs at the end of the frame its own clock reaches it in,
// and the move that think starts begins with the next frame: a scheduled start
// lands on the first whole frame at or after it, counted from a time that is
// itself a frame.  Measured: a close predicted on the schedule itself ran a
// frame ahead of the server's, 2.6 units on a 200 u/s door.
float DoorNet_OnFrame(float from, float dt) {
    return from + ceil(dt / SERVER_FRAME_DT - 0.001) * SERVER_FRAME_DT;
}

// The authoritative motion fields, also retained for older client queries.
// Load fields individually: the QC compiler cannot safely copy a whole
// struct through a pointer.
typedef struct {
    float tref, state, held, hold_t, elapsed, rem, close;
    vector org, from, dest;
} DN_Motion;

void DoorNet_LoadMotion(entity d, DN_Motion* m) {
    m->tref = d.dn_tref;
    m->state = d.dn_state;
    m->held = d.dn_held;
    m->hold_t = d.dn_hold_t;
    m->elapsed = d.dn_elapsed;
    m->rem = d.dn_rem;
    m->close = d.dn_close;
    m->org = d.dn_org;
    m->from = d.dn_from;
    m->dest = d.dn_dest;
}

// The close from the top that the state implies: scheduled, or the wait that
// door_hit_top will set when a leg up arrives.
float DoorNet_MotionClose(entity d, DN_Motion* m) {
    if (m->held)
        return 0;
    if (m->state == STATE_TOP)
        return m->close ? DoorNet_OnFrame(m->tref, m->close - m->tref) : 0;
    if (m->state == STATE_UP && d.dn_wait >= 0)
        return DoorNet_OnFrame(m->tref, m->rem + d.dn_wait);
    return 0;
}

// dt seconds into a close from the top.  SUB_CalcMove's speed, and its floor.
vector DoorNet_Closing(entity d, float dt) {
    float travel = max(vlen(d.dn_pos1 - d.dn_pos2) / d.dn_speed, 0.03);
    return d.dn_pos2 + (d.dn_pos1 - d.dn_pos2) * bound(0, dt / travel, 1);
}

// The world time the leg's elapsed and remaining seconds are counted at.  A
// held leg is anchored at its first block: later snapshots advance world time
// while its origin and local clock stay put.
static float DoorNet_MotionRef(DN_Motion* m) {
    if (m->held)
        return m->hold_t;
    return m->tref;
}

// Where the server's own motion has the door at server time t, given the close
// from the top at close_at (0: none).  The leg is run forward or back from the
// reference and stops at its ends.
vector DoorNet_MotionPos(entity d, DN_Motion* m, float t, float close_at) {
    float ref = DoorNet_MotionRef(m);
    if (m->held && t >= ref)
        return m->org;
    if (close_at && t > close_at)
        return DoorNet_Closing(d, t - close_at);
    float leg = m->elapsed + m->rem;
    if (leg <= 0)
        return m->org;
    float f = bound(0, (m->elapsed + t - ref) / leg, 1);
    return m->from + (m->dest - m->from) * f;
}

// What door_go_up would find at server time t, from the same state.  Before
// the leg in hand began, the door was where that leg started from.
float DoorNet_MotionPhase(entity d, DN_Motion* m, float t, float close_at) {
    float ref = DoorNet_MotionRef(m);
    if (m->held && t >= ref)
        return m->state;
    if (close_at && t > close_at) {
        float travel = max(vlen(d.dn_pos1 - d.dn_pos2) / d.dn_speed, 0.03);
        return t < close_at + travel ? STATE_DOWN : STATE_BOTTOM;
    }
    float start = ref - m->elapsed, end = ref + m->rem;
    if (m->state == STATE_UP) {
        if (t < start)
            return STATE_BOTTOM;
        return t < end ? STATE_UP : STATE_TOP;
    }
    if (m->state == STATE_DOWN) {
        if (t < start)
            return STATE_TOP;
        return t < end ? STATE_DOWN : STATE_BOTTOM;
    }
    return m->state;
}

float DoorNet_CloseAt(entity d) {
    DN_Motion m;
    DoorNet_LoadMotion(d, &m);
    return DoorNet_MotionClose(d, &m);
}

vector DoorNet_ServerPos(entity d, float t, float close_at) {
    DN_Motion m;
    DoorNet_LoadMotion(d, &m);
    return DoorNet_MotionPos(d, &m, t, close_at);
}

float DoorNet_ServerPhase(entity d, float t, float close_at) {
    DN_Motion m;
    DoorNet_LoadMotion(d, &m);
    return DoorNet_MotionPhase(d, &m, t, close_at);
}

// One body for both directions, as the predict state and projectiles are.
// Door poses and bounds determine exact brush contact. Coordinate rounding
// can remove an overlap before the native recovery nudge sees it.
#define DCOMMV(_field) \
    DCOMM(Float, _field##_x); \
    DCOMM(Float, _field##_y); \
    DCOMM(Float, _field##_z)
#ifdef SSQC
#define DCOMM(_type, _field) Write##_type(MSG_ENTITY, self.##_field)
float DoorNet_Write(float sf) {
    sf &= DN_ALL;
    if (sf & DN_MOTION) {
        if (self.dn_held)
            sf |= DN_HELD;
        else if (self.dn_resume_tref)
            sf |= DN_RESUME;
        if (self.dn_push_seq)
            sf |= DN_PUSH;
    }
    WriteByte(MSG_ENTITY, ENT_DOOR);
    WriteByte(MSG_ENTITY, sf);
#else
#define DCOMM(_type, _field) self.##_field = Read##_type()
void DoorPred_Updated(entity d, float isnew, float sf);
void EntUpdate_Door(float isnew) {
    float sf = ReadByte();
#endif
    if (sf & DN_STATIC) {
        DCOMM(Int, dn_serial);
        DCOMM(Short, dn_modelindex);
        DCOMM(Short, dn_doornum);
        DCOMMV(dn_pos1);
        DCOMMV(dn_pos2);
        DCOMM(Float, dn_speed);
        DCOMM(Float, dn_wait);
        DCOMMV(dn_bmin);
        DCOMMV(dn_bmax);
        // Trigger contact is inclusive at the linked hull boundary. Rounding
        // these bounds to coordinates can turn an exact touch into a miss.
        DCOMMV(dn_fmin);
        DCOMMV(dn_fmax);
    }
    if (sf & DN_MOTION) {
#ifdef CSQC
        self.dn_held = (sf & DN_HELD) != 0;
#endif
        DCOMM(Float, dn_tref);
#ifdef CSQC
        self.dn_hold_t = 0;
#endif
        if (sf & DN_HELD) {
            DCOMM(Float, dn_hold_t);
        }
        DCOMM(Byte, dn_state);
        DCOMMV(dn_org);
        DCOMMV(dn_from);
        DCOMMV(dn_dest);
        DCOMM(Float, dn_elapsed);
        DCOMM(Float, dn_rem);
        DCOMM(Float, dn_close);
        DCOMM(Float, dn_fieldready);
#ifdef CSQC
        self.dn_resume_tref = 0;
#endif
        if (sf & DN_RESUME) {
            DCOMM(Float, dn_resume_tref);
            DCOMM(Float, dn_resume_hold_t);
            DCOMM(Byte, dn_resume_state);
            DCOMMV(dn_resume_org);
            DCOMMV(dn_resume_from);
            DCOMMV(dn_resume_dest);
            DCOMM(Float, dn_resume_elapsed);
            DCOMM(Float, dn_resume_rem);
        }
#ifdef CSQC
        self.dn_push_seq = self.dn_push_gen = 0;
        self.dn_push_onground = 0;
        self.dn_push_mins = VEC_HULL_MIN;
        self.dn_push_maxs = VEC_HULL_MAX;
        self.dn_push = '0 0 0';
#endif
        if (sf & DN_PUSH) {
            DCOMM(Float, dn_push_seq);
            DCOMM(Float, dn_push_gen);
#ifdef SSQC
            float contact_flags = self.dn_push_onground;
            if (self.dn_push_mins != VEC_HULL_MIN || self.dn_push_maxs != VEC_HULL_MAX)
                contact_flags |= DNC_HULL;
            WriteByte(MSG_ENTITY, contact_flags);
#else
            float contact_flags = ReadByte();
            self.dn_push_onground = (contact_flags & DNC_ONGROUND) != 0;
#endif
            if (contact_flags & DNC_HULL) {
                DCOMMV(dn_push_mins);
                DCOMMV(dn_push_maxs);
            }
            // This is velocity, not a position: coordinate quantisation
            // changes the impulse on every replay.
            DCOMMV(dn_push);
        }
    }
    if (sf & DN_FIRES) {
        DCOMM(Float, dn_cseq);
        DCOMM(Float, dn_cgen);
        DCOMM(Int, dn_solid_mask);
        DCOMM(Float, dn_policy_t);
#ifdef SSQC
        float policy = (self.dn_fires ? DNP_FIRES : 0) |
                       (self.dn_collides ? DNP_COLLIDES : 0) |
                       (self.dn_touches ? DNP_TOUCHES : 0);
        WriteByte(MSG_ENTITY, policy);
#else
        float policy = ReadByte();
        self.dn_fires = (policy & DNP_FIRES) != 0;
        self.dn_collides = (policy & DNP_COLLIDES) != 0;
        self.dn_touches = (policy & DNP_TOUCHES) != 0;
#endif
    }
#ifdef SSQC
    return TRUE;
}
#else
    DoorPred_Updated(self, isnew, sf);
}
#endif
#undef DCOMM
#undef DCOMMV

// The pending snapshot can precede another pusher frame. Publish the final
// total when Native consumes it, before that command's PreThink. A recovered
// command normally has the pending sequence; a gap can name a later command.
enumflags { DPC_ONGROUND, DPC_HULL, DPC_REMAP };
#ifdef SSQC
#define DPCOMM(_type, _name) Write##_type(MSG_MULTICAST, _name)
void DoorNet_SendConsumedPush(float seq, float assigned, float gen, float tref,
                              vector impulse, float ground, vector low, vector high) {
    msg_entity = self;
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_PM_DOOR_PUSH);
    float flags = ground ? DPC_ONGROUND : 0;
    if (low != VEC_HULL_MIN || high != VEC_HULL_MAX)
        flags |= DPC_HULL;
    if (assigned != seq)
        flags |= DPC_REMAP;
#else
#define DPCOMM(_type, _name) _name = Read##_type()
void PM_DoorPushConsumed(float seq, float assigned, float gen, float tref,
                         vector impulse, float ground, vector low, vector high);
void DoorNet_RecvConsumedPush() {
    float seq, assigned, gen, tref, flags, ground;
    vector impulse, low = VEC_HULL_MIN, high = VEC_HULL_MAX;
#endif
    DPCOMM(Float, seq);
    DPCOMM(Float, gen);
    DPCOMM(Float, tref);
    DPCOMM(Byte, flags);
#ifdef CSQC
    assigned = seq;
    ground = (flags & DPC_ONGROUND) != 0;
#endif
    if (flags & DPC_REMAP) {
        DPCOMM(Float, assigned);
    }
    if (flags & DPC_HULL) {
        DPCOMM(Float, low_x); DPCOMM(Float, low_y); DPCOMM(Float, low_z);
        DPCOMM(Float, high_x); DPCOMM(Float, high_y); DPCOMM(Float, high_z);
    }
    DPCOMM(Float, impulse_x); DPCOMM(Float, impulse_y); DPCOMM(Float, impulse_z);
#ifdef SSQC
    multicast('0 0 0', MULTICAST_ONE_NOSPECS);
#else
    PM_DoorPushConsumed(seq, assigned, gen, tref, impulse, ground, low, high);
#endif
}
#undef DPCOMM

// An edict removal carries no time or command boundary. The lifetime token
// binds this notice to the brush even if its companion's slot is reused.
#ifdef SSQC
#define DRCOMM(_type, _name) Write##_type(MSG_MULTICAST, _name)
void DoorNet_SendRetirement(int serial, float tref, float seq, float gen) {
    msg_entity = self;
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_PM_DOOR_RETIRE);
#else
#define DRCOMM(_type, _name) _name = Read##_type()
void DoorPred_Retirement(int serial, float tref, float seq, float gen);
void DoorNet_RecvRetirement() {
    int serial;
    float tref, seq, gen;
#endif
    DRCOMM(Int, serial);
    DRCOMM(Float, tref);
    DRCOMM(Float, seq);
    DRCOMM(Float, gen);
#ifdef SSQC
    multicast('0 0 0', MULTICAST_ONE_R_NOSPECS);
#else
    DoorPred_Retirement(serial, tref, seq, gen);
#endif
}
#undef DRCOMM

#ifdef SSQC
void DoorNet_SendCollision(int serial, float seq, float gen, float tref, float collides) {
    msg_entity = self;
    WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
    WriteByte(MSG_MULTICAST, MSG_PM_DOOR_COLLIDE);
#define DCC(_type, _field) Write##_type(MSG_MULTICAST, _field)
#else
void DoorPred_Collision(int serial, float seq, float gen, float tref, float collides);
void DoorNet_RecvCollision() {
    int serial;
    float seq, gen, tref, collides;
#define DCC(_type, _field) _field = Read##_type()
#endif
    DCC(Int, serial);
    DCC(Float, seq);
    DCC(Float, gen);
    DCC(Float, tref);
    DCC(Byte, collides);
#ifdef SSQC
    multicast('0 0 0', MULTICAST_ONE_R_NOSPECS);
#else
    DoorPred_Collision(serial, seq, gen, tref, collides);
#endif
}
#undef DCC
