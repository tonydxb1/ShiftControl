#include "Turbo.h"
#include <sys/ioctl.h>
#include <sys/file.h>
#include <signal.h>

// Intel XCPM v2. These operations are independent of the EPP vectors.
// The only setter used here is the soft ceiling, in max/min MHz order.
#define LIMIT_VERSION _IOWR('X',0,uint32_t)
#define HARD_GET _IOWR('X',2,TurboLimits)
#define SOFT_GET _IOWR('X',17,TurboLimits)
#define SOFT_SET _IOWR('X',16,TurboLimits)
_Static_assert(sizeof(TurboLimits)==8 && HARD_GET==0xc0085802u &&
    SOFT_GET==0xc0085811u && SOFT_SET==0xc0085810u,"Unexpected XCPM limit ABI");

static bool sameLimits(TurboLimits a,TurboLimits b) {
    return a.maxMHz==b.maxMHz && a.minMHz==b.minMHz;
}
static bool confirmTurbo(int fd,TurboState expected) {
    TurboLimits hard={0},soft={0};
    TurboState observed={0};
    return ioctl(fd,HARD_GET,&hard)==0 && ioctl(fd,SOFT_GET,&soft)==0 &&
        sameLimits(hard,expected.hard) && sameLimits(soft,expected.soft) &&
        !readTurbo(&observed) && observed.baseMHz==expected.baseMHz &&
        sameLimits(observed.hard,hard) && sameLimits(observed.soft,soft);
}
static bool saveTurboRecord(int lock,TurboState before) {
    char record[96];
    int n=turboRecord(record,before);
    return n>0 && n<96 && fchmod(lock,0644)==0 && ftruncate(lock,0)==0 &&
        pwrite(lock,record,(size_t)n,0)==n && hasTurboRecord(lock,before);
}
static const char *changeTurbo(int fd,int lock,bool disable,TurboState before) {
    uint32_t version=0;
    if (ioctl(fd,LIMIT_VERSION,&version) || version!=2 || !confirmTurbo(fd,before))
        return "Cannot verify the XCPM frequency limits. No change was made.";
    if (!disable && !hasTurboRecord(lock,before))
        return "This cap was not set by ShiftControl during this boot.";
    if (disable && !saveTurboRecord(lock,before))
        return "Could not save the original CPU limit. No change was made.";
    if (!confirmTurbo(fd,before)) {
        if (disable) unlink(TURBO_RECORD);
        return "CPU limits changed. Check the switch again.";
    }
    TurboState after=before;
    after.soft.maxMHz=disable ? before.baseMHz : before.hard.maxMHz;
    TurboLimits value=after.soft;
    int rc=ioctl(fd,SOFT_SET,&value);
    // A failed copyout can still leave the requested limit in effect.
    // Read it back before retiring the record or reporting success.
    for (int attempt=0;attempt<3;attempt++) {
        if (attempt) usleep(30000);
        if (confirmTurbo(fd,after)) {
            if (!disable) unlink(TURBO_RECORD);
            printf("TURBO %s %u %u\n",disable ? "capped" : "normal",after.soft.maxMHz,after.soft.minMHz);
            return NULL;
        }
    }
    if (confirmTurbo(fd,before)) {
        if (disable) unlink(TURBO_RECORD);
        return rc ? "macOS refused the CPU limit change." : "The CPU limit did not change.";
    }
    return "Could not confirm the CPU limit. Check the switch again. Restart to clear a lingering cap.";
}

int runTurbo(bool disable) {
    TurboState start={0};
    const char *reason=readTurbo(&start);
    if (geteuid()!=0) reason="Administrator approval is required.";
    if (!reason && disable==(start.soft.maxMHz==start.baseMHz))
        reason="The CPU limit already changed. Check the switch again.";
    if (!reason && (signal(SIGHUP,SIG_IGN)==SIG_ERR || signal(SIGINT,SIG_IGN)==SIG_ERR ||
                    signal(SIGTERM,SIG_IGN)==SIG_ERR))
        reason="Could not protect the CPU limit change.";
    if (!reason) {
        int lock=open(TURBO_RECORD,O_RDWR|O_EXLOCK|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC|
                      (disable ? O_CREAT : 0),0600);
        if (lock<0 || !trustedTurboFile(lock)) {
            reason="The CPU limit is busy or its original setting is unavailable.";
        } else {
            int fd=open("/dev/xcpm",O_RDWR|O_NOFOLLOW|O_CLOEXEC);
            if (fd<0) reason="Could not open the Intel CPU power service.";
            else {
                reason=changeTurbo(fd,lock,disable,start);
                close(fd);
            }
        }
        if (lock>=0) close(lock);
    }
    if (!reason) return 0;
    fprintf(stderr,"ShiftControl: %s\n",reason);
    return 1;
}
