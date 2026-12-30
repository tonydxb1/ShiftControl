// Offline only. All generated files live in disposable Build/ directories.
// No launchctl, system settings, boot ID or CPU device is accessed.
#include <assert.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>
#include "../Helper/Policy.h"
#ifdef NDEBUG
#error Startup tests require assertions
#endif
#define STARTUP_FIXTURE
static const Values factory={128,{128,0,128,128,128,128,128}};
#define BOOT "933711BE-F751-4162-BCAE-E9775B835A19"
#define PREFIX "SC1 " BOOT " EPP "
static struct {
    const char *boot;
    bool denyAdd, denyRemove;
    int adds, removes, syncs, failAt;
} sim;

static int fakeSysctl(const char *key,void *buf,size_t *len,void *update,size_t updateLen) {
    assert(!strcmp(key,"kern.bootsessionuuid") && !update && !updateLen);
    if (!sim.boot) return -1;
    assert(*len>strlen(sim.boot));
    *len=strlen(sim.boot)+1;
    memcpy(buf,sim.boot,*len);
    return 0;
}
static int fakeSync(int fd) {
    if (++sim.syncs==sim.failAt) {errno=EIO;return -1;}
    return fsync(fd);
}
#define sysctlbyname fakeSysctl
#define fsync fakeSync
#include "../Helper/StartupStore.h"
#include "../Helper/StartupInstall.h"
#undef fsync
#undef sysctlbyname

static void checkMode(const char *path,mode_t mode) {
    struct stat s;
    assert(lstat(path,&s)==0 && s.st_uid==getuid() && (s.st_mode&07777)==mode);
}
static void checkContents(const char *path,const void *expected,size_t size) {
    FILE *f=fopen(path,"rb"); assert(f);
    unsigned char *data=malloc(size); assert(data);
    assert(fread(data,1,size,f)==size && fgetc(f)==EOF && !ferror(f));
    assert(!memcmp(expected,data,size));
    free(data); assert(fclose(f)==0);
}
static void checkProfile(Values v,int rev) {
    SavedEPP s;
    assert(loadProfile(&s) && s.revision==rev && equalValues(v,s.levels) && !strcmp(sim.boot,s.boot));
}
static bool launchJobControl(bool add) {
    // The full bundle must exist before registering and while unregistering.
    assert(startupFilesPresent() && sameJob());
    checkContents(JOB_TOOL,restoreImage,sizeof restoreImage);
    checkContents(JOB_PLIST,launchJob,sizeof launchJob-1);
    if (add) {
        sim.adds++;
        SavedEPP saved;
        assert(loadProfile(&saved));
        return !sim.denyAdd;
    }
    sim.removes++;
    return !sim.denyRemove;
}
static void clean(void) {
    assert(missing(STATE_DIR) && missing(JOB_TOOL) && missing(JOB_PLIST));
    DIR *d=opendir("."); assert(d);
    struct dirent *entry;
    while ((entry=readdir(d))) assert(!strcmp(entry->d_name,".") || !strcmp(entry->d_name,".."));
    assert(!closedir(d));
}
static void decoding(void) {
    SavedEPP s;
    static const char *bad[]={
        "", "\n","SC1\n","SC1 " BOOT "\n","SC1 invalid EPP 0 0 0 0 0 0 0 0 2\n",
        "SC2 " BOOT " EPP 0 0 0 0 0 0 0 0 2\n","SC1 " BOOT " OTHER 0 0 0 0 0 0 0 0 2\n",
        PREFIX "0 0 0 0\n",PREFIX "0 0 0 0 0 0 0 0\n",PREFIX "0 0 0 0 0 0 0 0 2",
        PREFIX "0 0 0 0 0 0 0 0 2\nextra\n",PREFIX "0 0 0 0 0 0 0 0 2 3\n",
        PREFIX "00 0 0 0 0 0 0 0 2\n",PREFIX "0 0 0 0 0 0 256 0 2\n",
        PREFIX "-1 0 0 0 0 0 0 0 2\n",PREFIX "0 0 0 0 0 0 0 0 0\n",
        PREFIX "0 0 0 0 0 0 0 0 2147483648\n",PREFIX "0 0 0 0 0 0 0 0 +2\n",
        PREFIX "0 0 0 0 0 0 0 0 02\n",PREFIX "0 0 0 0 0 0 0 0  2\n"
    };
    for (size_t i=0;i<sizeof bad/sizeof *bad;i++) assert(!decodeProfile(bad[i],strlen(bad[i]),&s));
    char embedded[]=PREFIX "0 0 0 0 0 0 0 0 2\0x\n";
    assert(!decodeProfile(embedded,sizeof embedded-1,&s));
    char longLine[128]; memset(longLine,' ',sizeof longLine); longLine[127]='\n';
    assert(!decodeProfile(longLine,sizeof longLine,&s));
    for (int i=0;i<256;i++) {
        char buf[128];
        SavedEPP input={.boot=BOOT,.levels=uniform(i),.revision=INT_MAX-i};
        int n=encodeProfile(buf,sizeof buf,&input);
        assert(n>0 && n<128 && decodeProfile(buf,n,&s));
        assert(s.revision==input.revision && equalValues(s.levels,input.levels));
    }
}
static void creation(void) {
    const Values mixed={0,{1,2,50,100,150,200,255}};
    assert(!startupFilesPresent() && lockProfile()==-1 && removeStartup());
    assert(activateStartup(mixed,9) && sim.adds==1);
    assert(!activateStartup(factory,10) && sim.adds==1);
    checkProfile(mixed,9);
    checkMode(STATE_DIR,0755);checkMode(STATE_FILE,0644);checkMode(LOCK_FILE,0600);
    checkMode(JOB_TOOL,0755);checkMode(JOB_PLIST,0644);
    assert(strstr(launchJob,"<key>RunAtLoad</key><true/>"));
    assert(strstr(launchJob,"<key>ProgramArguments</key><array><string>" JOB_TOOL "</string></array>"));
    assert(!strstr(launchJob,"KeepAlive") && !strstr(launchJob,"StartInterval"));
    int lock=lockProfile(); assert(lock>=0);
    assert(lockProfile()==-1 && !removeStartup() && sim.removes==0);
    close(lock);
    assert(removeStartup() && sim.removes==1 && removeStartup() && sim.removes==1);
    clean();
}
static void saves(void) {
    assert(activateStartup(factory,1));
    int fd=open(STATE_FILE,O_RDONLY|O_NOFOLLOW); assert(fd>=0);
    struct stat old,new; assert(!fstat(fd,&old));
    assert(saveProfile(uniform(128),2)); checkProfile(uniform(128),2);
    assert(stat(STATE_FILE,&new)==0 && new.st_ino!=old.st_ino);
    char stale[128]; SavedEPP snapshot;
    ssize_t n=read(fd,stale,sizeof stale);
    assert(n>0 && decodeProfile(stale,n,&snapshot) && equalValues(snapshot.levels,factory));
    close(fd);
    assert(!saveProfile(factory,0) && !saveProfile(factory,-1));
    sim.failAt=sim.syncs+1;
    assert(!saveProfile(factory,3));
    sim.boot="bad";assert(!saveProfile(factory,4));
    sim.boot=NULL;assert(!saveProfile(factory,5));
    sim.boot=BOOT;
    checkProfile(uniform(128),2);
    assert(saveProfile(uniform(255),6));checkProfile(uniform(255),6);
    assert(saveProfile(uniform(0),7));checkProfile(uniform(0),7);
    assert(removeStartup());clean();
}
static void collisions(void) {
    const char *paths[]={JOB_TOOL,JOB_PLIST,STATE_DIR};
    for (int i=0;i<3;i++) {
        assert(publish(paths[i],"existing",8,0644,false));
        assert(!publish(paths[i],"new",3,0644,false));
        assert(!activateStartup(factory,1) && !removeStartup());
        checkContents(paths[i],"existing",8);assert(!unlink(paths[i]));
        assert(!symlink("missing-file",paths[i]));
        assert(!activateStartup(factory,1) && !removeStartup());
        assert(!unlink(paths[i]));clean();
    }
    assert(!mkdir(STATE_DIR,0755) && !activateStartup(factory,1));
    assert(!rmdir(STATE_DIR) && sim.adds==0 && sim.removes==0);
    clean();
}
static void tampering(void) {
    assert(activateStartup(factory,1));
    SavedEPP s;
    assert(!chmod(STATE_DIR,0775) && !startupFilesPresent() && !loadProfile(&s) && !saveProfile(factory,1));
    assert(!chmod(STATE_DIR,0755));
    assert(!chmod(JOB_TOOL,0777) && !startupFilesPresent() && !removeStartup());
    assert(!chmod(JOB_TOOL,0755));
    assert(!chmod(JOB_PLIST,0664) && !startupFilesPresent() && !removeStartup());
    assert(!chmod(JOB_PLIST,0644));
    assert(publish(JOB_PLIST,"different",9,0644,true) && !sameJob() && !removeStartup());
    checkContents(JOB_PLIST,"different",9); assert(sim.removes==0);
    assert(publish(JOB_PLIST,launchJob,sizeof launchJob-1,0644,true));
    assert(!chmod(STATE_FILE,0666) && !loadProfile(&s) && !saveProfile(factory,2));
    assert(!chmod(STATE_FILE,0644));
    assert(!link(STATE_FILE,"other") && !loadProfile(&s) && !saveProfile(factory,2));
    assert(!unlink("other"));
    assert(!rename(STATE_FILE,"safe") && !symlink("../safe",STATE_FILE));
    assert(!loadProfile(&s) && !saveProfile(uniform(0),2));
    assert(!unlink(STATE_FILE) && !rename("safe",STATE_FILE));
    checkProfile(factory,1);
    assert(!unlink(LOCK_FILE) && !symlink("./profile",LOCK_FILE) && lockProfile()<0);
    assert(!unlink(LOCK_FILE));
    assert(publish(STATE_FILE,"bad",3,0644,true) && !loadProfile(&s));
    assert(removeStartup());clean();
}
static void rollback(void) {
    assert(!activateStartup(factory,0));clean();
    for (int i=1;i<=3;i++) {
        sim.syncs=0;sim.failAt=i;
        assert(!activateStartup(factory,1) && sim.adds==0);
        clean();
    }
    sim.failAt=0;sim.denyAdd=true;
    assert(!activateStartup(factory,1) && sim.adds==1);clean();
    sim.denyAdd=false;sim.denyRemove=true;
    assert(activateStartup(uniform(180),4) && !removeStartup() && sim.removes==1);
    checkProfile(uniform(180),4);assert(sameJob());
    sim.denyRemove=false;
    assert(removeStartup() && sim.removes==2);
    clean();
}
int main(void) {
    (void)matches;
    assert(geteuid()!=0);
    assert(!strcmp(STATE_DIR,"./state") && !strcmp(JOB_TOOL,"./restore") && !strcmp(JOB_PLIST,"./job.plist"));
    checkContents("Build/ShiftRestore",restoreImage,sizeof restoreImage);
    int cwd=open(".",O_RDONLY|O_DIRECTORY);assert(cwd>=0);
    void (*tests[])(void)={decoding,creation,saves,collisions,tampering,rollback};
    for (size_t i=0;i<sizeof tests/sizeof *tests;i++) {
        char folder[]="Build/StartupTests.XXXXXXXX";
        assert(mkdtemp(folder) && chdir(folder)==0);
        memset(&sim,0,sizeof sim);sim.boot=BOOT;
        tests[i]();clean();
        assert(fchdir(cwd)==0 && rmdir(folder)==0);
    }
    close(cwd);
    puts("Passed offline startup parsing, file modes, lock contention, embedded image, atomic saves, collisions, tampering, rollback and removal.");
}
