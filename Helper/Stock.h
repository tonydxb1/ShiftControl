#pragma once
#include "Policy.h"
#include <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

typedef struct { const char *model,*board; } Model;
static const Model models[]={
#define MODEL(model,board) {model,board},
#include "Models.def"
#undef MODEL
};

static inline const Model *lookupModel(const char *model) {
    for (size_t i=0;i<sizeof(models)/sizeof(*models);i++)
        if (!strcmp(model,models[i].model)) return &models[i];
    return NULL;
}

// Match only fields that XCPM preserves. GET synthesizes MHz, adds idle
// terminators on unused rows, expands variables and may reorder QoS classes.
static inline bool sameTable(const Vector *live,const Vector *apple) {
    // Both vectors must already have passed inspect().
    for (int i=0;i<32;i++) {
        const Step *a=&apple->steps[i],*b=&live->steps[i];
        if (a->type!=b->type) return false;
        if (!a->type) break;
        if (a->spec!=b->spec || a->dwell!=b->dwell) return false;
        for (int k=0;k<16;k++) {
            if (a->idle[k].duration!=b->idle[k].duration) return false;
            if (a->idle[k].duration==0xfffffffffffffULL) break;
            if (a->idle[k].next!=b->idle[k].next || a->idle[k].scale!=b->idle[k].scale) return false;
        }
    }
    uint16_t scale13=0;
    for (int i=0;i<16;i++) {
        const Class *a=&apple->classes[i];
        if (!a->name[0]) continue;
        const Class *b=NULL;
        for (int j=0;j<16;j++)
            if (!strncmp(a->name,live->classes[j].name,16)) { b=&live->classes[j]; break; }
        if (!b || a->lo!=b->lo || a->hi!=b->hi) return false;
        for (int j=a->lo;j<=a->hi;j++) {
            if (a->scale[j]!=b->scale[j] && !(a->scale[j]==13 && b->scale[j]==12)) return false;
            // GET may truncate 13% to 12%, but request() submits every
            // such entry as 13%. A mixed table cannot round-trip reliably.
            if (a->scale[j]==13) {
                if (scale13 && scale13!=b->scale[j]) return false;
                scale13=b->scale[j];
            }
        }
    }
    return true;
}

static inline bool stockValues(const Vector *v,Values *out) {
    if (inspect(v,out) || !out->base) return false;
    Values expected=uniform(out->base);
    expected.qos[classIndex("REALTIME_SHORT")]=0;
    if (!equalValues(expected,*out)) return false;
    for (int i=0;i<16;i++) {
        const Class *c=&v->classes[i];
        if (!c->name[0]) continue;
        for (int j=c->lo;j<=c->hi;j++) if (c->scale[j]==12) return false;
    }
    return true;
}

#define RESOURCE_DIR "/System/Library/Extensions/IOPlatformPluginFamily.kext/Contents/PlugIns/X86PlatformPlugin.kext/Contents/Resources/"
static inline CFPropertyListRef loadResource(const Model *model) {
    // No preferences, caller paths or untrusted board strings reach open().
    char path[512];
    int n=snprintf(path,sizeof(path),RESOURCE_DIR "%s.plist",model->board);
    if (n<0 || (size_t)n>=sizeof(path)) return NULL;
    int fd=open(path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    if (fd<0) return NULL;
    struct stat s;
    CFMutableDataRef data=NULL;
    if (!fstat(fd,&s) && S_ISREG(s.st_mode) && !s.st_uid && !(s.st_mode&0022) &&
        s.st_size>0 && s.st_size<=4*1024*1024) data=CFDataCreateMutable(NULL,(CFIndex)s.st_size);
    if (!data) { close(fd); return NULL; }
    CFDataSetLength(data,(CFIndex)s.st_size);
    off_t pos=0;
    while (pos<s.st_size) {
        ssize_t got=read(fd,CFDataGetMutableBytePtr(data)+pos,(size_t)(s.st_size-pos));
        if (got<=0) break;
        pos+=got;
    }
    close(fd);
    CFPropertyListRef plist=pos==s.st_size ? CFPropertyListCreateWithData(NULL,data,kCFPropertyListImmutable,NULL,NULL) : NULL;
    CFRelease(data);
    return plist;
}
static inline CFTypeRef dictionaryValue(CFTypeRef dictionary,CFStringRef key) {
    if (!dictionary || CFGetTypeID(dictionary)!=CFDictionaryGetTypeID()) return NULL;
    return CFDictionaryGetValue(dictionary,key);
}
static inline int validateResource(CFPropertyListRef root,const Vector *live,Values *defaults) {
    CFTypeRef profile=dictionaryValue(root,CFSTR("IOPlatformPowerProfile"));
    CFArrayRef vectors=dictionaryValue(profile,CFSTR("FrequencyVectors"));
    if (!vectors || CFGetTypeID(vectors)!=CFArrayGetTypeID()) return 0;
    CFIndex count=CFArrayGetCount(vectors);
    if (count<1 || count>32) return 0;
    Values common={0};
    bool found=live==NULL;
    for (CFIndex i=0;i<count;i++) {
        CFDataRef blob=CFArrayGetValueAtIndex(vectors,i);
        if (!blob || CFGetTypeID(blob)!=CFDataGetTypeID() || CFDataGetLength(blob)!=sizeof(Vector)) return 0;
        Vector candidate;
        memcpy(&candidate,CFDataGetBytePtr(blob),sizeof(candidate));
        Values stock={0};
        if (!stockValues(&candidate,&stock) || (i && !equalValues(common,stock))) return 0;
        common=stock;
        if (live && sameTable(live,&candidate)) found=true;
    }
    if (!found) return 0;
    *defaults=common;
    return (int)count;
}

// For the one-shot compatibility report only. Never use a partial count or
// an override stored on disk to authorize a write or infer the live policy.
enum { NoOverride=-1, MixedOverride=-2, InvalidOverride=-3 };
typedef struct {
    int total, valid, steps, baseEPP, fileOverride;
    bool scale13;
    char problem[160];
} StockSummary;

static inline int resourceOverride(const Vector *v) {
    int result=NoOverride;
    for (int i=0;i<16;i++) {
        const Variable *p=&v->vars[i];
        if (strncmp(p->name,"epp_override",sizeof(p->name))) continue;
        if (result!=NoOverride || p->type!=0 || p->number>255) return InvalidOverride;
        result=(int)p->number;
    }
    return result;
}

static inline StockSummary summarizeResource(CFPropertyListRef root) {
    StockSummary s={.baseEPP=-1,.fileOverride=NoOverride};
    CFTypeRef profile=dictionaryValue(root,CFSTR("IOPlatformPowerProfile"));
    CFArrayRef vectors=dictionaryValue(profile,CFSTR("FrequencyVectors"));
    if (!root || !profile || !vectors || CFGetTypeID(vectors)!=CFArrayGetTypeID()) {
        const char *why=!root ? "Apple profile could not be loaded or verified." :
                        !profile ? "Missing Apple power profile." : "Missing or invalid frequency vector array.";
        snprintf(s.problem,sizeof(s.problem),"%s",why);
        return s;
    }
    CFIndex count=CFArrayGetCount(vectors);
    if (count<1 || count>32) {
        snprintf(s.problem,sizeof(s.problem),"Unexpected vector count %ld (expected 1–32).",(long)count);
        return s;
    }
    s.total=(int)count;
    for (int i=0;i<s.total;i++) {
        CFDataRef blob=CFArrayGetValueAtIndex(vectors,i);
        if (!blob || CFGetTypeID(blob)!=CFDataGetTypeID()) {
            if (!s.problem[0]) snprintf(s.problem,sizeof(s.problem),"Vector %d is not binary data.",i+1);
            continue;
        }
        CFIndex length=CFDataGetLength(blob);
        if (length!=sizeof(Vector)) {
            if (!s.problem[0]) snprintf(s.problem,sizeof(s.problem),"Vector %d is %ld bytes (expected %zu).",i+1,(long)length,sizeof(Vector));
            continue;
        }
        Vector v;
        memcpy(&v,CFDataGetBytePtr(blob),sizeof(v));
        int steps=0;
        while (steps<32 && v.steps[steps].type) steps++;
        Values stock={0};
        if (!stockValues(&v,&stock)) {
            if (!s.problem[0]) {
                const char *why=inspect(&v,&stock);
                if (!why) {
                    Values expected=uniform(stock.base);
                    expected.qos[classIndex("REALTIME_SHORT")]=0;
                    if (!stock.base) why="Missing nonzero base EPP.";
                    else if (!equalValues(expected,stock)) why="Unexpected workload EPP defaults.";
                    else why="Unexpected 12% scale in the stored Apple vector.";
                }
                snprintf(s.problem,sizeof(s.problem),"Vector %d (v%u, %d steps) %s",i+1,v.version,steps,why);
            }
            continue;
        }
        int override=resourceOverride(&v);
        if (!s.valid) {
            s.steps=steps;
            s.fileOverride=override;
        } else {
            if (s.steps!=steps) s.steps=-1;
            if (s.fileOverride==InvalidOverride || override==InvalidOverride) s.fileOverride=InvalidOverride;
            else if (s.fileOverride!=override) s.fileOverride=MixedOverride;
        }
        for (int j=0;j<16;j++) {
            const Class *c=&v.classes[j];
            if (!c->name[0]) continue;
            for (int k=c->lo;k<=c->hi;k++) if (c->scale[k]==13) s.scale13=true;
        }
        s.valid++;
    }
    // Keep the same all-or-nothing factory validation as the actual helper.
    Values defaults={0};
    if (validateResource(root,NULL,&defaults)) s.baseEPP=defaults.base;
    else if (!s.problem[0]) snprintf(s.problem,sizeof(s.problem),"Apple vectors disagree on EPP defaults.");
    return s;
}

static inline int appleDefaults(const Model *model,const Vector *live,Values *defaults) {
    if (!model) return 0;
    // Helpers are single-threaded. Cache the immutable system resource for
    // repeated wake checks, never a live vector or a compatibility decision.
    static CFPropertyListRef resource;
    static const Model *owner;
    if (model!=owner || !resource) {
        if (resource) CFRelease(resource);
        resource=loadResource(model);
        owner=model;
    }
    return validateResource(resource,live,defaults);
}
