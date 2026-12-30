#pragma once
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>

// Intel XCPM version 2 as used on MacBookPro16,1 / macOS 13.7.8 (22H730).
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
// The three stock vectors for Mac-E1008331FDC96864 agree on these names and EPPs.
// Compare by name because GET returns kernel order rather than resource order.
static const char *names[Count]={"BACKGROUND","REALTIME_SHORT","KERNEL","THRU_TIER2","THRU_TIER3","THRU_TIER4","THRU_TIER5"};
static const Values factory={128,{128,0,128,128,128,128,128}};
static int classIndex(const char *name) {
    for (int i=0;i<Count;i++) if (!strncmp(name,names[i],16)) return i;
    return -1;
}
static inline Values uniform(uint8_t n) {
    Values v; memset(&v,n,sizeof(v)); return v;
}
static bool equalValues(Values a, Values b) { return !memcmp(&a,&b,sizeof(a)); }
static bool parseNumber(const char *s, uint8_t *out) {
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
static const char *inspect(const Vector *v, Values *values) {
    if (v->version!=2) return "Unsupported power profile version.";
    const uint32_t a[7]={13,20,25,31,36,41,100}, b[7]={13,20,26,32,38,44,100};
    const uint32_t *spec=v->steps[2].spec==a[2]?a:b;
    const uint64_t dwell[7]={1000,2500,3500,4500,5500,6500,10000};
    for (int i=0;i<7;i++) {
        const Step *s=&v->steps[i];
        if (s->type!=(i==6?3u:1u) || s->spec!=spec[i] || s->dwell!=dwell[i])
            return "The current frequency table does not match this Mac’s stock profiles.";
        bool end=false;
        for (int k=0;k<16;k++) {
            Idle entry=s->idle[k];
            if (entry.duration==0xfffffffffffffULL) {end=true; break;}
            if (entry.next>i || entry.scale>100) return "Unexpected idle profile.";
        }
        if (!end) return "Incomplete idle profile.";
    }
    if (v->steps[7].type) return "Unexpected number of frequency steps.";
    unsigned seen=0;
    for (int i=0;i<16;i++) {
        const Class *c=&v->classes[i];
        if (!c->name[0]) continue;
        int idx=classIndex(c->name);
        if (idx<0 || (seen & (1u<<idx)) || c->lo>c->hi || c->hi>=7)
            return "Unexpected workload table.";
        for (int j=c->lo;j<=c->hi;j++) {
            // Conversion through XCPM's 128-based fixed-point format must be exact.
            if (c->scale[j]%25 || c->scale[j]>200 || !c->scale[j])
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
    return (hwp && epp) ? NULL : "Ventura did not report an active Speed Shift policy.";
}
static Vector request(const Vector *live, Values target) {
    Vector out=*live;
    for (int i=0;i<16;i++) {
        int idx=classIndex(out.classes[i].name);
        if (idx>=0) out.classes[i].epp=target.qos[idx];
    }
    // GET includes informational and unrelated variables. Never replay those setters.
    memset(out.vars,0,sizeof(out.vars));
    memcpy(out.vars[0].name,"epp",4);
    out.vars[0].number=target.base;
    return out;
}
static bool matches(const Vector *before, const Vector *after, Values wanted) {
    Values actual={0};
    if (inspect(after,&actual) || !equalValues(actual,wanted)) return false;
    Vector a=request(before,wanted), b=request(after,wanted);
    if (memcmp(&a,&b,sizeof(a))) return false;
    // Confirm unrelated values such as perf-bias and thermal limits also survived.
    for (int i=0;i<16;i++) {
        if (!strncmp(before->vars[i].name,"epp",16)) continue;
        if (memcmp(&before->vars[i],&after->vars[i],sizeof(Variable))) return false;
    }
    return true;
}
