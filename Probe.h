#include <libproc.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include <string.h>
typedef struct {
 int parent, mine;
 unsigned long long bytes, born, cpu, io;
 char path[4096];
} Entry;
static inline Entry inspectPID(int pid) {
 Entry e={0};
 struct proc_bsdinfo b={0};
 if(proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&b,sizeof b)!=sizeof b) return e;
 e.parent=b.pbi_ppid; e.mine=b.pbi_uid==getuid();
 proc_pidpath(pid,e.path,sizeof e.path);
 e.path[sizeof(e.path)-1]=0;
 if(!e.path[0]) strlcpy(e.path,b.pbi_comm,sizeof e.path);
 struct rusage_info_v2 r={0};
 if(!proc_pid_rusage(pid,RUSAGE_INFO_V2,(rusage_info_t*)&r)){
  e.cpu=r.ri_user_time+r.ri_system_time; e.io=r.ri_diskio_bytesread+r.ri_diskio_byteswritten; e.bytes=r.ri_phys_footprint; e.born=r.ri_proc_start_abstime;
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
