# Headroom

A small Mac menu bar app that protects your Mac's memory while you work with AI agents. When the heavy processes they start use too much RAM, Headroom slows them down or pauses them, then resumes them once memory frees up. It never quits anything on its own.

## Getting started

You need macOS 12 or later and the Xcode Command Line Tools (the installer asks for them if they are missing).

```
cd path/to/Headroom
./install.sh      # build, check and install into ~/Applications
./uninstall.sh    # stop and remove
./build.sh        # only build into build/Headroom.app
./test.sh         # logic tests
```

## How it decides

The thresholds below apply to the "React normally" setting.

| State | When | What it does |
|---|---|---|
| OK | at least 25% of memory is free | resumes paused processes one by one, then restores full speed |
| Tight | 20% or less is free, or memory is disappearing quickly | slows heavy processes down (moves them to background priority) |
| Critical | 10% or less is free, or macOS reports critical pressure | pauses the heaviest half while the rest run at full speed |

- It currently recognizes two agents: Claude and Codex. Each can be turned off in Settings.
- It only touches processes larger than 100 MB that an agent started to run a command, such as tests, builds, scripts or browsers.
- It does not touch the agents themselves, their MCP servers, system processes, apps from `/Applications`, databases, Docker, git or ssh.
- While there is enough memory, it only reads the memory state every 3 seconds and looks at processes every 15 seconds. When memory gets tight, it checks every second.
- Before every action it checks that this is still the same process. The list of paused processes is kept on disk, so after a crash the app resumes them the next time it starts.

## Files

| File | What is in it |
|---|---|
| `src/core.c`, `src/core.h` | the logic: whose process it is and when to slow, pause and resume it; no macOS calls |
| `src/mac.c`, `src/mac.h` | reading memory and processes, slowing down and signals |
| `src/app.m` | icon, menu, settings and log |
| `src/Info.plist` | app details and version |
| `tests/test_core.c` | process recognition tests and a simulation of heavy workloads |

The thresholds are set in `loadSettings` (`src/app.m`), and the list of processes it leaves alone is in `core_protected` (`src/core.c`).

## Where it keeps things

- Log: `~/Library/Logs/Headroom.log`
- Automatic start: `~/Library/LaunchAgents/local.headroom.plist`
- State: `~/Library/Application Support/Headroom`

## Limitations

- A paused process, such as a test, can fail with a timeout if the pause lasts too long. The log shows what was paused and when.
- It does not see processes running in a virtual machine or Docker, or commands you run yourself in Terminal.
