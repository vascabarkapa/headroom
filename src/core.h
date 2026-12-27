// Headroom's logic. Plain C with no macOS calls, so it can be tested on its own.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#define MB (1024ull * 1024ull)
#define MAX_RAW 3000
#define MAX_PROC 512
#define MIN_ACT (100 * MB)   // smaller processes are left alone

enum { AGENT_NONE, AGENT_CLAUDE, AGENT_CODEX, AGENT_GEMINI, AGENT_COPILOT, AGENT_CURSOR, AGENT_ANTIGRAVITY, AGENT_OPENCODE,
  AGENT_AMP, AGENT_QWEN, AGENT_KIMI, AGENT_GROK, AGENT_KIRO, AGENT_DROID, AGENT_GOOSE, AGENT_AIDER, AGENT_CLINE, AGENT_KILO,
  AGENT_CRUSH, AGENT_PI, AGENT_JUNIE, AGENT_AUGGIE, AGENT_CONTINUE, AGENT_OPENHANDS, AGENT_VIBE, AGENT_TRAE, AGENT_OTHER, AGENT_COUNT };
typedef enum { MODE_OBSERVE = 0, MODE_SLOW = 1, MODE_FULL = 2 } Mode;
typedef enum { ACT_SLOW, ACT_UNSLOW, ACT_PAUSE, ACT_RESUME } ActKind;

typedef struct {            // one process, as the system sees it
  int pid, ppid;
  uint64_t start, mem;
  bool stopped;
  // The rest is worked out once, when the process first appears.
  bool shell, safe, mcp;    // safe: a program we never touch
  uint8_t agent, mark;      // the agent it is; the agent its environment names
  bool settled;             // old enough that its name will not change
  char comm[17], label[64];
} Raw;

typedef struct {            // a process we track
  int pid, ppid;
  uint64_t start, mem;
  bool seen, stopped;
  int agent;                // the agent it is, or -1 if we never touch it
  int owner;                // who started it (0 = leave alone)
  bool slowed, paused, manual, handsoff, obsSlow, obsPause;
  char plan;                // 'S' or 'P' while we are about to slow or pause it
  double pausedAt, resumedAt, spareUntil;
  char label[64];
} Proc;

typedef struct { int level; double avail; uint64_t used, total; } Mem; // level: 1, 2, 4

typedef struct {
  Proc p[MAX_PROC]; int n;
  Mode mode;
  double tight, crit;       // thresholds in % of free memory
  bool watch[AGENT_COUNT];
  int state;                // 0 OK, 1 tight, 2 critical
  double stateSince, lastPause, lastResume, lastT, lastAvail, slope;
  bool stuck;
} Core;

typedef struct { ActKind kind; int idx; } Action;

void core_init(Core *c);
void core_classify(Raw *r, const char *path, const char *args, int mark);   // args separated by '\n'
int  core_agent(const char *path, const char *args);
bool core_shell(const char *path);
bool core_protected(const char *path);
void core_label(const char *path, const char *args, char *out, int n);
void core_update(Core *c, const Raw *r, int n);
int  core_decide(Core *c, Mem m, double now, Action *out, int max);
bool core_candidate(const Core *c, const Proc *p);

const char *agent_key(int id);
const char *agent_title(int id);
bool agent_direct(int id);
bool agent_marks(int id);
int  agent_by_name(const char *s);
int  agent_by_path(const char *s);
int  agent_by_env(const char *s);   // "NAME=value" -> agent id | rank << 8, or 0
