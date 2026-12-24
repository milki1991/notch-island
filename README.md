# Notch Island

Turns the MacBook notch into a Dynamic Island for your AI agents, calendar, music and files. Native Swift, no dependencies.

## What it does

**Closed**, it looks like the normal notch until something is happening:

- An AI agent is working, needs you, or has finished. The app you are using is skipped, since you can already see it.
- Music is playing: album cover and moving bars, tinted from the cover.
- You grab a file: a drop area springs open until you let go.

**Open** (move the pointer onto the notch):

- **AI agents:** Claude Code sessions with what each is doing now, Codex tasks, and the Claude, ChatGPT, Claude Duet and Grok Bot apps. Click one to jump to it.
- **Calendar:** what is on now and in the next 7 days.
- **File tray:** drop files in, click to open, drag out when needed. It only points to your files and never copies or deletes them.
- **Music:** Spotify and Apple Music controls.

Click the gear to choose what appears, or to open it at login.

## Install

Needs macOS 14 or later, an Apple silicon Mac and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/milki1991/notch-island.git
cd notch-island
./build.sh
cp -R "Notch Island.app" /Applications/
open "/Applications/Notch Island.app"
```

On a Mac without a notch it shows as a pill at the top of the main display.

## Permissions

All optional. macOS asks for each one.

| Permission | Used for |
|---|---|
| Calendar | Showing your next events |
| Automation (Spotify, Music) | Album covers and the playback buttons |
| Accessibility | Seeing when an AI app is replying, by looking for its Stop button and the chat's title |

The app is signed ad hoc, so macOS treats every rebuild as a new app and asks again.

## Privacy

There is no server, account or analytics. The only network request is for the album cover, from Spotify's image servers. Agent status is read, never written, from the files Claude Code and Codex keep in your home folder.

## Limitations

- Agent status relies on undocumented local files and may break when those apps update.
- Reply detection sees only the chat open in the window, and matches English button labels.
- Codex does not record when it is waiting for you, so it shows only working or idle.
- The music bars are animated, not measured from the sound.

Not affiliated with Apple, Anthropic, OpenAI, xAI or Spotify.

## License

[MIT](LICENSE)
