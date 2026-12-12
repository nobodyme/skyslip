# SkySlip

A Mac app that shows the blog's Daily AI news in the notch.

## Priorities

- It lives in the background all day, so keep it light: no work while idle, cheap polling (the feed is checked with an `ETag`, and an unchanged feed is an empty `304`). Warn me about any change that would cost CPU, memory, battery or network, and optimise for it without losing accuracy or reliability.
- It must work on Macs with a notch and without one (the pill sits at the top centre there), on macOS 14 and later, on Apple silicon and Intel.
- Quiet by design: each day's edition releases at 9:00 AM local time on its date (or as soon as published East of India), pops once a day, never over a full-screen app, and never takes focus from what people are doing.

## Names

- **SkySlip is only the packaging name**, and it may change. It's set once, in `CFBundleName` and `CFBundleDisplayName` in `Support/Info.plist`. `scripts/bundle.sh`, the workflows and the app (`Product.name`) read it from there. Never write the product name into code, scripts or workflows. To rename, change those two values, then find and replace the name in the Markdown files.
- Everything internal is called `Daily`: the `Daily` and `DailyCore` targets, the `Daily` binary, the bundle id `com.nobodyme.daily`, the `DAILY_*` environment variables.

## The blog

- The app's product page is https://thecuriousengineer.dev/products/skyslip/. The news comes from the blog's Daily, https://thecuriousengineer.dev/daily/, through its feed, `/daily/latest.json`.
- The app, the README and those two pages describe the same thing, so they should agree: what the app does and promises, its wording, its views, keys and colours. When you work on anything they cover, compare them. If they've drifted, tell me what differs and suggest a change on whichever side is out of date, the blog included. The blog lives in its own repo, so suggest blog changes rather than making them.

## Docs

- `README.md` is for people using the app: what it does, installing it, using it. Its copy follows the product page. How it works inside, building, debugging and releasing go in `DEVELOPMENT.md`.

## Design

- If we are brainstorming a design, create an artifact to show me the diff of before and after with options and your recommendation, then build it based on my suggestions.
- Before sending a design artifact, open it in the built-in browser and check every before/after frame renders.
- In design artifacts, mockups should look like the real app: render the states with `--snapshot` rather than redrawing them. Don't leave change markers (dashed outlines, highlights, strike-throughs) on all the time; put them behind a "Highlight changes" toggle that is off by default.
- When I ask for design suggestions, check how popular apps in the space do it (notch apps, menu bar apps) and include that.
- When I ask for design variations, build the artifact so I can compare anything with anything:
  - Every option is pickable, the original included. The original (what ships today) is one entry in the list, not a fixed column.
  - A multi-select picker on the right lists every option with a checkbox, its short id (Original, N1, M3…) and its name. On a phone it becomes a sticky row of chips along the top.
  - Each ticked option is a column, side by side, in the order I ticked them. Unticking removes the column. With nothing ticked, show a one-line "tick cards to compare" message. Start with the original and your recommended variation ticked.
  - Cases stack vertically: when the design has several cases (short / medium / long content, light / dark, states), give each case a labelled row, so every row compares that case across all the ticked columns.
  - Each column header has the option's id, its name, and a folded "What changes" list that says everything it changes against the original.
  - Keep the ticked options in the URL hash (e.g. `#orig,n1,m3`) so a reload or a shared link reopens the same comparison.
  - Frames look and behave like the real thing: the app's fonts, `--snapshot` renders for the original, and live where the real one is (scroll, hover, copy). Each frame grows up to its real size, never past it, and is labelled with its % of real size. With many columns, columns keep a readable minimum width and the grid scrolls sideways.
  - New variations go into the same artifact as new options in the list. Never remove existing ones unless I ask.

## Code

- Hover, clicks outside and timers follow the real pointer and real state, not SwiftUI view events. `NotchRootView` is rebuilt with `.id(renderToken)` after every change, and a rebuilt view reports `onHover(false)` with the pointer still on it. That made the pill flicker under a resting pointer.

## Verifying

- Before raising a PR: `swift test` passes and `scripts/bundle.sh` builds and signs the app.
- For anything visible, render every state with `.build/debug/Daily --snapshot <dir>` and look at the PNGs.
- For behaviour (hover, popping, timers, keys), snapshots aren't enough: build a debug bundle (`CONFIGURATION=debug scripts/bundle.sh`), run it with `DAILY_DEBUG=1 DAILY_CAPTURE_DIR="$HOME/Library/Containers/com.nobodyme.daily/Data/tmp/<dir>"`, drive it with `scripts/debug.sh` and read `<dir>/debug.log`, which logs every state change. For hover, put the real pointer on the notch with computer use. A shell can't move the pointer without Accessibility permission; don't ask me to grant it.
- GIFs, videos and other animations for the README, docs or PRs must work on a phone too, not only on desktop. Check them in the iPhone simulator's Safari (it's WebKit, like the GitHub app): open the page on GitHub, in light and dark, and watch the whole loop. Keep them small, under about 1 MB, and tell me the size: everything committed stays in the repo's history. Animate an SVG with SMIL (`<animate>`) over plain SVG shapes and `<image>`s rather than making a GIF, and never wrap HTML in a `<foreignObject>`: WebKit draws that half blank or in the wrong place.
- Run one copy at a time: two copies both draw over the notch. Quit the copies you started when you're done (`pkill -x Daily`). It has no Dock icon, so it's not in Force Quit.

## PRs and branches

- The app is released, so work goes through `dev`: branch from `dev` and open every PR against `dev` (`gh pr create --base dev`). Never open a PR against `main` or push to `main`, unless I ask for it. This is only for this repo: the blog's repo still takes its PRs on `main`.
- Local `dev` could be out of date: always pull the latest `dev` and branch your work from it.
- Things could be done in parallel: use a worktree unless I say otherwise.
- Never push to a branch whose PR is merged or closed; commits pushed there never reach `dev`. The hook in `.claude/hooks/` blocks it. Branch from the latest `dev`, cherry-pick, and open a new PR.
- When a PR changes what the app looks like, include before and after screenshots in it.
- When a PR adds something people will notice and can try, add its line under `## Next` in `WHATS_NEW.md` (how: `DEVELOPMENT.md#whats-new`), and suggest an SF Symbol for it. The notes are user-facing only: say what changed for them and what to try. Speed and battery gains go in, written as what people feel. Never docs, README, CI, refactors, polish or small fixes people may not notice. One line per feature: a follow-up PR edits the line rather than adding another. Before a release PR into `main`, run `scripts/whats-new.sh stamp` on `dev`.
- Releasing is merging `dev` into `main`, and I decide when. Every merge to `main` that touches more than Markdown and `docs/` publishes a release. Merge `dev` into `main` with a merge commit, not a squash, so the two don't drift apart and the release still sees each PR's commit message. Put `[minor]` or `[major]` in a PR's title for a bigger version bump; the release reads every commit since the last tag.
- A fix that must ship before the rest of `dev` (a hotfix) branches from `main` and goes to `main`; then merge `main` back into `dev`.
- Check `gh pr view` before deleting a branch or worktree; `git branch --merged` can be wrong.
- When a PR merges or a task ends, quit the app copies you started, and remove that worktree once `gh pr view` says merged.
