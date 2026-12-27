#include "core.h"
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *base(const char *s) { const char *b = strrchr(s, '/'); return b ? b + 1 : s; }
static bool ieq(const char *a, const char *b) {
  while (*a && *b) if (tolower((unsigned char)*a++) != tolower((unsigned char)*b++)) return false;
  return *a == *b;
}
static bool in(const char *s, const char *const *l) { for (; *l; l++) if (ieq(s, *l)) return true; return false; }
static bool starts(const char *s, const char *p) { return !strncmp(s, p, strlen(p)); }

static bool arg(const char *args, int k, char *out, int n) {
  while (k-- > 0) { args = strchr(args, '\n'); if (!args) { out[0] = 0; return false; } args++; }
  int i = 0; while (args[i] && args[i] != '\n' && i < n - 1) { out[i] = args[i]; i++; }
  out[i] = 0; return i > 0;
}

void core_init(Core *c) {
  memset(c, 0, sizeof *c);
  c->tight = 20; c->crit = 10; for (int i = 1; i < AGENT_COUNT; i++) c->watch[i] = true;
  c->lastPause = c->lastResume = -1e9; c->lastT = -1;
}

static bool runtime(const char *b) {
  static const char *const l[] = {"node", "bun", "deno", 0};
  return in(b, l) || !strncasecmp(b, "python", 6);
}

int core_agent(const char *path, const char *args) {
  char a[1024]; int id = agent_by_path(path);
  if (!id) id = agent_by_name(path);
  if (!id && arg(args, 0, a, sizeof a)) id = agent_by_name(a);
  if (id || !runtime(base(path))) return id;
  // Many agents are scripts, so the program is node or python and the first argument that is not an option names the agent.
  for (int k = 1; k < 12 && arg(args, k, a, sizeof a); k++) {
    if (!strcmp(a, "-m")) return arg(args, k + 1, a, sizeof a) ? agent_by_name(a) : AGENT_NONE;
    if (!strcmp(a, "-r") || !strcmp(a, "--require") || !strcmp(a, "--import") || !strcmp(a, "--loader")) { k++; continue; }
    if (a[0] == '-') continue;
    id = agent_by_path(a); return id ? id : agent_by_name(a);
  }
  return AGENT_NONE;
}

bool core_shell(const char *path) {
  static const char *const l[] = {"sh", "bash", "zsh", "fish", "dash", "tcsh", "ksh", 0};
  return in(base(path), l);
}

bool core_protected(const char *path) {
  static const char *const l[] = {"postgres", "mysqld", "mongod", "redis-server", "docker", "colima",
    "limactl", "ssh", "sshd", "ssh-agent", "git", "sudo", "tmux", "screen", "launchd", 0};
  const char *b = base(path);
  if (in(b, l) || starts(b, "com.docker") || starts(b, "qemu-system") || core_shell(path)) return true;
  if (strstr(path, "/Contents/Developer/")) return false;   // Xcode tools (clang, swiftc...)
  return starts(path, "/System/") || strstr(path, "/Applications/") != NULL;
}

void core_label(const char *path, const char *args, char *out, int n) {
  const char *b = base(path); char a[1024], tool[1024] = "";
  arg(args, 0, a, sizeof a);
  if (strchr(a, '(') && a[0] != '/') { snprintf(out, n, "%s", a); return; }   // e.g. "node (vitest 3)"
  static const char *const rt[] = {"node", "bun", "deno", "ruby", "java", 0};
  if (in(b, rt) || !strncasecmp(b, "python", 6)) {
    for (int k = 1; k < 24 && arg(args, k, a, sizeof a); k++) {
      if (!strcmp(a, "-m") || !strcmp(a, "-jar")) { if (arg(args, k + 1, a, sizeof a)) snprintf(tool, sizeof tool, "%s", base(a)); break; }
      if (!strcmp(a, "-r") || !strcmp(a, "--require") || !strcmp(a, "--import") || !strcmp(a, "--loader")) { k++; continue; }
      if (a[0] == '-') continue;
      char *nm = NULL, *q = a; while ((q = strstr(q, "/node_modules/"))) { nm = q + 14; q = nm; }
      if (nm) {
        if (starts(nm, ".bin/")) nm += 5;
        char *s = strchr(nm, '/'); if (s && nm[0] == '@') s = strchr(s + 1, '/'); if (s) *s = 0;
        snprintf(tool, sizeof tool, "%s", nm);
      } else snprintf(tool, sizeof tool, "%s", base(a));
      break;
    }
  }
  if (tool[0]) snprintf(out, n, "%s (%.50s)", !strncasecmp(b, "python", 6) ? "python" : b, tool);
  else snprintf(out, n, "%s", b[0] ? b : "?");
}

static bool has_mcp(const char *s) {
  for (; *s; s++) if (tolower((unsigned char)s[0]) == 'm' && tolower((unsigned char)s[1]) == 'c' && tolower((unsigned char)s[2]) == 'p') return true;
  return false;
}

void core_classify(Raw *r, const char *path, const char *args, int mark) {
  r->agent = (uint8_t)core_agent(path, args); r->mark = (uint8_t)mark;
  r->shell = core_shell(path); r->safe = core_protected(path); r->mcp = has_mcp(args);
  core_label(path, args, r->label, sizeof r->label);
}

static int cmp_raw(const void *a, const void *b) { return ((const Raw *)a)->pid - ((const Raw *)b)->pid; }
static const Raw *find(const Raw *r, int n, int pid) { static Raw k; k.pid = pid; return bsearch(&k, r, n, sizeof *r, cmp_raw); }

// r must be sorted by pid.
void core_update(Core *c, const Raw *r, int n) {
  for (int i = 0; i < c->n; i++) c->p[i].seen = false;
  for (int i = 0; i < n; i++) {
    int ag = r[i].agent, own = 0; bool inside = false;
    if (!ag) {
      const Raw *x = &r[i];
      for (int d = 0; d < 64 && x->ppid > 1; d++) {
        const Raw *up = find(r, n, x->ppid);
        if (!up || up == x) break;
        int ua = up->agent;
        if (ua) {
          // Commands go through a shell. Processes started directly are usually MCP servers: the agent waits on them, so leave them alone.
          bool cmd = x->shell || (!x->mcp && (agent_direct(ua) || (agent_marks(ua) && x->mark == ua)));
          own = cmd ? ua : 0; inside = true; break;
        }
        x = up;
      }
      // No agent above it: it runs inside an editor, or its parent is gone. Then its environment tells who started it.
      if (!inside && !r[i].mcp) own = r[i].mark;
    }
    int k = -1;
    for (int j = 0; j < c->n; j++) if (c->p[j].pid == r[i].pid && c->p[j].start == r[i].start) { k = j; break; }
    if (k < 0) {
      if (!own || c->n >= MAX_PROC) continue;
      k = c->n++; memset(&c->p[k], 0, sizeof(Proc));
      c->p[k].pid = r[i].pid; c->p[k].start = r[i].start;
    }
    Proc *p = &c->p[k];
    p->seen = true; p->ppid = r[i].ppid; p->mem = r[i].mem; p->stopped = r[i].stopped; p->agent = ag;
    if (own) p->owner = own;                      // if its parent dies, we still know whose it is
    if (!ag && r[i].safe) p->agent = -1;
    memcpy(p->label, r[i].label, sizeof p->label);
  }
  int w = 0; for (int i = 0; i < c->n; i++) if (c->p[i].seen) { if (w != i) c->p[w] = c->p[i]; w++; }
  c->n = w;
}

bool core_candidate(const Core *c, const Proc *p) { return p->owner > 0 && c->watch[p->owner] && p->agent == 0; }

int core_decide(Core *c, Mem m, double now, Action *out, int max) {
  int k = 0;
  // How fast memory is disappearing (% per second), so we react before it gets tight.
  if (c->lastT >= 0 && now > c->lastT) {
    double s = (m.avail - c->lastAvail) / (now - c->lastT);
    c->slope = 0.5 * c->slope + 0.5 * s;
  }
  c->lastT = now; c->lastAvail = m.avail;
  double pred = m.avail + (c->slope < 0 ? c->slope * 6 : 0);
  bool crit = m.level >= 4 || m.avail <= c->crit || (m.avail <= c->tight && pred <= c->crit);
  bool tight = m.avail <= c->tight || (m.level >= 2 && m.avail <= c->tight + 15) || (m.avail <= c->tight + 15 && pred <= c->tight);
  bool calm = m.avail >= c->tight + 5 && !tight && m.level < 4;
  int st = crit ? 2 : tight ? 1 : calm ? 0 : (c->state ? 1 : 0);
  if (st != c->state) { c->state = st; c->stateSince = now; }
  double held = now - c->stateSince;

  int run[MAX_PROC], nr = 0, paused = 0, oldest = -1; bool anySlow = false;
  for (int i = 0; i < c->n; i++) {
    Proc *p = &c->p[i];
    if (p->paused && !p->stopped && now - p->pausedAt > 3) p->paused = p->manual = false;  // someone else resumed it
    if (p->slowed) anySlow = true;
    if (p->paused) { if (!p->manual) { paused++; if (oldest < 0 || p->pausedAt < c->p[oldest].pausedAt) oldest = i; } continue; }
    if (core_candidate(c, p) && !p->handsoff && !p->stopped && p->mem >= MIN_ACT) run[nr++] = i;
  }
  c->stuck = false;
  // A resumed process brings its memory back from disk, so there must be room for it.
  bool room = oldest >= 0 && (!m.total || m.avail - 65.0 * (double)c->p[oldest].mem / (double)m.total > c->crit + 3);

  if (st == 0) {
    if (oldest >= 0) {
      for (int j = 0; j < nr; j++) if (c->p[run[j]].slowed && k < max) out[k++] = (Action){ACT_UNSLOW, run[j]};
      if ((room || nr == 0) && held >= 4 && now - c->lastResume >= 5 && k < max) { out[k++] = (Action){ACT_RESUME, oldest}; c->lastResume = now; }
    } else if (held >= 10) {
      for (int i = 0; i < c->n; i++) {
        c->p[i].obsSlow = c->p[i].obsPause = false;
        // children inherit the slowdown, so restore everything
        if (anySlow && c->p[i].owner && k < max) out[k++] = (Action){ACT_UNSLOW, i};
      }
    }
    return k;
  }

  if (c->mode == MODE_OBSERVE) {
    int left = 0, big = -1;
    for (int j = 0; j < nr; j++) {
      Proc *p = &c->p[run[j]];
      if (!p->obsSlow && k < max) { p->obsSlow = true; out[k++] = (Action){ACT_SLOW, run[j]}; }
      if (!p->obsPause) { left++; if (big < 0 || p->mem > c->p[big].mem) big = run[j]; }
    }
    if (st == 2 && (left > 1 || held >= 2) && big >= 0 && k < max) { c->p[big].obsPause = true; out[k++] = (Action){ACT_PAUSE, big}; }
  } else {
    // When some are paused, the rest run at full speed: the sooner they finish, the sooner memory frees up.
    for (int j = 0; j < nr; j++) if (c->p[run[j]].slowed != (paused == 0) && k < max)
      out[k++] = (Action){paused ? ACT_UNSLOW : ACT_SLOW, run[j]};
  }

  if (c->mode == MODE_FULL && st == 2 && now - c->lastPause >= 2) {
    int v[MAX_PROC], nv = 0;
    for (int j = 0; j < nr; j++) if (c->p[run[j]].spareUntil <= now) v[nv++] = run[j];
    for (int a = 0; a < nv; a++) for (int b = a + 1; b < nv; b++)
      if (c->p[v[b]].resumedAt > c->p[v[a]].resumedAt ||
          (c->p[v[b]].resumedAt == c->p[v[a]].resumedAt && c->p[v[b]].mem > c->p[v[a]].mem)) { int t = v[a]; v[a] = v[b]; v[b] = t; }
    // First the heaviest half, then one at a time (the last resumed goes first, so the earlier ones can finish).
    // The last one running gets a little more time to finish by itself.
    int take = nr > 1 ? (paused ? 1 : (nr + 1) / 2) : (held >= 2 ? 1 : 0);
    if (nr > 1 && take >= nr) take = nr - 1;
    for (int a = 0; a < take && a < nv && k < max; a++) { out[k++] = (Action){ACT_PAUSE, v[a]}; c->lastPause = now; }
  }

  if (oldest >= 0 && now - c->lastPause >= 5) {
    double w = now - c->p[oldest].pausedAt;
    bool go = false;
    if (st == 1 && nr == 0 && now - c->lastResume >= 5) go = true;            // nothing is running: let one finish
    if (st == 1 && room && w >= 75 && now - c->lastResume >= 10) go = true;           // so it does not hit a timeout
    if (st == 2 && nr == 0 && w >= 60) c->stuck = true;                       // this needs a person
    if (go && k < max) { out[k++] = (Action){ACT_RESUME, oldest}; c->lastResume = now; }
  }
  return k;
}
