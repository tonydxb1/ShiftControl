// StartupStore and SwitchStore are compiled for a scratch directory. Supply,
// signal mask and XCPM calls are simulated. No live event loop runs here.
static int supply;
static uint64_t now=1000;
static uint64_t switchNow(void) {return now;}
static bool ready;
static unsigned unplugOrConnectAtRead;
static int activeSupply(void) {
    if (unplugOrConnectAtRead && device.reads>=unplugOrConnectAtRead) {
        supply=supply==ON_BATTERY?PLUGGED_IN:ON_BATTERY;
        unplugOrConnectAtRead=0;
    }
    return supply;
}
static bool switchReady(void) { return ready; }

static bool stepSwitch(SwitchState *last) {
    device.out[0]=device.err[0]=0;
    bool ok=synchronizeSwitch(last);
    assert(!maskSaved);
    return ok;
}
static void checkLive(unsigned writes,Values desired) {
    Values actual={0};
    assert(device.writes==writes && !inspect(&device.live,&actual) && equalValues(actual,desired));
}
static void checkSaved(int revision,Values desired) {
    SavedEPP s;
    assert(loadProfile(&s) && !strcmp(s.boot,session) && s.revision==revision && equalValues(s.levels,desired));
}
static void checkStatus(int source,int kind,int value,int revision) {
    char expected[96],actual[96];
    int n=snprintf(expected,sizeof(expected),"SS1 %s %d %d %d %d\n",session,source,kind,value,revision);
    FILE *f=fopen(SWITCH_STATUS,"rb");
    assert(f && n>0 && n<(int)sizeof(expected));
    assert(fread(actual,1,sizeof(actual),f)==(size_t)n && feof(f) && !memcmp(actual,expected,(size_t)n));
    assert(!fclose(f));
}

// Backdate files instead of sleeping or relying on filesystem resolution.
static struct stat backdate(const char *path) {
    const struct timespec stamps[2]={{1000000000,0},{1000000000,0}};
    struct stat s;
    assert(!utimensat(AT_FDCWD,path,stamps,AT_SYMLINK_NOFOLLOW) && !lstat(path,&s));
    return s;
}
static void checkFile(const char *path,struct stat before,bool replaced,bool newer) {
    struct stat s;
    assert(!lstat(path,&s));
    assert((s.st_ino!=before.st_ino)==replaced && (s.st_mtime>before.st_mtime)==newer);
}
static void periodicChecks(SwitchRules rules) {
    reset();
    supply=ON_BATTERY;
    rules.adapter=(SwitchTarget){1,30};
    SwitchState last={0};
    assert(writeRules(rules) && saveProfile(factory,1) && stepSwitch(&last));
    checkLive(1,uniform(203));
    struct stat profile=backdate(STATE_FILE),status=backdate(SWITCH_STATUS);
    now+=6000;
    assert(stepSwitch(&last) && device.opens==2);
    now+=53999;
    assert(stepSwitch(&last) && device.opens==2);
    checkFile(SWITCH_STATUS,status,false,false);
    now++;
    assert(stepSwitch(&last) && device.opens==3);
    checkLive(1,uniform(203));
    checkStatus(ON_BATTERY,3,203,2);
    checkFile(SWITCH_STATUS,status,false,true);
    checkFile(STATE_FILE,profile,false,false);
    // Neither a status notification nor another settling delay starts a
    // second check after a healthy periodic read.
    status=backdate(SWITCH_STATUS);
    assert(stepSwitch(&last) && device.opens==3);
    now+=6000;
    assert(stepSwitch(&last) && device.opens==3);
    checkFile(SWITCH_STATUS,status,false,false);
    // The base and counter still match. Only one workload has drifted.
    device.live.classes[0].epp^=1;
    now+=54000;
    assert(stepSwitch(&last) && device.opens==4);
    checkLive(2,uniform(203));
    checkSaved(3,uniform(203));
    checkStatus(ON_BATTERY,3,203,3);
    // A daemon restart needs a new SS1 even if every byte matches.
    status=backdate(SWITCH_STATUS);
    last=(SwitchState){0};
    assert(stepSwitch(&last) && device.opens==5);
    checkFile(SWITCH_STATUS,status,true,true);
    checkLive(2,uniform(203));
    // A failed live read cannot refresh the old success or bypass backoff.
    now+=60000;
    device.failRead=device.reads+1;
    assert(!stepSwitch(&last) && device.opens==6);
    checkStatus(ON_BATTERY,3,203,0);
    now+=1999;
    assert(!stepSwitch(&last) && device.opens==6);
    now++;
    assert(stepSwitch(&last) && device.opens==7);
    checkStatus(ON_BATTERY,3,203,3);
    checkLive(2,uniform(203));

    // The current manual change survives a wake, periodic checks and a
    // watcher restart. Only the restart republishes the marker.
    device.live=stock;
    device.reloads++;
    assert(saveProfile(factory,4) && recordManual(supply,factory,4));
    status=backdate(SWITCH_STATUS);
    assert(stepSwitch(&last) && last.manual);
    wake++;
    now+=120000;
    assert(stepSwitch(&last) && last.manual);
    now+=60000;
    assert(stepSwitch(&last) && last.manual && device.opens==7);
    checkFile(SWITCH_STATUS,status,false,false);
    last=(SwitchState){0};
    assert(stepSwitch(&last) && last.manual && device.opens==7);
    assert(statusMatches(true,supply,rules.battery,4));
    checkFile(SWITCH_STATUS,status,true,true);
    checkLive(2,factory);
    // A real source change ends that override even if the device is not
    // ready and we return to the original power source before it recovers.
    supply=PLUGGED_IN;
    ready=false;
    assert(!stepSwitch(&last) && device.opens==7);
    checkStatus(PLUGGED_IN,1,30,0);
    status=backdate(SWITCH_STATUS);
    assert(!stepSwitch(&last));
    checkFile(SWITCH_STATUS,status,false,false);
    ready=true;
    supply=ON_BATTERY;
    last=(SwitchState){0};
    assert(stepSwitch(&last) && !last.manual);
    checkLive(3,uniform(203));
    // The same applies if a rule changes while boot restore holds its lock.
    device.live=stock;
    device.reloads++;
    assert(recordManual(supply,factory,6) && stepSwitch(&last) && last.manual);
    int lock=lockProfile();
    rules.battery.value=220;
    assert(lock>=0 && writeRules(rules) && !stepSwitch(&last));
    checkStatus(ON_BATTERY,3,220,0);
    close(lock);
    rules.battery.value=203;
    assert(writeRules(rules) && stepSwitch(&last) && !last.manual);
    checkLive(4,uniform(203));
    checkStatus(ON_BATTERY,3,203,7);

    // XCPM can take control and silently revert the table between ticks.
    // A cached successful automatic report must not survive the takeover.
    unsigned opens=device.opens;
    now+=1000;
    device.override=true;
    device.live=stock;
    assert(!stepSwitch(&last) && device.opens==opens);
    checkLive(4,factory);
    checkStatus(ON_BATTERY,3,203,0);
    now+=1000;
    assert(!stepSwitch(&last) && device.opens==opens);
    device.override=false;
    assert(stepSwitch(&last) && device.opens==opens+1);
    checkLive(5,uniform(203));
    checkStatus(ON_BATTERY,3,203,8);
    checkSaved(8,uniform(203));

    // Preserve a manual preference across a system override, even if its
    // marker was saved after the last automatic check at the same revision.
    device.live=stock;
    assert(recordManual(supply,factory,8));
    device.override=true;
    assert(stepSwitch(&last) && last.manual);
    device.override=false;
    assert(stepSwitch(&last) && last.manual && device.opens==opens+1);
    assert(statusMatches(true,supply,rules.battery,8));
    checkLive(5,factory);
}

static void switchFlow(void) {
    assert(geteuid()!=0 && !strcmp(STATE_DIR,"./state") && !strcmp(SWITCH_DIR,"./switch-state"));
    assert(!strcmp(SWITCH_TOOL,"./switch") && !strcmp(SWITCH_JOB,"./switch.plist"));
    int cwd=open(".",O_RDONLY|O_DIRECTORY);assert(cwd>=0);
    char folder[]="Build/SwitchFlow.XXXXXXXX";
    assert(mkdtemp(folder) && chdir(folder)==0);
    session="70697EC8-CA64-4E6F-A965-A996A42714AA";
    reset();
    SwitchState last={0};
    SwitchRules rules={{3,255},{1,0}};
    supply=ON_BATTERY;
    assert(!stepSwitch(&last));
    assert(!mkdir(SWITCH_DIR,0755));
    assert(publish(SWITCH_TOOL,"fixture",7,0755,false));
    assert(publish(SWITCH_JOB,"fixture",7,0644,false));
    assert(!stepSwitch(&last));
    const char *invalid[]={"broken","SW1 0 0 0 0\n","SW1 0 42 1 32\n","SW1 1 256 3 255\n",
        "SW1 1 32 1 33\n","SW1 4 25 0 0\n","SW1 1 08 0 0\n","SW1 1 2 3\n","SW1 1 2 3 4\njunk"};
    for (size_t i=0;i<sizeof(invalid)/sizeof(*invalid);i++) {
        assert(publish(SWITCH_RULES,invalid[i],strlen(invalid[i]),0644,true));
        assert(!stepSwitch(&last));
    }
    assert(writeRules(rules));
    assert(!stepSwitch(&last)); // XCPM not yet ready
    ready=true;
    unsupportedBuild=true;
    assert(!stepSwitch(&last));
    unsupportedBuild=false;
    supply=NO_SOURCE;
    assert(!stepSwitch(&last));
    supply=ON_BATTERY;
    assert(!chmod(SWITCH_RULES,0666) && !stepSwitch(&last) && !chmod(SWITCH_RULES,0644));
    int lock=lockSwitch();
    assert(lock>=0 && !stepSwitch(&last));
    close(lock);
    assert(!device.opens && missing(SWITCH_STATUS));

    // First launch, both directions, endpoint 0 versus Keep current, and
    // changes to the active preset value without changing the preset name.
    assert(stepSwitch(&last));
    checkLive(1,uniform(255));
    checkStatus(ON_BATTERY,3,255,2);
    supply=PLUGGED_IN;
    assert(stepSwitch(&last));
    checkLive(2,uniform(0));
    checkStatus(PLUGGED_IN,1,0,3);
    rules.adapter.value=36;
    assert(writeRules(rules) && stepSwitch(&last));
    checkLive(3,uniform(36));
    device.live=stock; // manual override
    unsigned opens=device.opens;
    assert(stepSwitch(&last));
    rules.battery.value=203;
    assert(writeRules(rules) && stepSwitch(&last) && device.opens==opens);
    checkLive(3,factory);
    rules.adapter=(SwitchTarget){0,0};
    assert(writeRules(rules) && stepSwitch(&last) && device.opens==opens);
    checkStatus(PLUGGED_IN,0,0,0);
    supply=ON_BATTERY;
    assert(stepSwitch(&last));
    checkLive(4,uniform(203));
    supply=PLUGGED_IN;
    assert(stepSwitch(&last));
    checkLive(4,uniform(203));
    assert(missing(STATE_DIR)); // switching alone never installs boot restore

    // When boot restore exists, verify its lock and update only after readback.
    reset();
    supply=ON_BATTERY;
    rules.adapter=(SwitchTarget){1,30};
    assert(writeRules(rules));
    assert(!mkdir(STATE_DIR,0755) && !stepSwitch(&last));
    assert(publish(JOB_TOOL,"fixture",7,0755,false));
    assert(publish(JOB_PLIST,"fixture",7,0644,false));
    assert(publish(STATE_FILE,"broken",6,0644,false) && !stepSwitch(&last));
    assert(saveProfile(factory,1));
    lock=lockProfile();
    assert(lock>=0 && !stepSwitch(&last) && !device.opens);
    close(lock);
    assert(stepSwitch(&last));
    checkLive(1,uniform(203));
    checkSaved(2,uniform(203));
    checkStatus(ON_BATTERY,3,203,2);
    supply=PLUGGED_IN;
    assert(stepSwitch(&last));
    checkLive(2,uniform(30));
    checkSaved(3,uniform(30));
    checkStatus(PLUGGED_IN,1,30,3);

    // Flip before committing, then during post-write verification. Reject a
    // stale request and start afresh from the newly detected supply.
    for (unsigned flip=2;flip<=4;flip+=2) {
        reset();
        last=(SwitchState){0};
        assert(!unlink(SWITCH_STATUS) && saveProfile(factory,1));
        supply=ON_BATTERY;
        unplugOrConnectAtRead=flip;
        assert(!stepSwitch(&last) && !unplugOrConnectAtRead && supply==PLUGGED_IN);
        assert(last.source==NO_SOURCE && missing(SWITCH_STATUS));
        checkLive(flip==2?0:2,factory);
        checkSaved(1,factory);
        assert(stepSwitch(&last));
        checkLive(flip==2?1:3,uniform(30));
        checkSaved((int)device.writes+1,uniform(30));
    }

    // A source flip during the extra save-time GET must not replace the
    // boot profile with the old source's target.
    reset();
    last=(SwitchState){0};
    assert(!unlink(SWITCH_STATUS) && saveProfile(factory,1));
    supply=ON_BATTERY;
    unplugOrConnectAtRead=5;
    assert(!stepSwitch(&last) && supply==PLUGGED_IN && last.source==NO_SOURCE);
    checkSaved(1,factory);
    assert(stepSwitch(&last));
    checkLive(2,uniform(30));
    checkSaved(3,uniform(30));

    // A takeover during any read must retire the old success without
    // consuming the failure budget. Check again immediately when it clears.
    for (unsigned phase=2;phase<=5;phase++) {
        reset();
        last=(SwitchState){0};
        supply=ON_BATTERY;
        assert(saveProfile(factory,1));
        device.changeOverrideAt=phase;
        wake++;
        assert(!stepSwitch(&last) && device.override && !device.out[0]);
        assert(!last.failures && !switchUnsafe);
        assert(device.writes==(phase==2?0u:1u));
        checkStatus(ON_BATTERY,3,203,0);
        checkSaved(1,factory);
        unsigned before=device.opens;
        assert(!stepSwitch(&last) && device.opens==before);
        device.override=false;
        assert(stepSwitch(&last) && device.opens==before+1);
        checkLive(1,uniform(203));
        checkStatus(ON_BATTERY,3,203,2);
        checkSaved(2,uniform(203));
    }

    // A GET made before wake must not be published as a post-wake success.
    for (unsigned phase=1;phase<=5;phase++) {
        reset();
        last=(SwitchState){0};
        supply=ON_BATTERY;
        assert(saveProfile(factory,1));
        device.wakeAtRead=phase;
        assert(!stepSwitch(&last) && !last.failures && !switchUnsafe);
        assert(device.writes==(phase<=2?0u:1u));
        checkStatus(ON_BATTERY,3,203,0);
        checkSaved(1,factory);
        assert(stepSwitch(&last));
        checkLive(1,uniform(203));
        checkStatus(ON_BATTERY,3,203,2);
        checkSaved(2,uniform(203));
    }

    // Exercise the real wake/reload decision code with a simulated CPU.
    reset();
    last=(SwitchState){0};
    supply=ON_BATTERY;
    assert(saveProfile(factory,1) && stepSwitch(&last));
    checkLive(1,uniform(203));
    opens=device.opens;
    now+=100;
    assert(stepSwitch(&last) && device.opens==opens);
    // Sleep reset the EPP without changing the source or counter.
    device.live=stock;
    wake++;
    ready=false;
    assert(!stepSwitch(&last) && device.opens==opens);
    ready=true;
    assert(stepSwitch(&last));
    checkLive(2,uniform(203));
    checkStatus(ON_BATTERY,3,203,3);
    checkSaved(3,uniform(203));
    // A late driver reset with the same counter is caught at settle time.
    device.live=stock;
    now+=6100;
    assert(stepSwitch(&last));
    checkLive(3,uniform(203));
    checkSaved(4,uniform(203));
    // An ordinary reload after settling should also be repaired.
    device.live=stock;
    device.reloads++;
    assert(stepSwitch(&last));
    checkLive(4,uniform(203));
    checkStatus(ON_BATTERY,3,203,6);
    checkSaved(6,uniform(203));
    // Healthy wake or delayed verification reads, but never rewrites EPP.
    opens=device.opens;
    wake++;
    assert(stepSwitch(&last) && device.opens==opens+1);
    now+=6100;
    assert(stepSwitch(&last) && device.opens==opens+2);
    now+=10000;
    assert(stepSwitch(&last) && device.opens==opens+2);
    checkLive(4,uniform(203));
    // A deliberate manual change followed by wake is left intact. An old
    // marker for a prior revision must not suppress a new automatic preset.
    device.live=stock;
    device.reloads++;
    assert(recordManual(supply,factory,7));
    assert(stepSwitch(&last) && last.manual);
    wake++;
    assert(stepSwitch(&last) && last.manual);
    checkLive(4,factory);
    device.reloads++;
    assert(stepSwitch(&last) && !last.manual);
    checkLive(5,uniform(203));
    checkStatus(ON_BATTERY,3,203,9);
    assert(recordManual(supply,uniform(203),9));
    checkStatus(ON_BATTERY,3,203,9);
    supply=PLUGGED_IN;
    assert(stepSwitch(&last));
    checkLive(6,uniform(30));
    device.live=stock;
    device.reloads++;
    assert(recordManual(supply,factory,11));
    assert(stepSwitch(&last) && last.manual);
    supply=ON_BATTERY;
    assert(stepSwitch(&last));
    checkLive(7,uniform(203));
    rules.adapter=(SwitchTarget){0,0};
    supply=PLUGGED_IN;
    assert(writeRules(rules) && stepSwitch(&last));
    opens=device.opens;
    wake++;
    device.reloads++;
    assert(stepSwitch(&last) && device.opens==opens);
    checkLive(7,uniform(203));
    checkStatus(PLUGGED_IN,0,0,0);
    now+=120000;
    assert(stepSwitch(&last) && device.opens==opens);

    periodicChecks(rules);

    // Interrupted attempts keep the verified boot profile, report failure
    // and recover after backoff. Directory notifications cannot race retries.
    for (int failure=0;failure<4;failure++) {
        reset();
        last=(SwitchState){0};
        supply=ON_BATTERY;
        assert(saveProfile(factory,1));
        device.partialWrite=failure==0;
        device.drift=failure==1;
        device.failRead=failure==2?3:0;
        device.failSignalGuard=failure==3;
        assert(!stepSwitch(&last));
        checkLive(failure==3?0:2,factory);
        checkSaved(1,factory);
        checkStatus(ON_BATTERY,3,203,0);
        opens=device.opens;
        assert(!stepSwitch(&last) && device.opens==opens);
        device.partialWrite=device.drift=device.failSignalGuard=false;
        device.failRead=0;
        now+=2001;
        assert(stepSwitch(&last));
        checkLive(failure==3?1:3,uniform(203));
        checkStatus(ON_BATTERY,3,203,(int)device.writes+1);
    }
    reset();
    last=(SwitchState){0};
    device.ignoreWrite=true;
    for (unsigned attempt=1;attempt<=4;attempt++) {
        assert(!stepSwitch(&last) && device.writes==attempt);
        now+=16000;
    }
    opens=device.opens;
    device.reloads++;
    now+=120000;
    assert(!stepSwitch(&last) && device.opens==opens);
    device.ignoreWrite=false;
    wake++;
    assert(stepSwitch(&last));
    checkLive(5,uniform(203));

    // If even rollback is unverified, never immediately retry.
    reset();
    last=(SwitchState){0};
    device.partialWrite=true;
    device.failWrites=6;
    assert(!stepSwitch(&last) && switchUnsafe && device.writes==3);
    opens=device.opens;
    now+=60000;
    device.reloads++;
    assert(!stepSwitch(&last) && device.opens==opens);
    supply=PLUGGED_IN;
    wake++;
    assert(!stepSwitch(&last) && switchUnsafe && device.opens==opens);
    checkStatus(PLUGGED_IN,1,30,0);

    assert(!unlink(STATE_FILE) && !unlink(LOCK_FILE) && !unlink(JOB_TOOL) && !unlink(JOB_PLIST));
    assert(!rmdir(STATE_DIR));
    assert(!unlink(SWITCH_STATUS) && !unlink(SWITCH_RULES) && !unlink(SWITCH_LOCK));
    assert(!unlink(SWITCH_JOB) && !unlink(SWITCH_TOOL) && !rmdir(SWITCH_DIR));
    assert(!fchdir(cwd) && !rmdir(folder));
    close(cwd);
}
