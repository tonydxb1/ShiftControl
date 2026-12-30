// All installation paths are relative to a fresh scratch directory.
// No launchctl, CPU service or system configuration is used.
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
#error Tests require assertions
#endif
#define STARTUP_FIXTURE

static struct {
    bool denyAdd, denyRemoval, denyCurrent, denySwap;
    bool loaded, denyStatusRead, changeRulesOnStop;
    int adds, removals, syncs, failAt;
} sim;

static int fakeSysctl(const char *key,void *buf,size_t *len,void *update,size_t updateLen) {
    const char boot[]="0984662E-C39B-45EE-9E38-76895797D3B0";
    assert(!strcmp(key,"kern.bootsessionuuid") && !update && !updateLen && *len>=sizeof boot);
    memcpy(buf,boot,sizeof boot);
    *len=sizeof boot;
    return 0;
}
static int fakeSync(int fd) {
    if (++sim.syncs==sim.failAt) {errno=EIO;return -1;}
    return fsync(fd);
}
static int fakeRename(const char *from,const char *to,unsigned flags) {
    if (sim.denySwap && flags==RENAME_SWAP) {errno=EIO;return -1;}
    return renamex_np(from,to,flags);
}
#define sysctlbyname fakeSysctl
#define fsync fakeSync
#define renamex_np fakeRename
#include "../Helper/SwitchStore.h"
static int fakeLstat(const char *path,struct stat *s) {
    if (sim.denyStatusRead && !strcmp(path,SWITCH_STATUS)) {errno=EIO;return -1;}
    return lstat(path,s);
}
#define lstat fakeLstat
#include "../Helper/SwitchInstall.h"
#undef lstat
#undef renamex_np
#undef fsync
#undef sysctlbyname

static const SwitchRules both={{3,220},{1,25}},battery={{2,128},{0,0}},adapter={{0,0},{1,0}};

static bool switchJobControl(bool add) {
    bool current=sameSwitchInstallation();
    assert((current || (trustedSwitchJob() && previousSwitchImage(SWITCH_TOOL))) && lockSwitch()==-1);
    if (add) {
        SwitchRules check;
        assert(!sim.loaded && switchFilesPresent() && readRules(&check));
        sim.adds++;
        sim.loaded=!sim.denyAdd && !(current && sim.denyCurrent);
        return sim.loaded;
    }
    sim.removals++;
    if (sim.denyRemoval) return false;
    sim.loaded=false; // A job already absent also counts as unloaded.
    if (sim.changeRulesOnStop) assert(writeRules(battery));
    return true;
}

static void checkRules(SwitchRules expected) {
    SwitchRules stored;
    assert(readRules(&stored) && sameRules(stored,expected));
}
static void checkMode(const char *path,mode_t mode) {
    struct stat s;
    assert(lstat(path,&s)==0 && s.st_uid==getuid() && (s.st_mode&07777)==mode);
}
static void absent(void) {
    assert(missing(SWITCH_DIR) && missing(SWITCH_JOB) && missing(SWITCH_TOOL) && missing(SWITCH_STAGING));
}
static void lifecycle(void) {
    // Populate and hold a separate boot profile. The switch installer must
    // neither need that lock nor change those files.
    assert(!mkdir(STATE_DIR,0755));
    assert(publish(JOB_TOOL,"restore",7,0755,false) && publish(JOB_PLIST,"job",3,0644,false));
    int boot=lockProfile();
    assert(boot>=0 && saveProfile(uniform(185),8));
    assert(removeSwitch() && installSwitch(both) && sim.adds==1);
    checkMode(SWITCH_DIR,0755);checkMode(SWITCH_LOCK,0600);checkMode(SWITCH_RULES,0644);
    checkMode(SWITCH_JOB,0644);checkMode(SWITCH_TOOL,0755);
    assert(strstr(switchJob,"<key>RunAtLoad</key><true/>"));
    assert(strstr(switchJob,"<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>"));
    assert(strstr(switchJob,"<key>ProgramArguments</key><array><string>" SWITCH_TOOL "</string></array>"));
    assert(!strstr(switchJob,"StartInterval") && !strstr(switchJob,"/bin/"));
    checkRules(both);
    assert(publish(SWITCH_STATUS,"test",4,0644,false));
    int lock=lockSwitch();
    assert(lock>=0 && !installSwitch(battery) && !removeSwitch());
    close(lock);
    checkRules(both);
    int original=open(SWITCH_RULES,O_RDONLY|O_NOFOLLOW);
    struct stat prev,next;
    assert(original>=0 && !fstat(original,&prev));
    assert(installSwitch(battery) && installSwitch(battery));
    checkRules(battery);
    assert(!stat(SWITCH_RULES,&next) && prev.st_ino!=next.st_ino);
    close(original);
    assert(installSwitch(adapter));
    checkRules(adapter);
    assert(sim.adds==1 && sim.removals==0);
    assert(removeSwitch() && removeSwitch() && sim.removals==1);
    absent();
    SavedEPP saved;
    assert(startupFilesPresent() && loadProfile(&saved) && saved.revision==8);
    assert(equalValues(saved.levels,uniform(185)) && lockProfile()==-1);
    close(boot);
    assert(!unlink(STATE_FILE) && !unlink(LOCK_FILE) && !rmdir(STATE_DIR));
    assert(!unlink(JOB_TOOL) && !unlink(JOB_PLIST));
}

static void rollback(void) {
    const SwitchRules invalid[]={{{0,0},{0,0}},{{4,0},{1,2}},{{0,3},{1,2}},{{2,0},{2,1}}};
    for (size_t i=0;i<sizeof invalid/sizeof *invalid;i++) {
        assert(!installSwitch(invalid[i]));absent();
    }
    for (int i=1;i<=3;i++) {
        sim.syncs=0;sim.failAt=i;
        assert(!installSwitch(both) && sim.adds==0);absent();
    }
    sim.failAt=0;sim.denyAdd=true;
    assert(!installSwitch(both) && sim.adds==1);absent();
    sim.denyAdd=false;
    assert(installSwitch(both));
    sim.failAt=sim.syncs+1;
    assert(!installSwitch(battery));
    checkRules(both);
    assert(!installSwitch(invalid[0]));
    checkRules(both);
    sim.denyRemoval=true;
    assert(!removeSwitch() && sameSwitchInstallation() && sim.removals==1);
    checkRules(both);
    sim.denyRemoval=false;
    assert(removeSwitch() && sim.removals==2);absent();
}

static void collisions(void) {
    const char *paths[]={SWITCH_TOOL,SWITCH_JOB,SWITCH_DIR};
    for (size_t i=0;i<sizeof paths/sizeof *paths;i++) {
        assert(publish(paths[i],"existing",8,0644,false));
        assert(!installSwitch(both) && !removeSwitch());
        assert(switchFileEquals(paths[i],"existing",8,0644) && !unlink(paths[i]));
        assert(!symlink("missing-file",paths[i]));
        assert(!installSwitch(both) && !removeSwitch() && !unlink(paths[i]));
    }
    assert(!mkdir(SWITCH_DIR,0755) && !installSwitch(both) && !removeSwitch());
    assert(!rmdir(SWITCH_DIR) && sim.adds==0 && sim.removals==0);
}

static void tampering(void) {
    assert(installSwitch(both));
    assert(!chmod(SWITCH_DIR,0777) && !installSwitch(adapter) && !removeSwitch());
    assert(!chmod(SWITCH_DIR,0755));
    assert(!chmod(SWITCH_TOOL,0777) && !installSwitch(adapter) && !removeSwitch());
    assert(!chmod(SWITCH_TOOL,0755));
    assert(publish(SWITCH_JOB,"other",5,0644,true) && !installSwitch(adapter) && !removeSwitch());
    assert(publish(SWITCH_JOB,switchJob,sizeof(switchJob)-1,0644,true));
    assert(publish(SWITCH_TOOL,"other",5,0755,true) && !installSwitch(adapter) && !removeSwitch());
    assert(publish(SWITCH_TOOL,switchImage,sizeof(switchImage),0755,true));
    assert(!link(SWITCH_RULES,"extra") && !installSwitch(adapter) && !removeSwitch() && !unlink("extra"));
    assert(!symlink("rules",SWITCH_STATUS) && !installSwitch(adapter) && !removeSwitch() &&
           !upgradeSwitch() && !unlink(SWITCH_STATUS));
    assert(!unlink(SWITCH_LOCK) && !symlink("rules",SWITCH_LOCK));
    assert(!installSwitch(adapter) && !removeSwitch() && !unlink(SWITCH_LOCK));
    checkRules(both);
    assert(publish(SWITCH_RULES,"invalid",7,0644,true) && !installSwitch(adapter) && !upgradeSwitch());
    assert(sim.removals==0 && removeSwitch());
}

static ino_t inode(const char *path) {
    struct stat s;
    assert(lstat(path,&s)==0);
    return s.st_ino;
}

static void upgrade(const char *legacy,size_t length) {
    assert(!upgradeSwitch());
    assert(installSwitch(both) && sim.adds==1);
    assert(publish(SWITCH_STATUS,"status",6,0644,false));
    ino_t job=inode(SWITCH_JOB),rules=inode(SWITCH_RULES),status=inode(SWITCH_STATUS),lock=inode(SWITCH_LOCK);
    char bad[length];
    memcpy(bad,legacy,sizeof bad);
    bad[7]^=1;
    assert(publish(SWITCH_TOOL,bad,sizeof bad,0755,true) && !upgradeSwitch());
    assert(publish(SWITCH_TOOL,legacy,length+1,0755,true) && !upgradeSwitch());
    assert(publish(SWITCH_TOOL,legacy,length,0755,true) && previousSwitchImage(SWITCH_TOOL));
    assert(!installSwitch(adapter) && !removeSwitch()); // only upgrade may accept an earlier release
    ino_t original=inode(SWITCH_TOOL);
    assert(!chmod(SWITCH_TOOL,0777) && !upgradeSwitch() && !chmod(SWITCH_TOOL,0755));
    assert(!link(SWITCH_TOOL,"extra") && !upgradeSwitch() && !unlink("extra"));
    assert(!chmod(SWITCH_JOB,0600) && !upgradeSwitch() && !chmod(SWITCH_JOB,0644));
    int busy=lockSwitch();
    assert(busy>=0 && !upgradeSwitch());
    close(busy);
    assert(publish(SWITCH_STAGING,"other",5,0755,false) && !upgradeSwitch());
    assert(switchFileEquals(SWITCH_STAGING,"other",5,0755) && !unlink(SWITCH_STAGING));
    sim.failAt=sim.syncs+1;
    assert(!upgradeSwitch() && missing(SWITCH_STAGING));
    assert(sim.removals==0 && sim.adds==1 && inode(SWITCH_TOOL)==original);

    sim.denyRemoval=true;
    assert(!upgradeSwitch() && sim.removals==1 && sim.adds==1 && missing(SWITCH_STAGING));
    sim.denyRemoval=false;
    sim.denySwap=true;
    assert(!upgradeSwitch() && sim.removals==2 && sim.adds==2 && missing(SWITCH_STAGING));
    sim.denySwap=false;
    sim.denyCurrent=true;
    assert(!upgradeSwitch() && sim.removals==3 && sim.adds==4 && missing(SWITCH_STAGING));
    assert(sim.loaded && previousSwitchImage(SWITCH_TOOL) && inode(SWITCH_TOOL)==original);
    sim.denyCurrent=false;
    assert(upgradeSwitch() && sameSwitchInstallation() && missing(SWITCH_STAGING));
    assert(sim.loaded && sim.removals==4 && sim.adds==5 && priorSwitchStatus==status);
    assert(inode(SWITCH_JOB)==job && inode(SWITCH_RULES)==rules && inode(SWITCH_STATUS)==status && inode(SWITCH_LOCK)==lock);
    assert(switchFileEquals(SWITCH_STATUS,"status",6,0644));
    checkRules(both);
    assert(missing(STATE_DIR) && missing(JOB_PLIST) && missing(JOB_TOOL));
    assert(installSwitch(adapter) && removeSwitch());
}

static void upgrade16(void) {
    const char previous[]="ShiftControl switch v1.6 test image";
    upgrade(previous,sizeof(previous)-1);
}
static void upgrade17(void) {
    const char previous[]="ShiftControl switch v1.7 signed test image";
    upgrade(previous,sizeof(previous)-1);
}
// Optional signed image taken from an earlier public package. Test it as
// binary data only. All launchd operations are intercepted by the fixture.
static char earlier[256*1024+1];
static size_t earlierLength;
static void upgradeBinary(void) {upgrade(earlier,earlierLength);}

static void repair(void) {
    assert(installSwitch(both) && sim.loaded);
    ino_t job=inode(SWITCH_JOB),tool=inode(SWITCH_TOOL),rules=inode(SWITCH_RULES),lock=inode(SWITCH_LOCK);
    sim.denyStatusRead=true;
    assert(!upgradeSwitch() && sim.loaded && sim.removals==0);
    sim.denyStatusRead=false;
    sim.loaded=false;
    assert(upgradeSwitch() && sim.loaded && !priorSwitchStatus && missing(SWITCH_STATUS));
    assert(sim.removals==1 && sim.adds==2 && missing(SWITCH_STAGING));
    assert(publishStatus(true,ON_BATTERY,both.battery,19));
    ino_t status=inode(SWITCH_STATUS);
    sim.denyRemoval=true;
    assert(!upgradeSwitch() && sim.loaded && sim.removals==2 && sim.adds==2);
    sim.denyRemoval=false;
    sim.denyAdd=true;
    assert(!upgradeSwitch() && !sim.loaded && sim.removals==3 && sim.adds==3);
    sim.denyAdd=false;
    assert(upgradeSwitch() && sim.loaded && sim.removals==4 && sim.adds==4);
    assert(priorSwitchStatus==status && inode(SWITCH_STATUS)==status);
    assert(statusMatches(true,ON_BATTERY,both.battery,19));
    assert(inode(SWITCH_TOOL)==tool && inode(SWITCH_JOB)==job && inode(SWITCH_RULES)==rules && inode(SWITCH_LOCK)==lock);
    checkRules(both);
    // An unexpected rule change while booting out must prevent a restart.
    sim.changeRulesOnStop=true;
    assert(!upgradeSwitch() && !sim.loaded && sim.removals==5 && sim.adds==4);
    sim.changeRulesOnStop=false;
    checkRules(battery);
    assert(removeSwitch());
}

int main(int argc,char **argv) {
    (void)matches;
    assert(geteuid()!=0 && !strcmp(SWITCH_DIR,"./switch-state") &&
        !strcmp(SWITCH_JOB,"./switch.plist") && !strcmp(SWITCH_TOOL,"./switch"));
    assert(switchFileEquals("Build/ShiftSwitch",switchImage,sizeof(switchImage),0755));
    int cwd=open(".",O_RDONLY|O_DIRECTORY);assert(cwd>=0);
    assert(argc==1 || argc==2);
    if (argc==2) {
        FILE *input=fopen(argv[1],"rb"); assert(input);
        earlierLength=fread(earlier,1,sizeof(earlier),input);
        assert(earlierLength>=8 && earlierLength<sizeof(earlier) && feof(input) && !fclose(input));
    }
    void (*tests[])(void)={lifecycle,rollback,collisions,tampering,upgrade16,upgrade17,repair,upgradeBinary};
    for (size_t i=0;i<sizeof tests/sizeof *tests;i++) {
        if (tests[i]==upgradeBinary && !earlierLength) continue;
        char path[]="Build/SwitchInstallTests.XXXXXXXX";
        assert(mkdtemp(path) && !chdir(path));
        memset(&sim,0,sizeof sim);
        tests[i]();absent();
        DIR *dir=opendir(".");assert(dir);
        struct dirent *entry;
        while ((entry=readdir(dir))) assert(!strcmp(entry->d_name,".") || !strcmp(entry->d_name,".."));
        assert(!closedir(dir) && !fchdir(cwd) && !rmdir(path));
    }
    close(cwd);
    if (earlierLength) printf("Passed simulated upgrade of a %zu-byte released switch daemon.\n",earlierLength);
    puts("Passed offline switch install, 1.6 and 1.7 upgrades, restart repair, signed bytes, rule updates, boot isolation, collisions, rollback and removal.");
    return 0;
}
