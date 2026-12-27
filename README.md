<p align="center">
  <img src="docs/icon.png" width="160" alt="Headroom icon: a green ring around a glowing dot">
</p>

<h1 align="center">Headroom</h1>

<p align="center"><strong>Let your AI agents work hard. Keep your Mac usable.</strong></p>

AI agents can start a lot of heavy work at once. Your memory fills up, everything stutters, and you end up hunting for whatever is eating your RAM.

Headroom sits in your menu bar and handles it for you. When memory runs low, it slows down or pauses the heavy work your agents started. When there is room again, everything continues where it left off.

<p align="center">
  <img src="docs/menu.png" width="460" alt="The Headroom menu: memory is critical, two tests are paused, and two other processes are slowed down">
</p>

## Why you'll like it

- **It works on its own.** Install it once, and it steps in only when memory gets tight.
- **Work is paused, not lost.** Headroom never quits anything by itself. That choice is always yours.
- **It leaves your apps alone.** Your browser, your editor and the agents themselves are not touched, only the heavy work the agents start.
- **It's tiny and light.** The whole app is under 300 KB, and it uses almost no processor time while memory is fine.
- **It's private.** Headroom never connects to the internet. There is no account and no tracking.

## One look tells you everything

The ring in your menu bar fills up as your memory does. It sits next to the system icons, and you can move it by holding ⌘ and dragging.

| Ring | What it means |
|:---:|---|
| <img src="docs/ring-green.png" width="40" alt="Green ring with a dot"> | Plenty of room. Headroom stays out of the way. |
| <img src="docs/ring-orange.png" width="40" alt="Orange ring with a dash"> | Memory is getting tight. Heavy work is slowed down. |
| <img src="docs/ring-red.png" width="40" alt="Red ring with a pause sign"> | Memory is very low, or some work is paused until there is room. |
| <img src="docs/ring-gray.png" width="40" alt="Empty gray ring"> | Headroom is turned off. |

Click the ring to see what your agents are running and how much memory each item uses. You can pause, resume or quit any of it yourself, or tell Headroom to leave it alone.

## Make it yours

- **Choose how much it does:** slow and pause automatically, only slow down, or just watch and take notes.
- **Choose when it steps in:** early, normally or late.
- **Need full power?** Turn it off for an hour. It comes back by itself.
- **Want to know?** Get a notification whenever something is paused.

<p align="center">
  <img src="docs/settings.png" width="309" alt="Headroom settings: how much it does, when it reacts, which AI agents to watch, notifications and starting at login">
</p>

## Works with

All the well-known AI coding agents:

Claude, Codex, Gemini CLI, GitHub Copilot, Cursor, Antigravity, OpenCode, Amp, Qwen Code, Kimi, Grok, Kiro CLI, Droid, Goose, Aider, Cline, Kilo Code, Crush, Pi, Junie, Augment, Continue, OpenHands, Mistral Vibe and Trae.

In editors like Cursor and VS Code, Headroom only manages what the agent runs, not what you type in the terminal yourself. You can turn off any agent in Settings.

Is yours missing or not recognized? [Tell us](https://github.com/vascabarkapa/headroom/issues) and we'll add it.

Headroom runs on any Mac with macOS 12 or later.

## Get Headroom

### The quick way

Open Terminal, paste this and press Return:

```
curl -fsSL https://raw.githubusercontent.com/vascabarkapa/headroom/main/install.sh | bash
```

When the ring appears in your menu bar, you're done. Headroom will also start whenever you log in. Run the same line again any time to get the latest version.

### Or download it

1. [**Download Headroom**](https://github.com/vascabarkapa/headroom/releases/latest/download/Headroom.dmg), open the file and drag Headroom to Applications.
2. Open Headroom. The first time, your Mac will block it, because the app isn't registered with Apple. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Click the ring, then **Settings → Start at login**, so it's always there when you need it.

### Removing it

If you used the quick way, paste this in Terminal. Anything paused continues first.

```
curl -fsSL https://raw.githubusercontent.com/vascabarkapa/headroom/main/uninstall.sh | bash
```

If you downloaded it, turn off **Start at login**, choose **Quit Headroom** from the menu and drag the app to the Trash.

## Good to know

**Can pausing cause problems?** Sometimes. If something is paused for a long time, it may give up waiting and need to be run again. The log in the menu shows what was paused and when.

**Does it manage everything on my Mac?** No, only heavy work started by your AI agents. It doesn't manage things you start yourself, or work running inside Docker or a virtual machine.

---

Curious how it works inside? See the [technical notes](docs/DEVELOPMENT.md).
