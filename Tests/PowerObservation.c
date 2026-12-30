// Unprivileged check of the power notification and directory monitoring APIs.
// No XCPM access, no changes to system preferences, no service installation.
#include <assert.h>
#include <fcntl.h>
#include <stdlib.h>
#include <stdio.h>
#include <unistd.h>
#include <sys/event.h>
#include "../Helper/Supply.h"
#include <notify.h>

static void testPowerSource(void) {
    CFMutableDictionaryRef d=CFDictionaryCreateMutable(NULL,0,
        &kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    assert(d && batterySupply(NULL)==NO_SOURCE && batterySupply(d)==NO_SOURCE);
    CFDictionarySetValue(d,CFSTR("Power Source State"),CFSTR("AC Power"));
    CFDictionarySetValue(d,CFSTR("Type"),CFSTR("UPS"));
    assert(batterySupply(d)==NO_SOURCE);
    CFDictionarySetValue(d,CFSTR("Type"),CFSTR("InternalBattery"));
    CFDictionarySetValue(d,CFSTR("Is Charging"),kCFBooleanFalse);
    assert(batterySupply(d)==PLUGGED_IN);
    CFDictionarySetValue(d,CFSTR("Power Source State"),CFSTR("Battery Power"));
    assert(batterySupply(d)==ON_BATTERY);
    CFDictionarySetValue(d,CFSTR("Is Present"),kCFBooleanFalse);
    assert(batterySupply(d)==NO_SOURCE);
    CFDictionarySetValue(d,CFSTR("Is Present"),kCFBooleanTrue);
    CFDictionarySetValue(d,CFSTR("Power Source State"),CFSTR("Off Line"));
    assert(batterySupply(d)==NO_SOURCE);
    CFDictionaryRemoveValue(d,CFSTR("Power Source State"));
    assert(batterySupply(d)==NO_SOURCE);
    CFRelease(d);
}

int main(void) {
    assert(geteuid()!=0);
    testPowerSource();
    int source=activeSupply();
    assert(source==ON_BATTERY || source==PLUGGED_IN);
    puts(source==PLUGGED_IN?"Detected AC power.":"Detected battery power.");
    int kq=kqueue(),fd=-1,token=-1;
    assert(kq>=0);
    assert(notify_register_file_descriptor(kIOPSNotifyPowerSource,&fd,0,&token)==NOTIFY_STATUS_OK);
    char path[]="Build/Observe.XXXXXXXX";
    assert(mkdtemp(path));
    int dir=open(path,O_EVTONLY|O_CLOEXEC|O_DIRECTORY|O_NOFOLLOW);
    assert(dir>=0);
    struct kevent changes[3],events[3];
    EV_SET(&changes[0],fd,EVFILT_READ,EV_ADD,0,0,NULL);
    EV_SET(&changes[1],dir,EVFILT_VNODE,EV_ADD|EV_CLEAR,NOTE_WRITE|NOTE_RENAME|NOTE_DELETE,0,NULL);
    EV_SET(&changes[2],1,EVFILT_TIMER,EV_ADD|EV_CLEAR,NOTE_SECONDS|NOTE_MACH_CONTINUOUS_TIME,1,NULL);
    assert(kevent(kq,changes,3,NULL,0,NULL)==0);
    char entry[96];
    snprintf(entry,sizeof(entry),"%s/rules",path);
    int f=open(entry,O_CREAT|O_EXCL|O_WRONLY,0600);
    assert(f>=0 && !close(f));
    struct timespec timeout={2,0};
    bool wrote=false,ticked=false;
    for (int turn=0;turn<6 && (!wrote || !ticked);turn++) {
        int n=kevent(kq,NULL,0,events,3,&timeout);
        assert(n>0);
        for (int i=0;i<n;i++) {
            assert(!(events[i].flags&EV_ERROR));
            if (events[i].filter==EVFILT_VNODE && (events[i].fflags&NOTE_WRITE)) wrote=true;
            if (events[i].filter==EVFILT_TIMER) ticked=true;
            if (events[i].filter==EVFILT_READ) {
                uint32_t data;
                assert(read(fd,&data,sizeof(data))==sizeof(data));
            }
        }
    }
    close(kq);
    close(dir);
    notify_cancel(token);
    assert(!unlink(entry) && !rmdir(path));
    assert(wrote && ticked);
    puts("Registered for AC/battery changes, received a scratch directory update and verified the continuous timer.");
}
