#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main(int argc, char **argv){
    if(geteuid()==0) return 1;
    if(argc==2 && !strcmp(argv[1],"turbo-disable")) { puts("TURBO capped 2300 800"); return 0; }
    if(argc==2 && !strcmp(argv[1],"turbo-restore")) { puts("TURBO normal 4800 800"); return 0; }
    if(argc==2 && !strcmp(argv[1],"inspect-table")) {
        puts("TABLE 120 128 128 0 128 128 128 128 128 5"); return 0;
    }
    if(argc==2 && !strcmp(argv[1],"switch-upgrade")) {
        puts("EPP 185 185 185 185 185 185 185 185 7"); puts("SWITCH UPDATED"); return 0;
    }
    if(argc==2 && !strcmp(argv[1],"switch-off")) { puts("SWITCH OFF"); return 0; }
    if(argc==6 && !strcmp(argv[1],"switch-on")) {
        printf("SWITCH %s %s %s %s\n",argv[2],argv[3],argv[4],argv[5]);
        return 0;
    }
    if(argc==2 && !strcmp(argv[1],"startup-on")) { puts("EPP 185 185 185 185 185 185 185 185 7"); return 0; }
    if(argc==2 && !strcmp(argv[1],"startup-off")) { puts("STARTUP OFF"); return 0; }
    if(argc==4 && !strcmp(argv[1],"power")){
        if(!strcmp(argv[2],"battery") && !strcmp(argv[3],"0")) { puts("POWER battery 0"); return 0; }
        if(!strcmp(argv[2],"adapter") && !strcmp(argv[3],"1")) { puts("POWER adapter 1"); return 0; }
        puts("POWER wrong 1"); return 0;
    }
    if(argc==3 && !strcmp(argv[1],"reapply") && !strcmp(argv[2],"37")){
        puts("EPP 37 37 37 37 37 37 37 37 5"); return 0;
    }
    if(argc==3 && !strcmp(argv[1],"apply") && !strcmp(argv[2],"37")){
        puts("EPP 37 37 37 37 37 37 37 37 4"); return 0;
    }
    if(argc==2 && (!strcmp(argv[1],"read") || !strcmp(argv[1],"restore"))){
        puts("EPP 128 128 0 128 128 128 128 128 5"); return 0;
    }
    return 1;
}
