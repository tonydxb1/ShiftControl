#pragma once
#include "StartupStore.h"

#define SWITCH_ID "local.shiftcontrol.intel.switch"
#ifdef STARTUP_FIXTURE
#define SWITCH_DIR "./switch-state"
#define SWITCH_JOB "./switch.plist"
#define SWITCH_TOOL "./switch"
#else
#define SWITCH_DIR "/private/var/db/" SWITCH_ID
#define SWITCH_JOB "/Library/LaunchDaemons/" SWITCH_ID ".plist"
#define SWITCH_TOOL "/Library/PrivilegedHelperTools/" SWITCH_ID
#endif
#define SWITCH_RULES SWITCH_DIR "/rules"
#define SWITCH_LOCK SWITCH_DIR "/lock"
#define SWITCH_STATUS SWITCH_DIR "/status"

typedef struct { uint8_t kind, value; } SwitchTarget;
typedef struct { SwitchTarget battery, adapter; } SwitchRules;
static inline bool validTarget(SwitchTarget t) { return t.kind<=3 && (t.kind || t.value==0); }
static inline bool validRules(SwitchRules r) {
    return validTarget(r.battery) && validTarget(r.adapter) && (r.battery.kind || r.adapter.kind) &&
        (r.battery.kind!=r.adapter.kind || r.battery.value==r.adapter.value);
}
static inline bool sameTarget(SwitchTarget a,SwitchTarget b) { return a.kind==b.kind && a.value==b.value; }
static inline bool sameRules(SwitchRules a,SwitchRules b) {
    return sameTarget(a.battery,b.battery) && sameTarget(a.adapter,b.adapter);
}
static inline int lockSwitch(void) {
    if (!trusted(SWITCH_DIR,true)) return -1;
    int fd=open(SWITCH_LOCK,O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0600);
    if (fd<0) return -1;
    if (!trusted(SWITCH_LOCK,false) || flock(fd,LOCK_EX|LOCK_NB)<0) {close(fd);return -1;}
    return fd;
}
static inline bool switchFilesPresent(void) {
    return trusted(SWITCH_DIR,true) && trusted(SWITCH_JOB,false) && trusted(SWITCH_TOOL,false) &&
        trusted(SWITCH_RULES,false);
}
static inline bool parseTargets(const char *a,const char *b,const char *c,const char *d,SwitchRules *out) {
    SwitchRules r;
    if (!parseNumber(a,&r.battery.kind) || !parseNumber(b,&r.battery.value) ||
        !parseNumber(c,&r.adapter.kind) || !parseNumber(d,&r.adapter.value) || !validRules(r)) return false;
    *out=r;
    return true;
}
static inline int encodeRules(char *line,size_t cap,SwitchRules r) {
    return snprintf(line,cap,"SW1 %u %u %u %u\n",r.battery.kind,r.battery.value,r.adapter.kind,r.adapter.value);
}
static inline bool writeRules(SwitchRules r) {
    if (!validRules(r) || !trusted(SWITCH_DIR,true) ||
        (!missing(SWITCH_RULES) && !trusted(SWITCH_RULES,false))) return false;
    char line[48];
    int n=encodeRules(line,sizeof(line),r);
    return n>0 && n<(int)sizeof(line) && publish(SWITCH_RULES,line,(size_t)n,0644,true);
}
static inline bool readRules(SwitchRules *out) {
    if (!trusted(SWITCH_DIR,true) || !trusted(SWITCH_RULES,false)) return false;
    int fd=open(SWITCH_RULES,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return false;
    char buf[48], copy[48], canonical[48];
    ssize_t n=read(fd,buf,sizeof(buf));
    close(fd);
    if (n<=0 || n>=(ssize_t)sizeof(buf) || buf[n-1]!='\n' || memchr(buf,0,(size_t)n)) return false;
    memcpy(copy,buf,(size_t)n);
    copy[n-1]=0;
    char *rest=copy,*key=strsep(&rest," ");
    if (strcmp(key,"SW1")) return false;
    char *a=strsep(&rest," "),*b=strsep(&rest," "),*c=strsep(&rest," ");
    SwitchRules r;
    if (!parseTargets(a,b,c,rest,&r) || encodeRules(canonical,sizeof(canonical),r)!=n ||
        memcmp(canonical,buf,(size_t)n)) return false;
    *out=r;
    return true;
}

// All status reads and writes take place under lockSwitch. SS1 reports a
// verified automatic assignment (revision zero means unverified). SM1 records
// an intentional manual override for exactly one boot/source/rule/revision.
#ifdef STARTUP_FIXTURE
enum { NO_SOURCE=0, ON_BATTERY=1, PLUGGED_IN=2 };
#else
#include "Supply.h"
#endif
static inline int statusLine(char *out,size_t cap,bool manual,int source,SwitchTarget target,int revision) {
    char boot[37];
    if (!bootID(boot) || revision<0 || (manual && !revision)) return -1;
    return snprintf(out,cap,"%s %s %d %u %u %d\n",manual?"SM1":"SS1",boot,source,
                    target.kind,target.value,revision);
}
static inline bool statusMatches(bool manual,int source,SwitchTarget target,int revision) {
    char expected[96],live[96];
    int n=statusLine(expected,sizeof(expected),manual,source,target,revision);
    if (n<=0 || n>=(int)sizeof(expected) || !trusted(SWITCH_DIR,true) || !trusted(SWITCH_STATUS,false)) return false;
    int fd=open(SWITCH_STATUS,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return false;
    ssize_t bytes=read(fd,live,sizeof(live));
    close(fd);
    return bytes==n && !memcmp(expected,live,(size_t)n);
}
static inline bool publishStatus(bool manual,int source,SwitchTarget target,int revision) {
    char line[96];
    if (!trusted(SWITCH_DIR,true) || (!missing(SWITCH_STATUS) && !trusted(SWITCH_STATUS,false))) return false;
    int n=statusLine(line,sizeof(line),manual,source,target,revision);
    return n>0 && n<(int)sizeof(line) && publish(SWITCH_STATUS,line,(size_t)n,0644,true);
}
static inline SwitchTarget assignedTarget(SwitchRules r,int source) {
    return source==ON_BATTERY ? r.battery : r.adapter;
}
static inline bool recordManual(int source,Values applied,int revision) {
    SwitchRules rules;
    if (source==NO_SOURCE || !switchFilesPresent() || !readRules(&rules) || revision<=0) return false;
    SwitchTarget target=assignedTarget(rules,source);
    if (!target.kind) return true;
    bool different=!equalValues(applied,uniform(target.value));
    return publishStatus(different,source,target,revision);
}
