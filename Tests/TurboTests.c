// Real limit transaction with a simulated CPU and device. The only files
// created are test receipts in a private, disposable Build/ directory.
#include "../Helper/Stock.h"
#include <IOKit/IOKitLib.h>
#include <assert.h>
#include <cpuid.h>
#include <errno.h>
#include <signal.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <uuid/uuid.h>
#ifdef NDEBUG
#error Tests require assertions
#endif

#define SHIFT_TURBO_FIXTURE
#define SHIFT_MOCK_BOARD
enum { deviceFD=99999 };
static const char boot[]="0984662E-C39B-45EE-9E38-76895797D3B0";
static struct {
    const char *session;
    bool virtualCPU, noTurbo, wrongBoard, noDevice, noRoot, pcps, badHz;
    bool badHard, ignoreWrite, failWrite, failCopyout, driftAfter, failGuard;
    int softMax, softMin, hardMax, version, driftAt, reads, writes, delays, stale;
    char out[128],error[256];
} sim;

static bool boardMatches(const char *id) {
    return !sim.wrongBoard && !strcmp(id,"Mac-E1008331FDC96864");
}
static int fakeID(unsigned leaf,unsigned *a,unsigned *b,unsigned *c,unsigned *d) {
    *a=*b=*c=*d=0;
    if (leaf==1) *c=sim.virtualCPU ? 1u<<31 : 0;
    else if (leaf==6) *a=(1u<<7)|(sim.noTurbo ? 0u : 2u);
    else { assert(leaf==0x16); *a=2300; *b=4800; *c=100; }
    return 1;
}
static int fakeSysctl(const char *key,void *buf,size_t *len,void *update,size_t updateLen) {
    assert(!update && !updateLen);
    const char *s=NULL;
    int n=0;
    if (!strcmp(key,"hw.cpufrequency")) {
        assert(*len==sizeof(uint64_t));
        *(uint64_t *)buf=sim.badHz ? 2400000000ULL : 2300000000ULL;
        return 0;
    }
    if (!strcmp(key,"kern.bootsessionuuid")) s=sim.session;
    else if (!strcmp(key,"kern.osrelease")) s="22.6.0";
    else if (!strcmp(key,"machdep.cpu.vendor")) s="GenuineIntel";
    else if (!strcmp(key,"hw.model")) s="MacBookPro16,1";
    else if (!strcmp(key,"machdep.xcpm.mode")) n=1;
    else if (!strcmp(key,"machdep.xcpm.pcps_mode")) n=sim.pcps;
    else if (!strcmp(key,"machdep.xcpm.vectors_loaded_count")) n=9;
    else if (!strcmp(key,"machdep.xcpm.hard_plimit_max_100mhz_ratio")) n=sim.hardMax;
    else if (!strcmp(key,"machdep.xcpm.hard_plimit_min_100mhz_ratio")) n=8;
    else if (!strcmp(key,"machdep.xcpm.soft_plimit_max_100mhz_ratio")) n=sim.softMax;
    else if (!strcmp(key,"machdep.xcpm.soft_plimit_min_100mhz_ratio")) n=sim.softMin;
    else assert(0);
    size_t size=s ? strlen(s)+1 : sizeof(n);
    assert(*len>=size);
    memcpy(buf,s ? (const void *)s : (const void *)&n,size);
    *len=size;
    return 0;
}
static int fakeStat(const char *path,struct stat *s) {
    assert(!strcmp(path,"/dev/xcpm"));
    *s=(struct stat){.st_mode=S_IFCHR,.st_uid=0};
    return sim.noDevice ? -1 : 0;
}
static int fakeOpen(const char *path,int flags,...) {
    assert((flags&O_NOFOLLOW) && (flags&O_CLOEXEC));
    if (!strcmp(path,"/dev/xcpm")) {
        assert((flags&O_ACCMODE)==O_RDWR);
        return deviceFD;
    }
    assert(!strcmp(path,"./turbo-session"));
    return open(path,flags,0600);
}
static int fakeClose(int fd) { return fd==deviceFD ? 0 : close(fd); }

#define __get_cpuid fakeID
#define sysctlbyname fakeSysctl
#define lstat fakeStat
#define open fakeOpen
#define close fakeClose
#include "../Helper/Turbo.h"

static int fakeIoctl(int fd,unsigned long command,void *ptr) {
    assert(fd==deviceFD && ptr);
    TurboLimits *limits=ptr;
    if (command==0xc0045800u) *(uint32_t *)ptr=sim.version;
    else if (command==0xc0085802u) *limits=(TurboLimits){sim.badHard ? 4900u : 4800u,800};
    else if (command==0xc0085811u) {
        if (++sim.reads==sim.driftAt) sim.softMax=35;
        if (sim.writes && sim.stale>0) { sim.stale--; return -1; }
        *limits=(TurboLimits){sim.softMax*100,sim.softMin*100};
    } else {
        // No hard setter, EPP vector or arbitrary frequency is allowed.
        assert(command==0xc0085810u && limits->minMHz==800);
        assert(limits->maxMHz==(sim.softMax==48 ? 2300u : 4800u));
        assert(++sim.writes==1);
        if (sim.failWrite) return -1;
        if (!sim.ignoreWrite) sim.softMax=sim.driftAfter ? 35 : (int)limits->maxMHz/100;
        if (sim.failCopyout) return -1;
    }
    return 0;
}
#define ioctl fakeIoctl
#define geteuid() (sim.noRoot ? 501 : 0)
#define signal(sig,handler) (sim.failGuard ? SIG_ERR : SIG_DFL)
#define usleep(n) ((void)++sim.delays)
#define printf(...) snprintf(sim.out,sizeof(sim.out),__VA_ARGS__)
#define fprintf(stream,...) snprintf(sim.error,sizeof(sim.error),__VA_ARGS__)
#include "../Helper/Turbo.c"
#undef printf
#undef fprintf
#undef usleep
#undef signal
#undef geteuid
#undef ioctl
#undef close
#undef open
#undef lstat
#undef sysctlbyname
#undef __get_cpuid

static void reset(void) {
    assert(unlink(TURBO_RECORD)==0 || errno==ENOENT);
    memset(&sim,0,sizeof(sim));
    sim.hardMax=sim.softMax=48;
    sim.softMin=8;
    sim.version=2;
    sim.session=boot;
}
static void check(bool disable,int writes,bool success) {
    sim.reads=sim.writes=sim.delays=0;
    sim.out[0]=sim.error[0]=0;
    assert((runTurbo(disable)==0)==success);
    assert(sim.writes==writes);
    if (success) {
        assert(!sim.error[0]);
        assert(!strcmp(sim.out,disable ? "TURBO capped 2300 800\n" : "TURBO normal 4800 800\n"));
        TurboState state={0};
        assert(!readTurbo(&state) && ownsTurboLimit(state)==disable);
        assert(sim.softMax==(disable ? 23 : 48) && sim.softMin==8 && sim.hardMax==48);
    } else assert(!sim.out[0] && strstr(sim.error,"ShiftControl: "));
}
int main(void) {
    char dir[]="Build/TurboTests.XXXXXXXX";
    int cwd=open(".",O_RDONLY);
    assert(cwd>=0 && mkdtemp(dir) && !chdir(dir));
    reset();
    check(true,1,true);
    check(true,0,false);
    check(false,1,true);
    check(false,0,false);
    assert(access(TURBO_RECORD,F_OK)<0);

    // Unknown CPUs, unsupported modes and foreign ceilings never get a SET.
    bool *invalid[]={&sim.virtualCPU,&sim.noTurbo,&sim.wrongBoard,&sim.noDevice,
                     &sim.noRoot,&sim.pcps,&sim.badHz,&sim.badHard,&sim.failGuard};
    for (size_t i=0;i<sizeof(invalid)/sizeof(*invalid);i++) {
        reset(); *invalid[i]=true; check(true,0,false);
    }
    reset(); sim.version=3; check(true,0,false);
    reset(); sim.hardMax=45; check(true,0,false);
    reset(); sim.softMax=0; check(true,0,false);
    reset(); sim.softMin=9; check(true,0,false);
    reset(); sim.softMax=35; check(true,0,false); check(false,0,false);
    reset(); sim.softMax=23; check(false,0,false);
    reset(); sim.driftAt=2; check(true,0,false);
    assert(sim.softMax==35 && access(TURBO_RECORD,F_OK)<0);

    // Validate limits independently of the fixture CPU model.
    TurboState other={1800,{4100,400},{4100,400}};
    assert(!validateTurbo(other,4100,1800000000));
    other.soft.maxMHz=1800;
    assert(!validateTurbo(other,4100,1800000000));
    other.baseMHz=1850;
    assert(validateTurbo(other,4100,1850000000));

    // A valid record belongs to one boot and must still match exactly.
    reset(); check(true,1,true);
    int busy=open(TURBO_RECORD,O_RDWR|O_EXLOCK|O_NONBLOCK);
    assert(busy>=0);
    check(false,0,false);
    assert(!close(busy));
    sim.session="986F0CE0-672F-4093-8E1D-017F6BAD959C"; check(false,0,false);
    sim.session=boot;
    assert(!chmod(TURBO_RECORD,0666)); check(false,0,false);
    assert(!chmod(TURBO_RECORD,0644));
    assert(!truncate(TURBO_RECORD,8)); check(false,0,false);
    reset(); assert(!symlink("missing-file",TURBO_RECORD)); check(true,0,false);
    reset(); sim.session="not-a-uuid"; check(true,0,false);

    // Retry readback only. Refusing a restore must keep the original receipt.
    reset(); sim.stale=2; check(true,1,true); assert(sim.delays==2);
    sim.failWrite=true; check(false,1,false); assert(sim.softMax==23);
    sim.failWrite=false; sim.failCopyout=true; check(false,1,true);
    reset(); sim.ignoreWrite=true; check(true,1,false);
    assert(sim.softMax==48 && access(TURBO_RECORD,F_OK)<0);
    reset(); sim.driftAfter=true; check(true,1,false); check(false,0,false);
    assert(sim.softMax==35);
    reset(); sim.stale=4; check(true,1,false); check(false,1,true);

    reset();
    assert(!fchdir(cwd) && !close(cwd) && !rmdir(dir));
    puts("Passed simulated Turbo Boost limits, receipt ownership, refusal, drift and readback.");
    return 0;
}
