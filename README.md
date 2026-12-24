# Milki Notch Island

Turns the MacBook notch into a Dynamic Island for your AI apps, calendar, music and files.

![Milki Notch Island showing working agents, music, a file drop and the open view](docs/demo.gif)

## Installation guide

Needs macOS 14 or later, on Apple silicon or Intel.

1. **Download** [Milki Notch Island.dmg](https://github.com/milki1991/notch-island/releases/latest/download/Milki.Notch.Island.dmg) and open it.
2. **Drag** Milki Notch Island onto Applications.
3. **Open** it from your Applications folder.

> [!IMPORTANT]
> **The first time you open it, macOS will say it can't check the app**, because it isn't registered with Apple. To open it anyway:
>
> 1. Click **Done** on the message.
> 2. Go to **System Settings > Privacy & Security** and scroll down.
> 3. Click **Open Anyway** next to Milki Notch Island, then confirm.
>
> You only do this once per version.

A short setup then finds your AI apps and lets you choose what to show.

<img src="docs/setup.png" width="480" alt="Setup page with a list of AI apps to choose from">

## What it does

**Closed**, it looks like the normal notch until something is happening:

- An AI is working, needs you, or has finished. When several work at once, you see an icon for each, up to three.
- An AI app sends a notification: it opens in the notch, and a click takes you to the app.
- Music is playing in any app: album cover and moving bars, tinted from the cover.
- You grab a file: a drop area springs open until you let go.

| Several AIs working | Music playing |
|---|---|
| ![](docs/agent.png) | ![](docs/music.png) |

![A notification from an AI app](docs/notice.png)

**Open** (move the pointer onto the notch):

- **AI apps:** any app you add. Common ones are found for you. Claude Code and Codex also show each session or task. Click one to jump to it.
- **Calendar:** what is on now and in the next 7 days.
- **File tray:** drop files in, click to open, drag out when needed. It only points to your files and never copies or deletes them.
- **Music:** cover and controls for whatever music app is playing.

![The open notch with AI apps, calendar, file tray and music](docs/open.png)

Click the gear to add or remove AI apps, choose what appears, or open it at login. If you don't want to see the app you are already using, turn on **Hide the app I'm using**.

## Build it yourself

Needs the Xcode Command Line Tools (`xcode-select --install`). `./package.sh` makes the download file.

```bash
git clone https://github.com/milki1991/notch-island.git
cd notch-island
./build.sh
cp -R "Milki Notch Island.app" /Applications/
open "/Applications/Milki Notch Island.app"
```

On a Mac without a notch it shows as a pill at the top of the main display.

## Permissions

All optional. macOS asks for each one.

| Permission | Used for |
|---|---|
| Calendar | Showing your next events |
| Accessibility | Seeing when an AI app is replying, by looking for its Stop button and the chat's title, and showing notifications from the AI apps you added |

The app is signed ad hoc, so macOS treats every new version as a new app and asks again.

## Privacy

There is no server, account or analytics. Agent status is read, never written, from the files Claude Code and Codex keep in your home folder. Notifications are read only while their banner is on screen, only from the AI apps you added, and are never saved or sent.

What is playing comes from macOS itself. Only if that stops working does the app ask Spotify or Apple Music directly, which needs a permission and, for Spotify, downloads the cover from its image servers.

## Limitations

- Agent status relies on undocumented local files and may break when those apps update.
- For most AI apps the notch can show only what they expose: whether they are replying, and an unread count if they put one on their Dock icon. How well this works varies by app, and not every app has been tested.
- AI used in a browser tab is not detected. Save the site as an app (in Safari, File > Add to Dock) and add that instead.
- Reply detection sees only the chat open in the window, and matches English button labels.
- Codex does not record when it is waiting for you, so it shows only working or idle.
- Notifications show only when macOS shows a banner for them, so not in a Focus or for apps with banners turned off.
- Reading what is playing uses a private part of macOS and may break with an update. Spotify and Apple Music have a fallback.
- Music in a browser tab is not shown, because macOS cannot tell it from a video or a call.
- Other notch apps, such as Boring Notch, NotchNook or Alcove, use the same spot. Run one at a time.
- The music bars are animated, not measured from the sound.

Not affiliated with Apple, Anthropic, OpenAI, xAI or Spotify.

## License

[MIT](LICENSE)
