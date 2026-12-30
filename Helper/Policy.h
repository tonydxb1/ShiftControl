#pragma once
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>

// Intel XCPM version 2 for supported Intel Macs.
// Byte-packed on x86_64. This is a private, build-specific interface.
#pragma pack(push,1)
typedef struct { uint64_t duration; uint8_t next, scale; } Idle;
typedef struct { uint32_t spec, type, mhz; uint64_t dwell; Idle idle[16]; } Step;
typedef struct { char name[16]; uint8_t lo, hi; uint16_t scale[32]; uint8_t epp; } Class;
typedef struct { char name[16]; uint32_t type; union { uint64_t number; char text[16]; }; } Variable;
typedef struct { uint32_t version; Step steps[32]; Class classes[16]; Variable vars[16]; } Vector;
#pragma pack(pop)
_Static_assert(sizeof(Vector)==7668 && sizeof(Step)==180 && sizeof(Class)==83, "Wrong XCPM ABI");
_Static_assert(offsetof(Vector,classes)==5764 && offsetof(Class,epp)==82 && offsetof(Vector,vars)==7092, "Wrong offsets");
enum { Count=7 };
typedef struct { uint8_t base, qos[Count]; } Values;
_Static_assert(sizeof(Values)==8, "Unexpected padding");
// Apple's supported Intel MacBook Pro profiles share these workload names.
// Compare by name because GET returns kernel order rather than resource order.
static const char *names[Count]={"BACKGROUND","REALTIME_SHORT","KERNEL","THRU_TIER2","THRU_TIER3","THRU_TIER4","THRU_TIER5"};

static int classIndex(const char *name) {
    for (int i=0;i<Count;i++) if (!strncmp(name,names[i],16)) return i;
    return -1;
}
static inline Values uniform(uint8_t n) {
    Values v; memset(&v,n,sizeof(v)); return v;
}
static bool equalValues(Values a, Values b) { return !memcmp(&a,&b,sizeof(a)); }
static inline bool parseNumber(const char *s, uint8_t *out) {
    if (!s || !*s) return false;
    int x=0;
    for (int i=0;s[i];i++) {
        if (i>=3 || s[i]<'0' || s[i]>'9') return false;
        x=10*x+(s[i]-'0');
    }
    if (x>255) return false;
    *out=(uint8_t)x;
    return true;
}
static inline const char *inspect(const Vector *v, Values *values) {
    if (v->version!=2) return "Unsupported power profile version.";
    int count=0;
    while (count<32 && v->steps[count].type) count++;
    if (count!=5 && count!=6 && count!=7 && count!=11) return "Unknown frequency step count.";
    for (int i=0;i<count;i++) {
        const Step *s=&v->steps[i];
        if (s->type!=(i==count-1?3u:1u) || (i==count-1 && s->spec!=100) ||
            !s->spec || (i && s->spec<=v->steps[i-1].spec) || s->dwell<700 || s->dwell>100000)
            return "Unexpected CPU frequency table.";
        bool end=false;
        for (int k=0;k<16;k++) {
            Idle entry=s->idle[k];
            if (entry.duration==0xfffffffffffffULL) {end=true; break;}
            if (entry.next>i || entry.scale>100) return "Unexpected idle profile.";
        }
        if (!end) return "Incomplete idle profile.";
    }
    for (int i=count;i<32;i++) if (v->steps[i].type) return "Unexpected extra frequency step.";
    unsigned seen=0;
    for (int i=0;i<16;i++) {
        const Class *c=&v->classes[i];
        if (!c->name[0]) continue;
        int idx=classIndex(c->name);
        if (idx<0 || (seen & (1u<<idx)) || c->lo>c->hi || c->hi>=count)
            return "Unexpected workload table.";
        for (int j=c->lo;j<=c->hi;j++) {
            // The board profile must independently confirm every active scale.
            uint16_t scale=c->scale[j];
            if (scale!=13 && scale!=12 && scale!=800 && (!scale || scale%25 || scale>200))
                return "This policy cannot be safely round-tripped.";
        }
        seen|=1u<<idx;
        values->qos[idx]=c->epp;
    }
    if (seen!=((1u<<Count)-1)) return "Missing workload classes.";
    bool hwp=false, epp=false;
    for (int i=0;i<16;i++) {
        const Variable *p=&v->vars[i];
        if (!strncmp(p->name,"hwp",16)) {
            if (hwp || p->type!=1 || strncmp(p->text,"on",16)) return "Speed Shift is not enabled.";
            hwp=true;
        }
        if (!strncmp(p->name,"epp",16)) {
            if (epp || p->type || p->number>255) return "Invalid EPP field.";
            epp=true; values->base=(uint8_t)p->number;
        }
    }
    return (hwp && epp) ? NULL : "macOS did not report an active Speed Shift policy.";
}
static inline Vector request(const Vector *live, Values target) {
    Vector out=*live;
    for (int i=0;i<16;i++) {
        int idx=classIndex(out.classes[i].name);
        if (idx<0) continue;
        out.classes[i].epp=target.qos[idx];
        // Some boards use 13%. XCPM may export floor(16*100/128)=12.
        // Only a matching 13% Apple resource permits this representation.
        for (int j=out.classes[i].lo;j<=out.classes[i].hi;j++)
            if (out.classes[i].scale[j]==12) out.classes[i].scale[j]=13;
    }
    // GET includes informational and unrelated variables. Never replay those setters.
    memset(out.vars,0,sizeof(out.vars));
    memcpy(out.vars[0].name,"epp",4);
    out.vars[0].number=target.base;
    return out;
}
static inline bool matches(const Vector *before, const Vector *after, Values wanted) {
    Values actual={0};
    if (inspect(after,&actual) || !equalValues(actual,wanted)) return false;
    Vector expected=*before;
    for (int i=0;i<16;i++) {
        int idx=classIndex(expected.classes[i].name);
        if (idx>=0) expected.classes[i].epp=wanted.qos[idx];
    }
    if (memcmp(&expected,after,offsetof(Vector,vars))) return false;
    // Confirm unrelated values such as perf-bias and thermal limits also survived.
    for (int i=0;i<16;i++) {
        if (!strncmp(before->vars[i].name,"epp",16)) continue;
        if (memcmp(&before->vars[i],&after->vars[i],sizeof(Variable))) return false;
    }
    return true;
}
