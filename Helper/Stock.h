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
    for (int i=0;i<16;i++) {
        const Class *a=&apple->classes[i];
        if (!a->name[0]) continue;
        const Class *b=NULL;
        for (int j=0;j<16;j++)
            if (!strncmp(a->name,live->classes[j].name,16)) { b=&live->classes[j]; break; }
        if (!b || a->lo!=b->lo || a->hi!=b->hi) return false;
        for (int j=a->lo;j<=a->hi;j++)
            if (a->scale[j]!=b->scale[j] && !(a->scale[j]==13 && b->scale[j]==12)) return false;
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
