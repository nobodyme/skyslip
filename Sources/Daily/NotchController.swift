import AppKit
import Combine
import DailyCore
import SwiftUI

/// A borderless panel that sits over the notch, above the menu bar. Nothing
/// private: it's an ordinary window placed where the notch is. It joins every
/// space but not full-screen ones, so it never covers a full-screen app.
final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
    }

    // Becomes key when pulled down, for the arrow keys and Esc, without
    // activating the app or taking focus from what's in front.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Clicks work on the first try, without first focusing the panel.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Keeps the panel on the notch at the right size for each mode, and turns
/// mouse and keyboard events into model actions.
@MainActor
final class NotchController {
    private let model: NotchModel
    private let panel = NotchPanel()
    private let statusItem: MenuBarStatusItem
    private var screen: NSScreen?
    private var localInputMonitor: Any?
    private var outsideClickMonitors: [Any] = []
    private var mouseMoveMonitors: [Any] = []
    private var cancellables: Set<AnyCancellable> = []
    private var scrollPager = ScrollPager()
    private enum InnerScrollState { case inactive, deciding, active, paging }
    private var innerScrollState: InnerScrollState = .inactive
    private var shrinkTimer: Timer?
    private var rebuildTimer: Timer?
    private var debugHooks: DebugHooks?

    init(model: NotchModel) {
        self.model = model
        self.statusItem = MenuBarStatusItem(model: model)
        let hosting = FirstMouseHostingView(rootView: NotchRootView(model: model))
        hosting.sizingOptions = []
        panel.contentView = hosting
        model.canPop = { [weak panel] in panel?.isOnActiveSpace ?? false }
        model.isPointerOverPanel = { [weak self] in
            guard let self else { return false }
            // A few points of slack: the pointer can rest on the screen's very top edge.
            return self.frame(for: self.model.mode).insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
        }

        resolveScreen()
        let competing = screen.flatMap { Self.competingNotchOwner(on: $0, geometry: model.geometry) }
        model.resolveInitialPlacement(hasNotch: model.geometry.hasNotch, competingNotchOwner: competing)
        applyPlacement(model.placement)
        panel.orderFrontRegardless()

        model.$state
            .map(\.mode)
            .removeDuplicates()
            .sink { [weak self] mode in self?.apply(mode) }
            .store(in: &cancellables)
        model.$state
            .map(\.phase)
            .removeDuplicates()
            .sink { [weak self] phase in self?.updateMonitors(for: phase) }
            .store(in: &cancellables)
        model.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.statusItem.update() }
            .store(in: &cancellables)
        model.$placement
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] placement in self?.applyPlacement(placement) }
            .store(in: &cancellables)
        // Open, the panel is List-sized or card-sized, and a little taller while the
        // "Showing …" line is up. `@Published` sends in `willSet` (before storing);
        // resizing the panel synchronously inside `willSet` triggers `NSHostingView`
        // layout while the old value is still stored, which consumes SwiftUI's
        // pending redraw and leaves Cards -> List stuck until a second click.
        // `.receive(on: DispatchQueue.main)` runs after the new values are stored.
        Publishers.CombineLatest4(model.$state, model.$viewMode, model.$waitingStatus.map { $0 != nil }, model.$listening.map { $0 != nil })
            .map { [unowned model] state, viewMode, waiting, listening -> CGSize? in
                guard state.mode == .expanded else { return nil }
                return NotchLayout.size(for: .expanded, model: model, viewMode: viewMode,
                                        showsWaitingLine: state.dayIndex == 0 && waiting, showsPlayer: listening)
            }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] size in
                guard let self, size != nil, self.model.mode == .expanded else { return }
                self.fit(NotchLayout.size(for: .expanded, model: self.model)) { [weak self] in self?.model.mode == .expanded }
            }
            .store(in: &cancellables)
        // While a day is read aloud, its pill stays up when the notch is put away,
        // and takes clicks there.
        model.$listening
            .map { $0 != nil }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateMouseEvents() }
            .store(in: &cancellables)
        Publishers.CombineLatest(
            model.$state.map(\.dayIndex).removeDuplicates(),
            model.$viewMode.removeDuplicates()
        )
        .dropFirst()
        .sink { [weak self] _, _ in
            self?.scrollPager.reset()
            self?.innerScrollState = .inactive
        }
        .store(in: &cancellables)
        installLocalInputMonitor()
        debugHooks = DebugHooks.installIfEnabled(model: model, panel: panel)

        // An animation that starts while the panel isn't visible yet (just after
        // launch, or while macOS thinks it's covered) never gets a frame and stays
        // stuck on its first one, so a launch-time pop showed an empty notch.
        // On becoming visible, rebuild the views at their current state.
        NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: panel)
            .sink { [weak self] _ in
                guard let self, self.panel.occlusionState.contains(.visible) else { return }
                DebugHooks.log("became visible in \(self.model.mode); rebuilding views")
                self.model.renderToken += 1
                // A pop held back because the panel wasn't visible yet goes out now.
                DispatchQueue.main.async { self.model.popIfDue() }
            }
            .store(in: &cancellables)
    }

    /// Moves to the notched screen (or the primary one) and fits the current mode.
    func reposition() {
        shrinkTimer?.invalidate()
        shrinkTimer = nil
        resolveScreen()
        guard screen != nil else { return }
        if model.placement == .menuBar && model.mode != .peek && model.mode != .expanded {
            panel.setFrame(frame(for: CGSize(width: 1, height: 1)), display: false)
        } else {
            panel.setFrame(frame(for: model.mode), display: true)
        }
    }

    private func resolveScreen() {
        screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first ?? NSScreen.main
        if let screen {
            model.geometry = NotchGeometry.of(screen)
        }
    }

    private func applyPlacement(_ placement: Placement) {
        statusItem.setVisible(placement == .menuBar)
        reposition()
        apply(model.mode)
        updateMonitors(for: model.state.phase)
        model.renderToken += 1
    }

    private func frame(for mode: NotchModel.Mode) -> NSRect {
        frame(for: NotchLayout.size(for: mode, model: model))
    }

    private func frame(for size: CGSize) -> NSRect {
        if model.placement == .menuBar {
            if let anchor = statusItem.anchorRect() {
                let visible = anchor.screen.visibleFrame
                let margin: CGFloat = 12
                let preferredX = anchor.rect.midX - size.width / 2
                let x = min(max(preferredX, visible.minX + margin), visible.maxX - size.width - margin)
                let topY = min(anchor.rect.minY, visible.maxY) - 6
                return NSRect(x: x, y: topY - size.height, width: size.width, height: size.height)
            }
            guard let screen else { return .zero }
            let visible = screen.visibleFrame
            return NSRect(x: visible.maxX - size.width - 12, y: visible.maxY - 6 - size.height, width: size.width, height: size.height)
        }
        guard let screen else { return .zero }
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
    }

    /// One-shot check at launch for whether another app already has a notch-sized
    /// window sitting over the physical notch. Uses `CGWindowListCopyWindowInfo`,
    /// which needs no Screen Recording or Accessibility permission.
    private static func competingNotchOwner(on screen: NSScreen, geometry: NotchGeometry) -> String? {
        guard geometry.hasNotch else { return nil }
        guard let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let screenNotch = NotchConflict.ScreenNotch(
            screenX: screen.frame.minX,
            screenY: primaryHeight - screen.frame.maxY,
            screenWidth: screen.frame.width,
            notchWidth: geometry.notchWidth,
            notchHeight: geometry.notchHeight
        )
        let windows: [NotchConflict.Window] = list.compactMap { entry in
            guard let pid = entry[kCGWindowOwnerPID as String] as? Int32,
                  let owner = entry[kCGWindowOwnerName as String] as? String,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict)
            else { return nil }
            return NotchConflict.Window(
                ownerPID: pid,
                ownerName: owner,
                layer: layer,
                x: rect.origin.x,
                y: rect.origin.y,
                width: rect.width,
                height: rect.height
            )
        }
        return NotchConflict.competingOwner(
            in: windows,
            notch: screenNotch,
            ignoringPID: ProcessInfo.processInfo.processIdentifier
        )
    }

    private func apply(_ mode: NotchModel.Mode) {
        if debugHooks != nil { DebugHooks.log("apply \(mode) placement=\(model.placement.rawValue) visible=\(panel.occlusionState.contains(.visible))") }
        shrinkTimer?.invalidate()
        shrinkTimer = nil
        rebuildTimer?.invalidate()
        rebuildTimer = nil
        if mode != .expanded {
            scrollPager.reset()
            innerScrollState = .inactive
        }

        if model.placement == .menuBar {
            let showPanel = mode == .peek || mode == .expanded
            panel.ignoresMouseEvents = !showPanel
            panel.hasShadow = showPanel
            if !showPanel {
                // Keep the panel ordered in (transparent and click-through) so
                // `panel.isOnActiveSpace` still suppresses peeks in full-screen apps.
                panel.alphaValue = 0
                panel.setFrame(frame(for: CGSize(width: 1, height: 1)), display: false)
                if panel.isKeyWindow { panel.resignKey() }
                return
            }
            if mode != .expanded {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.model.mode == mode, self.model.placement == .menuBar else { return }
                    self.fit(NotchLayout.size(for: mode, model: self.model)) { [weak self] in
                        self?.model.mode == mode && self?.model.placement == .menuBar
                    }
                    self.panel.alphaValue = 1
                    self.panel.orderFrontRegardless()
                }
            } else {
                // Fit immediately on the next tick via the expanded size publisher or now if unchanged.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.model.mode == .expanded, self.model.placement == .menuBar else { return }
                    self.fit(NotchLayout.size(for: .expanded, model: self.model)) { [weak self] in
                        self?.model.mode == .expanded && self?.model.placement == .menuBar
                    }
                    self.panel.alphaValue = 1
                    self.panel.orderFrontRegardless()
                    self.panel.makeKey()
                }
            }
            scheduleRebuild(for: mode)
            return
        }

        panel.hasShadow = false
        panel.alphaValue = 1
        // Open, the size subscription fits the panel. For other modes, defer `fit`
        // out of `@Published`'s `willSet` so the new `state` (and `feed` on first
        // launch peek) is stored before `panel.setFrame` triggers `NSHostingView` layout.
        // `.common` RunLoop modes ensure the fit still runs if a modal alert
        // (e.g. Sparkle's "You're up to date!") starts immediately after collapsing.
        if mode != .expanded {
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.model.mode == mode else { return }
                    self.fit(NotchLayout.size(for: mode, model: self.model)) { [weak self] in self?.model.mode == mode }
                }
            }
        }
        // Safeguard: SwiftUI's animation clock doesn't always run for this panel
        // (just after it appears, or right after it becomes visible), and a stalled
        // animation stays on its first frame. Once the animation should be done,
        // rebuild the views at the final state. If it ran normally, nothing changes.
        scheduleRebuild(for: mode)
        // Hidden, it's only the notch: let clicks fall through to the menu bar.
        updateMouseEvents(for: mode)
        if mode == .expanded {
            panel.makeKey()
        } else if panel.isKeyWindow {
            panel.resignKey()
        }
    }

    /// Hidden, the panel is only the notch, and clicks fall through to the menu
    /// bar, unless a day is being read aloud: then it's the pill, with its button.
    private func updateMouseEvents(for mode: NotchModel.Mode? = nil) {
        guard model.placement == .notch else { return }
        panel.ignoresMouseEvents = (mode ?? model.mode) == .hidden && model.listening == nil
    }

    /// Runs in `.common` RunLoop modes so collapsing still finishes cleanly even
    /// while a modal alert (`NSAlert.runModal`, e.g. Sparkle's "You're up to date!")
    /// holds the run loop in `.modalPanel` mode.
    private func scheduleRebuild(for mode: NotchModel.Mode) {
        rebuildTimer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.mode == mode else { return }
                self.rebuildTimer = nil
                self.model.renderToken += 1
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        rebuildTimer = timer
    }

    /// Fits the panel to `target` without clipping the shape as it animates: first
    /// the panel takes room for both the old and new shape (wider from the peek to
    /// Cards, for instance, before it narrows), and once the animation is done it
    /// fits the new shape, if `stillCurrent` holds.
    private func fit(_ target: CGSize, stillCurrent: @escaping () -> Bool) {
        shrinkTimer?.invalidate()
        shrinkTimer = nil
        let room = CGSize(width: max(target.width, panel.frame.width), height: max(target.height, panel.frame.height))
        if debugHooks != nil { DebugHooks.log("fit \(Int(target.width))x\(Int(target.height)) from \(Int(panel.frame.width))x\(Int(panel.frame.height))") }
        if room != panel.frame.size {
            panel.setFrame(frame(for: room), display: true)
        }
        if room != target {
            let timer = Timer(timeInterval: 0.4, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, stillCurrent() else { return }
                    self.shrinkTimer = nil
                    self.panel.setFrame(self.frame(for: self.model.mode), display: true)
                    if self.debugHooks != nil { DebugHooks.log("fitted \(Int(self.panel.frame.width))x\(Int(self.panel.frame.height))") }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            shrinkTimer = timer
        }
    }

    private func installLocalInputMonitor() {
        // `handle` returns nil for an event it used up. Don't write this as
        // `self?.handle(event) ?? event`: that turns the nil back into the event,
        // which then reaches the panel, and macOS beeps at a key nothing took.
        localInputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel], handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return event }
                return self.handle(event)
            }
        })
    }

    /// Keeps global event monitors installed only for the phases that use them:
    /// no click monitor while collapsed, and no mouse-move monitors while empty,
    /// showing an unread pill, peeking before timer expiry, or expanded.
    /// (Hidden still monitors mouse moves so hovering the notch reveals the pill.)
    /// Takes `phase` directly because `@Published` sends in `willSet`, before
    /// `model.state` has been updated.
    private func updateMonitors(for phase: NotchState.Phase) {
        // A click anywhere else puts the pulled-down day away — including clicks
        // on our own secondary windows (Sparkle updates, About), while ignoring
        // clicks on the panel itself, pop-up menus, and the menu bar status item.
        // Not the peek: for someone mid-task that would be their very next click,
        // and they'd never see it. The peek goes on its own after a few seconds,
        // or by its buttons.
        if phase == .expanded {
            if outsideClickMonitors.isEmpty {
                if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.model.mode == .expanded else { return }
                        self.model.collapse()
                    }
                }) { outsideClickMonitors.append(monitor) }
                if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
                    MainActor.assumeIsolated {
                        guard let self, self.model.mode == .expanded,
                              let window = event.window,
                              window !== self.panel,
                              !self.statusItem.owns(window),
                              window.level.rawValue < NSWindow.Level.popUpMenu.rawValue
                        else { return }
                        self.model.collapse()
                    }
                    return event
                }) { outsideClickMonitors.append(monitor) }
            }
        } else if !outsideClickMonitors.isEmpty {
            for monitor in outsideClickMonitors { NSEvent.removeMonitor(monitor) }
            outsideClickMonitors.removeAll()
        }

        // Hovering the notch shows the pill, moving off a read pill hides it, and
        // moving off an expired pointer-held peek collapses it. In Menu Bar mode
        // there is no notch hover trigger, so idle uses zero mouse-move monitors.
        let needsPointer: Bool
        if model.placement == .menuBar {
            needsPointer = phase == .peeking(awaitingPointerLeave: true)
        } else {
            switch phase {
            case .hidden, .hoveredPill, .peeking(awaitingPointerLeave: true):
                needsPointer = true
            case .empty, .unreadPill, .peeking(awaitingPointerLeave: false), .expanded:
                needsPointer = false
            }
        }
        if needsPointer {
            if mouseMoveMonitors.isEmpty {
                if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
                    MainActor.assumeIsolated { self?.mouseMoved() }
                }) { mouseMoveMonitors.append(monitor) }
                if let monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
                    MainActor.assumeIsolated { self?.mouseMoved() }
                    return event
                }) { mouseMoveMonitors.append(monitor) }
            }
        } else if !mouseMoveMonitors.isEmpty {
            for monitor in mouseMoveMonitors { NSEvent.removeMonitor(monitor) }
            mouseMoveMonitors.removeAll()
        }
    }

    /// Shows the pill when the pointer reaches the notch and hides it once the
    /// pointer is clearly off the pill. Both follow where the pointer really is,
    /// so a pointer resting on the notch keeps the pill steady. The pill is wider
    /// than the notch and has a margin, so a pointer near an edge doesn't flicker it.
    private func mouseMoved() {
        guard let screen else { return }
        let point = NSEvent.mouseLocation
        switch model.mode {
        case .hidden:
            guard model.placement == .notch else { return }
            let geometry = model.geometry
            let width = geometry.hasNotch ? geometry.notchWidth : NotchLayout.size(for: .pill, model: model).width
            let zone = NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - geometry.notchHeight, width: width, height: geometry.notchHeight)
            if zone.insetBy(dx: -4, dy: -2).contains(point) { model.hoverNotch() }
        case .pill:
            guard model.placement == .notch else { return }
            if !frame(for: .pill).insetBy(dx: -8, dy: -8).contains(point) { model.leavePill() }
        case .peek:
            if !frame(for: .peek).insetBy(dx: -4, dy: -4).contains(point) { model.leavePeek() }
        case .expanded:
            break
        }
    }

    /// Esc closes. In Cards, ↑ brings the next card up from below and ↓ the
    /// previous one back down, like a phone feed, unless the arrows are switched
    /// from the menu (`CardArrowKeys`). ←/→ move between days and T jumps back
    /// to today. These are the blog's keys.
    /// A swipe or the scroll wheel pages the cards too, one card per swipe.
    /// Other keys do nothing, quietly: nothing in the panel takes typing, so
    /// passing them on would only make macOS beep. ⌘ shortcuts still go through.
    private func handle(_ event: NSEvent) -> NSEvent? {
        guard model.mode == .expanded, event.window === panel || event.window == nil else { return event }
        if event.type == .keyDown {
            if event.modifierFlags.contains(.command) { return event }
            if !event.modifierFlags.intersection([.control, .option]).isEmpty { return nil }
            let chars = event.charactersIgnoringModifiers
            let isNonASCII = chars?.unicodeScalars.contains(where: { !$0.isASCII }) == true
            if chars?.lowercased() == "t" || (isNonASCII && event.keyCode == 17) {
                model.showToday()
                return nil
            }
            switch event.keyCode {
            case 49: model.toggleListening() // Space: play/pause while reading aloud
            case 53: model.collapse() // Esc
            case 123: model.showOlderDay() // ←
            case 124: model.showNewerDay() // →
            case 126: if model.viewMode == .cards { moveCard(model.cardArrowKeys.move(for: .up)) } // ↑
            case 125: if model.viewMode == .cards { moveCard(model.cardArrowKeys.move(for: .down)) } // ↓
            default: break
            }
            return nil
        }
        guard event.type == .scrollWheel, model.viewMode == .cards else { return event }
        let phase = Self.scrollPhase(of: event)
        if shouldLetInnerScrollHandle(event, phase: phase) {
            return event
        }
        // Ignore predominantly horizontal deltas so sideways trackpad motion doesn't
        // flip cards, while still letting `.began` reset the pager for the swipe.
        let deltaY = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? 0 : event.scrollingDeltaY
        if let move = scrollPager.handle(phase: phase, deltaY: deltaY, time: ProcessInfo.processInfo.systemUptime) {
            moveCard(move)
        }
        return nil
    }

    private func moveCard(_ move: ScrollPager.Move) {
        switch move {
        case .next: model.nextCard()
        case .previous: model.previousCard()
        }
    }

    /// Lets a scrollable overflowing prompt box handle scroll gestures under the
    /// pointer instead of paging to another card. A gesture that starts scrolling
    /// the prompt keeps its momentum inside the box; once at the top or bottom edge,
    /// the next fresh swipe chains straight to card paging.
    private func shouldLetInnerScrollHandle(_ event: NSEvent, phase: ScrollPager.Phase) -> Bool {
        let deltaY = Double(event.scrollingDeltaY)
        switch phase {
        case .wheel:
            innerScrollState = .inactive
            guard let sv = innerScrollView(for: event) else { return false }
            return canInnerScroll(sv, deltaY: deltaY)
        case .began:
            guard let sv = innerScrollView(for: event), isOverflowing(sv) else {
                innerScrollState = .paging
                return false
            }
            if deltaY == 0 {
                innerScrollState = .deciding
                return true
            }
            if canInnerScroll(sv, deltaY: deltaY) {
                innerScrollState = .active
                return true
            }
            innerScrollState = .paging
            return false
        case .changed:
            switch innerScrollState {
            case .deciding:
                guard deltaY != 0 else { return true }
                if let sv = innerScrollView(for: event), canInnerScroll(sv, deltaY: deltaY) {
                    innerScrollState = .active
                    return true
                }
                innerScrollState = .paging
                _ = scrollPager.handle(phase: .began, deltaY: 0, time: ProcessInfo.processInfo.systemUptime)
                return false
            case .active:
                return true
            case .paging, .inactive:
                return false
            }
        case .ended, .momentum:
            let keepInner = innerScrollState == .active || innerScrollState == .deciding
            if phase == .momentum, event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                innerScrollState = .inactive
            }
            return keepInner
        }
    }

    private func innerScrollView(for event: NSEvent) -> NSScrollView? {
        guard let root = panel.contentView else { return nil }
        let point = event.window === panel
            ? event.locationInWindow
            : panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        var view = root.hitTest(point)
        while let current = view {
            if let scrollView = current as? NSScrollView { return scrollView }
            view = current.superview
        }
        return nil
    }

    private func isOverflowing(_ scrollView: NSScrollView) -> Bool {
        guard let document = scrollView.documentView else { return false }
        let visible = scrollView.contentView.documentVisibleRect
        return document.bounds.height > visible.height + InnerScrollHandoff.edgeTolerance
    }

    private func canInnerScroll(_ scrollView: NSScrollView, deltaY: Double) -> Bool {
        guard let document = scrollView.documentView else { return false }
        let visible = scrollView.contentView.documentVisibleRect
        let doc = document.bounds
        return InnerScrollHandoff.canScroll(
            visibleMinY: visible.minY,
            visibleMaxY: visible.maxY,
            documentMinY: doc.minY,
            documentMaxY: doc.maxY,
            isFlipped: document.isFlipped,
            deltaY: deltaY
        )
    }

    /// Where a scroll event sits in its swipe. A mouse wheel's events have no phase.
    private static func scrollPhase(of event: NSEvent) -> ScrollPager.Phase {
        if !event.momentumPhase.isEmpty { return .momentum }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) { return .began }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) { return .ended }
        if event.phase.isEmpty { return .wheel }
        return .changed
    }
}

/// How big the notch grows in each mode.
enum NotchLayout {
    static let wing: CGFloat = 84

    static let peekWidth: CGFloat = 560

    /// List: room for a day's paragraphs.
    static let listSize = CGSize(width: 680, height: 646)
    static let menuBarListSize = CGSize(width: 680, height: 624)

    /// Cards: the panel hugs the poster, with the day nav's inset either side and
    /// below it. From top to bottom: the notch (or popover top inset), the day nav,
    /// the "Showing …" line while today's edition waits, the poster, and the key hints.
    enum Cards {
        static let inset: CGFloat = 24
        static let navTop: CGFloat = 6
        static let navHeight: CGFloat = 30
        static let navBottom: CGFloat = 10
        static let spacing: CGFloat = 10
        static let waitingLineHeight: CGFloat = 16
        static let keyHintHeight: CGFloat = 18
    }

    static func expandedSize(viewMode: ViewMode, topInset: CGFloat, placement: Placement = .notch, showsWaitingLine: Bool, showsPlayer: Bool = false) -> CGSize {
        switch viewMode {
        case .list:
            return placement == .menuBar ? menuBarListSize : listSize
        case .cards:
            let waiting = showsWaitingLine ? Cards.waitingLineHeight + Cards.spacing : 0
            // While a day is read aloud, the player takes the key hints' place.
            let bottom = showsPlayer ? PlayerBar.height : Cards.keyHintHeight
            let height = topInset + Cards.navTop + Cards.navHeight + Cards.navBottom
                + waiting + Poster.size.height + Cards.spacing + bottom + Cards.inset
            return CGSize(width: Poster.size.width + 2 * Cards.inset, height: height)
        }
    }

    @MainActor
    static func size(for mode: NotchModel.Mode, model: NotchModel) -> CGSize {
        size(for: mode, model: model, viewMode: model.viewMode, showsWaitingLine: model.showsWaitingLine, showsPlayer: model.listening != nil)
    }

    /// The size for `mode`, with the view and waiting line given: the controller
    /// passes the values being published, which the model doesn't hold yet.
    @MainActor
    static func size(for mode: NotchModel.Mode, model: NotchModel, viewMode: ViewMode, showsWaitingLine: Bool, showsPlayer: Bool) -> CGSize {
        let geometry = model.geometry
        switch mode {
        case .hidden, .pill:
            // Hidden keeps the pill's frame, transparent and click-through. A panel
            // that fits entirely behind the notch counts as occluded, and macOS
            // stops drawing it, so the next pop would show stale content.
            return CGSize(width: geometry.hasNotch ? geometry.notchWidth + 2 * wing : 248, height: geometry.notchHeight)
        case .peek:
            // As tall as the top story needs, up to 4 lines (a longer one ends in "…").
            return CGSize(width: peekWidth, height: model.peekHeight)
        case .expanded:
            return expandedSize(viewMode: viewMode, topInset: model.topInset, placement: model.placement,
                                showsWaitingLine: showsWaitingLine, showsPlayer: showsPlayer)
        }
    }

    static func cornerRadius(for mode: NotchModel.Mode, placement: Placement = .notch) -> CGFloat {
        if placement == .menuBar {
            return mode == .peek ? 18 : 20
        }
        switch mode {
        case .hidden, .pill: return 12
        case .peek: return 24
        case .expanded: return 28
        }
    }
}
