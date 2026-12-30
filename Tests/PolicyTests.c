#include "../Helper/Stock.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

// Exercise the diagnostic parser in memory and compare its result against
// the unchanged eligibility validator. Never open the CPU power device.
static StockSummary review(CFTypeRef first,CFTypeRef second,bool eligible) {
    CFMutableArrayRef vectors=CFArrayCreateMutable(NULL,0,&kCFTypeArrayCallBacks);
    if (first) CFArrayAppendValue(vectors,first);
    if (second) CFArrayAppendValue(vectors,second);
    CFMutableDictionaryRef profile=CFDictionaryCreateMutable(NULL,0,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    CFMutableDictionaryRef root=CFDictionaryCreateMutable(NULL,0,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(profile,CFSTR("FrequencyVectors"),vectors);
    CFDictionarySetValue(root,CFSTR("IOPlatformPowerProfile"),profile);
    StockSummary summary=summarizeResource(root);
    Values defaults={0};
    int count=validateResource(root,NULL,&defaults);
    assert((count>0)==eligible);
    if (eligible) {
        assert(!summary.problem[0] && summary.valid==count && summary.total==count);
        assert(summary.baseEPP==defaults.base);
    } else {
        assert(summary.problem[0] && summary.baseEPP==-1);
    }
    CFRelease(root);
    CFRelease(profile);
    CFRelease(vectors);
    return summary;
}

static void checkDiagnostics(const Vector *input,int epp,int hwp) {
    Vector a=*input,b=*input;
    CFDataRef first=CFDataCreate(NULL,(const UInt8 *)&a,sizeof(a));
    StockSummary s=review(first,NULL,true);
    int steps=0;
    while (steps<32 && a.steps[steps].type) steps++;
    assert(steps==s.steps && s.baseEPP==(int)a.vars[epp].number);
    int override=NoOverride,slot=-1;
    for (int i=0;i<16;i++) {
        if (!strcmp(a.vars[i].name,"epp_override")) {
            override=(int)a.vars[i].number;
            memset(&a.vars[i],0,sizeof(Variable));
        }
        if (i!=hwp && i!=epp) slot=i;
    }
    assert(s.fileOverride==override);
    assert(resourceOverride(&a)==NoOverride);
    a.vars[slot]=(Variable){.name="epp_override",.number=120};
    assert(resourceOverride(&a)==120);
    CFDataRef withOverride=CFDataCreate(NULL,(const UInt8 *)&a,sizeof(a));
    assert(review(withOverride,NULL,true).fileOverride==120);
    if (override!=120) assert(review(first,withOverride,true).fileOverride==MixedOverride);
    CFRelease(withOverride);
    a.vars[slot].number=256;
    assert(resourceOverride(&a)==InvalidOverride);
    a.vars[slot].number=0;
    assert(resourceOverride(&a)==0);
    a.vars[hwp]=a.vars[slot];
    assert(resourceOverride(&a)==InvalidOverride);

    s=review(first,CFSTR("not a vector"),false);
    assert(s.total==2 && s.valid==1 && strstr(s.problem,"Vector 2"));
    CFDataRef shortBlob=CFDataCreate(NULL,(const UInt8 *)&b,12);
    s=review(shortBlob,first,false);
    assert(s.total==2 && s.valid==1 && strstr(s.problem,"12 bytes"));
    CFRelease(shortBlob);
    b.version=3;
    CFDataRef other=CFDataCreate(NULL,(const UInt8 *)&b,sizeof(b));
    s=review(first,other,false);
    assert(s.valid==1 && strstr(s.problem,"v3") && strstr(s.problem,"version"));
    CFRelease(other);
    b=*input;
    b.vars[epp].number=0;
    other=CFDataCreate(NULL,(const UInt8 *)&b,sizeof(b));
    assert(strstr(review(other,NULL,false).problem,"base EPP"));
    CFRelease(other);
    b=*input;
    b.classes[0].epp^=1;
    other=CFDataCreate(NULL,(const UInt8 *)&b,sizeof(b));
    assert(strstr(review(other,NULL,false).problem,"workload EPP"));
    CFRelease(other);
    b=*input;
    b.classes[0].scale[b.classes[0].lo]=12;
    other=CFDataCreate(NULL,(const UInt8 *)&b,sizeof(b));
    assert(strstr(review(other,NULL,false).problem,"12% scale"));
    CFRelease(other);
    b=*input;
    uint8_t different=b.vars[epp].number==1 ? 2 : 1;
    b.vars[epp].number=different;
    for (int i=0;i<16;i++) if (b.classes[i].epp) b.classes[i].epp=different;
    other=CFDataCreate(NULL,(const UInt8 *)&b,sizeof(b));
    s=review(first,other,false);
    assert(s.valid==2 && strstr(s.problem,"disagree"));
    CFRelease(other);
    CFRelease(first);
}

// MacBookPro15,4 and 16,3 have three identical 13% REALTIME_SHORT scales.
// Simulate the full set of GET encodings with the workload order shuffled.
static void checkScaleEncoding(const Vector *base,const Vector *resource,Values stock) {
    for (unsigned mask=0;mask<8;mask++) {
        Vector live=*base;
        unsigned count=0;
        for (int j=0;j<16;j++) {
            Class *c=&live.classes[j];
            if (!c->name[0]) continue;
            for (int k=c->lo;k<=c->hi;k++) {
                if (c->scale[k]!=13) continue;
                assert(!strcmp(c->name,"REALTIME_SHORT") && count<3);
                if (mask & (1u<<count)) c->scale[k]=12;
                count++;
                if (!mask) {
                    c->scale[k]=25; // Valid scale on a different board.
                    assert(!sameTable(&live,resource));
                    c->scale[k]=13;
                }
            }
        }
        Values actual;
        assert(!inspect(&live,&actual) && equalValues(actual,stock));
        assert(count==0 || count==3);
        bool consistent=mask==0 || mask==7;
        assert(sameTable(&live,resource)==consistent);
        if (consistent) {
            Vector sent=request(&live,stock);
            assert(!memcmp(base->classes,sent.classes,sizeof(sent.classes)));
        }
        if (!count) break;
    }
}

int main(int argc,char **argv){
    assert(argc>=2);
    assert(summarizeResource(NULL).problem[0]);
    assert(summarizeResource(CFSTR("malformed")).problem[0]);
    assert(review(NULL,NULL,false).problem[0]);
    uint8_t n=0;
    const char *invalid[]={"","-1","1.2","256","257","1000","3x"," 2","0x20","+0","\n","1;2","999999999999999"};
    for (unsigned i=0;i<sizeof(invalid)/sizeof(*invalid);i++) assert(!parseNumber(invalid[i],&n));
    for (int i=1;i<argc;i++) {
        Vector base;
        FILE *f=fopen(argv[i],"rb"); assert(f);
        assert(fread(&base,1,sizeof(base),f)==sizeof(base)); assert(fgetc(f)==EOF);
        fclose(f);
        Values stock;
        assert(!inspect(&base,&stock));
        Values factory;
        assert(stockValues(&base,&factory));
        assert(factory.base==128 || factory.base==144 || factory.base==146);
        int hwp=-1,epp=-1;
        for (int j=0;j<16;j++) {
            if (!strcmp(base.vars[j].name,"hwp")) hwp=j;
            if (!strcmp(base.vars[j].name,"epp")) epp=j;
        }
        assert(hwp>=0 && epp>=0);
        checkDiagnostics(&base,epp,hwp);
        Vector resource=base;
        // Simulate GET's different QoS order.
        Class tmp=base.classes[1]; base.classes[1]=base.classes[2]; base.classes[2]=tmp;
        assert(!inspect(&base,&stock)); assert(equalValues(stock,factory));
        assert(sameTable(&base,&resource));
        checkScaleEncoding(&base,&resource,stock);
        for (int k=0;k<=255;k++) {
            char number[4]; snprintf(number,sizeof(number),"%d",k);
            assert(parseNumber(number,&n) && n==k);
            Values target=uniform(n);
            Vector sent=request(&base,target);
            assert(!memcmp(&sent,&base,offsetof(Vector,classes)));
            assert(!strcmp(sent.vars[0].name,"epp") && sent.vars[0].type==0 && sent.vars[0].number==n);
            Variable zero[15]={0};
            assert(!memcmp(sent.vars+1,zero,sizeof(zero)));
            Vector get=base;
            for (int j=0;j<16;j++) {
                assert(!memcmp(&sent.classes[j],&base.classes[j],offsetof(Class,epp)));
                if (base.classes[j].name[0]) assert(sent.classes[j].epp==n);
                get.classes[j].epp=sent.classes[j].epp;
                if (!strcmp(get.vars[j].name,"epp")) get.vars[j].number=sent.vars[0].number;
            }
            assert(matches(&base,&get,target));
            assert(matches(&get,&base,stock));
            get.steps[0].mhz++;
            assert(!matches(&base,&get,target));
            get=base; get.classes[3].epp^=1;
            assert(!matches(&base,&get,stock));
            get=base; get.vars[hwp].text[0]^=1;
            assert(!matches(&base,&get,stock));
        }
        Vector bad=base; Values x;
        bad.version=3; assert(inspect(&bad,&x));
        bad=base; bad.steps[0].idle[0].next=4; assert(inspect(&bad,&x));
        bad=base; bad.steps[0].idle[0].scale=155; assert(inspect(&bad,&x));
        bad=base; bad.classes[0].scale[0]=101; assert(inspect(&bad,&x));
        bad=base; bad.classes[0]=bad.classes[1]; assert(inspect(&bad,&x));
        bad=base; bad.vars[hwp].text[1]='f'; assert(inspect(&bad,&x));
        bad=base; bad.vars[epp].number=256; assert(inspect(&bad,&x));
    }
    printf("Passed %d Apple profile fixtures, local diagnostics, all 256 EPP values each, restore, input and malformed profile checks.\n",argc-1);
}
