#include "mac.h"
#include <errno.h>
#include <libproc.h>
#include <mach/mach.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

static bool info(int pid, struct proc_bsdinfo *b) {
  return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, b, sizeof *b) == (int)sizeof *b;
}
static uint64_t st(const struct proc_bsdinfo *b) { return b->pbi_start_tvsec * 1000000ull + b->pbi_start_tvusec; }

uint64_t mac_start(int pid, bool *stopped) {
  struct proc_bsdinfo b;
  if (!info(pid, &b)) return 0;
  if (stopped) *stopped = b.pbi_status == 4;    // SSTOP
  return st(&b);
}

Mem mac_memory(void) {
  static mach_port_t host; if (!host) host = mach_host_self();
  Mem m = {1, 100, 0, 0};
  static uint64_t total; size_t l = sizeof total; if (!total) sysctlbyname("hw.memsize", &total, &l, NULL, 0);
  m.total = total;
  int v = 0; l = sizeof v;
  if (!sysctlbyname("kern.memorystatus_vm_pressure_level", &v, &l, NULL, 0) && v > 0) m.level = v;
  vm_statistics64_data_t s; mach_msg_type_number_t c = HOST_VM_INFO64_COUNT;
  bool ok = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&s, &c) == KERN_SUCCESS;
  uint64_t pg = (uint64_t)getpagesize();
  if (ok) {
    uint64_t app = s.internal_page_count > s.purgeable_count ? s.internal_page_count - s.purgeable_count : 0;
    m.used = (app + s.wire_count + s.compressor_page_count) * pg;   // what Activity Monitor calls "Memory Used"
  }
  v = 0; l = sizeof v;
  if (!sysctlbyname("kern.memorystatus_level", &v, &l, NULL, 0) && v > 0) m.avail = v;
  else if (ok && m.total) m.avail = m.used < m.total ? 100.0 * (double)(m.total - m.used) / (double)m.total : 0;
  return m;
}

// Reads the arguments (separated by '\n') and returns the agent named by the environment. Nothing else from the environment is kept.
static int details(int pid, char *out, int n) {
  static size_t cap;
  out[0] = 0;
  if (!cap) { int mx = 0; size_t l = sizeof mx; int q[2] = {CTL_KERN, KERN_ARGMAX};
    cap = sysctl(q, 2, &mx, &l, NULL, 0) || mx <= 0 ? 1 << 20 : (size_t)mx; }
  static char *buf; if (!buf && !(buf = malloc(cap + 1))) return 0;
  int q[3] = {CTL_KERN, KERN_PROCARGS2, pid}; size_t l = cap;
  if (sysctl(q, 3, buf, &l, NULL, 0) || l <= sizeof(int)) return 0;
  buf[l] = 0;
  int argc; memcpy(&argc, buf, sizeof argc);
  char *p = buf + sizeof argc, *e = buf + l;
  while (p < e && *p) p++;                       // path
  while (p < e && !*p) p++;                      // zero padding
  int w = 0;
  for (int i = 0; i < argc && p < e; i++) {
    if (i && w < n - 1) out[w++] = '\n';
    while (p < e && *p) { if (w < n - 1) out[w++] = *p == '\n' ? ' ' : *p; p++; }
    p++;
  }
  out[w] = 0;
  int best = 0;
  while (p < e && *p) { int m = agent_by_env(p); if (m >> 8 > best >> 8) best = m; p += strlen(p) + 1; }
  return best & 255;
}

static int cmp(const void *a, const void *b) { return ((const Raw *)a)->pid - ((const Raw *)b)->pid; }

// Path, arguments and environment are read only for new processes; for known ones the result is copied from the previous list.
int mac_list(Raw *out, int max) {
  static int pids[8192]; static Raw *prev; static int np; static size_t cap;
  int n = proc_listpids(PROC_UID_ONLY, getuid(), pids, sizeof pids) / (int)sizeof *pids, k = 0; time_t t = time(NULL);
  for (int i = 0; i < n && k < max; i++) {
    struct proc_bsdinfo b; char path[PROC_PIDPATHINFO_MAXSIZE], args[1024];
    if (pids[i] <= 1 || pids[i] == getpid() || !info(pids[i], &b) || b.pbi_status == 5) continue;   // 5: SZOMB
    Raw *r = &out[k], *o; r->pid = pids[i];
    o = np ? bsearch(r, prev, (size_t)np, sizeof *r, cmp) : NULL;
    // For its first 20 s a process may still change its name (e.g. "node (vitest 1)"). A new comm means it became another program.
    if (o && o->start == st(&b) && o->settled && !strncmp(o->comm, b.pbi_comm, sizeof o->comm - 1)) *r = *o;
    else {
      if (proc_pidpath(pids[i], path, sizeof path) <= 0) continue;
      memset(r, 0, sizeof *r); r->pid = pids[i]; r->start = st(&b); r->settled = t - (time_t)b.pbi_start_tvsec > 20;
      strlcpy(r->comm, b.pbi_comm, sizeof r->comm);
      int mark = details(r->pid, args, sizeof args); core_classify(r, path, args, mark);
    }
    r->ppid = (int)b.pbi_ppid; r->stopped = b.pbi_status == 4; k++;
  }
  qsort(out, (size_t)k, sizeof *out, cmp);
  if ((size_t)k > cap) { Raw *x = realloc(prev, (size_t)(k + 64) * sizeof *x); if (!x) { np = 0; return k; } prev = x; cap = (size_t)k + 64; }
  memcpy(prev, out, (size_t)k * sizeof *out); np = k;
  return k;
}

uint64_t mac_footprint(int pid) {
  struct rusage_info_v2 u;
  return proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&u) ? 0 : u.ri_phys_footprint;
}

// Before every action, check that this is still the same process and not a new one with the same pid.
bool mac_slow(int pid, uint64_t start, bool on) {
  if (pid <= 1 || mac_start(pid, NULL) != start) return false;
  return setpriority(PRIO_DARWIN_PROCESS, (id_t)pid, on ? PRIO_DARWIN_BG : 0) == 0;
}
bool mac_signal(int pid, uint64_t start, int sig) {
  if (pid <= 1 || mac_start(pid, NULL) != start) return false;
  return kill(pid, sig) == 0;
}
