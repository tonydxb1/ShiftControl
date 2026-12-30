#pragma once
#include "SwitchStore.h"
#include <time.h>
#include <sys/time.h>

// Wake timestamps and deadlines are independent. Compare the kernel's wake
// stamp for equality, but measure retry delays using a monotonic clock.
typedef struct {
    int source;
    SwitchTarget target;
    uint64_t wake;
    int revision;
    unsigned failures;
    uint64_t retryAt, settleAt, verifyAt;
    bool manual;
} SwitchState;
static int requestedSupply;
enum { verificationInterval=60000 };

#ifdef STARTUP_FIXTURE
static int activeSupply(void);
static bool switchReady(void);
static uint64_t switchNow(void);
#else
#include <notify.h>
#include <sys/event.h>
static bool switchReady(void) {return access("/dev/xcpm",R_OK|W_OK)==0;}
static uint64_t switchNow(void) {return clock_gettime_nsec_np(CLOCK_MONOTONIC)/1000000ULL;}
#endif

static bool matchingSupply(void) {return requestedSupply!=NO_SOURCE && activeSupply()==requestedSupply;}
static int currentRevision(void) {return integer("machdep.xcpm.vectors_loaded_count");}

// Avoid a feedback loop: publishing status itself wakes the directory watcher.
// Retry a transient failure at most three times for this source/rule/wake.
// A failed rollback is never followed by another automatic attempt.
static bool failedSwitch(SwitchState *last,uint64_t now) {
    static const unsigned delays[]={2000,5000,15000};
    last->revision=currentRevision();
    last->settleAt=0;
    last->failures++;
    last->retryAt=!switchUnsafe && last->failures<=3 ? now+delays[last->failures-1] : UINT64_MAX;
    if (!statusMatches(false,last->source,last->target,0))
        (void)publishStatus(false,last->source,last->target,0);
    return false;
}

// Readiness/lock failures have not attempted a transaction. Leave it pending,
// but retire the previous source's or rule's override even if XCPM is down.
// Otherwise an unplug/replug during preflight could revive the old SM1.
static bool pendingSwitch(SwitchState *last) {
    last->revision=0;
    if (!missing(SWITCH_STATUS) && !statusMatches(false,last->source,last->target,0))
        (void)publishStatus(false,last->source,last->target,0);
    return false;
}

static bool updateSwitch(SwitchState *last) {
    SwitchRules rules;
    if (!switchFilesPresent() || !readRules(&rules)) return false;
    int source=activeSupply();
    if (source!=ON_BATTERY && source!=PLUGGED_IN) return false;
    SwitchTarget target=assignedTarget(rules,source);
    uint64_t now=switchNow(), wake=wakeStamp();
    if (!wake) wake=last->wake;
    bool changed=last->source!=source || !sameTarget(last->target,target);
    bool resumed=last->wake!=wake;
    bool starting=last->source==NO_SOURCE;
    int revision=target.kind ? currentRevision() : 0;
    if (switchUnsafe) {
        if (!statusMatches(false,source,target,0)) (void)publishStatus(false,source,target,0);
        return false;
    }
    if (target.kind && revision<=0) {
        // A missing counter cannot disprove a manual override on the same
        // source. A known transition does end the previous assignment.
        if (changed && !starting) {
            bool oldManual=last->revision>0 && statusMatches(true,last->source,last->target,last->revision);
            *last=(SwitchState){.source=source,.target=target,.wake=wake};
            if (oldManual) return pendingSwitch(last);
        }
        return false;
    }
    if (changed || resumed) {
        *last=(SwitchState){.source=source,.target=target,.wake=wake};
        if (!target.kind) {
            if (publishStatus(false,source,target,0)) return true;
            last->source=NO_SOURCE;
            return false;
        }
    }
    if (!target.kind) return true;
    bool reloaded=revision!=last->revision;
    // macOS may assert an override while the vector counter is unchanged.
    // Retire SS1 promptly and verify again when it clears. A manual SM1
    // marker still belongs to the user and must not be replaced here.
    if (!last->failures && !reloaded && now<last->verifyAt &&
        (!last->settleAt || now<last->settleAt) &&
        (last->manual || integer("machdep.xcpm.epp_override")==0)) return true;
    // A user Apply or Apple defaults can advance the same counter as macOS.
    // Only the interactive helper originates an override, under our lock.
    if (statusMatches(true,source,target,revision)) {
        // A fresh file acknowledges a daemon restart without applying EPP.
        if (starting && !publishStatus(true,source,target,revision)) {
            last->source=NO_SOURCE;
            return false;
        }
        *last=(SwitchState){.source=source,.target=target,.wake=wake,.revision=revision,.manual=true,
                            .verifyAt=now+verificationInterval};
        return true;
    }
    if (last->failures && now<last->retryAt) return false;
    requestedSupply=source;
    if (compatible() || !switchReady() || !matchingSupply()) return pendingSwitch(last);
    int startup=-1;
    if (!missing(STATE_DIR)) {
        if (!startupFilesPresent() || (startup=lockProfile())<0) return pendingSwitch(last);
        SavedEPP current;
        if (!loadProfile(&current)) {close(startup);return pendingSwitch(last);}
    }
    switchRevision=0;
    sigset_t original;
    int result=1;
    if (!sigprocmask(SIG_SETMASK,NULL,&original)) {
        result=runPolicy(false,false,uniform(target.value),false);
        if (sigprocmask(SIG_SETMASK,&original,NULL)) _exit(1);
    }
    if (startup>=0) close(startup);
    if (switchUnsafe) return failedSwitch(last,now);
    if (!matchingSupply()) {last->source=NO_SOURCE;return false;}
    // A takeover during GET may leave both the old revision and the numeric
    // target intact. Retire the confirmation and resume when macOS releases it.
    uint64_t latestWake=wakeStamp();
    if ((latestWake && latestWake!=wake) || integer("machdep.xcpm.epp_override")!=0)
        return pendingSwitch(last);
    if (result || switchRevision<=0 || switchRevision!=currentRevision()) return failedSwitch(last,now);

    // Reverify after drivers settle, then once a minute even if the kernel's
    // counter never changes. runPolicy skips SET for a matching vector. On
    // healthy checks refresh only the verified file's timestamp, without
    // rewriting or fsyncing the profile and status on each timer tick.
    bool event=reloaded || last->failures;
    bool periodic=now>=last->verifyAt;
    bool fresh=event || switchRevision!=revision || !statusMatches(false,source,target,switchRevision);
    if (fresh) {
        if (!publishStatus(false,source,target,switchRevision)) return failedSwitch(last,now);
    } else if (periodic && utimensat(AT_FDCWD,SWITCH_STATUS,NULL,AT_SYMLINK_NOFOLLOW)!=0) {
        return failedSwitch(last,now);
    }
    bool settle=event || (periodic && switchRevision!=revision);
    *last=(SwitchState){.source=source,.target=target,.wake=wake,.revision=switchRevision,
                        .settleAt=settle ? now+6000 : 0,
                        .verifyAt=fresh || periodic ? now+verificationInterval : last->verifyAt};
    return true;
}

static bool synchronizeSwitch(SwitchState *last) {
    if (!switchFilesPresent()) return false;
    int lock=lockSwitch();
    if (lock<0) return false;
    bool ok=updateSwitch(last);
    close(lock);
    return ok;
}

#ifndef STARTUP_FIXTURE
// The continuous timer counts time spent asleep without keeping the Mac awake.
// A long sleep therefore leaves a pending check at resume. The wake stamp also
// detects shorter sleeps on the next tick. No power assertions or sleep vetoes.
int main(int argc,char **argv) {
    (void)argv;
    if (argc!=1 || geteuid()!=0 || !switchFilesPresent()) return fail("Invalid automatic switching installation.");
    int kq=kqueue(),fd=-1,token=-1;
    int dir=open(SWITCH_DIR,O_EVTONLY|O_CLOEXEC|O_DIRECTORY|O_NOFOLLOW);
    if (kq<0 || dir<0 || notify_register_file_descriptor(kIOPSNotifyPowerSource,&fd,0,&token)!=NOTIFY_STATUS_OK)
        return fail("Could not monitor power source.");
    struct kevent changes[3],events[3];
    EV_SET(&changes[0],fd,EVFILT_READ,EV_ADD,0,0,NULL);
    EV_SET(&changes[1],dir,EVFILT_VNODE,EV_ADD|EV_CLEAR,NOTE_WRITE|NOTE_RENAME|NOTE_DELETE,0,NULL);
    EV_SET(&changes[2],1,EVFILT_TIMER,EV_ADD|EV_CLEAR,NOTE_SECONDS|NOTE_MACH_CONTINUOUS_TIME,5,NULL);
    if (kevent(kq,changes,3,NULL,0,NULL)<0) return systemError("Monitoring power source");
    SwitchState last={0};
    for (;;) {
        bool ok=synchronizeSwitch(&last);
        uint64_t due=last.failures ? last.retryAt : last.settleAt ? last.settleAt : last.verifyAt;
        uint64_t now=switchNow();
        uint64_t delay=due>now && due-now<5000 ? due-now : ok || last.failures ? 5000 : 2000;
        struct timespec timeout={(time_t)(delay/1000),(long)(delay%1000)*1000000};
        int count=kevent(kq,NULL,0,events,3,&timeout);
        if (count<0 && errno==EINTR) continue;
        if (count<0) return systemError("Waiting for power source");
        bool powerChanged=false;
        for (int i=0;i<count;i++) {
            if (events[i].flags&EV_ERROR) return fail("Power notification unavailable.");
            if (events[i].filter==EVFILT_READ) {
                uint32_t data;
                if (read(fd,&data,sizeof(data))!=sizeof(data)) return fail("Power notification ended.");
                powerChanged=true;
            } else if (events[i].filter==EVFILT_VNODE && (events[i].fflags&(NOTE_RENAME|NOTE_DELETE))) return 0;
        }
        if (powerChanged) usleep(450000);
    }
}
#endif
