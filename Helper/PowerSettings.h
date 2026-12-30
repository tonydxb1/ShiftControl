#pragma once
#include <stdio.h>
#include <string.h>

// The app and privileged helper require both per-source settings to exist.
typedef struct { int battery, adapter; } Profile;
static Profile parseSettings(FILE *file) {
    Profile p={-1,-1};
    char line[512], key[100];
    int row=-1;
    int *out=NULL;
    while (fgets(line,sizeof(line),file)) {
        if (!strncmp(line,"Battery Power:",14)) out=&p.battery;
        else if (!strncmp(line,"AC Power:",9)) out=&p.adapter;
        else if (line[0]!=' ' && line[0]!='\t') out=NULL;
        else if (out && sscanf(line,"%99s %d",key,&row)==2 && !strcmp(key,"lowpowermode") && (row==0 || row==1)) *out=row;
    }
    return p;
}
#ifndef POWER_SIMULATION
static Profile settings(void) {
    FILE *f=popen("LC_ALL=C /usr/bin/pmset -g custom","r");
    if (!f) return (Profile){-1,-1};
    Profile p=parseSettings(f);
    if (pclose(f)!=0) return (Profile){-1,-1};
    return p;
}
#endif
