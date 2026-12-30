#include "../Helper/Policy.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc,char **argv){
    assert(argc>=2);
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
        assert(equalValues(stock,factory));
        // Simulate GET's different QoS order.
        Class tmp=base.classes[1]; base.classes[1]=base.classes[2]; base.classes[2]=tmp;
        assert(!inspect(&base,&stock)); assert(equalValues(stock,factory));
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
            get=base; get.vars[0].text[0]^=1;
            assert(!matches(&base,&get,stock));
        }
        Vector bad=base; Values x;
        bad.version=3; assert(inspect(&bad,&x));
        bad=base; bad.steps[0].idle[0].next=4; assert(inspect(&bad,&x));
        bad=base; bad.steps[0].idle[0].scale=155; assert(inspect(&bad,&x));
        bad=base; bad.classes[0].scale[0]=101; assert(inspect(&bad,&x));
        bad=base; bad.classes[0]=bad.classes[1]; assert(inspect(&bad,&x));
        bad=base; bad.vars[2].text[1]='f'; assert(inspect(&bad,&x));
        bad=base; bad.vars[3].number=256; assert(inspect(&bad,&x));
    }
    printf("Passed %d Apple profile fixtures, all 256 EPP values each, restore, input and malformed profile checks.\n",argc-1);
}
