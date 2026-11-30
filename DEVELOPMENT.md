# Developing SkySlip

What users see is in the [README](README.md). This is how the app gets its news, and how to build, run and release it.

## How it works

<p align="center">
  <img src="docs/how-it-works.svg" width="100%" alt="A daily job picks the day's AI news around 9am IST and commits it to the blog repo. The blog's deploy publishes latest.json, a static file with the last 7 days. SkySlip asks for it at launch, on wake or unlock, and every 30 minutes until a new day arrives, then rests for about 20 hours. It sends the last ETag and gets back an empty 304 when nothing changed. A new day pops in the notch once, between 5am and 6pm local time, and the last copy is kept for offline use.">
</p>

- **No API, no token, no server.** The feed is a static file on the blog ([thecuriousengineer.dev/daily/latest.json](https://thecuriousengineer.dev/daily/latest.json)), built from the blog's own Daily data (`src/pages/daily/latest.json.ts` in the blog repo). It holds the last 7 days, newest first, plus a link to the day before them. Each item has its headline, gist, @handle, links and its section's colours, so the app matches the site without its own copy of them.
- **Cheap to poll.** SkySlip sends the last `ETag`, so an unchanged feed is an empty `304`. The last good copy is kept in `~/Library/Application Support/com.nobodyme.daily/` for offline use.
- **Rests once the day is in.** The blog publishes once a day, at about 03:35 UTC (9am IST). The timer checks every 30 minutes until a new day arrives, then rests for 20 hours from when it first saw that day. The rest never runs past midnight UTC at the start of the next day's date, so a day first seen late (the Mac slept all morning) doesn't push back the next morning's check. That's about 10 checks a day instead of 48. Launch, wake, unlock and *Check for news now* still check whenever they happen, so a day edited after it's published is picked up at the next one. The rule is `PollSchedule` in `DailyCore`.
- **Peeks in the reader's morning.** 03:35 UTC is the evening before in the Americas, so the notch only peeks between 5am and 6pm local time (`PopPolicy.peekHours`). A day that lands outside those hours shows the pill (*N new*) and peeks at 5am, or at the first wake or unlock after it. If nobody has touched the Mac for 5 minutes at 5am, it waits for them rather than playing the 12-second peek to an empty room. *Check for news now* peeks whatever the hour. That way a New York reader gets Monday's Daily on Monday morning, not on Sunday night.
- **Nothing private.** The notch panel is an ordinary borderless window placed over the notch, above the menu bar. Macs without a notch get the same pill at the top centre. Hovering needs no Accessibility permission, and no Screen Recording either.

The diagram is [docs/how-it-works.svg](docs/how-it-works.svg), plain SVG you can edit by hand. It follows the reader's light or dark mode.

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

# Render every state to PNGs (for checks, PR screenshots and the ones in the README)
.build/debug/Daily --snapshot /tmp/shots --feed Tests/DailyCoreTests/Fixtures/latest.json

# Drive and capture the real running app (debug builds of behaviour, no Screen Recording needed)
open build/SkySlip.app --env DAILY_DEBUG=1 --env DAILY_CAPTURE_DIR=/tmp/live
scripts/debug.sh expand   # also: cards, list, next, prev, older, newer, today, collapse, hover, hide, capture, refresh, morning
scripts/debug.sh key:up   # real key presses (key:down, key:left, key:right, key:t, key:esc)
scripts/debug.sh click:215,190   # a real click, in points from the panel's top-left

# Try the peek hours in another timezone: launch with --env TZ=America/New_York, then
scripts/debug.sh clock:2026-12-01T06:30:00-05:00   # pretend it's this time and re-check the pop
scripts/debug.sh drag:340,300,-120   # a real mouse drag on the card (negative is up)
scripts/debug.sh swipe:up   # one hard trackpad swipe with its momentum (also swipe:down, swipe:flick, wheel:up, wheel:down)

# Redraw the app icon (Support/AppIcon.icns and docs/screenshots/icon.png) after changing scripts/make-icon.swift
scripts/make-icon.sh
```

To point an installed copy at another feed: `defaults write com.nobodyme.daily feedURL <url>`.

*Open at login* is switched on at first launch when SkySlip runs from Applications. Builds run from `build/` leave your login items alone.

## Releases

Every merge to `main` that touches more than Markdown and `docs/` publishes a new GitHub Release with a universal `SkySlip.app`, as a disk image and a zip. Patch bumps by default; put `[minor]` or `[major]` in the PR title for bigger bumps. Releases are ad-hoc signed until Developer ID secrets are added. See [docs/RELEASING.md](docs/RELEASING.md).
