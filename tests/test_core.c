#include "core.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
static Raw R[MAX_RAW]; static int N;
static Raw *add(int pid,int pp,const char*path,const char*args,double mb){Raw*r=&R[N++];memset(r,0,sizeof*r);r->pid=pid;r->ppid=pp;r->start=pid*10;r->mem=mb*MB;core_classify(r,path,args,0);return r;}
// Same, for a process whose environment holds the given "NAME=value".
static Raw *env(int pid,int pp,const char*path,const char*args,const char*e){Raw*r=add(pid,pp,path,args,500);r->mark=agent_by_env(e)&255;return r;}
static Proc*P(Core*c,int pid){for(int i=0;i<c->n;i++)if(c->p[i].pid==pid)return&c->p[i];return 0;}
#define CL "/Users/v/.local/share/claude/versions/2.1.9"
#define ND "/Users/v/.nvm/versions/node/v24/bin/node"
static void tree(void){
  Core c;core_init(&c);N=0;
  add(10,1,"/Applications/iTerm.app/Contents/MacOS/iTerm2","iTerm2",300);
  add(11,10,"/bin/zsh","-zsh",5);
  add(12,11,CL,"claude",600);
  add(13,12,ND,"node\n/Users/v/x/mcp-server.js",200);           // MCP: started directly
  add(14,12,"/bin/zsh","/bin/zsh\n-c\nnpm test",5);
  add(15,14,ND,"npm test",120);
  add(16,15,ND,"node\n/Users/v/app/node_modules/.bin/vitest\nrun",800);
  add(17,16,ND,"node (vitest 1)",900);
  add(18,11,ND,"node\n/Users/v/my/server.js",900);               // mine, not Claude's
  add(19,14,"/opt/homebrew/bin/mongod","mongod",900);
  add(20,14,"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome","chrome",900);
  add(21,14,"/Users/v/Library/Caches/ms-playwright/chromium-1/chrome-mac/Chromium.app/Contents/MacOS/Chromium","Chromium",900);
  add(22,14,"/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang","clang",300);
  add(30,1,"/opt/homebrew/bin/codex","codex",200);
  add(31,30,ND,"node\n/Users/v/node_modules/jest/bin/jest.js",700);
  add(32,30,ND,"npm exec @x/some-mcp",100);
  add(33,32,"/bin/sh","sh\n-c\nx",2); add(34,33,ND,"node\nz.js",300);
  add(35,12,ND,"npm exec @y/tool",100); add(36,35,"/bin/sh","sh",2); add(37,36,ND,"node\nz.js",300);
  core_update(&c,R,N);
  int yes[]={15,16,17,21,22,31},no[]={10,11,12,13,14,18,19,20,30,32,33,34,35,37};
  for(unsigned i=0;i<sizeof yes/4;i++){Proc*p=P(&c,yes[i]);if(!p||!core_candidate(&c,p)){printf("should be a candidate: %d\n",yes[i]);abort();}}
  for(unsigned i=0;i<sizeof no/4;i++){Proc*p=P(&c,no[i]);if(p&&core_candidate(&c,p)){printf("must not be a candidate: %d\n",no[i]);abort();}}
  assert(!strcmp(P(&c,16)->label,"node (vitest)"));assert(!strcmp(P(&c,17)->label,"node (vitest 1)"));assert(!strcmp(P(&c,31)->label,"node (jest)"));
  c.watch[AGENT_CODEX]=false;assert(!core_candidate(&c,P(&c,31)));
  // parent died: still tracked; recycled pid: not
  N=0;add(17,1,ND,"node (vitest 1)",900);Raw*r=add(16,1,ND,"node\nx.js",900);r->start=999;
  Raw t=R[0];R[0]=R[1];R[1]=t;core_update(&c,R,N);
  assert(P(&c,17)&&core_candidate(&c,P(&c,17)));assert(!P(&c,16));
  puts("tree ok");
}
static void is(int want,const char*path,const char*args){int g=core_agent(path,args);if(g!=want){printf("%s %s: got %d, want %d\n",path,args,g,want);abort();}}
static void agents(void){
#define G "/opt/homebrew/lib/node_modules/"
  is(AGENT_CLAUDE,"/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe","claude");
  is(AGENT_CLAUDE,ND,"node\n/opt/homebrew/bin/claude");
  is(AGENT_CODEX,"/x/codex-aarch64-apple-darwin","codex");is(AGENT_CODEX,ND,"node\n/opt/homebrew/bin/codex");
  is(AGENT_GEMINI,ND,"node\n--no-warnings=DEP0040\n/opt/homebrew/bin/gemini");is(AGENT_GEMINI,ND,"node\n" G "@google/gemini-cli/bundle/gemini.js");
  is(AGENT_COPILOT,ND,"node\n/opt/homebrew/bin/copilot");is(AGENT_CURSOR,"/Users/v/.local/share/cursor-agent/versions/1/node","agent\nindex.js");
  is(AGENT_ANTIGRAVITY,"/usr/local/bin/agy","agy");is(AGENT_OPENCODE,G "opencode-ai/bin/opencode.exe","opencode");is(AGENT_AMP,"/x/amp.exe","amp");
  is(AGENT_QWEN,ND,"node\n/opt/homebrew/bin/qwen");is(AGENT_KIMI,ND,"node\n/opt/homebrew/bin/kimi");is(AGENT_GROK,"/opt/homebrew/bin/grok","grok");
  is(AGENT_KIRO,"/Users/v/.local/bin/kiro-cli-chat","kiro-cli-chat\nchat");is(AGENT_DROID,"/Users/v/.local/bin/droid","droid");
  is(AGENT_GOOSE,"/Applications/Goose.app/Contents/Resources/bin/goosed","goosed\nagent");is(AGENT_AIDER,"/opt/homebrew/bin/python3.12","python\n/Users/v/.local/bin/aider");
  is(AGENT_AIDER,"/opt/homebrew/bin/python3.12","python\n-m\naider");is(AGENT_CLINE,"/opt/homebrew/bin/cline","cline");is(AGENT_KILO,"/x/kilo","kilo");
  is(AGENT_CRUSH,"/opt/homebrew/bin/crush","crush");is(AGENT_PI,ND,"node\n/opt/homebrew/bin/pi");is(AGENT_JUNIE,"/Users/v/.local/bin/junie","junie");
  is(AGENT_AUGGIE,ND,"node\n/opt/homebrew/bin/auggie");is(AGENT_CONTINUE,ND,"node\n/opt/homebrew/bin/cn");
  is(AGENT_OPENHANDS,"/Users/v/.local/share/uv/tools/openhands/bin/python","python\nopenhands");is(AGENT_VIBE,"/Users/v/.local/share/uv/tools/mistral-vibe/bin/python","python\nvibe");
  is(0,ND,"node\nserver.js");is(0,ND,"node\n/Users/v/app/pi.js");is(0,ND,"node\n-r\nts-node/register\nx.ts");is(0,"/usr/bin/vim","vim\nclaude");is(0,"/bin/zsh","-zsh");
  for(int i=1;i<AGENT_COUNT;i++)assert(agent_key(i)&&agent_title(i));

  assert(agent_by_env("CLAUDECODE=1")==(AGENT_CLAUDE|1<<8));assert((agent_by_env("AI_AGENT=claude-code_2.1_agent")&255)==AGENT_CLAUDE);
  assert((agent_by_env("AI_AGENT=github_copilot_vscode_agent")&255)==AGENT_COPILOT);assert((agent_by_env("AI_AGENT=brand-new")&255)==AGENT_OTHER);
  assert((agent_by_env("AGENT=amp")&255)==AGENT_AMP);assert((agent_by_env("AGENT=goose")&255)==AGENT_GOOSE);
  assert(!agent_by_env("AGENT=x"));assert(!agent_by_env("CLAUDECODE="));assert(!agent_by_env("CLAUDECODE=0"));assert(!agent_by_env("CLAUDECODE_X=1"));assert(!agent_by_env("PATH=/bin"));assert(!agent_by_env(""));assert(!agent_by_env("A"));

  Core c;core_init(&c);N=0;
#define ED "/Applications/Cursor.app/Contents/MacOS/Cursor"
  add(10,1,ED,"Cursor",900);
  add(11,10,"/bin/zsh","-zsh",5);add(12,11,ND,"node\nmine.js",900);                              // my terminal in the editor
  add(13,10,"/bin/zsh","zsh",5);env(14,13,ND,"node\nvitest.js","CURSOR_AGENT=1");                // the agent's terminal
  env(15,10,ND,"node\nmcp-server.js","CURSOR_AGENT=1");env(16,1,ND,"node\nlost.js","CLAUDECODE=1");  // MCP; parent already gone
  add(20,1,ND,"node\n/opt/homebrew/bin/gemini",300);env(21,20,ND,"node\ntool.js","GEMINI_CLI=1");  // Gemini marks its servers too
  add(22,20,"/bin/bash","bash\n-c\nx",5);add(23,22,ND,"node\njest.js",500);
  add(30,1,"/opt/homebrew/bin/goose","goose",100);env(31,30,ND,"node\nbuild.js","GOOSE_TERMINAL=1");add(32,30,ND,"node\nserver.js",500);
  env(33,1,"/opt/homebrew/bin/postgres","postgres","CLAUDECODE=1");
  core_update(&c,R,N);
  int yes[]={14,16,23,31},own[]={AGENT_CURSOR,AGENT_CLAUDE,AGENT_GEMINI,AGENT_GOOSE},no[]={10,11,12,13,15,20,21,22,30,32,33};
  for(unsigned i=0;i<sizeof yes/4;i++){Proc*p=P(&c,yes[i]);if(!p||!core_candidate(&c,p)||p->owner!=own[i]){printf("agents: should be a candidate: %d\n",yes[i]);abort();}}
  for(unsigned i=0;i<sizeof no/4;i++){Proc*p=P(&c,no[i]);if(p&&core_candidate(&c,p)){printf("agents: must not be a candidate: %d\n",no[i]);abort();}}
  puts("agents ok");
}
typedef struct{double mem,peak,work;bool slow,pause,done;int pid;}W;
// Rough model: 16 GB Mac, 7.5 GB of other things, workers grow to their peak and then finish.
static int sim(int nw,double peakGB,Mode mode,bool verbose){
  Core c;core_init(&c);c.mode=mode;W w[32];double T=16,baseu=7.5;int pauses=0,crits=0,maxp=0;double minA=100,longest=0;double pt[32]={0};
  for(int i=0;i<nw;i++)w[i]=(W){0.12,peakGB*(0.7+0.6*((i*7)%5)/5.0),0,0,0,0,100+i};
  for(int t=0;t<3000;t++){
    double used=baseu,cache=0;N=0;add(12,1,CL,"claude",600);add(14,12,"/bin/zsh","zsh",5);
    int alive=0,running=0;
    for(int i=0;i<nw;i++)if(!w[i].done&&!w[i].pause)running++;
    for(int i=0;i<nw;i++){if(w[i].done)continue;alive++;
      if(!w[i].pause){double v=(w[i].slow?0.35:1.0)*(running>8?8.0/running:1);w[i].work+=v;w[i].mem=0.12+w[i].peak*(w[i].work<15?w[i].work/15:1);if(w[i].work>40){w[i].done=true;continue;}pt[i]=0;}
      else{pt[i]++;if(pt[i]>longest)longest=pt[i];}
      // the system gradually compresses paused pages
      double eff=w[i].pause?w[i].mem*(pt[i]>10?0.35:1-0.065*pt[i]):w[i].mem;used+=eff;
      Raw*r=add(w[i].pid,14,ND,"node (vitest)",w[i].mem*1024);r->stopped=w[i].pause;}
    (void)cache;if(!alive){if(verbose)printf("  done in %d s\n",t);printf("n=%d peak=%.1f mode=%d: end=%ds pauses=%d critical=%ds min free=%.0f%% longest pause=%.0fs\n",nw,peakGB,mode,t,pauses,crits,minA,longest);return t;}
    double av=100*(T-used)/T;if(av<minA)minA=av;Mem m={av<5?4:av<14?2:1,av<0?0:av,0,16*1024ull*MB};if(av<10)crits++;
    core_update(&c,R,N);Action a[64];int k=core_decide(&c,m,t,a,64);
    for(int j=0;j<k;j++){Proc*p=&c.p[a[j].idx];W*q=0;for(int i=0;i<nw;i++)if(w[i].pid==p->pid)q=&w[i];
      if(verbose)printf("  t=%3d free=%3.0f%% %s %d (%.1f GB)\n",t,av,(char*[]){"slow","unslow","PAUSE","resume"}[a[j].kind],p->pid,p->mem/1024.0/MB);
      if(mode==MODE_OBSERVE){continue;}
      switch(a[j].kind){case ACT_SLOW:p->slowed=q->slow=1;break;case ACT_UNSLOW:p->slowed=0;if(q)q->slow=0;break;case ACT_PAUSE:p->paused=q->pause=1;p->pausedAt=t;pauses++;break;case ACT_RESUME:p->paused=q->pause=0;p->spareUntil=t+4;p->resumedAt=t;break;}}
    int np=0;for(int i=0;i<nw;i++)np+=w[i].pause&&!w[i].done;if(np>maxp)maxp=np;
    assert(!(mode==MODE_SLOW&&pauses));
  }
  printf("n=%d peak=%.1f mode=%d: NEVER ENDS stuck=%d\n",nw,peakGB,mode,c.stuck);return -1;}
int main(void){tree();agents();
  for(int m=0;m<3;m++){assert(sim(4,0.8,m,0)>0);assert(sim(8,1.2,m,0)>0);assert(sim(12,1.5,m,0)>0);assert(sim(1,7,m,0)>0);assert(sim(2,5,m,0)>0);}
  puts("--- example");sim(8,1.2,MODE_FULL,1);return 0;}
