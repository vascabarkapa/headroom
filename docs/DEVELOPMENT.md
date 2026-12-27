# Development

Technical notes for anyone who wants to build or change Headroom. For what the app does, see the [README](../README.md).

## Commands

You need macOS 12 or later and the Xcode Command Line Tools. Run these from a copy of the project:

```
./install.sh      # build, check and install into ~/Applications
./uninstall.sh    # stop and remove
./build.sh        # only build into build/Headroom.app
./test.sh         # logic tests
./package.sh      # build build/Headroom.dmg for a release
```

Run on its own, as in the README, `install.sh` downloads the latest release instead of building from source.

## Releasing

1. Set the version in `src/Info.plist`.
2. Run `./test.sh` and `./package.sh`.
3. Create a GitHub release and attach `build/Headroom.dmg`. Keep that file name, because the installer and the README link to it.

The app runs on Apple silicon and Intel. It is signed ad hoc and not notarized, so macOS blocks a downloaded copy until the user allows it. Files downloaded with `curl` are not affected.

## How it decides

The thresholds below apply to the "React normally" setting.

| State | When | What it does |
|---|---|---|
| OK | at least 25% of memory is free | resumes paused processes one by one, then restores full speed |
| Tight | 20% or less is free, or memory is disappearing quickly | slows heavy processes down (moves them to background priority) |
| Critical | 10% or less is free, or macOS reports critical pressure | pauses the heaviest half while the rest run at full speed |

- It only touches processes larger than 100 MB that an agent started to run a command, such as tests, builds, scripts or browsers.
- It does not touch the agents themselves, their MCP servers, system processes, apps from `/Applications`, databases, Docker, git or ssh.
- While there is enough memory, it only reads the memory state, every 6 seconds, or every 3 if an agent is running something, and looks at processes every 15 seconds. When memory gets tight, it checks every second. macOS also wakes it as soon as memory pressure changes.
- A process is examined once, when it first appears. Its memory use is read only if an agent started it and memory is getting tight, or while the menu is open.
- Before every action it checks that this is still the same process. The list of paused processes is kept on disk, so after a crash the app resumes them the next time it starts.

## How it recognizes agents

1. **By program.** It looks for an agent among the parents of each process, by program name or path. Commands an agent runs through a shell count as its work. Processes it starts directly are usually MCP servers, so they are left alone unless the agent is known to work without a shell.
2. **By environment.** If no parent is an agent, as in editors, or if the parent has already quit, it checks whether the process has a variable that agents set on the commands they run, such as `CLAUDECODE`, `CURSOR_AGENT` or `AI_AGENT`. Only the agent's identity is kept, nothing else from the environment.

To add an agent, add an id in `src/core.h`, a row in `src/agents.c` and a line in `tests/test_core.c`.

## Files

| File | What is in it |
|---|---|
| `src/core.c`, `src/core.h` | the logic: whose process it is and when to slow, pause and resume it; no macOS calls |
| `src/agents.c` | the list of known AI agents and how to recognize them |
| `src/mac.c`, `src/mac.h` | reading memory and processes, slowing down and signals |
| `src/app.m` | icon, menu, settings and log |
| `src/Info.plist` | app details and version |
| `tests/test_core.c` | process recognition tests and a simulation of heavy workloads |

The thresholds are set in `loadSettings` (`src/app.m`), and the list of processes it leaves alone is in `core_protected` (`src/core.c`).

## Where it keeps things

- Log: `~/Library/Logs/Headroom.log`
- Automatic start: `~/Library/LaunchAgents/local.headroom.plist`
- State: `~/Library/Application Support/Headroom`
