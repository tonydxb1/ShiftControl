#include "Policy.h"
#include <stdio.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/stat.h>
#include <cpuid.h>

// GET and SET are IOC_VOID calls which take the vector's address directly.
#define XCPM_VERSION _IOWR('X',0,uint32_t)
#define XCPM_GET _IO('X',6)
#define XCPM_SET _IO('X',7)
_Static_assert(XCPM_VERSION==0xc0045800u && XCPM_GET==0x20005806u && XCPM_SET==0x20005807u, "Invalid command numbers");

#include "Platform.h"
static int fail(const char *reason) { fprintf(stderr,"ShiftControl: %s\n",reason); return 1; }
static int systemError(const char *operation) {
    int e=errno; fprintf(stderr,"ShiftControl: %s failed (%s).\n",operation,strerror(e)); return 1;
}
static int getVector(int fd,Vector *v) {
    memset(v,0,sizeof(*v)); v->version=2;
    return ioctl(fd,XCPM_GET,v);
}
static uint64_t wakeStamp(void) {
    struct timeval t={0};
    size_t size=sizeof(t);
    if (sysctlbyname("kern.waketime",&t,&size,NULL,0)!=0 || size!=sizeof(t) || t.tv_sec<=0) return 0;
    return (uint64_t)t.tv_sec*1000000ULL+(uint64_t)t.tv_usec;
}
// Each helper runs just one transaction at a time. A wake can reset EPP
// without changing either the power source or the profile counter.
static uint64_t requestWake;
// A GET can race macOS taking control of EPP without advancing the profile
// counter. Check the mutable gates after I/O and as close as possible to SET.
// The board, CPU and OS have already passed compatible() for this request.
static bool policyCurrent(int revision) {
    return revision>0 && integer("machdep.xcpm.mode")==1 && integer("machdep.xcpm.pcps_mode")==0 &&
           revision==integer("machdep.xcpm.vectors_loaded_count") &&
           integer("machdep.xcpm.epp_override")==0 && wakeStamp()==requestWake;
}
// Only the boot job may retry a transient failure, and only before SET.
// The same device can appear in /dev before its first table is ready.
enum { retryBootInspection = 2 };
static int inspectionError(const char *operation) {
#ifdef SHIFT_BOOT_ONLY
    switch (errno) {
        case EAGAIN: case EBUSY: case ENXIO: case ENOENT:
        case ENODEV: case EIO: case EINTR: return retryBootInspection;
    }
#endif
    return systemError(operation);
}
static int changedDuringInspection(int revision) {
#ifdef SHIFT_BOOT_ONLY
    int current=integer("machdep.xcpm.vectors_loaded_count");
    if (current!=revision && policyCurrent(current)) return retryBootInspection;
#else
    (void)revision;
#endif
    return fail("The profile changed during inspection. Retry.");
}
enum { policyChanged = -2 }; // No SET attempted. Distinct from ioctl failure.
static int setVector(int fd,const Vector *original,Values wanted,int revision) {
    Vector data=request(original,wanted);
    if (!policyCurrent(revision)) return policyChanged;
    return ioctl(fd,XCPM_SET,&data);
}
static bool verify(int fd,const Vector *original,Values wanted) {
    Vector live;
    return !getVector(fd,&live) && matches(original,&live,wanted);
}
static bool verifiedPolicy(int fd,const Vector *original,Values wanted,int revision) {
    return verify(fd,original,wanted) && policyCurrent(revision);
}
static bool rollback(int fd,const Vector *original,Values start,int *revision) {
    for (int attempt=0;attempt<2;attempt++) {
        // Never replay the old frequency table over a new system policy.
        // Partial EPP writes are recoverable if all other fields are intact.
        Vector live;
        Values now={0};
        if (compatible() || *revision<=0 || getVector(fd,&live) ||
            inspect(&live,&now) || !matches(original,&live,now) ||
            !policyCurrent(*revision)) return false;
        if (equalValues(now,start)) return true;
        int result=setVector(fd,&live,start,*revision);
        if (result==policyChanged) return false;
        *revision=integer("machdep.xcpm.vectors_loaded_count");
        if (!result && verifiedPolicy(fd,original,start,*revision)) return true;
    }
    return false;
}
// Single-threaded CLI. Only the explicit reapply operation may force a write.
static bool reapplyRequested,restoreRequested;
#ifdef SHIFT_SWITCH
static bool preflightOnly;
static Values verifiedLevels;
static int verifiedRevision;
#endif
static void report(Values v,int probe,int revision) {
#ifdef SHIFT_SWITCH
    verifiedLevels=v;
    verifiedRevision=revision;
#endif
    printf("EPP %u",v.base);
    for (int i=0;i<Count;i++) printf(" %u",v.qos[i]);
    printf(" %d",revision);
    if (probe>=0) printf(" TESTED %d RESTORED %u",probe,v.base);
    puts("");
}
#ifdef SHIFT_SWITCH_ONLY
static bool matchingSupply(void);
static int switchRevision;
static bool switchUnsafe;
#endif
static int transaction(int fd, const Vector *initial, Values start, Values desired, bool check, int *revision) {
    bool needsWrite=reapplyRequested || !equalValues(start,desired);
    if (needsWrite && compatible()) return fail("The CPU power mode changed during inspection. Retry.");
    Vector latest;
    if (getVector(fd,&latest)) return inspectionError("Rechecking the CPU power profile");
    if (!matches(initial,&latest,start) || !policyCurrent(*revision))
        return changedDuringInspection(*revision);
    if (!needsWrite) return 0;
    // A close or cancellation during the short commit/check window must not skip rollback.
    sigset_t blocked; sigfillset(&blocked);
    if (sigprocmask(SIG_BLOCK,&blocked,NULL)) return systemError("Signal guard");
#ifdef SHIFT_SWITCH_ONLY
    if (!matchingSupply()) return fail("Power source changed before applying the preset.");
#endif
    int result=setVector(fd,initial,desired,*revision);
    if (result==policyChanged) return fail("macOS changed the CPU policy before Apply. No write was attempted.");
    bool ok=result==0;
    int committed=integer("machdep.xcpm.vectors_loaded_count");
    if (ok) {
        // A same-value readback alone cannot establish that Reapply took effect.
        ok=committed>0 && (!reapplyRequested || committed>*revision) && verify(fd,initial,desired);
        if (ok && !check && !policyCurrent(committed))
            return fail("macOS changed its policy during verification. Read EPP again.");
        if (ok) { usleep(150000); ok=verify(fd,initial,desired); }
#ifdef SHIFT_SWITCH_ONLY
        if (ok && !matchingSupply()) ok=false;
#endif
    }
    if (check || !ok) {
        if (!rollback(fd,initial,start,&committed) || !verifiedPolicy(fd,initial,start,committed)) {
#ifdef SHIFT_SWITCH_ONLY
            switchUnsafe=true;
#endif
            return fail("Could not verify restoration. Turn off Restore EPP at boot if enabled. Restart your Mac to reload Apple’s CPU profile.");
        }
        if (!ok) return fail("macOS did not confirm the requested policy. The original profile was verified.");
    } else if (!policyCurrent(committed))
        return fail("macOS changed its policy during verification. Read EPP again.");
    *revision=committed;
    return 0;
}

#ifdef SHIFT_STARTUP
#include "StartupStore.h"
#if !defined(SHIFT_BOOT_ONLY) && !defined(SHIFT_SWITCH_ONLY)
#include "StartupInstall.h"
#endif
#endif
#ifdef SHIFT_SWITCH
#include "SwitchStore.h"
#include "SwitchInstall.h"
#endif

static int readSnapshot(int fd,Vector *initial,int *revision,Values *start,Values *defaults) {
    struct stat s;
    if (fstat(fd,&s) || !S_ISCHR(s.st_mode) || s.st_uid!=0) return fail("Unexpected CPU power device.");
    uint32_t version=0;
    if (ioctl(fd,XCPM_VERSION,&version)) return inspectionError("Checking the XCPM interface");
    if (version!=2) return fail("Unknown CPU profile version.");
    *revision=integer("machdep.xcpm.vectors_loaded_count");
    if (getVector(fd,initial)) return inspectionError("Reading the CPU power profile");
    if (*revision<=0 || *revision!=integer("machdep.xcpm.vectors_loaded_count"))
        return changedDuringInspection(*revision);
    const char *problem=inspect(initial,start);
    if (problem) return fail(problem);
    if (!appleDefaults(currentModel(),initial,defaults))
        return fail("The active frequency table does not match this Mac’s Apple profile. No change was made.");
    return 0;
}

#if !defined(SHIFT_BOOT_ONLY) && !defined(SHIFT_SWITCH_ONLY)
// A macOS override can mask every value below. Keep this command separate
// from operate(), the EPP response format, and both persistence mechanisms.
static int inspectOverrideTable(void) {
    if (geteuid()!=0) return fail("Administrator approval is required.");
    int observed=-1,after=-1,revision=0;
    const char *problem=tableRequirements(&observed);
    if (problem) return fail(problem);
    if (observed<=0) return fail("The macOS override has cleared. Use Read EPP.");
    int fd=open("/dev/xcpm",O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return systemError("Opening the CPU power service");
    Vector initial;
    Values values={0},defaults={0};
    int result=readSnapshot(fd,&initial,&revision,&values,&defaults);
    if (!result && (!verify(fd,&initial,values) || tableRequirements(&after) ||
                    after!=observed || revision!=integer("machdep.xcpm.vectors_loaded_count")))
        result=fail("The CPU policy changed during inspection. Try again.");
    close(fd);
    if (result) return result;
    printf("TABLE %d %u",observed,values.base);
    for (int i=0;i<Count;i++) printf(" %u",values.qos[i]);
    printf(" %d\n",revision);
    return 0;
}
#endif

// The boot target cannot dispatch power, installation or interactive commands.
static int operate(int fd,bool readOnly,bool check,Values target,bool installing) {
    Vector initial;
    int revision=0;
    Values start={0},defaults={0};
    int snapshot=readSnapshot(fd,&initial,&revision,&start,&defaults);
    if (snapshot) return snapshot;
    if (compatible() || !policyCurrent(revision)) return changedDuringInspection(revision);
#ifdef SHIFT_SWITCH
    if (preflightOnly) return 0;
#endif
    Values desired=restoreRequested ? defaults : target;
#if defined(SHIFT_STARTUP) && !defined(SHIFT_BOOT_ONLY) && !defined(SHIFT_SWITCH_ONLY)
    if (installing) {
        if (!verifiedPolicy(fd,&initial,start,revision) ||
            !activateStartup(start,revision))
            return fail("Could not register the startup helper. Check for an existing installation or disabled background item.");
        if (!verifiedPolicy(fd,&initial,start,revision))
            return fail("The startup helper was installed, but current EPP could not be verified. Read EPP again.");
        report(start,-1,revision);
        return 0;
    }
#else
    (void)installing;
#endif
    if (readOnly) { report(start,-1,revision); return 0; }
    if (check) {
        desired=start;
        desired.base=start.base==255 ? 254 : start.base+1;
    }
    int result=transaction(fd,&initial,start,desired,check,&revision);
#ifdef SHIFT_SWITCH_ONLY
    if (!result) {
        if (!verifiedPolicy(fd,&initial,desired,revision) || !matchingSupply())
            return fail("Automatic EPP verification failed.");
        if (startupFilesPresent()) {
            SavedEPP saved;
            char session[37];
            if (!loadProfile(&saved) || !bootID(session))
                return fail("Could not verify the saved boot profile.");
            if ((saved.revision!=revision || strcmp(session,saved.boot) || !equalValues(saved.levels,desired)) &&
                (!matchingSupply() || !policyCurrent(revision) || !saveProfile(desired,revision)))
                return fail("Automatic EPP could not be saved for restart.");
        }
        switchRevision=revision;
    }
#else
#ifdef SHIFT_STARTUP
    if (result==0 && !check && startupFilesPresent()) {
        if (!verifiedPolicy(fd,&initial,desired,revision) ||
            !saveProfile(desired,revision)) {
            return fail("The active EPP may have changed, but the next startup profile could not be verified. Read EPP and check the restore switch.");
        }
    }
#endif
#endif
    if (!result && !policyCurrent(revision)) return fail("macOS changed its CPU policy. Read EPP again.");
    if (!result) report(check?start:desired,check?desired.base:-1,revision);
    return result;
}

static int runPolicy(bool readOnly,bool check,Values target,bool installing) {
#ifndef SHIFT_BOOT_ONLY
    requestWake=wakeStamp();
#endif
    int fd=open("/dev/xcpm",(readOnly?O_RDONLY:O_RDWR)|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return inspectionError("Opening the CPU power service");
    int result=operate(fd,readOnly,check,target,installing);
    close(fd);
    return result;
}

#ifdef SHIFT_SWITCH
static int checkInstallationTarget(void) {
    preflightOnly=true;
    int result=runPolicy(true,false,uniform(0),false);
    preflightOnly=false;
    return result;
}
#endif
#ifdef SHIFT_SWITCH_ONLY
#include "SwitchRuntime.h"
#elif defined(SHIFT_BOOT_ONLY)
int main(int argc,char **argv) {
    (void)argv;
    if (argc!=1 || geteuid()!=0) return fail("Only the installed startup job can restore a profile.");
    // Early boot has no guaranteed driver ordering. Wait for the CPU service,
    // without holding the profile lock while devices initialize.
    // Keep the original wake timestamp across device and lock acquisition.
    // Treating a later wake as the start of a new request could replay a
    // previous boot's settings after the user has resumed work.
    requestWake=wakeStamp();
    for (int attempt=0;attempt<30;attempt++) {
        if (wakeStamp()!=requestWake) return fail("The Mac woke during startup. Skipped boot restore.");
        if (!startupFilesPresent()) return fail("Startup configuration is missing or unsafe.");
        if (compatible() || access("/dev/xcpm",R_OK|W_OK)!=0) {sleep(2);continue;}
        int lock=lockProfile();
        if (lock<0) {sleep(1);continue;}
        SavedEPP saved;
        char id[37];
        if (!loadProfile(&saved) || !bootID(id)) {close(lock);return fail("Invalid or missing EPP profile.");}
        // The installer or a manual Apply has already verified the profile on this boot.
        if (!strcmp(saved.boot,id)) {close(lock);return 0;}
        int result=runPolicy(false,false,saved.levels,false);
        close(lock);
        // A manual or automatic change can win while we wait. Reopen the
        // device and reread the saved boot ID under a fresh lock next time.
        if (result==retryBootInspection) {sleep(2);continue;}
        return result;
    }
    return fail("CPU power management unavailable. Skipped this boot.");
}
#else
int runPower(const char *sourceArg,const char *op);
#ifdef SHIFT_SWITCH
int runTurbo(bool disable);
#endif
int main(int argc,char **argv) {
    bool installing=false;
    if (argc==2 && !strcmp(argv[1],"inspect-table")) return inspectOverrideTable();
    if (argc==2 && !strcmp(argv[1],"diagnose")) {
        char name[64],release[64];
        Values defaults={0};
        const char *reason=eligibility(&defaults);
        printf("Model: %s\n",sysText("hw.model",name,sizeof(name)) ? name : "unknown");
        printf("Darwin: %s\n",sysText("kern.osrelease",release,sizeof(release)) ? release : "unknown");
        printf("Low Power Mode: %s\n",supportsPower() ? "available" : "unavailable");
        if (reason) printf("Speed Shift: %s\n",reason);
        else printf("Speed Shift: candidate, Apple base EPP %u. Use Read EPP to verify the live table.\n",defaults.base);
        return 0;
    }
#ifdef SHIFT_SWITCH
    if (argc==2 && !strcmp(argv[1],"turbo-disable")) return runTurbo(true);
    if (argc==2 && !strcmp(argv[1],"turbo-restore")) return runTurbo(false);
    if (argc==2 && !strcmp(argv[1],"switch-upgrade")) {
        if (geteuid()!=0) return fail("Administrator approval is required.");
        const char *reason=compatible();
        if (reason) return fail(reason);
        if (checkInstallationTarget()) return 1;
        if (!upgradeSwitch()) return fail("Could not update Auto Switch. Check the installed files and launch job.");
        // The daemon performs the only automatic write. Independently read the
        // live vector once its status matches this boot, assignment and revision.
        for (int attempt=0;attempt<60;attempt++) {
            usleep(250000);
            int guard=lockSwitch();
            if (guard<0) continue;
            SwitchRules rules;
            int source=activeSupply();
            if (source!=NO_SOURCE && readRules(&rules)) {
                SwitchTarget target=assignedTarget(rules,source);
                int revision=integer("machdep.xcpm.vectors_loaded_count");
                // Every newly started daemon atomically publishes its own status.
                // The old record may have identical contents on this same boot.
                struct stat fresh;
                bool manual=target.kind && revision>0 && statusMatches(true,source,target,revision);
                if (revision>0 && trusted(SWITCH_STATUS,false) && !lstat(SWITCH_STATUS,&fresh) &&
                    fresh.st_ino!=priorSwitchStatus &&
                    (manual || statusMatches(false,source,target,target.kind?revision:0))) {
                    int result=runPolicy(true,false,uniform(0),false);
                    bool stable=!result && source==activeSupply() && revision==verifiedRevision && policyCurrent(revision);
                    bool matchesTarget=!target.kind || manual || equalValues(verifiedLevels,uniform(target.value));
                    close(guard);
                    if (stable && matchesTarget) {
                        puts(manual ? "SWITCH UPDATED MANUAL" : "SWITCH UPDATED");
                        return 0;
                    }
                    continue;
                }
            }
            close(guard);
        }
        return fail("Auto Switch updated but the current policy is unverified.");
    }
    if (argc==2 && !strcmp(argv[1],"switch-off")) {
        if (geteuid()!=0) return fail("Administrator approval is required.");
        if (!removeSwitch()) return fail("Could not remove automatic switching. Check the installed files and try again.");
        puts("SWITCH OFF");
        return 0;
    }
    if (argc==6 && !strcmp(argv[1],"switch-on")) {
        if (geteuid()!=0) return fail("Administrator approval is required.");
        const char *reason=compatible();
        if (reason) return fail(reason);
        SwitchRules rules;
        if (!parseTargets(argv[2],argv[3],argv[4],argv[5],&rules)) return fail("Invalid battery or charger preset.");
        if (checkInstallationTarget()) return 1;
        if (!installSwitch(rules)) return fail("Could not enable automatic switching. Check the background item and try again.");
        printf("SWITCH %u %u %u %u\n",rules.battery.kind,rules.battery.value,rules.adapter.kind,rules.adapter.value);
        return 0;
    }
#endif
#ifdef SHIFT_STARTUP
    if (argc==2 && !strcmp(argv[1],"startup-off")) {
        if (geteuid()!=0) return fail("Administrator approval is required.");
        if (!removeStartup()) return fail("Could not remove the startup helper. Check that the job is idle and the files belong to ShiftControl.");
        puts("STARTUP OFF");
        return 0;
    }
    installing=argc==2 && !strcmp(argv[1],"startup-on");
#endif
    if (argc==4 && !strcmp(argv[1],"power")) {
        if (geteuid()!=0) return fail("Administrator approval is required.");
        if (!supportsPower()) return fail("Low Power Mode is unavailable on this Mac.");
        if (signal(SIGHUP,SIG_IGN)==SIG_ERR || signal(SIGINT,SIG_IGN)==SIG_ERR || signal(SIGTERM,SIG_IGN)==SIG_ERR)
            return systemError("Power command guard");
        return runPower(argv[2],argv[3]);
    }
    bool readOnly=argc==2 && !strcmp(argv[1],"read");
    bool restore=argc==2 && !strcmp(argv[1],"restore");
    bool check=argc==2 && !strcmp(argv[1],"check");
    uint8_t n=0;
    reapplyRequested=argc==3 && !strcmp(argv[1],"reapply");
    bool apply=argc==3 && (!strcmp(argv[1],"apply") || reapplyRequested) && parseNumber(argv[2],&n);
    if (!installing && !readOnly && !restore && !check && !apply) return fail("Use read, restore, check, apply or reapply with an integer from 0 to 255.");
    const char *problem=compatible();
    if (problem) return fail(problem);
    if (geteuid()!=0) return fail("Administrator approval is required.");

    int lock=-1;
#ifdef SHIFT_SWITCH
    // Take locks in the same order as the watcher, including when boot restore is off.
    int powerLock=-1;
    if ((!readOnly || installing) && !missing(SWITCH_DIR) && (powerLock=lockSwitch())<0)
        return fail("Automatic switching is busy. Wait a moment and try again.");
#endif
#ifdef SHIFT_STARTUP
    if (!installing && !readOnly && !check && !missing(STATE_DIR)) {
        if (!startupFilesPresent() || (lock=lockProfile())<0)
            return fail("The startup profile is busy or incomplete. Check Restore at boot and try again.");
    }
#endif
#ifdef SHIFT_SWITCH
    bool manual=powerLock>=0 && (apply || restore);
    int manualSource=manual ? activeSupply() : NO_SOURCE;
    if (manual && !manualSource) return fail("Power source unavailable. Try again once the Mac has finished waking.");
#endif
    restoreRequested=restore;
    Values desired=uniform(n);
    int outcome=runPolicy(readOnly || installing,check,desired,installing);
#ifdef SHIFT_SWITCH
    if (!outcome && manualSource && manualSource==activeSupply() &&
        (!policyCurrent(verifiedRevision) ||
         !recordManual(manualSource,verifiedLevels,verifiedRevision)))
        outcome=fail("EPP was applied but the manual override could not be recorded. Read EPP again.");
#endif
    if (lock>=0) close(lock);
#ifdef SHIFT_SWITCH
    if (powerLock>=0) close(powerLock);
#endif
    return outcome;
}
#endif
