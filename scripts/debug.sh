#!/bin/sh
# Sends a test command to the app, launched with DAILY_DEBUG=1 (see DebugHooks.swift).
#   scripts/debug.sh expand|collapse|list|cards|next|prev|older|newer|today|hover|hide|capture|refresh
#   scripts/debug.sh key:up|key:down|key:w|key:s|key:left|key:right|key:t|key:esc
#   scripts/debug.sh click:<x>,<y>   (points from the panel's top-left)
set -eu
swift - "$1" <<'SWIFT'
import Foundation
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("com.nobodyme.daily.debug"), object: CommandLine.arguments[1], userInfo: nil, deliverImmediately: true)
SWIFT
