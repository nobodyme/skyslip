# SkySlip

A Mac app that shows the blog's Daily AI news in the notch. `CLAUDE.md` is a symlink to this file, so every agent reads the same rules. Edit `AGENTS.md`, not the symlink.

## Priorities

- It lives in the background all day, so keep it light: no work while idle, cheap polling (the feed is checked with an `ETag`, and an unchanged feed is an empty `304`). Warn me about any change that would cost CPU, memory, battery or network, and optimise for it without losing accuracy or reliability.
- It must work on Macs with a notch and without one (the pill sits at the top centre there), on macOS 14 and later, on Apple silicon and Intel.
- Quiet by design: it pops once a day, only between 5am and 6pm local time (a day that lands in someone's evening waits for their morning), never over a full-screen app, and never takes focus from what people are doing.

## Names

- **SkySlip is only the packaging name**, and it may change. It's set once, in `CFBundleName` and `CFBundleDisplayName` in `Support/Info.plist`. `scripts/bundle.sh`, the workflows and the app (`Product.name`) read it from there. Never write the product name into code, scripts or workflows. To rename, change those two values, then find and replace the name in the Markdown files.
- Everything internal is called `Daily`: the `Daily` and `DailyCore` targets, the `Daily` binary, the bundle id `com.nobodyme.daily`, the `DAILY_*` environment variables.

## The blog

- The app's product page is https://thecuriousengineer.dev/products/skyslip/. The news comes from the blog's Daily, https://thecuriousengineer.dev/daily/, through its feed, `/daily/latest.json`.
- The app, the README and those two pages describe the same thing, so they should agree: what the app does and promises, its wording, its views, keys and colours. When you work on anything they cover, compare them. If they've drifted, tell me what differs and suggest a change on whichever side is out of date, the blog included. The blog lives in its own repo, so suggest blog changes rather than making them.

## Docs

- `README.md` is for people using the app: what it does, installing it, using it. Its copy follows the product page. How it works inside, building, debugging and releasing go in `DEVELOPMENT.md`.

## Design

- If we are brainstorming a design, create an artifact to show me the diff of before and after, then build it based on my suggestions.
- Before sending a design artifact, open it in the built-in browser and check every before/after frame renders.
- In design artifacts, mockups should look like the real app: render the states with `--snapshot` rather than redrawing them. Don't leave change markers (dashed outlines, highlights, strike-throughs) on all the time; put them behind a "Highlight changes" toggle that is off by default.
- When I ask for design suggestions, check how popular apps in the space do it (notch apps, menu bar apps) and include that.

## Code

- Nothing has been released to users yet. Don't keep backwards-compat shims or migrations. Explain what one does before removing it.
- Hover, clicks outside and timers follow the real pointer and real state, not SwiftUI view events. `NotchRootView` is rebuilt with `.id(renderToken)` after every change, and a rebuilt view reports `onHover(false)` with the pointer still on it. That made the pill flicker under a resting pointer.

## Verifying

- Before raising a PR: `swift test` passes and `scripts/bundle.sh` builds and signs the app.
- For anything visible, render every state with `.build/debug/Daily --snapshot <dir>` and look at the PNGs.
- For behaviour (hover, popping, timers, keys), snapshots aren't enough: run the real app with `DAILY_DEBUG=1 DAILY_CAPTURE_DIR=<dir>`, drive it with `scripts/debug.sh` and read `<dir>/debug.log`, which logs every state change. For hover, put the real pointer on the notch with computer use. A shell can't move the pointer without Accessibility permission; don't ask me to grant it.
- Run one copy at a time: two copies both draw over the notch. Quit the copies you started when you're done (`pkill -x Daily`). It has no Dock icon, so it's not in Force Quit.

## PRs and branches

- Local main could be out of date: always pull the latest main and branch your work from it.
- Things could be done in parallel: use a worktree unless I say otherwise.
- Never push to a branch whose PR is merged or closed; commits pushed there never reach main. The hook in `.claude/hooks/` blocks it. Branch from the latest main, cherry-pick, and open a new PR.
- When a PR changes what the app looks like, include before and after screenshots in it.
- Every merge to `main` that touches more than Markdown and `docs/` publishes a release. Put `[minor]` or `[major]` in the PR title for a bigger version bump.
- Offer to raise a PR for typos you find, even when we're working on something else.
- Check `gh pr view` before deleting a branch or worktree; `git branch --merged` can be wrong.
- When a PR merges or a task ends, quit the app copies you started, and remove that worktree once `gh pr view` says merged.
