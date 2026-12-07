<p align="center">
  <img src="docs/screenshots/icon.png" width="96" alt="SkySlip app icon: a dark screen with the notch at the top and four coloured squares under it">
</p>

<h1 align="center">SkySlip</h1>

<p align="center"><b>Your morning AI news, dropped from the top of the screen.</b><br></br>SkySlip brings <a href="https://thecuriousengineer.dev/daily/">The Curious Engineer's Daily</a> to your Mac's notch, once each morning.</p>

<p align="center">
  <img src="docs/screenshots/peek.png" width="620" alt="The notch dropped down with the day's top story, and Hide for today and See all 15 buttons">
</p>

<p align="center">
  <img src="docs/screenshots/list.png" width="300" alt="The whole day as a list, grouped under Top story and Builders">
  <img src="docs/screenshots/cards.png" width="300" alt="The top story as a full-size blue card, with the List and Cards switch above it">
</p>

- **Never in your way.** It shows up once each morning with the top story, waits while you're in a full-screen app, and hides with one click (*Hide for today*). Left alone, it goes back up after 12 seconds.
- **Nothing to set up.** No account, no settings, no API key and no permissions to grant. It opens at login and works offline, from the last day it fetched.
- **Curated by AI.** Each morning's picks are gathered and summarised from X by AI, with every item linking straight to the source.

## Install

You need macOS 14 or later, on Apple silicon or Intel. In Terminal, run:

```sh
curl -fsSL https://github.com/nobodyme/skyslip/releases/latest/download/install.sh | sh
```

It downloads the latest release, checks it against its checksum, puts SkySlip in **Applications** (replacing any copy already there) and opens it. Run it again any time to reinstall. You can read the script first: it's `install.sh` on the [latest release](https://github.com/nobodyme/skyslip/releases/latest).

Or install it by hand:

1. Download `SkySlip-<version>.dmg` from the [latest release](https://github.com/nobodyme/skyslip/releases/latest), under **Assets**.
2. Open it and drag `SkySlip` onto **Applications**. Run it from there: *Open at login* is only switched on for a copy in Applications. (There's a zip of the same app too, if you'd rather unzip it.)
3. Open it. Releases aren't notarized by Apple yet, so the first time macOS refuses to open a copy downloaded in a browser. Go to **System Settings › Privacy & Security**, scroll to **Security** and click **Open Anyway** next to SkySlip. On macOS 14 you can instead right-click the app and choose **Open**. macOS remembers this, so later launches open normally.

SkySlip has no Dock icon or menu bar item: it lives in the notch. **Right-click** the pill or the open panel for *Check for news now*, *Open on the blog*, *Open at login*, *About SkySlip*, *Check for updates…*, *Report a bug…* and *Quit SkySlip*.

Found a bug? *Report a bug…* opens a GitHub issue with your app version, macOS version, Mac and whether it has a notch already filled in. Nothing is sent until you submit it. Ideas are welcome too, under [Issues](https://github.com/nobodyme/skyslip/issues/new/choose).

SkySlip keeps itself up to date. Once a day it checks for a new release, downloads it in the background, and silently installs and relaunches once the panel is closed and your Mac is idle for 5 minutes or locked (or the next time it quits). Nothing pops up. To update right away, right-click and choose *Check for updates…*.

## Using it

| State | What you see | How you get there |
| --- | --- | --- |
| Hidden | Just the notch | The day is read |
| Pill | Section colours left, "15 new", "Yesterday" or the weekday right | A new unread day, or hover the notch |
| Peek | The top story, *Hide for today*, *See all 15* | Once per new day, from 9:00 AM your time (or when published if later) |
| Pulled down | The day as List or Cards | Click the pill or *See all* |

When it's pulled down, the blog's day links sit either side of the List | Cards switch: **‹ Sat** for the day before, **Mon ›** for the day after, and **Today** (or **Latest** before today's edition releases) once you're two or more days back. Past the oldest of the 7 days, "‹" opens the blog instead (it shows ↗). Reopening always starts at the latest edition.

| Do this | Press |
| --- | --- |
| Next card / previous card | ↑ / ↓, like a phone feed. Or swipe, scroll, or drag the card |
| Move between days | ← / → |
| Go to today | T |
| Close | Esc, or click outside |
| Open an item's X post | Click it |
| Copy a prompt of the day | *Copy prompt* in List, the copy icon in Cards |

Clicking elsewhere doesn't dismiss the peek, so it isn't gone before you've seen it.

## Developing

How the app gets its news, and how to build, run and release it, is in [DEVELOPMENT.md](DEVELOPMENT.md).
