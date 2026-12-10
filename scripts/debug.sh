#!/bin/sh
# Sends a test command to the app, launched with DAILY_DEBUG=1 (see DebugHooks.swift).
#   scripts/debug.sh expand|collapse|list|cards|next|prev|older|newer|today|hover|hide|menubar|notch|capture|refresh
#   scripts/debug.sh clock:<ISO 8601>   (pretend it's this time, for the 9:00 AM release gate)
#   scripts/debug.sh key:up|key:down|key:left|key:right|key:t|key:esc
#   scripts/debug.sh click:<x>,<y>   (points from the panel's top-left)
#   scripts/debug.sh drag:<x>,<y>,<dy>[,<ms>]   (a mouse drag; negative dy is up)
#   scripts/debug.sh swipe:up|swipe:down|swipe:flick|swipe:read-up|swipe:read-down|wheel:up|wheel:down
#     (add @x,y to aim at a point on the panel, and *n to a wheel for n turns)
#   scripts/debug.sh rec:<seconds>   (save the panel's frames to rec-<n>/ for a video)
#   scripts/debug.sh "seq:<command>;wait:<seconds>;<command>"
#   scripts/debug.sh menu|about|bug-url
#   scripts/debug.sh check-updates|windows|quit
set -eu
swift - "$1" <<'SWIFT'
import Foundation
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("com.nobodyme.daily.debug"), object: CommandLine.arguments[1], userInfo: nil, deliverImmediately: true)
SWIFT
