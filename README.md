<p align="center">
  <img src="docs/screenshots/icon.png" width="96" alt="SkySlip app icon: a dark screen with the notch at the top and four coloured squares under it">
</p>

<h1 align="center">SkySlip</h1>

<p align="center">
  <b>Your morning AI news, dropped from the top of the screen.</b><br>
  SkySlip brings <a href="https://thecuriousengineer.dev/daily/">The Curious Engineer's Daily</a> to your Mac's notch, once each morning.
</p>

<p align="center">
  <a href="https://github.com/nobodyme/skyslip/releases/latest"><b>Download for Mac</b></a> · macOS 14 or later · Apple silicon &amp; Intel
</p>

<p align="center">
  <img src="docs/screenshots/pill.png" width="620" alt="The notch with small wings: today's section colours on the left and an orange dot with 15 new on the right">
</p>

<p align="center">
  <img src="docs/screenshots/peek.png" width="620" alt="The notch dropped down with the day's top story, and Hide for today and See all 15 buttons">
</p>

<p align="center">
  <img src="docs/screenshots/list.png" width="306" alt="The whole day as a list, grouped under Top story and Builders">
  <img src="docs/screenshots/cards.png" width="306" alt="The top story as a full-size blue card, with the List and Cards switch above it">
</p>

- **Never in your way.** It shows up once each morning with the top story, waits while you're in a full-screen app, and hides with one click (*Hide for today*). Left alone, it shrinks back to the pill after 12 seconds—or stays open while your pointer is over it.
- **Nothing to set up.** No account, no settings, no API key and no permissions to grant. It opens at login, works on Macs with or without a notch, and works offline from the last week it fetched.

## Install

1. Download `SkySlip-<version>.dmg` from the [latest release](https://github.com/nobodyme/skyslip/releases/latest), under **Assets**. Needs macOS 14 or later, on Apple silicon or Intel.
2. Open it and drag `SkySlip` onto **Applications**. Run it from there: *Open at login* is only switched on for a copy in Applications. (There's a zip of the same app too, if you'd rather unzip it.)
3. Open it. Releases aren't notarized by Apple yet, so the first time macOS blocks it—click **Done**, then go to **System Settings › Privacy & Security**, scroll to **Security** and click **Open Anyway** next to SkySlip. On macOS 14 you can instead right-click the app and choose **Open**. macOS remembers this, so later launches open normally.

SkySlip has no Dock icon or menu bar item: it lives in the notch, or at the top centre of the screen on Macs without one. **Right-click** the pill or the open panel for *Check for news now*, *Open on the blog*, *Open at login* and *Quit SkySlip*.

To update, quit SkySlip, then replace the app in Applications with the new one.

## Using it

| State | What you see | When it shows |
| --- | --- | --- |
| **Hidden** | Just the notch | The day is read or hidden for today |
| **Pill** | Section colours left, `15 new` (with an unread dot) or the weekday right | While a day is unread, or when you hover the notch |
| **Peek** | The top story, *Hide for today*, *See all 15* | Once per new day (stays while hovered; shrinks to the pill after 12 seconds) |
| **Pulled down** | The whole day as **List** or **Cards** | Click the pill or *See all* |

Clicking elsewhere doesn't dismiss the peek, so it isn't gone before you've seen it.

When pulled down, the **List | Cards** switch sits at the top centre—your choice is remembered between launches. The blog's day links sit either side: **‹ Sat** for the day before, **Mon ›** for the day after, and **Today** once you're two or more days back. Past the oldest of the 7 days, **‹** opens the blog instead (it shows `↗`). Reopening always starts at today.

| Action | How |
| --- | --- |
| Next / previous card | <kbd>↑</kbd> / <kbd>↓</kbd>, like a phone feed—or swipe, scroll, or drag the card |
| Move between days | <kbd>←</kbd> / <kbd>→</kbd> |
| Go to today | <kbd>T</kbd> |
| Close | <kbd>Esc</kbd>, or click outside |
| Open an item's X post | Click the story (or click any secondary `↗` link directly) |
| Open the day on the blog | Click the date heading in List, or right-click → *Open on the blog* |
| Copy a prompt of the day | *Copy prompt* in List, or the copy icon in Cards |

## Developing

How the app gets its news, and how to build, run and release it, is in [DEVELOPMENT.md](DEVELOPMENT.md).
