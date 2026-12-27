// Logika Headrooma. Čist C bez macOS poziva, da može da se testira odvojeno.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#define MB (1024ull * 1024ull)
#define MAX_RAW 3000
#define MAX_PROC 512
#define MIN_ACT (100 * MB)   // manje procese ne diramo

enum { AGENT_NONE = 0, AGENT_CLAUDE = 1, AGENT_CODEX = 2 };
typedef enum { MODE_OBSERVE = 0, MODE_SLOW = 1, MODE_FULL = 2 } Mode;
typedef enum { ACT_SLOW, ACT_UNSLOW, ACT_PAUSE, ACT_RESUME } ActKind;

typedef struct {            // jedan proces, onako kako ga sistem vidi
  int pid, ppid;
  uint64_t start, mem;
  bool stopped;
  char path[512];
  char args[768];          // argumenti razdvojeni sa '\n'
} Raw;

typedef struct {            // proces koji pratimo
  int pid, ppid;
  uint64_t start, mem;
  bool seen, stopped;
  int agent;                // da li je sam Claude/Codex
  int owner;                // ko ga je pokrenuo (0 = ne diramo)
  bool slowed, paused, manual, handsoff, obsSlow, obsPause;
  double pausedAt, resumedAt, spareUntil;
  char label[80];
} Proc;

typedef struct { int level; double avail; uint64_t used, total; } Mem; // level: 1, 2, 4

typedef struct {
  Proc p[MAX_PROC]; int n;
  Mode mode;
  double tight, crit;       // pragovi u % slobodne memorije
  bool watch[3];
  int state;                // 0 u redu, 1 tesno, 2 kritično
  double stateSince, lastPause, lastResume, lastT, lastAvail, slope;
  bool stuck;
} Core;

typedef struct { ActKind kind; int idx; } Action;

void core_init(Core *c);
int  core_agent(const char *path, const char *args);
bool core_shell(const char *path);
bool core_protected(const char *path);
void core_label(const char *path, const char *args, char *out, int n);
void core_update(Core *c, const Raw *r, int n);
int  core_decide(Core *c, Mem m, double now, Action *out, int max);
bool core_candidate(const Core *c, const Proc *p);
