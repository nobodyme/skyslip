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
    private var screen: NSScreen?
    private var localInputMonitor: Any?
    private var outsideClickMonitor: Any?
    private var mouseMoveMonitors: [Any] = []
    private var cancellables: Set<AnyCancellable> = []
    private var scrollPager = ScrollPager()
    private enum InnerScrollState { case inactive, deciding, active, paging }
    private var innerScrollState: InnerScrollState = .inactive
    private var shrinkWork: DispatchWorkItem?
    private var rebuildWork: DispatchWorkItem?
    private var debugHooks: DebugHooks?

    init(model: NotchModel) {
        self.model = model
        let hosting = FirstMouseHostingView(rootView: NotchRootView(model: model))
        hosting.sizingOptions = []
        panel.contentView = hosting
        model.canPop = { [weak panel] in panel?.isOnActiveSpace ?? false }
        model.isPointerOverPanel = { [weak self] in
            guard let self else { return false }
            // A few points of slack: the pointer can rest on the screen's very top edge.
            return self.frame(for: self.model.mode).insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
        }

        reposition()
        panel.orderFrontRegardless()

        model.$state
            .map(\.mode)
            .removeDuplicates()
            .sink { [weak self] mode in self?.apply(mode) }
            .store(in: &cancellables)
        model.$state
            .map(\.phase)
            .removeDuplicates()
            .sink { [weak self] _ in self?.updateMonitors() }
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
        updateMonitors()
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
        shrinkWork?.cancel()
        shrinkWork = nil
        screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first ?? NSScreen.main
        guard let screen else { return }
        model.geometry = NotchGeometry.of(screen)
        panel.setFrame(frame(for: model.mode), display: true)
    }

    private func frame(for mode: NotchModel.Mode) -> NSRect {
        guard let screen else { return .zero }
        let size = NotchLayout.size(for: mode, geometry: model.geometry)
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
    }

    private func apply(_ mode: NotchModel.Mode) {
        if debugHooks != nil { DebugHooks.log("apply \(mode) visible=\(panel.occlusionState.contains(.visible))") }
        shrinkWork?.cancel()
        shrinkWork = nil
        rebuildWork?.cancel()
        rebuildWork = nil
        if mode != .expanded {
            scrollPager.reset()
            innerScrollState = .inactive
        }

        let target = frame(for: mode)
        if target.width >= panel.frame.width || target.height >= panel.frame.height {
            // Growing: make room first, then SwiftUI animates the shape into it.
            panel.setFrame(target, display: true)
        } else {
            // Shrinking: let the shape animate in, then fit the panel to it.
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.model.mode == mode else { return }
                self.shrinkWork = nil
                self.panel.setFrame(self.frame(for: mode), display: true)
            }
            shrinkWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
        // Safeguard: SwiftUI's animation clock doesn't always run for this panel
        // (just after it appears, or right after it becomes visible), and a stalled
        // animation stays on its first frame. Once the animation should be done,
        // rebuild the views at the final state. Skip for hidden (nothing drawn).
        if mode != .hidden {
            let rebuild = DispatchWorkItem { [weak self] in
                guard let self, self.model.mode == mode else { return }
                self.rebuildWork = nil
                self.model.renderToken += 1
            }
            rebuildWork = rebuild
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: rebuild)
        }
        // Hidden, it's only the notch: let clicks fall through to the menu bar.
        panel.ignoresMouseEvents = mode == .hidden
        if mode == .expanded {
            panel.makeKey()
        } else if panel.isKeyWindow {
            panel.resignKey()
        }
        updateMonitors()
    }

    private func installLocalInputMonitor() {
        localInputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? event }
        })
    }

    /// Keeps global event monitors installed only for the states that use them,
    /// so the background app isn't woken by clicks or mouse movement while idle.
    private func updateMonitors() {
        // A click anywhere else puts the pulled-down day away. Not the peek: for
        // someone mid-task that would be their very next click, and they'd never
        // see it. The peek goes on its own after a few seconds, or by its buttons.
        if model.mode == .expanded {
            if outsideClickMonitor == nil {
                outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.model.mode == .expanded else { return }
                        self.model.collapse()
                    }
                }
            }
        } else if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }

        // Hovering the notch shows the pill, moving off a read pill hides it, and
        // moving off an expired pointer-held peek collapses it. Mouse monitors need
        // no Accessibility permission and aren't needed in other phases.
        let needsPointer: Bool
        switch model.state.phase {
        case .hidden, .hoveredPill, .peeking(awaitingPointerLeave: true):
            needsPointer = true
        case .empty, .unreadPill, .peeking(awaitingPointerLeave: false), .expanded:
            needsPointer = false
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
            let geometry = model.geometry
            let width = geometry.hasNotch ? geometry.notchWidth : NotchLayout.size(for: .pill, geometry: geometry).width
            let zone = NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - geometry.notchHeight, width: width, height: geometry.notchHeight)
            if zone.insetBy(dx: -4, dy: -2).contains(point) { model.hoverNotch() }
        case .pill:
            if !frame(for: .pill).insetBy(dx: -8, dy: -8).contains(point) { model.leavePill() }
        case .peek:
            if !frame(for: .peek).insetBy(dx: -4, dy: -4).contains(point) { model.leavePeek() }
        case .expanded:
            break
        }
    }

    /// Esc closes. In Cards, ↑ brings the next card up from below and ↓ the
    /// previous one back down, like a phone feed. ←/→ move between days and T
    /// jumps back to today. These are the blog's keys.
    /// A swipe or the scroll wheel pages the cards too, one card per swipe.
    private func handle(_ event: NSEvent) -> NSEvent? {
        guard model.mode == .expanded else { return event }
        if event.type == .keyDown {
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            if event.charactersIgnoringModifiers?.lowercased() == "t" {
                model.showToday()
                return nil
            }
            switch event.keyCode {
            case 53: model.collapse(); return nil // Esc
            case 123: model.showOlderDay(); return nil // ←
            case 124: model.showNewerDay(); return nil // →
            case 126: if model.viewMode == .cards { model.nextCard(); return nil } // ↑
            case 125: if model.viewMode == .cards { model.previousCard(); return nil } // ↓
            default: break
            }
            return event
        }
        guard event.type == .scrollWheel, model.viewMode == .cards else { return event }
        let phase = Self.scrollPhase(of: event)
        if shouldLetInnerScrollHandle(event, phase: phase) {
            return event
        }
        // Ignore predominantly horizontal swipes so sideways trackpad motion doesn't flip cards.
        if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) { return nil }
        switch scrollPager.handle(phase: phase, deltaY: event.scrollingDeltaY, time: ProcessInfo.processInfo.systemUptime) {
        case .next: model.nextCard()
        case .previous: model.previousCard()
        case nil: break
        }
        return nil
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
    static let wing: CGFloat = 72

    static func size(for mode: NotchModel.Mode, geometry: NotchGeometry) -> CGSize {
        switch mode {
        case .hidden, .pill:
            // Hidden keeps the pill's frame, transparent and click-through. A panel
            // that fits entirely behind the notch counts as occluded, and macOS
            // stops drawing it, so the next pop would show stale content.
            return CGSize(width: geometry.hasNotch ? geometry.notchWidth + 2 * wing : 230, height: geometry.notchHeight)
        case .peek:
            return CGSize(width: 560, height: geometry.notchHeight + 168)
        case .expanded:
            return CGSize(width: 680, height: 626)
        }
    }

    static func cornerRadius(for mode: NotchModel.Mode) -> CGFloat {
        switch mode {
        case .hidden, .pill: return 12
        case .peek: return 24
        case .expanded: return 28
        }
    }
}
