# Skyslip

The blog's [Daily AI news](https://nobodyme.github.io/blog/daily/) in your Mac's notch.

Once a day, when a new day of news lands, the notch drops down with the top story. After that a small pill stays by the notch until you open it. Pull it down to read the whole day as **List** or **Cards**, the same two views as the blog (your choice is remembered). You can page back through the last 7 days without leaving the notch.

## How it works

```
Daily job (Grok, ~9am) ─► commits content/daily/YYYY-MM.json to the blog
                         ─► the blog's deploy publishes /blog/daily/latest.json (last 7 days, ~33 KB, ~11 KB gzipped)
                                                         │
Skyslip ◄── checks at launch, on wake/unlock, and every 30 min ─┘
```

- **No API, no token, no server.** The feed is a static file on GitHub Pages, built from the blog's own Daily data (`src/pages/daily/latest.json.ts` in the blog repo). It holds the last 7 days, newest first, plus a link to the day before them. Each item has its headline, gist, @handle, links and its section's colours, so the app matches the site without its own copy of them.
- **Cheap to poll.** Skyslip sends the last `ETag`, so an unchanged feed is an empty `304`. The last good copy is kept in `~/Library/Application Support/Skyslip/` for offline use.
- **Quiet by design.** It pops once per day, never while you're in a full-screen app (it waits until you're back), and the pop goes away on its own after 12 seconds. Clicking elsewhere doesn't dismiss the pop, so it isn't gone before you've seen it. *Hide for today* marks the day read.
- **Nothing private.** The notch panel is an ordinary borderless window placed over the notch, above the menu bar. Macs without a notch get the same pill at the top centre. Hovering needs no Accessibility permission, and no Screen Recording either.

| State | What you see | How you get there |
| --- | --- | --- |
| Hidden | Just the notch | The day is read |
| Pill | Section colours left, "15 new" or the weekday right | A new unread day, or hover the notch |
| Peek | The top story, *Hide for today*, *See all 15* | Once per new day |
| Pulled down | The day as List or Cards | Click the pill or *See all* |

When it's pulled down, the blog's day links sit either side of the List | Cards switch: **‹ Sat** for the day before, **Mon ›** for the day after, and **Today** once you're two or more days back. Past the oldest of the 7 days, "‹" opens the blog instead (it shows ↗). Reopening always starts at today.

Keys: **↑/↓ or W/S** (or a scroll/swipe) move between cards, **←/→** move between days, **T** goes to today, **Esc** or a click outside closes it. Clicking an item opens its X post. **Right-click** anywhere on it for *Check for news now*, *Open on the blog*, *Open at login* and *Quit* (it has no Dock icon or menu bar item).

## Build and run

Needs Xcode 16+ and macOS 14+.

```sh
swift test                      # unit tests: feed decoding, paging through days, pop rules, ETag/304, colours
scripts/bundle.sh               # build/Skyslip.app (universal, ad-hoc signed)
open build/Skyslip.app
```

Useful while developing:

```sh
# Read a local feed (e.g. from the blog's `npm run build`) instead of the live one
open build/Skyslip.app --env SKYSLIP_FEED_URL=file:///path/to/blog/dist/daily/latest.json

# Forget what was read, so today pops again
open build/Skyslip.app --args --reset

# Render every state to PNGs (for checks and PR screenshots)
.build/debug/Skyslip --snapshot /tmp/shots --feed Tests/SkyslipCoreTests/Fixtures/latest.json

# Drive and capture the real running app (debug builds of behaviour, no Screen Recording needed)
open build/Skyslip.app --env SKYSLIP_DEBUG=1 --env SKYSLIP_CAPTURE_DIR=/tmp/live
scripts/debug.sh expand   # also: cards, list, next, prev, older, newer, today, collapse, hover, hide, capture
```

To point an installed copy at another feed: `defaults write com.nobodyme.skyslip feedURL <url>`.

*Open at login* is switched on at first launch when Skyslip runs from Applications. Builds run from `build/` leave your login items alone.

## Releases

Every merge to `main` publishes a new GitHub Release with a zipped, universal `Skyslip.app`. Patch bumps by default; put `[minor]` or `[major]` in the PR title for bigger bumps. Releases are ad-hoc signed until Developer ID secrets are added. Until then, people open it the first time with right-click → Open (or System Settings › Privacy & Security › Open Anyway). See [docs/RELEASING.md](docs/RELEASING.md).
