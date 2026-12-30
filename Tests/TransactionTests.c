// Exercise the real CLI and transaction code against an in-memory XCPM device.
// The startup fixtures also use temporary files under Build.
#include "../Helper/Policy.h"
#include <assert.h>
#include <cpuid.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

#ifdef NDEBUG
#error Tests require assertions
#endif
#if defined(SHIFT_SWITCH_ONLY) && !defined(STARTUP_FIXTURE)
#error Switching tests require isolated storage and simulated power sources
#endif

enum { fakeFD = 41 };
static Vector stock;
#ifdef STARTUP_FIXTURE
static const char *session;
static bool unsupportedBuild;
#ifdef SHIFT_BOOT_ONLY
static int waits;
static int fakeReady(const char *path,int mode) {
    assert(!strcmp(path,"/dev/xcpm") && mode==(R_OK|W_OK));
    if (waits>0) { waits--;return -1; }
    return 0;
}
#endif
#endif
static struct {
    Vector live, firstCommit;
    uint32_t version;
    unsigned opens, reads, writes, delays, reloads;
    int access;
    unsigned failRead, failWrites, reloadDuringRead;
    bool frozenRevision;
    bool ignoreWrite, partialWrite, drift, failSignalGuard, unprivileged;
    char out[256], err[512];
} device;

static void reset(void) {
    memset(&device, 0, sizeof(device));
    device.live = stock;
    device.version = 2;
}

static int fakeSysctl(const char *key, void *value, size_t *len, void *newValue, size_t newLen) {
    assert(newValue == NULL && newLen == 0);
    const char *s = NULL;
    int n = 0;
    #ifdef STARTUP_FIXTURE
    if (!strcmp(key,"kern.bootsessionuuid")) s=session;
    else if (unsupportedBuild && !strcmp(key,"kern.osversion")) s="unsupported";
    else
    #endif
    if (!strcmp(key, "kern.osversion")) s = "22H730";
    else if (!strcmp(key, "hw.model")) s = "MacBookPro16,1";
    else if (!strcmp(key, "machdep.cpu.brand_string")) s = "Intel(R) Core(TM) i9-9880H CPU @ 2.30GHz";
    else if (!strcmp(key, "machdep.cpu.signature")) n = 0x906ed;
    else if (!strcmp(key, "machdep.xcpm.mode")) n = 1;
    else if (!strcmp(key, "machdep.xcpm.vectors_loaded_count")) n = 1 + (device.frozenRevision ? 0 : (int)device.writes) + (int)device.reloads;
    else assert(!strcmp(key, "machdep.xcpm.pcps_mode") || !strcmp(key, "machdep.xcpm.epp_override"));
    size_t size = s ? strlen(s) + 1 : sizeof(n);
    assert(*len >= size);
    *len = size;
    memcpy(value, s ? (const void *)s : (const void *)&n, size);
    return 0;
}

static int fakeCPUID(unsigned leaf, unsigned *a, unsigned *b, unsigned *c, unsigned *d) {
    assert(leaf == 1 || leaf == 6);
    *b = *c = *d = 0;
    *a = leaf == 6 ? (1u << 7) | (1u << 10) : 0x906ed;
    return 1;
}

static int fakeOpen(const char *path, int flags) {
    assert(!strcmp(path, "/dev/xcpm"));
    assert((flags & O_CLOEXEC) && (flags & O_NOFOLLOW));
    device.opens++;
    device.access = flags & O_ACCMODE;
    return fakeFD;
}

static int fakeStat(int fd, struct stat *s) {
    assert(fd == fakeFD);
    *s = (struct stat){ .st_mode = S_IFCHR, .st_uid = 0 };
    return 0;
}

static int fakeClose(int fd) { if (fd==fakeFD) return 0; return close(fd); }

static int fakeIoctl(int fd, unsigned long command, void *data) {
    assert(fd == fakeFD && data);
    if (command == 0xc0045800u) {
        *(uint32_t *)data = device.version;
        return 0;
    }
    Vector *v = data;
    assert(v->version == 2);
    if (command == 0x20005806u) {
        if (++device.reads == device.failRead) { errno = EIO; return -1; }
        *v = device.live;
        if (device.reads==device.reloadDuringRead) device.reloads++;
        return 0;
    }
    assert(command == 0x20005807u && device.access == O_RDWR);
    assert(!memcmp(v, &stock, offsetof(Vector, classes)));
    assert(!strcmp(v->vars[0].name, "epp") && !v->vars[0].type && v->vars[0].number <= 255);
    Variable zeros[15] = {0};
    assert(!memcmp(v->vars + 1, zeros, sizeof(zeros)));
    device.writes++;
    if (device.failWrites & (1u << (device.writes - 1))) { errno = EIO; return -1; }
    if (device.ignoreWrite) return 0;
    for (int i = 0; i < 16; ++i) {
        assert(!memcmp(&v->classes[i], &stock.classes[i], offsetof(Class, epp)));
        if (!strcmp(device.live.vars[i].name, "epp"))
            device.live.vars[i].number = v->vars[0].number;
        if (device.partialWrite && device.writes == 1 && i == 0) continue;
        device.live.classes[i].epp = v->classes[i].epp;
    }
    if (device.writes == 1) device.firstCommit = device.live;
    return 0;
}

static int fakeDelay(unsigned micros) {
    assert(micros > 0);
    device.delays++;
    if (device.drift) device.live.classes[2].epp ^= 1;
    return 0;
}

#ifdef SHIFT_SWITCH_ONLY
static bool maskSaved;
#endif
static int fakeSignalGuard(int op, const sigset_t *mask, sigset_t *prev) {
#ifdef SHIFT_SWITCH_ONLY
    if (op==SIG_SETMASK) {
        if (prev) {
            assert(!mask && !maskSaved);
            sigemptyset(prev);
            maskSaved=true;
        } else {
            assert(mask && maskSaved && !sigismember(mask,SIGTERM));
            maskSaved=false;
        }
        return 0;
    }
    assert(maskSaved);
#endif
    assert(op == SIG_BLOCK && mask && !prev);
    if (device.failSignalGuard) { errno = EINVAL; return -1; }
    return 0;
}

static int append(char *buf, size_t size, const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    size_t used = strlen(buf);
    int count = vsnprintf(buf + used, size - used, format, ap);
    va_end(ap);
    assert(count >= 0 && (size_t)count < size - used);
    return count;
}

// Include after the SDK headers so replacements apply only to the helper's calls.
#ifdef STARTUP_FIXTURE
#define sysctlbyname fakeSysctl
#include "../Helper/StartupStore.h"
#ifdef SHIFT_SWITCH_ONLY
#include "../Helper/SwitchStore.h"
#elif !defined(SHIFT_BOOT_ONLY)
#include "../Helper/StartupInstall.h"
static bool launchJobControl(bool add) { (void)add; return true; }
#else
#define access fakeReady
#define sleep(n) ((void)(n))
#endif
#undef sysctlbyname
#endif
#define main helperMain
#define __get_cpuid fakeCPUID
#define sysctlbyname fakeSysctl
#define geteuid() (device.unprivileged ? 501 : 0)
#define open fakeOpen
#define fstat fakeStat
#define ioctl fakeIoctl
#define close fakeClose
#define usleep fakeDelay
#define sigprocmask fakeSignalGuard
#define printf(...) append(device.out, sizeof(device.out), __VA_ARGS__)
#define puts(s) append(device.out, sizeof(device.out), "%s\n", (s))
#define fprintf(stream, ...) append(device.err, sizeof(device.err), __VA_ARGS__)
int runPower(const char *s, const char *n) { (void)s; (void)n; assert(0); return 1; }
#include "../Helper/Control.c"
#undef main
#undef access
#undef sleep
#undef __get_cpuid
#undef sysctlbyname
#undef geteuid
#undef open
#undef fstat
#undef ioctl
#undef close
#undef usleep
#undef sigprocmask
#undef printf
#undef puts
#undef fprintf

#ifdef SHIFT_SWITCH_ONLY
#include "SwitchFlow.h"
#else
static bool run(char *command, char *number) {
    device.out[0] = device.err[0] = 0;
#ifdef SHIFT_BOOT_ONLY
    char *args[] = { command, number, NULL };
    int rc = helperMain(number ? 2 : 1, args);
#else
    char *args[] = { "ShiftHelper", command, number, NULL };
    int rc = helperMain(number ? 3 : 2, args);
    assert((rc == 0) == (device.out[0] != 0));
#endif
    assert((rc != 0) == (device.err[0] != 0));
    return rc == 0;
}

#ifdef STARTUP_FIXTURE
#include "StartupFlow.h"
#endif
#ifndef SHIFT_BOOT_ONLY
static void unchanged(unsigned expectedWrites) {
    assert(device.writes == expectedWrites && !memcmp(&device.live, &stock, sizeof(stock)));
}

#endif
#endif
int main(int argc, char **argv) {
    assert(argc == 2);
    FILE *fixture = fopen(argv[1], "rb");
    assert(fixture && fread(&stock, 1, sizeof(stock), fixture) == sizeof(stock));
    assert(fgetc(fixture) == EOF && !fclose(fixture));
    // GET returns derived MHz and an idle sentinel on the terminator row.
    for (int i = 0; i < 7; ++i)
        stock.steps[i].mhz = i == 6 ? 4800 : stock.steps[i].spec * 100;
    stock.steps[7].idle[0].duration = 0xfffffffffffffULL;
    Class tmp = stock.classes[1]; stock.classes[1] = stock.classes[2]; stock.classes[2] = tmp;

#ifdef SHIFT_SWITCH_ONLY
    switchFlow();
    puts("Passed automatic EPP, wake, late reset, reload, manual overrides, bounded retries, locks, races and rollback.");
#elif defined(STARTUP_FIXTURE)
    startupFlow();
    puts("Passed offline startup flow.");
#endif
#if !defined(SHIFT_BOOT_ONLY) && !defined(SHIFT_SWITCH_ONLY)
    reset();
    assert(run("read", NULL) && device.reads == 1 && device.access == O_RDONLY);
    assert(!strcmp(device.out, "EPP 128 128 0 128 128 128 128 128 1\n"));
    unchanged(0);

    for (int n = 0; n <= 255; ++n) {
        reset();
        char number[4];
        snprintf(number, sizeof(number), "%d", n);
        assert(run("apply", number) && device.writes == 1 && device.delays == 1);
        assert(device.live.vars[3].number == (unsigned)n);
        for (int j = 0; j < Count; ++j) assert(device.live.classes[j].epp == n);
        assert(run("apply", number) && device.writes == 1); // already applied
        assert(run("reapply", number) && device.writes==2 && device.delays==2);
        assert(run("apply",number) && device.writes==2);
        assert(run("restore", NULL));
        unchanged(3);
    }

    reset();
    assert(run("check", NULL) && strstr(device.out, "TESTED 129 RESTORED 128"));
    assert(device.firstCommit.vars[3].number == 129);
    assert(!memcmp(&device.firstCommit.classes, &stock.classes, sizeof(stock.classes)));
    unchanged(2);
    reset();
    assert(run("apply", "255"));
    Vector maximum = device.live;
    assert(run("check", NULL) && strstr(device.out, "TESTED 254 RESTORED 255"));
    assert(!memcmp(&maximum, &device.live, sizeof(maximum)));

    reset(); device.reloadDuringRead=1; assert(!run("read", NULL)); unchanged(0);
    reset(); device.reloadDuringRead=2; assert(!run("reapply", "185")); unchanged(0);
    reset(); assert(!run("reapply","256") && !device.opens); unchanged(0);
    reset(); device.unprivileged=true; assert(!run("reapply","185") && !device.opens); unchanged(0);
    reset(); assert(run("apply","185"));
    device.frozenRevision=true; device.ignoreWrite=true;
    assert(!run("reapply","185") && device.writes==2);
    reset(); assert(run("apply","185"));
    device.drift=true;
    assert(!run("reapply","185") && device.writes==3);
    Values restored={0};
    assert(!inspect(&device.live,&restored) && equalValues(restored,uniform(185)));
    reset(); assert(!run("apply", "256") && !device.opens); unchanged(0);
    reset(); device.unprivileged = true; assert(!run("read", NULL) && !device.opens); unchanged(0);
    reset(); device.version = 3; assert(!run("apply", "0") && !device.reads); unchanged(0);
    reset(); device.failRead = 1; assert(!run("read", NULL)); unchanged(0);
    reset(); device.failRead = 2; assert(!run("apply", "0")); unchanged(0);
    reset(); device.failSignalGuard = true; assert(!run("apply", "0")); unchanged(0);
    reset(); device.failWrites = 1; assert(!run("apply", "0")); unchanged(1);
    reset(); device.ignoreWrite = true; assert(!run("apply", "0")); unchanged(1);
    reset(); device.partialWrite = true; assert(!run("apply", "0")); unchanged(2);
    reset(); device.failRead = 3; assert(!run("apply", "0")); unchanged(2);
    reset(); device.drift = true; assert(!run("apply", "0") && device.delays == 1); unchanged(2);
    reset(); device.failWrites = 2; assert(run("check", NULL)); unchanged(3);
    reset(); device.failWrites = 2 | 4;
    assert(!run("check", NULL) && device.writes == 3 && strstr(device.err, "Restart"));
    assert(memcmp(&device.live, &stock, sizeof(stock)));

    puts("Passed offline helper transactions: stable reads, 256 applies, forced reapplications and restores, probes, failures, retries and rollback.");
#endif
    return 0;
}
