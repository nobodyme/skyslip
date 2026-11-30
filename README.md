<p align="center">
  <img src="docs/screenshots/icon.png" width="96" alt="SkySlip app icon: a dark screen with the notch at the top and four coloured squares under it">
</p>

<h1 align="center">SkySlip</h1>

<p align="center"><b>Your morning AI news, dropped from the top of the screen.</b><br></br>SkySlip brings <a href="https://thecuriousengineer.dev/daily/">The Curious Engineer's Daily</a> to your Mac's notch, once each morning. <a href="https://thecuriousengineer.dev/products/skyslip/">Product page</a></p>

<p align="center">
  <img src="docs/screenshots/peek.png" width="620" alt="The notch dropped down with the day's top story, and Hide for today and See all 9 buttons">
</p>

<p align="center">
  <img src="docs/screenshots/list.png" width="300" alt="The whole day as a list, grouped under Top story, Builders and Product launches">
  <img src="docs/screenshots/cards.png" width="300" alt="The top story as a full-size blue card, with the List and Cards switch above it">
</p>

- **Never in your way.** It shows up once each morning with the top story, waits while you're in a full-screen app, and hides with one click (*Hide for today*). Left alone, it goes back up after 12 seconds.
- **Waits its turn.** After that a small pill stays by the notch, with the day's section colours and how many stories are new, until you open it.
- **The whole day, two ways.** Click the pill to read the day as **List** or **Cards**, the same two views as the blog. Your choice is remembered.
- **The last 7 days.** Page back through the week without leaving the notch.
- **Nothing to set up.** No account, no settings, no API key and no permissions to grant. It opens at login and works offline, from the last day it fetched.

## Install

1. Download `SkySlip-<version>.dmg` from the [latest release](https://github.com/nobodyme/skyslip/releases/latest), under **Assets**. You need macOS 14 or later, on Apple silicon or Intel.
2. Open it and drag `SkySlip` onto **Applications**. Run it from there: *Open at login* is only switched on for a copy in Applications. (There's a zip of the same app too, if you'd rather unzip it.)
3. Open it. Releases aren't notarized by Apple yet, so the first time macOS refuses to open it. Go to **System Settings › Privacy & Security**, scroll to **Security** and click **Open Anyway** next to SkySlip. On macOS 14 you can instead right-click the app and choose **Open**. macOS remembers this, so later launches open normally.

SkySlip has no Dock icon or menu bar item: it lives in the notch. **Right-click** the pill or the open panel for *Check for news now*, *Open on the blog*, *Open at login* and *Quit SkySlip*.

To update, quit SkySlip, then replace the app in Applications with the new one.

## Using it

| State | What you see | How you get there |
| --- | --- | --- |
| Hidden | Just the notch | The day is read |
| Pill | Section colours left, "15 new" or the weekday right | A new unread day, or hover the notch |
| Peek | The top story, *Hide for today*, *See all 15* | Once per new day |
| Pulled down | The day as List or Cards | Click the pill or *See all* |

When it's pulled down, the blog's day links sit either side of the List | Cards switch: **‹ Sat** for the day before, **Mon ›** for the day after, and **Today** once you're two or more days back. Past the oldest of the 7 days, "‹" opens the blog instead (it shows ↗). Reopening always starts at today.

| Do this | Press |
| --- | --- |
| Next card / previous card | ↑ or W / ↓ or S, like a phone feed (or scroll / swipe) |
| Move between days | ← / → |
| Go to today | T |
| Close | Esc, or click outside |
| Open an item's X post | Click it |
| Copy a prompt of the day | *Copy prompt* in List, the copy icon in Cards |

Clicking elsewhere doesn't dismiss the peek, so it isn't gone before you've seen it.

## How it works

```
Daily job (Grok, ~9am) ─► commits content/daily/YYYY-MM.json to the blog
                         ─► the blog's deploy publishes /daily/latest.json (last 7 days, ~33 KB, ~11 KB gzipped)
                                                         │
SkySlip ◄── checks at launch, on wake/unlock, and every 30 min ─┘
```

- **No API, no token, no server.** The feed is a static file on the blog ([thecuriousengineer.dev/daily/latest.json](https://thecuriousengineer.dev/daily/latest.json)), built from the blog's own Daily data (`src/pages/daily/latest.json.ts` in the blog repo). It holds the last 7 days, newest first, plus a link to the day before them. Each item has its headline, gist, @handle, links and its section's colours, so the app matches the site without its own copy of them.
- **Cheap to poll.** SkySlip sends the last `ETag`, so an unchanged feed is an empty `304`. The last good copy is kept in `~/Library/Application Support/com.nobodyme.daily/` for offline use.
- **Credit stays with the source.** The picks are curated from posts on X. Every item names its author's @handle and opens the original post, the same credit the blog's Daily gives. SkySlip only shows what the feed holds.
- **Nothing private.** The notch panel is an ordinary borderless window placed over the notch, above the menu bar. Macs without a notch get the same pill at the top centre. Hovering needs no Accessibility permission, and no Screen Recording either.

## Build and run

Needs Xcode 16+ and macOS 14+.

```sh
swift test                      # unit tests: feed decoding, paging through days, pop rules, ETag/304, colours
scripts/bundle.sh               # build/SkySlip.app (universal, ad-hoc signed)
open build/SkySlip.app
```

Useful while developing:

```sh
# Read a local feed (e.g. from the blog's `npm run build`) instead of the live one
open build/SkySlip.app --env DAILY_FEED_URL=file:///path/to/blog/dist/daily/latest.json

# Forget what was read, so today pops again
open build/SkySlip.app --args --reset

# Render every state to PNGs (for checks, PR screenshots and the ones in this README)
.build/debug/Daily --snapshot /tmp/shots --feed Tests/DailyCoreTests/Fixtures/latest.json

# Drive and capture the real running app (debug builds of behaviour, no Screen Recording needed)
open build/SkySlip.app --env DAILY_DEBUG=1 --env DAILY_CAPTURE_DIR=/tmp/live
scripts/debug.sh expand   # also: cards, list, next, prev, older, newer, today, collapse, hover, hide, capture
scripts/debug.sh key:up   # real key presses (key:down, key:w, key:s, key:left, key:right, key:t, key:esc)
scripts/debug.sh click:215,190   # a real click, in points from the panel's top-left

# Redraw the app icon (Support/AppIcon.icns and docs/screenshots/icon.png) after changing scripts/make-icon.swift
scripts/make-icon.sh
```

To point an installed copy at another feed: `defaults write com.nobodyme.daily feedURL <url>`.

*Open at login* is switched on at first launch when SkySlip runs from Applications. Builds run from `build/` leave your login items alone.

### The product name

"SkySlip" is only the packaging name. The code is called `Daily` (the `Daily` and `DailyCore` targets, the `Daily` binary, the bundle id `com.nobodyme.daily`, the `DAILY_*` variables), so none of it changes with the name.

The name itself is set once, in `CFBundleName` and `CFBundleDisplayName` in [Support/Info.plist](Support/Info.plist). `scripts/bundle.sh`, the CI and release workflows and the app's Quit menu all read it from there, so the app, the zip, the disk image and the release follow it. To rename, change those two values, then find and replace the name in the Markdown files.

## Releases

Every merge to `main` publishes a new GitHub Release with a universal `SkySlip.app`, as a disk image and a zip. Patch bumps by default; put `[minor]` or `[major]` in the PR title for bigger bumps. Releases are ad-hoc signed until Developer ID secrets are added. See [docs/RELEASING.md](docs/RELEASING.md).
