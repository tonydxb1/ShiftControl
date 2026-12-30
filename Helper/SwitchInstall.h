#pragma once
#include <CommonCrypto/CommonDigest.h>
#include <spawn.h>
#include <sys/wait.h>
#include "SwitchImage.h"

// launchd always starts the dedicated switcher. Preset numbers live in the
// root-owned rules file, never in the executable path or the argument list.
static const char switchJob[]=
"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
"<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
"<plist version=\"1.0\"><dict>\n"
"<key>Label</key><string>" SWITCH_ID "</string>\n"
"<key>ProgramArguments</key><array><string>" SWITCH_TOOL "</string></array>\n"
"<key>AssociatedBundleIdentifiers</key><array><string>local.shiftcontrol.intel</string></array>\n"
"<key>RunAtLoad</key><true/>\n"
"<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>\n"
"<key>ProcessType</key><string>Background</string>\n"
"</dict></plist>\n";

#ifdef STARTUP_FIXTURE
static bool switchJobControl(bool add);
#else
static bool switchJobControl(bool add) {
    char *start[]={"/bin/launchctl","bootstrap","system",SWITCH_JOB,NULL};
    char *stop[]={"/bin/launchctl","bootout","system/" SWITCH_ID,NULL};
    char *env[]={"PATH=/usr/bin:/bin:/usr/sbin:/sbin","LC_ALL=C",NULL};
    pid_t pid;
    if (posix_spawn(&pid,start[0],NULL,NULL,add?start:stop,env)!=0) return false;
    int status=0;
    pid_t done;
    do {done=waitpid(pid,&status,0);} while (done<0 && errno==EINTR);
    if (done!=pid || !WIFEXITED(status)) return false;
    int code=WEXITSTATUS(status);
    return code==0 || (!add && (code==ESRCH || code==ENOENT));
}
#endif

// Reject unrelated files, symlinks, extra hard links and modified installers.
static bool switchFileEquals(const char *path,const void *bytes,size_t size,mode_t mode) {
    if (!trusted(path,false)) return false;
    int fd=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return false;
    struct stat s;
    bool ok=fstat(fd,&s)==0 && (s.st_mode&07777)==mode && s.st_size==(off_t)size;
    const unsigned char *p=bytes;
    unsigned char buf[4096];
    while (ok && size) {
        ssize_t n=read(fd,buf,size<sizeof(buf)?size:sizeof(buf));
        if (n<0 && errno==EINTR) continue;
        if (n<=0 || memcmp(buf,p,(size_t)n)) {ok=false;break;}
        p+=n;size-=(size_t)n;
    }
    close(fd);
    return ok;
}

static bool trustedSwitchJob(void) {
    return trusted(SWITCH_DIR,true) &&
        switchFileEquals(SWITCH_JOB,switchJob,sizeof(switchJob)-1,0644) &&
        (missing(SWITCH_STATUS) || trusted(SWITCH_STATUS,false)) &&
        (missing(SWITCH_RULES) || trusted(SWITCH_RULES,false));
}

static bool sameSwitchInstallation(void) {
    return trustedSwitchJob() && switchFileEquals(SWITCH_TOOL,switchImage,sizeof(switchImage),0755);
}

// Only an explicit upgrade accepts an earlier signed switch daemon. Pin each
// released file's exact length and SHA-256 together, including its signature.
static bool previousSwitchImage(const char *path) {
    static const struct {
        off_t length;
        unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    } releases[]={
        {54416,{ // 1.6
            0x43,0x88,0xfa,0xc5,0x30,0x4c,0x03,0xf7,0xf5,0xa8,0x12,0xeb,0xe5,0x6c,0x2f,0x5b,
            0x23,0xcf,0x1d,0xbb,0x67,0xc2,0x89,0x16,0xef,0x59,0x7e,0x1e,0xe1,0x52,0x79,0xee
        }},
        {71536,{ // 1.7
            0xb8,0xa5,0x1f,0xa0,0x84,0x44,0x7e,0x1e,0x3c,0xea,0x9b,0x33,0xc8,0xe1,0xe5,0x5e,
            0x8f,0x74,0x80,0xcf,0x76,0x68,0x6b,0x45,0x3b,0xec,0xae,0xe9,0x03,0x4c,0xa9,0xf9
        }},
        {71584,{ // 1.8
            0xa4,0x00,0x91,0x59,0x96,0xb9,0x4d,0xc7,0x3f,0x13,0xa4,0x12,0x56,0xf4,0xa1,0x38,
            0x46,0x28,0x50,0xc2,0x72,0x6e,0xce,0x23,0x2d,0x2a,0x55,0xef,0x4d,0x70,0xba,0xb8
        }},
        {89616,{ // 1.9 beta, published build 12
            0x91,0x80,0x78,0x37,0xd0,0xf7,0x34,0xaf,0x02,0x40,0x9e,0x42,0x31,0x2d,0xcd,0xac,
            0x55,0x4a,0xb9,0xa0,0xfa,0xd5,0x47,0xf1,0x79,0xb9,0xeb,0x10,0xf3,0x74,0x67,0x19
        }},
        {89584,{ // 1.9 beta, published build 14
            0x75,0xb2,0x61,0xd7,0x1b,0x34,0x2f,0xb1,0x2c,0xa7,0x37,0x23,0x4e,0xba,0x82,0xde,
            0x29,0xd6,0xc1,0x6b,0xe7,0x99,0x1b,0x31,0xb0,0x66,0xa9,0xdf,0xa4,0x9e,0xb1,0x2c
        }},
        {89712,{ // 1.9 beta, local build 15
            0x45,0x8f,0x63,0xaf,0x01,0xad,0xe5,0x4c,0x3c,0xb9,0x86,0x65,0x40,0x49,0xd1,0xae,
            0xc9,0xfe,0xa4,0xef,0x65,0x51,0x25,0x0b,0x26,0x8c,0xa5,0x1d,0x9e,0x54,0x62,0xab
        }},
#ifdef STARTUP_FIXTURE
        {35,{
            0xc0,0x66,0x69,0x2a,0x07,0xbc,0xd1,0xd0,0xdc,0xd1,0xa8,0xcd,0x29,0x32,0x75,0x03,
            0x43,0x5f,0xdd,0x4d,0x51,0xc8,0xc5,0x37,0x7e,0xc0,0x18,0x55,0x61,0x98,0x15,0xe9
        }},
        {42,{
            0xe9,0x28,0xe4,0x9b,0x51,0x09,0xc0,0x16,0x56,0x03,0x39,0x05,0x51,0xc8,0xd5,0x70,
            0x76,0x07,0x03,0x9a,0xcc,0x84,0x57,0xc3,0xba,0x5b,0x7d,0xa6,0x78,0x14,0x4f,0x9e
        }},
#endif
    };
    if (!trusted(path,false)) return false;
    int fd=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    if (fd<0) return false;
    struct stat s;
    // Two signed builds can have the same size. Compare the digest against
    // every release of that size instead of trusting the last table entry.
    bool knownSize=false;
    if (fstat(fd,&s)==0 && S_ISREG(s.st_mode) && s.st_uid==FILE_OWNER && s.st_nlink==1 &&
        (s.st_mode&07777)==0755)
        for (size_t i=0;i<sizeof releases/sizeof *releases;i++)
            if (s.st_size==releases[i].length) knownSize=true;
    CC_SHA256_CTX hash;
    unsigned char block[4096],digest[CC_SHA256_DIGEST_LENGTH];
    bool ok=knownSize && CC_SHA256_Init(&hash);
    size_t remaining=ok?(size_t)s.st_size:0;
    while (ok && remaining) {
        ssize_t n=read(fd,block,remaining<sizeof block?remaining:sizeof block);
        if (n<0 && errno==EINTR) continue;
        if (n<=0) {ok=false;break;}
        ok=CC_SHA256_Update(&hash,block,(CC_LONG)n);
        remaining-=(size_t)n;
    }
    close(fd);
    if (!ok || !CC_SHA256_Final(digest,&hash)) return false;
    for (size_t i=0;i<sizeof releases/sizeof *releases;i++)
        if (s.st_size==releases[i].length && !memcmp(digest,releases[i].digest,sizeof digest)) return true;
    return false;
}

static bool startUpgradedSwitch(SwitchRules expected) {
    SwitchRules stored;
    return sameSwitchInstallation() && readRules(&stored) && sameRules(stored,expected) &&
        switchJobControl(true);
}

// Keep both executable images on the same filesystem until launchd accepts
// the replacement. No job, assignment, status or boot file is republished.
#define SWITCH_STAGING SWITCH_TOOL ".upgrade"
static ino_t priorSwitchStatus;
static bool upgradeSwitch(void) {
    if (!switchFilesPresent() || !trusted(SWITCH_LOCK,false)) return false;
    int lock=lockSwitch();
    if (lock<0) return false;
    SwitchRules rules,stored;
    bool ok=false;
    struct stat status;
    priorSwitchStatus=0;
    if (!lstat(SWITCH_STATUS,&status)) priorSwitchStatus=status.st_ino;
    else if (errno!=ENOENT) goto done;
    if (!trustedSwitchJob() || !readRules(&rules)) goto done;
    if (sameSwitchInstallation()) {
        // A stopped job can still have the exact current executable on disk.
        ok=switchJobControl(false) && startUpgradedSwitch(rules);
        goto done;
    }
    if (!previousSwitchImage(SWITCH_TOOL) ||
        !publish(SWITCH_STAGING,switchImage,sizeof(switchImage),0755,false)) goto done;
    if (!switchFileEquals(SWITCH_STAGING,switchImage,sizeof(switchImage),0755) ||
        !switchJobControl(false)) goto cleanup;
    if (renamex_np(SWITCH_STAGING,SWITCH_TOOL,RENAME_SWAP)==0) {
        if (startUpgradedSwitch(rules)) {
            ok=true;
            goto cleanup;
        }
        // Never discard the original if the filesystem refuses rollback.
        if (renamex_np(SWITCH_STAGING,SWITCH_TOOL,RENAME_SWAP)) goto done;
    }
    if (trustedSwitchJob() && previousSwitchImage(SWITCH_TOOL) &&
        readRules(&stored) && sameRules(stored,rules)) switchJobControl(true);
cleanup:
    unlink(SWITCH_STAGING);
done:
    close(lock);
    return ok;
}

static bool replaceSwitchRules(SwitchRules requested) {
    SwitchRules original,check;
    if (!readRules(&original)) return false;
    if (sameRules(original,requested)) return true;
    if (!writeRules(requested)) return false;
    if (readRules(&check) && sameRules(requested,check)) return true;
    // Keep the watcher locked out while rolling back a failed readback.
    writeRules(original);
    return false;
}

static bool installSwitch(SwitchRules requested) {
    if (!missing(SWITCH_DIR)) {
        if (!switchFilesPresent() || !sameSwitchInstallation()) return false;
        int lock=lockSwitch();
        if (lock<0) return false;
        bool ok=replaceSwitchRules(requested);
        close(lock);
        return ok;
    }
    if (!missing(SWITCH_JOB) || !missing(SWITCH_TOOL) || mkdir(SWITCH_DIR,0755)) return false;
    int lock=-1;
    bool tool=false,job=false;
    SwitchRules check;
    if (chmod(SWITCH_DIR,0755) || (lock=lockSwitch())<0 || !writeRules(requested) ||
        !readRules(&check) || !sameRules(requested,check)) goto cleanup;
    tool=publish(SWITCH_TOOL,switchImage,sizeof(switchImage),0755,false);
    if (!tool) goto cleanup;
    job=publish(SWITCH_JOB,switchJob,sizeof(switchJob)-1,0644,false);
    if (!job || !sameSwitchInstallation() || !switchJobControl(true)) goto cleanup;
    close(lock);
    return true;
cleanup:
    if (job) unlink(SWITCH_JOB);
    if (tool) unlink(SWITCH_TOOL);
    unlink(SWITCH_RULES);
    unlink(SWITCH_LOCK);
    if (lock>=0) close(lock);
    rmdir(SWITCH_DIR);
    return false;
}

static bool removeSwitch(void) {
    if (missing(SWITCH_DIR) && missing(SWITCH_TOOL) && missing(SWITCH_JOB)) return true;
    if (!sameSwitchInstallation()) return false;
    int lock=lockSwitch();
    if (lock<0) return false;
    // No files are removed until launchd has unloaded this specific service.
    bool ok=switchJobControl(false) && unlink(SWITCH_JOB)==0 && unlink(SWITCH_TOOL)==0 &&
        (missing(SWITCH_STATUS) || unlink(SWITCH_STATUS)==0) &&
        (missing(SWITCH_RULES) || unlink(SWITCH_RULES)==0) &&
        unlink(SWITCH_LOCK)==0 && rmdir(SWITCH_DIR)==0;
    close(lock);
    return ok;
}
