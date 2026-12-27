<p align="center">
  <img src="docs/icon.png" width="160" alt="Headroom icon: a green ring around a glowing dot">
</p>

<h1 align="center">Headroom</h1>

<p align="center"><strong>Let your AI agents work hard. Keep your Mac usable.</strong></p>

AI agents can start a lot of heavy work at once. Your memory fills up, everything stutters, and you end up hunting for whatever is eating your RAM.

Headroom sits in your menu bar and handles it for you. When memory runs low, it slows down or pauses the heavy work your agents started. When there is room again, everything continues where it left off.

## Why you'll like it

- **It works on its own.** Install it once. It starts with your Mac and steps in only when memory gets tight.
- **Work is paused, not lost.** Headroom never quits anything by itself. That choice is always yours.
- **It leaves your apps alone.** Your browser, your editor and the agents themselves are not touched, only the heavy work the agents start.
- **It's tiny.** The whole app is just over 1 MB.
- **It's private.** Headroom never connects to the internet. There is no account and no tracking.

## One look tells you everything

The ring in your menu bar fills up as your memory does.

| Ring | What it means |
|---|---|
| 🟢 Green | Plenty of room. Headroom stays out of the way. |
| 🟠 Orange | Memory is getting tight. Heavy work is slowed down. |
| 🔴 Red | Memory is very low, or some work is paused until there is room. |
| ⚪️ Gray | Headroom is turned off. |

Click the ring to see what your agents are running and how much memory each item uses. You can pause, resume or quit any of it yourself, or tell Headroom to leave it alone.

## Make it yours

- **Choose how much it does:** slow and pause automatically, only slow down, or just watch and take notes.
- **Choose when it steps in:** early, normally or late.
- **Need full power?** Turn it off for an hour. It comes back by itself.
- **Want to know?** Get a notification whenever something is paused.

## Works with

Claude and Codex, on any Mac with macOS 12 or later.

## Get Headroom

Open Terminal, paste this and press Return:

```
git clone https://github.com/vascabarkapa/headroom.git && cd headroom && ./install.sh
```

When the ring appears in your menu bar, you're done. If your Mac asks to install Apple's developer tools, accept, wait for it to finish, then run the same line again.

To remove Headroom, run `./uninstall.sh` from the same folder. Anything paused continues first.

## Good to know

**Can pausing cause problems?** Sometimes. If something is paused for a long time, it may give up waiting and need to be run again. The log in the menu shows what was paused and when.

**Does it manage everything on my Mac?** No, only heavy work started by your AI agents. It doesn't manage things you start yourself, or work running inside Docker or a virtual machine.

---

Curious how it works inside? See the [technical notes](docs/DEVELOPMENT.md).
