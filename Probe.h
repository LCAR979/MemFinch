#include <libproc.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include <string.h>
typedef struct {
 int parent, mine, traced;
 unsigned long long bytes, born, cpu;
 char path[4096];
} Entry;
static inline Entry inspectPID(int pid) {
 Entry e={0};
 struct proc_bsdinfo b={0};
 if(proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&b,sizeof b)!=sizeof b) return e;
 e.traced=(b.pbi_flags & PROC_FLAG_TRACED)!=0;
 e.parent=b.pbi_ppid; e.mine=b.pbi_uid==getuid();
 proc_pidpath(pid,e.path,sizeof e.path);
 e.path[sizeof(e.path)-1]=0;
 if(!e.path[0]) strlcpy(e.path,b.pbi_comm,sizeof e.path);
 struct rusage_info_v2 r={0};
 if(!proc_pid_rusage(pid,RUSAGE_INFO_V2,(rusage_info_t*)&r)){
  e.cpu=r.ri_user_time+r.ri_system_time; e.bytes=r.ri_phys_footprint; e.born=r.ri_proc_start_abstime;
 }
 return e;
}
static inline int pressure(void){
 int v=0; size_t n=sizeof v;
 return sysctlbyname("kern.memorystatus_vm_pressure_level",&v,&n,NULL,0)?0:v;
}
static inline unsigned long long swapped(void){
 struct xsw_usage x={0}; size_t n=sizeof x;
 return sysctlbyname("vm.swapusage",&x,&n,NULL,0)?0:x.xsu_used;
}

#include <mach/mach.h>
static inline int helperIdentity(pid_t pid, audit_token_t *token) {
 mach_port_t task=MACH_PORT_NULL;
 if (pid<=1 || pid==getpid() || task_name_for_pid(mach_task_self(),pid,&task)!=KERN_SUCCESS) return 0;
 mach_msg_type_number_t n=TASK_AUDIT_TOKEN_COUNT;
 kern_return_t result=task_info(task,TASK_AUDIT_TOKEN,(task_info_t)token,&n);
 mach_port_deallocate(mach_task_self(),task);
 return result==KERN_SUCCESS && n==TASK_AUDIT_TOKEN_COUNT;
}

// Physical footprint of anonymous non-purgeable, wired and compressed pages.
static inline uint64_t usedPhysicalBytes(void) {
  vm_statistics64_data_t stats = {0};
  mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
  mach_port_t host = mach_host_self();
  kern_return_t result = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&stats, &count);
  mach_port_deallocate(mach_task_self(), host);
  if (result != KERN_SUCCESS || count < HOST_VM_INFO64_COUNT) return 0;
  uint64_t app = stats.internal_page_count > stats.purgeable_count
    ? stats.internal_page_count - stats.purgeable_count : 0;
  return (app + stats.wire_count + stats.compressor_page_count) * vm_kernel_page_size;
}

// KERN_PROCARGS2 also returns environment data. Walk argc entries only, expose
// only target options to Swift and clear the temporary buffer before releasing it.
#include <stdlib.h>
#include <limits.h>
static inline int hasSimulatorTarget(int pid, int (*matches)(const char *, const char *)) {
 int mib[] = { CTL_KERN, KERN_PROCARGS2, pid };
 size_t size = ARG_MAX;
 char *buffer = malloc(size);
 if (!buffer) return 0;
 int found = 0;
 if (sysctl(mib, 3, buffer, &size, NULL, 0) == 0 && size > sizeof(int)) {
  int argc;
  memcpy(&argc, buffer, sizeof(argc));
  char *end = buffer + size;
  char *p = memchr(buffer + sizeof(argc), 0, size - sizeof(argc));
  if (p) {
   while (p < end && !*p) ++p;
   const char *key = NULL;
   for (int i = 0; i < argc && p < end; i++) {
    char *next = memchr(p, 0, end - p);
    if (!next) break;
    if (key) {
     found = matches(key, p);
     key = NULL;
    } else if (!strcmp(p,"-destination") || !strcmp(p,"-sdk") || !strcmp(p,"-isysroot")
               || !strcmp(p,"-target") || !strcmp(p,"--target") || !strcmp(p,"-triple")
               || !strcmp(p,"--sysroot")) {
     key = p;
    } else if (!strncmp(p,"--target=",9)) found = matches("--target",p+9);
    else if (!strncmp(p,"--sysroot=",10)) found = matches("--sysroot",p+10);
    else if (!strncmp(p,"SDKROOT=",8)) found = matches("SDKROOT",p+8);
    if (found) break;
    p = next + 1;
   }
  }
 }
 memset_s(buffer, ARG_MAX, 0, ARG_MAX);
 free(buffer);
 return found;
}
