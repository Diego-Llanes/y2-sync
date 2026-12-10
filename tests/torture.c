#include "y2mtp.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>
static char R[500];static int bad,runs;
static void sh(const char*f,...){char b[4000];va_list a;va_start(a,f);vsnprintf(b,4000,f,a);va_end(a);system(b);}
static void reset(void){y2_close();sh("rm -rf '%s' '%s.fault'; mkdir -p '%s/Music/A'; head -c 3000000 /dev/zero | tr '\\0' o > '%s/Music/A/s.flac'; echo keep > '%s/Music/A/other.mp3'; head -c 3000001 /dev/zero | tr '\\0' n > '%s.new'",R,R,R,R,R,R);y2_open(0);}
static void set(const char*op,int n,const char*k){char p[600];snprintf(p,600,"%s.fault",R);FILE*f=fopen(p,"w");fprintf(f,"%s %d %s",op,n,k);fclose(f);}
static int started;static void cb(uint64_t d,uint64_t t,void*c){started=1;}
static int files(void){char b[700];snprintf(b,700,"find '%s' -type f | wc -l",R);FILE*p=popen(b,"r");int n;fscanf(p,"%d",&n);pclose(p);return n;}
static int is(const char*f,const char*g){char b[1500];snprintf(b,1500,"cmp -s '%s/%s' '%s'",R,f,g);return system(b)==0;}
static void ck(int ok,const char*w,const char*op,int n,const char*k){runs++;if(!ok){bad++;printf("BAD %s  fault=%s %d %s: %s\n",w,op,n,k,y2_last_error());sh("find '%s' -type f",R);}}
int main(int c,char**v){if(c>1&&!strcmp(v[1],"--mtp-helper"))return y2_helper_main();snprintf(R,500,"%s",getenv("ROOT"));char N[600],P[700];snprintf(N,600,"%s.new",R);
const char*ops[]={"list","send","read","delete","rename","none"},*ks[]={"before","after","empty"};
for(int o=0;o<6;o++)for(int n=1;n<=9;n++)for(int k=0;k<3;k++){int rc,i;
 reset();set(ops[o],n,ks[k]);for(i=0;i<4;i++){if(i)y2_open(0);rc=y2_replace(N,"Music/A/s.flac",3000000,i>0,cb,0);if(rc!=Y2_LINK_LOST)break;}
 ck(rc==0&&is("Music/A/s.flac",N)&&files()==2,"replace",ops[o],n,ks[k]);
 /* never both gone, even if we give up after the first loss */
 reset();set(ops[o],n,ks[k]);rc=y2_replace(N,"Music/A/s.flac",3000000,0,cb,0);y2_open(0);y2_finish_swap("Music/A/s.flac");
 snprintf(P,700,"test $(stat -f %%z '%s/Music/A/s.flac') -ge 3000000",R);ck(system(P)==0,"give-up",ops[o],n,ks[k]);
 reset();set(ops[o],n,ks[k]);started=0;for(i=0;i<4;i++){if(i)y2_open(0);rc=y2_put(N,"Music/B/C","x.flac",1,i>0&&started,cb,0);if(rc!=Y2_LINK_LOST)break;}
 ck(rc==0&&is("Music/B/C/x.flac",N)&&files()==3,"put",ops[o],n,ks[k]);
 reset();set(ops[o],n,ks[k]);started=0;for(i=0;i<4;i++){if(i)y2_open(0);rc=y2_put(N,"Music/A","S.FLAC",1,i>0&&started,cb,0);if(rc!=Y2_LINK_LOST)break;}
 ck(rc==Y2_EXISTS&&files()==2,"put-exists",ops[o],n,ks[k]);
 reset();set(ops[o],n,ks[k]);for(i=0;i<4;i++){if(i)y2_open(0);rc=y2_delete("Music/A/s.flac",3000000);if(rc!=Y2_LINK_LOST)break;}
 ck((rc==0||(i&&rc==Y2_NOT_FOUND))&&files()==1&&is("Music/A/other.mp3",N)==0,"delete",ops[o],n,ks[k]);
 rc=y2_delete_empty_folder("Music/A");if(rc==Y2_LINK_LOST){y2_open(0);rc=y2_delete_empty_folder("Music/A");}ck(rc==Y2_DELETE_FAILED&&files()==1,"rmdir-nonempty",ops[o],n,ks[k]);
 ck(y2_delete_empty_folder("Music")==Y2_DELETE_FAILED,"rmdir-top","-",0,"-");
}
reset();ck(y2_delete("Music/A/s.flac",5)==Y2_CHANGED&&files()==2,"wrong size","-",0,"-");ck(y2_replace(N,"Music/A/s.flac",5,0,0,0)==Y2_CHANGED,"wrong size","-",0,"-");
printf("%d checks, %d bad\n",runs,bad);}
