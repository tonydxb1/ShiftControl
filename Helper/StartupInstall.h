#pragma once
#include <spawn.h>
#include <sys/wait.h>
#include "BootImage.h"

// launchd executes only the embedded, signed restore executable. There are no
// arguments from the login account, no KeepAlive, timer, IPC endpoint or shell.
static const char launchJob[]=
"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
"<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
"<plist version=\"1.0\"><dict>\n"
"<key>Label</key><string>" JOB_ID "</string>\n"
"<key>ProgramArguments</key><array><string>" JOB_TOOL "</string></array>\n"
"<key>AssociatedBundleIdentifiers</key><array><string>local.shiftcontrol.intel</string></array>\n"
"<key>RunAtLoad</key><true/>\n"
"<key>ProcessType</key><string>Background</string>\n"
"</dict></plist>\n";

#ifndef STARTUP_FIXTURE
static bool launchJobControl(bool add) {
    char *args[]={"/bin/launchctl",add?"bootstrap":"bootout","system",JOB_PLIST,NULL};
    char *env[]={"PATH=/usr/bin:/bin:/usr/sbin:/sbin","LC_ALL=C",NULL};
    pid_t pid;
    if (posix_spawn(&pid,args[0],NULL,NULL,args,env)!=0) return false;
    int status=0;
    pid_t done;
    do {done=waitpid(pid,&status,0);} while (done<0 && errno==EINTR);
    // ESRCH/ENOENT indicate that a job being removed is already unloaded.
    if (done!=pid || !WIFEXITED(status)) return false;
    int code=WEXITSTATUS(status);
    return code==0 || (!add && (code==ESRCH || code==ENOENT));
}
#else
static bool launchJobControl(bool add);
#endif
static bool sameJob(void) {
    if (!trusted(JOB_PLIST,false)) return false;
    int fd=open(JOB_PLIST,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return false;
    char data[sizeof(launchJob)];
    ssize_t n=read(fd,data,sizeof(data));
    close(fd);
    return n==(ssize_t)sizeof(launchJob)-1 && !memcmp(data,launchJob,(size_t)n);
}
static bool activateStartup(Values live,int revision) {
    if (!missing(JOB_PLIST) || !missing(JOB_TOOL) || !missing(STATE_DIR)) return false;
    if (mkdir(STATE_DIR,0755)) return false;
    int lock=-1;
    bool tool=false,job=false;
    if (chmod(STATE_DIR,0755)!=0 || (lock=lockProfile())<0 || !saveProfile(live,revision)) goto cleanup;
    SavedEPP saved;
    if (!loadProfile(&saved) || !equalValues(saved.levels,live) || saved.revision!=revision) goto cleanup;
    tool=publish(JOB_TOOL,restoreImage,sizeof(restoreImage),0755,false);
    if (!tool) goto cleanup;
    job=publish(JOB_PLIST,launchJob,sizeof(launchJob)-1,0644,false);
    if (!job || !sameJob() || !launchJobControl(true)) goto cleanup;
    close(lock);
    return true;
cleanup:
    if (job) unlink(JOB_PLIST);
    if (tool) unlink(JOB_TOOL);
    unlink(STATE_FILE);
    unlink(LOCK_FILE);
    if (lock>=0) close(lock);
    rmdir(STATE_DIR);
    return false;
}
static bool removeStartup(void) {
    if (missing(STATE_DIR) && missing(JOB_PLIST) && missing(JOB_TOOL)) return true;
    if (!trusted(STATE_DIR,true) || (!missing(JOB_PLIST) && !sameJob()) ||
        (!missing(JOB_TOOL) && !trusted(JOB_TOOL,false))) return false;
    int lock=lockProfile();
    if (lock<0) return false;
    bool ok=missing(JOB_PLIST) || (launchJobControl(false) && unlink(JOB_PLIST)==0);
    if (ok) ok=missing(JOB_TOOL) || unlink(JOB_TOOL)==0;
    if (ok) ok=missing(STATE_FILE) || unlink(STATE_FILE)==0;
    if (ok) ok=unlink(LOCK_FILE)==0 && rmdir(STATE_DIR)==0;
    close(lock);
    return ok;
}
