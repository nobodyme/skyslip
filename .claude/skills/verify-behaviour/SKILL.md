---
name: verify-behaviour
description: How to check SkySlip's behaviour in the real running app (hover, popping, timers, keys, clicks outside). Use when a change affects behaviour rather than only looks, or when debugging how the running app acts.
---

# Verifying behaviour

Snapshots aren't enough for hover, popping, timers or keys.

1. Build a debug bundle: `CONFIGURATION=debug scripts/bundle.sh`.
2. Quit any running copy first (`pkill -x Daily`): two copies both draw over the notch.
3. Run it with `DAILY_DEBUG=1 DAILY_CAPTURE_DIR="$HOME/Library/Containers/com.nobodyme.daily/Data/tmp/<dir>"`.
4. Drive it with `scripts/debug.sh` and read `<dir>/debug.log`, which logs every state change.
5. For hover, put the real pointer on the notch with computer use. A shell can't move the pointer without Accessibility permission; don't ask me to grant it.
6. Quit the copies you started when you're done (`pkill -x Daily`). It has no Dock icon, so it's not in Force Quit.

More flags (local feed, forgetting what was read, updates) are in `DEVELOPMENT.md#build-and-run`.
