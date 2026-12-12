#include "quantum.h"
#include "q1_glass.h"
#include "q1_glass_wire.h"
#include <assert.h>
#include <stdio.h>
uint32_t default_layer_state=1;
static uint32_t now, awake_at;
static int awake_resets;
void lpm_timer_reset(void){awake_at=now;awake_resets++;}
static bool held,media,busy,power;
static int transport=1,measurements,saves;
static uint8_t e=7,b=200,s=127,h=25,sat=250,on=1,persistent=1;
static uint8_t raw[32],field;
static uint16_t reports[4096];static uint32_t report_times[4096];static int count;
uint32_t timer_read32(void){return now;}uint32_t timer_elapsed32(uint32_t t){return now-t;}
bool matrix_is_on(uint8_t r,uint8_t c){return held&&r==0&&c==0;}void clear_keyboard(void){}
uint8_t rgb_matrix_is_enabled(void){return on;}uint8_t rgb_matrix_get_mode(void){return e;}uint8_t rgb_matrix_get_val(void){return b;}uint8_t rgb_matrix_get_speed(void){return s;}uint8_t rgb_matrix_get_hue(void){return h;}uint8_t rgb_matrix_get_sat(void){return sat;}
void rgb_matrix_enable_noeeprom(void){on=1;if(b<32)b=32;}void rgb_matrix_disable_noeeprom(void){on=0;}void rgb_matrix_mode_noeeprom(uint8_t v){if(on)e=v;}void rgb_matrix_sethsv_noeeprom(uint16_t hue,uint8_t sa,uint8_t value){if(on){h=hue;sat=sa;b=value;}}void rgb_matrix_set_speed_noeeprom(uint8_t v){s=v;}void eeconfig_update_rgb_matrix(void){saves++;}
uint8_t eeconfig_read_default_layer(void){return persistent;}void default_layer_set(uint32_t v){default_layer_state=v;}void set_single_persistent_default_layer(uint8_t v){persistent=1<<v;default_layer_state=1<<v;}
int bluetooth_get_state(void){return 3;}int get_transport(void){return transport;}bool usb_power_connected(void){return power;}uint8_t battery_get_percentage(void){return 64;}void battery_measure(void){measurements++;}
bool report_buffer_is_empty(void){return !busy;}uint8_t report_buffer_get_retry(void){return 0;}
void raw_hid_send(uint8_t*data,uint8_t len){assert(len==32);memcpy(raw,data,32);}
void bluetooth_send_consumer(uint16_t usage){assert(count<4096);report_times[count]=now;reports[count++]=usage;q1_glass_consumer_state(usage);}
static void tick(uint32_t dt){now+=dt;q1_glass_task();}
static void write_field(uint8_t target){for(int i=0;i<3;i++){field=(field&~(1<<i))|(target&(1<<i));now++;q1_glass_led_event((field<<2)|2);q1_glass_task();}}
static void send(uint8_t seq,uint8_t op,const uint8_t*values,int n){uint8_t bytes[10]={0xA7,seq,op};memcpy(bytes+3,values,n);uint16_t crc=qg_crc16(bytes,8);bytes[8]=crc>>8;bytes[9]=crc;write_field(7);tick(250);assert(now-awake_at<1000);write_field(0);tick(70);uint8_t clock=0;for(int i=0;i<10;i++)for(int shift=0;shift<8;shift+=2){clock^=1;write_field(((bytes[i]>>shift)&3)|(clock<<2));tick(35);assert(now-awake_at<1000);}write_field(0);}
static void query(void){uint8_t data[32]={0xAD,0};assert(q1_glass_raw(data,32));assert(raw[0]==0xAD&&raw[2]==2&&raw[3]==0xD3);assert(qg_crc8(raw+3,14)==raw[17]);}
int main(int argc,char**argv){tick(61000);assert(count==0);query();assert(raw[12]==255&&!(raw[15]&2));q1_glass_battery_sample(1000);query();assert(raw[12]==255);q1_glass_battery_sample(3982);query();assert(raw[12]==64&&raw[13]==0x8E&&raw[14]==0x0F&&(raw[15]&2));q1_glass_battery_sample(1000);query();assert(raw[12]==64&&raw[13]==0x8E&&raw[14]==0x0F);held=true;q1_glass_key_activity();uint8_t params[]={1,0,201,254,255};send(1,1,params,5);tick(1000);assert(e==7&&b==200&&count==0);held=false;q1_glass_key_activity();tick(401);assert(e==1&&b==0&&s==201&&h==254&&sat==255);for(int i=0;i<100;i++)tick(7);assert(count>0);held=true;q1_glass_key_activity();int before=count;for(int i=0;i<50;i++)tick(7);for(int i=before;i<count;i++)assert(reports[i]==0);held=false;q1_glass_key_activity();tick(401);for(int i=0;i<100;i++)tick(7);uint8_t mode=2;send(2,2,&mode,1);tick(401);assert(default_layer_state==4&&persistent==4);send(3,3,NULL,0);tick(401);assert(saves==1);q1_glass_consumer_state(0xE9);before=count;for(int i=0;i<50;i++)tick(7);assert(count==before);q1_glass_consumer_state(0);for(int i=0;i<100;i++)tick(7);tick(121000);query();assert(raw[12]==255&&!(raw[15]&2));transport=0;power=true;tick(5001);assert(measurements>0);transport=1;on=0;int wake_before=awake_resets;send(99,0,NULL,0);assert(awake_resets>wake_before);for(int i=0;i<200;i++){tick(7);if(i<80)assert(now-awake_at<1000);}if(argc>1){FILE*f=fopen(argv[1],"w");assert(f);for(int i=0;i<count;i++)fprintf(f,"%u %u\n",report_times[i],reports[i]);fclose(f);}puts("PASS: real firmware bridge guards unknown/stale battery, reports measured voltage, defers commands and telemetry for held keys/media, applies exact RGB/OS/save, polls ADC and protects ordinary typing and keeps the MCU awake for commands with LEDs off");}
