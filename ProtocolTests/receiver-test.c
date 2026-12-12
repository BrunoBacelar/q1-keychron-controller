#include <stdio.h>
#include <stdlib.h>
#include <assert.h>
#include <string.h>
#include "q1_glass_wire.h"
static uint32_t now;
static uint8_t field;
static int accepted;
static uint8_t output[10];
static qg_receiver_t r;
static void tick(uint32_t duration){now+=duration;qg_receiver_tick(&r,now);}
static void write_field(uint8_t target){for(int i=0;i<3;i++){field=(field&~(1<<i))|(target&(1<<i));now++;if(qg_receiver_feed(&r,field,now,output))accepted++;}}
static void send(const uint8_t *bytes,int length){memset(&r,0,sizeof r);field=0;accepted=0;memset(output,0xCD,sizeof output);write_field(7);tick(250);write_field(0);tick(70);uint8_t clock=0;for(int i=0;i<length;i++)for(int shift=0;shift<8;shift+=2){clock^=1;write_field(((bytes[i]>>shift)&3)|(clock<<2));tick(35);}write_field(0);}
int main(int argc,char**argv){assert(argc==2);const uint8_t text[]="123456789";assert(qg_crc8(text,9)==0xF4);FILE*f=fopen(argv[1],"r");assert(f);char line[100];int packets=0;while(fgets(line,sizeof line,f)){uint8_t bytes[10]={0};int length=strcspn(line,"\n")/2;assert(length<=10);for(int i=0;i<length;i++){unsigned x;assert(sscanf(line+i*2,"%2x",&x)==1);bytes[i]=x;}send(bytes,length);assert(accepted==1&&memcmp(output,bytes,length)==0);for(int i=0;i<length;i++)for(int bit=0;bit<8;bit++){uint8_t bad[10];memcpy(bad,bytes,10);bad[i]^=1<<bit;send(bad,length);assert(accepted==0);}for(int n=0;n<length;n++){send(bytes,n);tick(601);assert(accepted==0&&!r.receiving);}packets++;}fclose(f);assert(packets==27);uint8_t invalid[10]={0xA7,33,2,1};uint16_t crc=qg_crc16(invalid,8);invalid[8]=crc>>8;invalid[9]=crc;send(invalid,10);assert(accepted==0);now=0xFFFFFF50u;uint8_t valid[10]={0xA7,17,0};crc=qg_crc16(valid,8);valid[8]=crc>>8;valid[9]=crc;send(valid,10);assert(accepted==1);puts("PASS: real firmware parser decodes all Swift commands, rejects every single-bit corruption, partial frames/invalid modes, handles separate LED writes and timer wrap");}
