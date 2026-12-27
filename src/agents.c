// The AI agents Headroom knows. To add one, add an id in core.h and a row here.
#include "core.h"
#include <stdio.h>
#include <string.h>
#include <strings.h>

// key: name in settings; names: program names; paths: parts of the program's path.
// DIRECT: starts commands without a shell. MARKS: puts its environment variable only on commands, not on MCP servers.
enum { DIRECT = 1, MARKS = 2 };
typedef struct { const char *key, *title, *names[4], *paths[3]; int flags; } Agent;
static const Agent A[AGENT_COUNT] = {
  [AGENT_CLAUDE]      = {"claude", "Claude", {"claude"}, {"/claude/versions/", "/Claude.app/", "/@anthropic-ai/claude-code/"}, 0},
  [AGENT_CODEX]       = {"codex", "Codex", {"codex"}, {"/Codex.app/", "/@openai/codex/"}, DIRECT},
  [AGENT_GEMINI]      = {"gemini", "Gemini CLI", {"gemini"}, {"/@google/gemini-cli/"}, 0},
  [AGENT_COPILOT]     = {"copilot", "GitHub Copilot", {"copilot"}, {"/@github/copilot/"}, MARKS},
  [AGENT_CURSOR]      = {"cursor", "Cursor", {"cursor-agent"}, {"/cursor-agent/"}, MARKS},
  [AGENT_ANTIGRAVITY] = {"antigravity", "Antigravity", {"agy"}, {0}, 0},
  [AGENT_OPENCODE]    = {"opencode", "OpenCode", {"opencode", "opencode-cli"}, {"/opencode-ai/"}, 0},
  [AGENT_AMP]         = {"amp", "Amp", {"amp"}, {"/@sourcegraph/amp/", "/@ampcode/"}, 0},
  [AGENT_QWEN]        = {"qwen", "Qwen Code", {"qwen"}, {"/@qwen-code/"}, 0},
  [AGENT_KIMI]        = {"kimi", "Kimi", {"kimi"}, {"/kimi-cli/", "/@moonshot-ai/kimi-code/"}, 0},
  [AGENT_GROK]        = {"grok", "Grok", {"grok"}, {"/@xai-official/grok/", "/@vibe-kit/grok-cli/"}, 0},
  [AGENT_KIRO]        = {"kiro", "Kiro CLI", {"kiro-cli", "kiro-cli-chat", "qchat"}, {0}, 0},
  [AGENT_DROID]       = {"droid", "Droid", {"droid"}, {"/@factory/cli/"}, 0},
  [AGENT_GOOSE]       = {"goose", "Goose", {"goose", "goosed"}, {0}, MARKS},
  [AGENT_AIDER]       = {"aider", "Aider", {"aider"}, {"/aider-chat/"}, DIRECT},
  [AGENT_CLINE]       = {"cline", "Cline", {"cline"}, {0}, MARKS},
  [AGENT_KILO]        = {"kilo", "Kilo Code", {"kilo", "kilocode"}, {"/@kilocode/cli/"}, 0},
  [AGENT_CRUSH]       = {"crush", "Crush", {"crush"}, {"/@charmland/crush/"}, MARKS},
  [AGENT_PI]          = {"pi", "Pi", {"pi"}, {"/pi-coding-agent/"}, 0},
  [AGENT_JUNIE]       = {"junie", "Junie", {"junie"}, {"/@jetbrains/junie"}, 0},
  [AGENT_AUGGIE]      = {"auggie", "Augment", {"auggie"}, {"/@augmentcode/auggie/"}, 0},
  [AGENT_CONTINUE]    = {"continue", "Continue", {"cn"}, {"/@continuedev/cli/"}, 0},
  [AGENT_OPENHANDS]   = {"openhands", "OpenHands", {"openhands"}, {"/tools/openhands/"}, 0},
  [AGENT_VIBE]        = {"vibe", "Mistral Vibe", {"vibe"}, {"/mistral-vibe/"}, 0},
  [AGENT_TRAE]        = {"trae", "Trae", {"trae-cli"}, {0}, 0},
  [AGENT_OTHER]       = {"other", "Other agents", {0}, {0}, 0},
};

// Environment variables agents put on the commands they run. This is how agents inside editors are recognized.
// The highest rank wins: Amp also sets CLAUDECODE, and Qwen Code is built on Gemini CLI.
static const struct { const char *name; uint8_t id, rank; } M[] = {
  {"CLAUDECODE", AGENT_CLAUDE, 1}, {"GEMINI_CLI", AGENT_GEMINI, 1}, {"OPENCODE", AGENT_OPENCODE, 1},
  {"CODEX_THREAD_ID", AGENT_CODEX, 2}, {"CODEX_SANDBOX", AGENT_CODEX, 2}, {"CODEX_CI", AGENT_CODEX, 2},
  {"COPILOT_CLI", AGENT_COPILOT, 2}, {"COPILOT_AGENT", AGENT_COPILOT, 2}, {"COPILOT_AGENT_SESSION_ID", AGENT_COPILOT, 2},
  {"CURSOR_AGENT", AGENT_CURSOR, 2}, {"ANTIGRAVITY_AGENT", AGENT_ANTIGRAVITY, 2}, {"AMP_CURRENT_THREAD_ID", AGENT_AMP, 2},
  {"QWEN_CODE", AGENT_QWEN, 2}, {"GROK_AGENT", AGENT_GROK, 2}, {"GOOSE_TERMINAL", AGENT_GOOSE, 2}, {"CLINE_ACTIVE", AGENT_CLINE, 2},
  {"CRUSH", AGENT_CRUSH, 2}, {"PI_CODING_AGENT", AGENT_PI, 2}, {"JUNIE_DATA", AGENT_JUNIE, 2}, {"AUGMENT_AGENT", AGENT_AUGGIE, 2},
  {"TRAE_AI_SHELL_ID", AGENT_TRAE, 2},
};

const char *agent_key(int id) { return A[id].key; }
const char *agent_title(int id) { return A[id].title; }
bool agent_direct(int id) { return A[id].flags & DIRECT; }
bool agent_marks(int id) { return A[id].flags & MARKS; }

int agent_by_name(const char *s) {
  char b[24]; const char *e = strrchr(s, '/'); if (e) s = e + 1;
  size_t n = strlen(s); if (n > 4 && !strcmp(s + n - 4, ".exe")) n -= 4;
  if (!strncmp(s, "codex-", 6)) return AGENT_CODEX;
  if (!n || n >= sizeof b) return AGENT_NONE;
  memcpy(b, s, n); b[n] = 0;
  for (int i = 1; i < AGENT_COUNT; i++) for (int k = 0; k < 4 && A[i].names[k]; k++) if (!strcasecmp(b, A[i].names[k])) return i;
  return AGENT_NONE;
}

int agent_by_path(const char *s) {
  for (int i = 1; i < AGENT_COUNT; i++) for (int k = 0; k < 3 && A[i].paths[k]; k++) if (strstr(s, A[i].paths[k])) return i;
  return AGENT_NONE;
}

// AGENT and AI_AGENT carry a name, e.g. "goose", "claude-code_2.1_agent" or "github_copilot_vscode_agent".
static int by_value(const char *v) {
  for (int i = 1; i < AGENT_OTHER; i++) if (!strcasecmp(v, A[i].key) || (strlen(A[i].key) > 3 && strcasestr(v, A[i].key))) return i;
  return AGENT_NONE;
}

int agent_by_env(const char *s) {
  const char *v = strchr(s, '='); if (!v || !v[1] || !strcmp(v, "=0") || !strcmp(v, "=false")) return AGENT_NONE;
  size_t n = (size_t)(v++ - s);
  if (n == 5 && !memcmp(s, "AGENT", 5)) { int id = by_value(v); return id ? id | 3 << 8 : AGENT_NONE; }
  if (n == 8 && !memcmp(s, "AI_AGENT", 8)) { int id = by_value(v); return (id ? id : AGENT_OTHER) | 3 << 8; }
  for (size_t i = 0; i < sizeof M / sizeof *M; i++) if (s[0] == M[i].name[0] && strlen(M[i].name) == n && !memcmp(s, M[i].name, n)) return M[i].id | M[i].rank << 8;
  return AGENT_NONE;
}
