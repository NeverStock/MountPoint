// SPDX-License-Identifier: GPL-2.0-or-later
#include <stdlib.h>
#include <mach/mach_time.h>
#include <sys/resource.h>
#include <libproc.h>
#include <stdio.h>
#include <time.h>
int main(int argc,char **argv) {
  mach_timebase_info_data_t b; mach_timebase_info(&b);
  double unit=(double)b.numer/b.denom/1e6;
  if(argc<2 || argc>32) return 1;
  int pid[32];
  for(int j=1; j<argc; ++j) {
    pid[j-1]=atoi(argv[j]);
    if(pid[j-1]<=0) return 1;
  }
  for(int i=0;i<argc-1;++i){
    struct rusage_info_v6 s={0};
    if(proc_pid_rusage(pid[i],RUSAGE_INFO_V6,(rusage_info_t*)&s))return 1;
    printf("%d %.5f %.5f %.3f %llu %llu\n",pid[i],mach_continuous_time()*unit/1000,
        (s.ri_user_time+s.ri_system_time)*unit,s.ri_phys_footprint/1048576.,s.ri_energy_nj,s.ri_interrupt_wkups);
  }
}
