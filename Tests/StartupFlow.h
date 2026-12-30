// Reuse the in-memory XCPM device in TransactionTests with either release entry
// point and a scratch profile. This code never starts launchd or touches /Library.
static void startupFlow(void) {
    assert(geteuid()!=0 && !strcmp(STATE_DIR,"./state"));
    int cwd=open(".",O_RDONLY|O_DIRECTORY);assert(cwd>=0);
    char folder[]="Build/StartupFlow.XXXXXXXX";
    assert(mkdtemp(folder) && chdir(folder)==0);
    SavedEPP s;
    reset();
    session="70697EC8-CA64-4E6F-A965-A996A42714AA";
#ifdef SHIFT_BOOT_ONLY
    assert(!mkdir(STATE_DIR,0755));
    assert(publish(JOB_TOOL,"fixture",7,0755,false));
    assert(publish(JOB_PLIST,"fixture",7,0644,false));
    assert(saveProfile(uniform(185),7));
    // Installer registration must do nothing on the current boot.
    assert(run("program",NULL) && !device.opens);
    session="69F77340-9D8F-4F29-9756-853A9992C908";
    assert(!run("program","200") && !device.opens);
    device.unprivileged=true;
    assert(!run("program",NULL) && !device.opens);
    device.unprivileged=false;
    unsupportedBuild=true;
    assert(!run("program",NULL) && !device.opens);
    unsupportedBuild=false;
    waits=3;
    assert(run("program",NULL) && waits==0);
    assert(device.writes==1 && device.live.vars[eppIndex].number==185);
    for (int j=0;j<7;j++) assert(device.live.classes[j].epp==185);
    assert(loadProfile(&s) && !strcmp(s.boot,session) && s.revision==2);
    assert(run("program",NULL) && device.writes==1);
    // Disabled or unreadable settings never reach a hardware write.
    assert(publish(STATE_FILE,"broken",6,0644,true));
    assert(!run("program",NULL) && device.writes==1);
    assert(saveProfile(factory,4));
    session="79F77340-9D8F-4F29-9756-853A9992C908";
    assert(run("program",NULL) && device.writes==2);
    Values actual={0};
    assert(!inspect(&device.live,&actual) && equalValues(factory,actual));
    // A failed readback rolls back and never marks this boot as verified.
    reset();
    assert(saveProfile(uniform(255),7));
    session="89F77340-9D8F-4F29-9756-853A9992C908";
    device.partialWrite=true;
    assert(!run("program",NULL));
    assert(device.writes==2 && !memcmp(&device.live,&stock,sizeof(stock)));
    assert(loadProfile(&s) && strcmp(s.boot,session) && s.levels.base==255);
    for (unsigned phase=2;phase<=5;phase++) {
        reset(); device.changeOverrideAt=phase;
        assert(!run("program",NULL) && device.override && !device.out[0]);
        assert(device.writes==(phase==2?0u:1u));
        assert(loadProfile(&s) && strcmp(s.boot,session) && s.levels.base==255 && s.revision==7);
    }
    waits=100;
    reset();
    assert(!run("program",NULL) && !device.opens && waits==70);
    assert(!unlink(STATE_FILE) && !unlink(LOCK_FILE) && !unlink(JOB_TOOL) && !unlink(JOB_PLIST));
    assert(!rmdir(STATE_DIR));
#else
    device.changeOverrideAt=2;
    assert(!run("startup-on",NULL) && device.override && !device.writes && missing(STATE_DIR));
    reset();
    device.overrideAtRegistration=true;
    assert(!run("startup-on",NULL) && device.override && !device.out[0] && strstr(device.err,"installed"));
    assert(!device.writes && loadProfile(&s) && equalValues(factory,s.levels));
    assert(run("startup-off",NULL) && missing(STATE_DIR));
    reset();
    assert(run("apply","185"));
    assert(run("startup-on",NULL));
    assert(device.writes==1 && loadProfile(&s) && equalValues(uniform(185),s.levels));
    device.override=true;
    assert(run("inspect-table",NULL) && device.access==O_RDONLY && device.writes==1);
    assert(loadProfile(&s) && s.revision==2 && equalValues(s.levels,uniform(185)));
    device.override=false;
    // An override asserted on the save-time GET invalidates the apparent
    // success. Preserve the last confirmed profile until a new full check.
    device.changeOverrideAt=device.reads+5;
    assert(!run("apply","77") && device.override && !device.out[0]);
    assert(loadProfile(&s) && s.revision==2 && equalValues(s.levels,uniform(185)));
    device.override=false;
    assert(run("reapply","185") && loadProfile(&s) && s.revision==4 && equalValues(uniform(185),s.levels));
    assert(run("apply","0") && loadProfile(&s) && equalValues(uniform(0),s.levels));
    device.live.vars[eppIndex].number=222; // an external policy change must not be persisted by Read
    assert(run("read",NULL) && loadProfile(&s) && equalValues(uniform(0),s.levels));
    device.live.vars[eppIndex].number=0;
    assert(!run("apply","256") && loadProfile(&s) && equalValues(uniform(0),s.levels));
    device.ignoreWrite=true;
    assert(!run("apply","64") && loadProfile(&s) && equalValues(uniform(0),s.levels));
    device.ignoreWrite=false;
    assert(run("apply","128") && loadProfile(&s) && equalValues(uniform(128),s.levels));
    assert(run("restore",NULL) && loadProfile(&s) && equalValues(factory,s.levels));
    unsigned writes=device.writes;
    unsupportedBuild=true; // still removable after a macOS update
    assert(run("startup-off",NULL) && device.writes==writes && missing(STATE_DIR));
    unsupportedBuild=false;
    assert(run("apply","255") && missing(STATE_DIR));
#endif
    assert(!fchdir(cwd) && !rmdir(folder));
    close(cwd);
}
