#pragma once
#include <stdlib.h>
#include <sys/file.h>
#include <uuid/uuid.h>
#include <limits.h>

#define JOB_ID "local.shiftcontrol.intel.restore"
#ifdef STARTUP_FIXTURE
// Unit tests operate in a disposable directory and never use the production paths.
#define STATE_DIR "./state"
#define JOB_PLIST "./job.plist"
#define JOB_TOOL "./restore"
#define FILE_OWNER getuid()
#else
#define STATE_DIR "/private/var/db/local.shiftcontrol.intel"
#define JOB_PLIST "/Library/LaunchDaemons/" JOB_ID ".plist"
#define JOB_TOOL "/Library/PrivilegedHelperTools/" JOB_ID
#define FILE_OWNER 0
#endif
#define STATE_FILE STATE_DIR "/profile"
#define LOCK_FILE STATE_DIR "/lock"
typedef struct { char boot[37]; Values levels; int revision; } SavedEPP;

static bool trusted(const char *path, bool directory) {
    struct stat s;
    return lstat(path,&s)==0 && s.st_uid==FILE_OWNER && !(s.st_mode&0022) &&
        (directory ? S_ISDIR(s.st_mode) : (S_ISREG(s.st_mode) && s.st_nlink==1));
}
static bool missing(const char *path) {
    struct stat s;
    return lstat(path,&s)<0 && errno==ENOENT;
}
// Lock before reading the saved request and keep it through verification and commit.
static int lockProfile(void) {
    if (!trusted(STATE_DIR,true)) return -1;
    int fd=open(LOCK_FILE,O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0600);
    if (fd<0) return -1;
    if (!trusted(LOCK_FILE,false) || flock(fd,LOCK_EX|LOCK_NB)<0) {close(fd);return -1;}
    return fd;
}
static bool startupFilesPresent(void) {
    return trusted(STATE_DIR,true) && trusted(JOB_TOOL,false) && trusted(JOB_PLIST,false);
}
// Publish a full file from the same directory. New installs never replace an existing file.
static bool publish(const char *path,const void *bytes,size_t count,mode_t mode,bool replace) {
    char tmp[PATH_MAX];
    if (snprintf(tmp,sizeof(tmp),"%s.XXXXXXXX",path)>=(int)sizeof(tmp)) return false;
    int fd=mkstemp(tmp);
    if (fd<0) return false;
    bool ok=true;
    const unsigned char *p=bytes;
    while (count>0) {
        ssize_t n=write(fd,p,count);
        if (n<0 && errno==EINTR) continue;
        if (n<=0) {ok=false;break;}
        p+=n;count-=(size_t)n;
    }
#ifndef STARTUP_FIXTURE
    if (ok) ok=fchown(fd,0,0)==0;
#endif
    if (ok) ok=fchmod(fd,mode)==0 && fsync(fd)==0;
    if (close(fd)!=0) ok=false;
    if (ok && replace) ok=rename(tmp,path)==0;
    else if (ok) ok=renamex_np(tmp,path,RENAME_EXCL)==0;
    if (!ok) unlink(tmp);
    return ok;
}
static bool bootID(char id[37]) {
    size_t size=37;
    uuid_t uuid;
    memset(id,0,37);
    return sysctlbyname("kern.bootsessionuuid",id,&size,NULL,0)==0 && id[36]==0 && uuid_parse(id,uuid)==0;
}
static int encodeProfile(char *out,size_t cap,const SavedEPP *p) {
    const uint8_t *q=p->levels.qos;
    return snprintf(out,cap,"SC1 %s EPP %u %u %u %u %u %u %u %u %d\n",p->boot,p->levels.base,
        q[0],q[1],q[2],q[3],q[4],q[5],q[6],p->revision);
}
static bool saveProfile(Values v,int revision) {
    SavedEPP data={.levels=v,.revision=revision};
    if (revision<=0 || !bootID(data.boot) || !trusted(STATE_DIR,true) ||
        (!missing(STATE_FILE) && !trusted(STATE_FILE,false))) return false;
    char out[128];
    int n=encodeProfile(out,sizeof(out),&data);
    return n>0 && n<(int)sizeof(out) && publish(STATE_FILE,out,(size_t)n,0644,true);
}
static bool decodeProfile(const char *input,size_t length,SavedEPP *out) {
    if (!length || length>=128 || input[length-1]!='\n' || memchr(input,0,length)) return false;
    char line[128];
    memcpy(line,input,length);
    line[length-1]=0;
    char *rest=line;
    char *version=strsep(&rest," "), *boot=strsep(&rest," "), *key=strsep(&rest," ");
    uuid_t parsed;
    if (!version || strcmp(version,"SC1") || !boot || strlen(boot)!=36 || uuid_parse(boot,parsed) ||
        !key || strcmp(key,"EPP")) return false;
    SavedEPP result={0};
    memcpy(result.boot,boot,37);
    for (int i=0;i<8;i++) {
        char *token=strsep(&rest," ");
        if (!parseNumber(token,i==0?&result.levels.base:&result.levels.qos[i-1])) return false;
    }
    if (!rest || !*rest) return false;
    char *tail=NULL;
    long rev=strtol(rest,&tail,10);
    if (*tail || rev<1 || rev>INT_MAX) return false;
    result.revision=(int)rev;
    char normalized[128];
    if (encodeProfile(normalized,sizeof(normalized),&result)!=(int)length || memcmp(input,normalized,length)) return false;
    *out=result;
    return true;
}
static bool loadProfile(SavedEPP *saved) {
    if (!trusted(STATE_DIR,true) || !trusted(STATE_FILE,false)) return false;
    int fd=open(STATE_FILE,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return false;
    char buf[128];
    ssize_t n=read(fd,buf,sizeof(buf));
    close(fd);
    return n>0 && decodeProfile(buf,(size_t)n,saved);
}
