#!/bin/sh
# Sends a test command to a SkySlip launched with SKYSLIP_DEBUG=1 (see DebugHooks.swift).
#   scripts/debug.sh expand|collapse|list|cards|next|prev|older|newer|today|hover|hide|capture
set -eu
swift - "$1" <<'SWIFT'
import Foundation
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("com.nobodyme.skyslip.debug"), object: CommandLine.arguments[1], userInfo: nil, deliverImmediately: true)
SWIFT
