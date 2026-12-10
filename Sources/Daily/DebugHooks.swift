import AppKit
#if DEBUG
import Combine
import DailyCore

/// Test hooks for driving and capturing the real running app, without Screen
/// Recording permission. Off unless launched with `DAILY_DEBUG=1` in a debug
/// bundle (`CONFIGURATION=debug scripts/bundle.sh`):
///
///   open build/*.app --env DAILY_DEBUG=1 --env DAILY_CAPTURE_DIR="$HOME/Library/Containers/com.nobodyme.daily/Data/tmp/shots"
///   scripts/debug.sh expand | cards | list | next | prev | older | newer | today | collapse | hover | hide | capture | refresh
///   scripts/debug.sh clock:<ISO 8601>   (pretend it's this time and re-evaluate the 9:00 AM release gate)
///   scripts/debug.sh key:up | key:down | key:left | key:right | key:t | key:esc
///   scripts/debug.sh click:<x>,<y>   (points from the panel's top-left)
///   scripts/debug.sh drag:<x>,<y>,<dy>[,<ms>]   (press, move dy points down (negative is up) over ms, release)
///   scripts/debug.sh swipe:up | swipe:down | swipe:flick | swipe:read-up | swipe:read-down | wheel:up | wheel:down
///   scripts/debug.sh swipe:read-up@230,330 | wheel:up*30@230,330   (aimed at x,y on the panel; *n turns)
///   scripts/debug.sh rec:<seconds>   (save the panel's frames to rec-<n>/, for a video)
///   scripts/debug.sh "seq:next;wait:1.2;swipe:read-up@230,330"   (commands in order, with pauses)
///   scripts/debug.sh menu | about | bug-url
///
/// `menu` right-clicks the middle of the panel, captures the menu that opens
/// and closes it again. `about` opens the About window and captures it.
/// `bug-url` logs the link *Report a bug…* would open, without opening it.
///
///   scripts/debug.sh check-updates | windows | quit
///
/// `check-updates` is the menu's "Check for updates…", and captures Sparkle's
/// windows every 3 seconds for 30 seconds (its alerts are modal, and block
/// commands until they close). `windows` captures every
/// other window the app has open, such as Sparkle's. `quit` quits the way the
/// menu's Quit does, so an update Sparkle has downloaded gets installed (a
/// `pkill` would skip that).
///
/// `key:`, `click:` and `drag:` post real events to the panel, so they go through
/// the same monitors and views as a person's keys and clicks. `swipe:` posts the
/// scroll events of one hard trackpad swipe (fingers moving, then momentum),
/// and `wheel:` five quick turns of a mouse wheel.
///
/// Each change saves what the panel is really drawing (the live view, not a
/// re-render) to DAILY_CAPTURE_DIR.
@MainActor
final class DebugHooks {
    static let notification = Notification.Name("com.nobodyme.daily.debug")

    /// Appends a line to debug.log in DAILY_CAPTURE_DIR.
    static func log(_ line: @autoclosure () -> String) {
        guard let dir = ProcessInfo.processInfo.environment["DAILY_CAPTURE_DIR"] else { return }
        let file = URL(fileURLWithPath: dir).appendingPathComponent("debug.log")
        let data = Data("\(Date().timeIntervalSince1970) \(line())\n".utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile(); handle.write(data); try? handle.close()
        } else {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file)
        }
    }

    private let model: NotchModel
    private let panel: NSPanel
    private let captureDir: URL?
    private var counter = 0
    private var cancellables: Set<AnyCancellable> = []
    private var observer: NSObjectProtocol?
    private var menuObserver: NSObjectProtocol?
    private var openMenu: NSMenu?

    static func installIfEnabled(model: NotchModel, panel: NSPanel) -> DebugHooks? {
        guard ProcessInfo.processInfo.environment["DAILY_DEBUG"] == "1" else { return nil }
        return DebugHooks(model: model, panel: panel)
    }

    private init(model: NotchModel, panel: NSPanel) {
        self.model = model
        self.panel = panel
        captureDir = ProcessInfo.processInfo.environment["DAILY_CAPTURE_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let captureDir { try? FileManager.default.createDirectory(at: captureDir, withIntermediateDirectories: true) }

        observer = DistributedNotificationCenter.default().addObserver(forName: Self.notification, object: nil, queue: .main) { [weak self] note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { self?.run(command) }
        }

        Publishers.CombineLatest(model.$state, model.$viewMode)
            .map { state, view in (state.mode, view, state.dayIndex, state.cardIndex) }
            .removeDuplicates { $0 == $1 }
            .dropFirst()
            .debounce(for: .milliseconds(700), scheduler: RunLoop.main)
            .sink { [weak self] mode, view, day, card in self?.capture("\(mode)-\(view)-day\(day)-card\(card)") }
            .store(in: &cancellables)
        model.$copiedPrompt
            .dropFirst()
            .sink { prompt in Self.log("copied \(prompt.map { "\"\($0)\"" } ?? "cleared")") }
            .store(in: &cancellables)
    }

    private func run(_ command: String) {
        Self.log("\(command)")
        switch command {
        case "expand": model.expand()
        case "collapse": model.collapse()
        case "list": model.viewMode = .list
        case "cards": model.viewMode = .cards
        case "next": model.nextCard()
        case "prev": model.previousCard()
        case "hover": model.hoverNotch()
        case "older": model.showOlderDay()
        case "newer": model.showNewerDay()
        case "today": model.showToday()
        case "hide": model.hideForToday()
        case "menubar": model.setPlacement(.menuBar)
        case "notch": model.setPlacement(.notch)
        case "capture": capture("manual")
        case "refresh": Task { await model.refresh() }
        case let clock where clock.hasPrefix("clock:"): setClock(String(clock.dropFirst(6)))
        case "menu": openAndCaptureMenu()
        case "about": showAndCaptureAbout()
        case "check-updates": checkForUpdatesAndCapture()
        case "windows": captureOtherWindows()
        case "quit": NSApp.terminate(nil)
        case "bug-url": Self.log("bug-url \(AboutAndFeedback.bugReportURL(hasNotch: model.geometry.hasNotch)?.absoluteString ?? "none")")
        case let key where key.hasPrefix("key:"): press(String(key.dropFirst(4)))
        case let click where click.hasPrefix("click:"): self.click(String(click.dropFirst(6)))
        case let drag where drag.hasPrefix("drag:"): self.drag(String(drag.dropFirst(5)))
        case let swipe where swipe.hasPrefix("swipe:"): self.swipe(String(swipe.dropFirst(6)))
        case let wheel where wheel.hasPrefix("wheel:"): self.wheel(String(wheel.dropFirst(6)))
        case let rec where rec.hasPrefix("rec:"): record(seconds: Double(rec.dropFirst(4)) ?? 5)
        case let seq where seq.hasPrefix("seq:"): sequence(String(seq.dropFirst(4)))
        default: Self.log("unknown command \(command)")
        }
    }

    private static let keyCodes: [String: (UInt16, String)] = [
        "up": (126, "\u{F700}"), "down": (125, "\u{F701}"), "left": (123, "\u{F702}"), "right": (124, "\u{F703}"),
        "w": (13, "w"), "s": (1, "s"), "j": (38, "j"), "k": (40, "k"), "t": (17, "t"), "esc": (53, "\u{1B}"),
    ]

    /// Pretends it's this time (ISO 8601, e.g. 2026-12-01T07:30:00+05:30) and
    /// re-evaluates the 9:00 AM release gate.
    private func setClock(_ text: String) {
        guard let date = ISO8601DateFormatter().date(from: text) else { return Self.log("bad clock \(text)") }
        model.now = { date }
        model.popIfDue()
        Self.log("clock \(date.formatted(.iso8601)), visibleLatest=\(model.feed?.latest.date ?? "none"), waiting=\(model.waitingStatus?.label ?? "none")")
    }

    private func press(_ name: String) {
        guard let (code, characters) = Self.keyCodes[name],
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: panel.windowNumber, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        else { return Self.log("unknown key \(name)") }
        NSApp.postEvent(event, atStart: false)
    }

    /// A left click on the panel: a press, then a release a moment later.
    private func click(_ point: String) {
        let parts = point.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 2 else { return Self.log("click needs x,y") }
        // Window coordinates run up from the bottom.
        let location = NSPoint(x: parts[0], y: panel.frame.height - parts[1])
        let post = { [panel] (type: NSEvent.EventType) in
            if let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                NSApp.postEvent(event, atStart: false)
            }
        }
        post(.leftMouseDown)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { post(.leftMouseUp) }
    }

    /// A press at x,y, a move of dy points (down is positive) over ms
    /// milliseconds, and a release: a mouse drag on the panel.
    private func drag(_ spec: String) {
        let parts = spec.split(separator: ",").compactMap { Double($0) }
        guard parts.count >= 3 else { return Self.log("drag needs x,y,dy") }
        let (x, y, dy) = (parts[0], parts[1], parts[2])
        let duration = (parts.count > 3 ? parts[3] : 300) / 1000
        let steps = 12
        let post = { [panel] (type: NSEvent.EventType, offset: Double) in
            let location = NSPoint(x: x, y: panel.frame.height - (y + offset))
            if let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                NSApp.postEvent(event, atStart: false)
            }
        }
        post(.leftMouseDown, 0)
        for step in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + duration * Double(step) / Double(steps)) {
                post(.leftMouseDragged, dy * Double(step) / Double(steps))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.02) { post(.leftMouseUp, dy) }
    }

    /// One trackpad swipe, as macOS sends it: the fingers move for about half a
    /// second, lift, and momentum carries on for a second and a half. "up"
    /// scrolls the content up (the next card), "flick" is a short quick one.
    /// "read-up"/"read-down" is a gentler swipe, the size of one you'd use to read
    /// on through a long prompt. Any of them can end in `@x,y` (points from the
    /// panel's top-left) to aim at that spot, as if the pointer rested there.
    private func swipe(_ spec: String) {
        let (kind, target) = Self.parseTarget(spec)
        let sign: Double = kind.hasSuffix("down") ? 1 : -1
        // (scroll phase, momentum phase, delta): CGScrollPhase began 1, changed 2,
        // ended 4; CGMomentumScrollPhase begin 1, continue 2, end 3.
        var events: [(scroll: Int64, momentum: Int64, delta: Double)] = []
        let flick = kind == "flick", read = kind.hasPrefix("read")
        events.append((1, 0, flick ? -6 : read ? 2 * sign : 4 * sign))
        for _ in 0..<(flick ? 1 : read ? 10 : 30) { events.append((2, 0, flick ? -8 : read ? 7 * sign : 12 * sign)) }
        events.append((4, 0, 0))
        let coast = flick ? 40 : read ? 36 : 90
        for step in 0..<coast {
            let speed: Double = flick ? Double(24 - step / 2) : read ? Double(12 - step / 3) : Double(40 - step / 3)
            events.append((0, step == 0 ? 1 : 2, (flick ? -1 : sign) * speed))
        }
        events.append((0, 3, 0))
        mark(target, label: "\(read ? "swipe" : "hard swipe") \(sign < 0 ? "↑" : "↓")", for: 0.016 * Double(events.count))
        for (index, event) in events.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016 * Double(index)) { [self] in
                guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(event.delta), wheel2: 0, wheel3: 0) else { return }
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: event.scroll)
                cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: event.momentum)
                aim(cg, at: target)
                if let ns = NSEvent(cgEvent: cg) { NSApp.postEvent(ns, atStart: false) }
            }
        }
    }

    /// Quick turns of a mouse wheel, 50 ms apart: five, or `*n` of them, and
    /// optionally `@x,y` as for `swipe:`.
    private func wheel(_ spec: String) {
        var (direction, target) = Self.parseTarget(spec)
        var turns = 5
        if let star = direction.firstIndex(of: "*") {
            turns = Int(direction[direction.index(after: star)...]) ?? 5
            direction = String(direction[..<star])
        }
        mark(target, label: "mouse wheel \(direction == "down" ? "↓" : "↑")", for: 0.05 * Double(turns) + 0.2)
        for index in 0..<turns {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(index)) { [self] in
                guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: direction == "down" ? 1 : -1, wheel2: 0, wheel3: 0) else { return }
                aim(cg, at: target)
                if let ns = NSEvent(cgEvent: cg) { NSApp.postEvent(ns, atStart: false) }
            }
        }
    }

    /// Splits "kind@x,y" into the kind and the point (from the panel's top-left).
    private static func parseTarget(_ spec: String) -> (String, CGPoint?) {
        let parts = spec.split(separator: "@", maxSplits: 1).map(String.init)
        let xy = parts.count > 1 ? parts[1].split(separator: ",").compactMap { Double($0) } : []
        return (parts.first ?? spec, xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil)
    }

    /// Sends a scroll event to the panel at a point on it, as if the pointer were
    /// there, without moving the real pointer.
    private func aim(_ event: CGEvent, at target: CGPoint?) {
        guard let target, let primary = NSScreen.screens.first else { return }
        // Quartz global coordinates run down from the top of the primary display.
        let frame = panel.frame
        event.location = CGPoint(x: frame.minX + target.x, y: primary.frame.maxY - (frame.maxY - target.y))
        // An NSEvent made from a CGEvent takes its window from field 51 and its
        // place in that window (from the top-left) from CGEventSetWindowLocation.
        if let window = CGEventField(rawValue: 51) { event.setIntegerValueField(window, value: Int64(panel.windowNumber)) }
        Self.setWindowLocation?(event, target)
    }

    private typealias SetWindowLocation = @convention(c) (CGEvent, CGPoint) -> Void
    private static let setWindowLocation: SetWindowLocation? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") else { return nil }
        return unsafeBitCast(symbol, to: SetWindowLocation.self)
    }()

    /// Runs commands one after another: "seq:cards;next;wait:1.5;swipe:read-up@200,300".
    private func sequence(_ script: String) {
        var delay: TimeInterval = 0
        for step in script.split(separator: ";").map(String.init) {
            if step.hasPrefix("wait:") {
                delay += Double(step.dropFirst(5)) ?? 0
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.run(step) }
            }
        }
    }

    // MARK: Recording

    /// What the next recorded frames show over the panel: where a gesture is
    /// aimed and what it is, as there's no pointer in a window capture.
    private var marker: (point: CGPoint?, label: String, until: TimeInterval)?
    private var recordTimer: Timer?

    private func mark(_ point: CGPoint?, label: String, for duration: TimeInterval) {
        marker = (point, label, ProcessInfo.processInfo.systemUptime + max(duration, 0.6))
    }

    /// Saves what the panel draws, 30 times a second for `seconds`, to
    /// rec-<n>/ in DAILY_CAPTURE_DIR, for turning into a video with ffmpeg.
    private func record(seconds: Double) {
        guard let captureDir, let createImage = Self.createImage else { return }
        counter += 1
        let dir = captureDir.appendingPathComponent(String(format: "rec-%02d", counter), isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let end = ProcessInfo.processInfo.systemUptime + seconds
        var frame = 0
        recordTimer?.invalidate()
        recordTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, ProcessInfo.processInfo.systemUptime < end else {
                    timer.invalidate()
                    Self.log("recorded \(frame) frames to \(dir.lastPathComponent)")
                    return
                }
                // Nominal resolution (no bestResolution flag), so a frame takes a few ms.
                guard let image = createImage(.null, 1 << 3, UInt32(self.panel.windowNumber), 1)?.takeRetainedValue() else { return }
                frame += 1
                let annotated = self.annotate(image)
                let file = dir.appendingPathComponent(String(format: "%05d.png", frame))
                DispatchQueue.global(qos: .userInitiated).async {
                    try? NSBitmapImageRep(cgImage: annotated).representation(using: .png, properties: [:])?.write(to: file)
                }
            }
        }
        Self.log("recording \(seconds)s to \(dir.lastPathComponent)")
    }

    /// Draws the active marker (a soft dot where the gesture is aimed, and its
    /// name) on a captured frame, plus which card is showing.
    private func annotate(_ image: CGImage) -> CGImage {
        let scale = CGFloat(image.width) / panel.frame.width
        let size = NSSize(width: image.width, height: image.height)
        let out = NSImage(size: size)
        out.lockFocusFlipped(true)
        NSGraphicsContext.current?.cgContext.saveGState()
        NSGraphicsContext.current?.cgContext.translateBy(x: 0, y: size.height)
        NSGraphicsContext.current?.cgContext.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current?.cgContext.draw(image, in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.current?.cgContext.restoreGState()
        let font = NSFont.systemFont(ofSize: 13 * scale, weight: .semibold)
        func pill(_ text: String, at origin: CGPoint) {
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
            let textSize = (text as NSString).size(withAttributes: attributes)
            let box = CGRect(x: origin.x, y: origin.y, width: textSize.width + 16 * scale, height: textSize.height + 8 * scale)
            NSColor(white: 1, alpha: 0.92).setFill()
            NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
            (text as NSString).draw(at: CGPoint(x: box.minX + 8 * scale, y: box.minY + 4 * scale), withAttributes: attributes)
        }
        if let marker, ProcessInfo.processInfo.systemUptime < marker.until {
            if let point = marker.point {
                let center = CGPoint(x: point.x * scale, y: point.y * scale)
                let radius = 16 * scale
                let dot = NSBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                NSColor(white: 1, alpha: 0.45).setFill()
                dot.fill()
                NSColor.white.setStroke()
                dot.lineWidth = 2 * scale
                dot.stroke()
                pill(marker.label, at: CGPoint(x: center.x + radius + 6 * scale, y: center.y - 12 * scale))
            } else {
                pill(marker.label, at: CGPoint(x: 12 * scale, y: size.height - 40 * scale))
            }
        }
        if model.viewMode == .cards, !model.cards.isEmpty {
            pill("card \(model.cardIndex + 1) of \(model.cards.count)", at: CGPoint(x: 12 * scale, y: 12 * scale))
        }
        out.unlockFocus()
        return out.cgImage(forProposedRect: nil, context: nil, hints: nil) ?? image
    }

    /// A right-click in the middle of the panel. The menu runs its own event
    /// loop until it closes, so the capture and the close are set up first,
    /// on the menu's own start notification.
    private func openAndCaptureMenu() {
        // Menus open on the main thread, and a nil queue calls back right there.
        menuObserver = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let menu = note.object as? NSMenu else { return }
                if let menuObserver = self.menuObserver { NotificationCenter.default.removeObserver(menuObserver) }
                self.menuObserver = nil
                Self.log("menu \(menu.items.map { $0.isSeparatorItem ? "---" : $0.title }.joined(separator: " | "))")
                self.openMenu = menu
                // .common, so it fires inside the menu's own event loop.
                let timer = Timer(timeInterval: 0.6, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
                        if let number = Self.ownWindows().first(where: { $0.layer == level })?.number {
                            self?.capture("menu", window: number)
                        }
                        self?.openMenu?.cancelTracking()
                        self?.openMenu = nil
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        let location = NSPoint(x: panel.frame.width / 2, y: panel.frame.height - 12)
        if let event = NSEvent.mouseEvent(with: .rightMouseDown, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
            NSApp.postEvent(event, atStart: false)
        }
    }

    private func checkForUpdatesAndCapture() {
        model.checkForUpdates()
        var ticks = 0
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                ticks += 1
                self?.captureOtherWindows()
                if ticks >= 10 { timer.invalidate() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func captureOtherWindows() {
        let windows = NSApp.windows.filter { $0.isVisible && $0 !== panel }
        if windows.isEmpty { Self.log("no other windows") }
        for window in windows {
            let f = window.frame
            let title = window.title.isEmpty ? "untitled" : window.title
            Self.log("other window title=\(title) frame=\(Int(f.origin.x)),\(Int(f.origin.y)) \(Int(f.width))x\(Int(f.height)) level=\(window.level.rawValue)")
            capture("window-\(title)", window: window.windowNumber)
        }
        if !windows.isEmpty {
            capture("panel-alongside")
        }
    }

    private func showAndCaptureAbout() {
        model.showAbout()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, panel] in
            guard let about = NSApp.windows.first(where: { $0.isVisible && $0 !== panel }) else { return Self.log("no About window") }
            self?.capture("about", window: about.windowNumber)
        }
    }

    /// This app's on-screen windows, menus included (they aren't in NSApp.windows).
    private static func ownWindows() -> [(number: Int, layer: Int)] {
        let info = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let pid = Int(ProcessInfo.processInfo.processIdentifier)
        return info.compactMap { window in
            guard window[kCGWindowOwnerPID as String] as? Int == pid,
                  let number = window[kCGWindowNumber as String] as? Int,
                  let layer = window[kCGWindowLayer as String] as? Int else { return nil }
            return (number, layer)
        }
    }

    /// `CGWindowListCreateImage` is marked unavailable in the macOS 15 SDK in
    /// favour of ScreenCaptureKit, but still works, and an app may capture its
    /// own windows without Screen Recording permission. Debug-only, so it's
    /// looked up at runtime rather than pulling in ScreenCaptureKit.
    private typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private static let createImage: CreateImage? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: CreateImage.self)
    }()

    private func capture(_ name: String, window: Int? = nil) {
        guard let captureDir, let createImage = Self.createImage else { return }
        // .null bounds = the window's own bounds; 1<<3 = optionIncludingWindow;
        // 1|8 = boundsIgnoreFraming | bestResolution.
        guard let image = createImage(.null, 1 << 3, UInt32(window ?? panel.windowNumber), 1 | 8)?.takeRetainedValue() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        counter += 1
        let file = captureDir.appendingPathComponent(String(format: "%02d-%@.png", counter, name))
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
        let frame = panel.frame
        Self.log("captured \(file.lastPathComponent) panel=\(Int(frame.origin.x)),\(Int(frame.origin.y)) \(Int(frame.width))x\(Int(frame.height)) key=\(panel.isKeyWindow) ignoresMouse=\(panel.ignoresMouseEvents)")
    }
}
#else
@MainActor
final class DebugHooks {
    static func log(_ line: @autoclosure () -> String) {}
    static func installIfEnabled(model: NotchModel, panel: NSPanel) -> DebugHooks? { nil }
}
#endif
