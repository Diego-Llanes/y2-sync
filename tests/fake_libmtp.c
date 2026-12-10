#include <libmtp.h>
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
/* env ROOT = dir. File $ROOT/../fault holds "op n kind": on the n-th call of op: die-before, die-after, hang, empty (link dead from then on). Fires once. */
static char *paths[10000]; static int np=1; static int dead; static LIBMTP_mtpdevice_t D; static LIBMTP_devicestorage_t S; static LIBMTP_error_t E;
static const char*root(){return getenv("ROOT");}
static char ff[2000]; static char kind[32];
static int fault(const char*op){char o[32];int n;snprintf(ff,2000,"%s.fault",root());FILE*f=fopen(ff,"r");if(!f)return 0;if(fscanf(f,"%31s %d %31s",o,&n,kind)!=3){fclose(f);return 0;}fclose(f);if(strcmp(o,op))return 0;if(n>1){f=fopen(ff,"w");fprintf(f,"%s %d %s",o,n-1,kind);fclose(f);return 0;}unlink(ff);
 if(!strcmp(kind,"before"))abort(); if(!strcmp(kind,"after"))return 1; if(!strcmp(kind,"hang"))sleep(1000); if(!strcmp(kind,"empty")){dead=1;return 2;}return 0;}
#define POST(x) if((x)==1)abort();
static uint32_t idof(const char*p){for(int i=1;i<np;i++)if(paths[i]&&!strcmp(paths[i],p))return i;paths[np]=strdup(p);return np++;}
static const char*pathof(uint32_t i){return i==0?root():paths[i];}
void LIBMTP_Init(void){} 
LIBMTP_error_number_t LIBMTP_Detect_Raw_Devices(LIBMTP_raw_device_t**r,int*n){*r=calloc(1,sizeof**r);(*r)->device_entry.vendor_id=0x525;(*r)->device_entry.product_id=0xa4aa;*n=1;return 0;}
LIBMTP_mtpdevice_t*LIBMTP_Open_Raw_Device_Uncached(LIBMTP_raw_device_t*r){return &D;}
void LIBMTP_Release_Device(LIBMTP_mtpdevice_t*d){}
int LIBMTP_Get_Storage(LIBMTP_mtpdevice_t*d,int s){if(dead)return -1;S.id=0xFFFF0002;S.StorageDescription="SD Card";S.FreeSpaceInBytes=1e10;S.MaxCapacity=2e10;d->storage=&S;return 0;}
char*LIBMTP_Get_Modelname(LIBMTP_mtpdevice_t*d){return strdup("Fake");}
LIBMTP_error_t*LIBMTP_Get_Errorstack(LIBMTP_mtpdevice_t*d){return 0;} void LIBMTP_Clear_Errorstack(LIBMTP_mtpdevice_t*d){}
LIBMTP_file_t*LIBMTP_new_file_t(void){return calloc(1,sizeof(LIBMTP_file_t));} void LIBMTP_destroy_file_t(LIBMTP_file_t*f){free(f->filename);free(f);}
static LIBMTP_file_t*meta(const char*p){struct stat st;if(stat(p,&st))return 0;LIBMTP_file_t*f=LIBMTP_new_file_t();f->item_id=idof(p);f->filename=strdup(strrchr(p,'/')+1);f->filesize=st.st_size;f->filetype=S_ISDIR(st.st_mode)?LIBMTP_FILETYPE_FOLDER:LIBMTP_FILETYPE_UNKNOWN;f->modificationdate=st.st_mtime;return f;}
int LIBMTP_Get_Children(LIBMTP_mtpdevice_t*d,uint32_t s,uint32_t p,uint32_t**o){if(dead)return -1;DIR*x=opendir(pathof(p));int n=0;struct dirent*e;while((e=readdir(x)))if(strcmp(e->d_name,".")&&strcmp(e->d_name,".."))n++;closedir(x);*o=malloc(4);return n;}
LIBMTP_file_t*LIBMTP_Get_Files_And_Folders(LIBMTP_mtpdevice_t*d,uint32_t s,uint32_t p){int k=fault("list");if(dead)return 0;char b[2000];snprintf(b,2000,"%s",pathof(p));DIR*x=opendir(b);LIBMTP_file_t*h=0;struct dirent*e;while((e=readdir(x)))if(strcmp(e->d_name,".")&&strcmp(e->d_name,"..")){char q[3000];snprintf(q,3000,"%s/%s",b,e->d_name);LIBMTP_file_t*f=meta(q);f->next=h;h=f;}closedir(x);POST(k);return h;}
LIBMTP_file_t*LIBMTP_Get_Filemetadata(LIBMTP_mtpdevice_t*d,uint32_t i){return dead?0:meta(pathof(i));}
uint32_t LIBMTP_Create_Folder(LIBMTP_mtpdevice_t*d,char*n,uint32_t p,uint32_t s){if(dead)return 0;char q[3000];snprintf(q,3000,"%s/%s",pathof(p),n);mkdir(q,0755);return idof(q);}
int LIBMTP_Send_File_From_File(LIBMTP_mtpdevice_t*d,char const*l,LIBMTP_file_t*f,LIBMTP_progressfunc_t cb,void const*c){char q[3000];snprintf(q,3000,"%s/%s",pathof(f->parent_id),f->filename);if(dead)return -1;FILE*a=fopen(l,"rb"),*b=fopen(q,"wb");char*buf=malloc(f->filesize);fread(buf,1,f->filesize,a);fwrite(buf,1,f->filesize/2,b);fflush(b);cb(f->filesize/2,f->filesize,c);int k=fault("send");if(dead)return -1;fwrite(buf+f->filesize/2,1,f->filesize-f->filesize/2,b);fclose(b);fclose(a);f->item_id=idof(q);cb(f->filesize,f->filesize,c);POST(k);return 0;}
int LIBMTP_GetPartialObject(LIBMTP_mtpdevice_t*d,uint32_t i,uint64_t o,uint32_t n,unsigned char**b,unsigned*g){int k=fault("read");if(dead)return -1;FILE*f=fopen(pathof(i),"rb");if(!f)return -1;fseek(f,o,0);*b=malloc(n);*g=fread(*b,1,n,f);fclose(f);POST(k);return 0;}
int LIBMTP_Get_File_To_File(LIBMTP_mtpdevice_t*d,uint32_t i,char const*l,LIBMTP_progressfunc_t cb,void const*c){int k=fault("get");if(dead)return -1;char q[4000];snprintf(q,4000,"cp '%s' '%s'",pathof(i),l);int r=system(q);POST(k);return r;}
int LIBMTP_Delete_Object(LIBMTP_mtpdevice_t*d,uint32_t i){int k=fault("delete");if(dead)return -1;char q[3000];snprintf(q,3000,"rm -rf '%s'",pathof(i));system(q);POST(k);return 0;}
int LIBMTP_Set_File_Name(LIBMTP_mtpdevice_t*d,LIBMTP_file_t*f,const char*n){int k=fault("rename");if(dead)return -1;char q[3000];snprintf(q,3000,"%s",pathof(f->item_id));char r[3000];snprintf(r,3000,"%s",q);strcpy(strrchr(r,'/')+1,n);rename(q,r);paths[f->item_id]=strdup(r);POST(k);return 0;}
