import AppKit
import DailyCore
import SwiftUI

/// Everything drawn in the panel: a black shape that grows out of the notch
/// (or a rounded floating popover under the menu bar icon in Menu Bar mode),
/// with the current mode's content inside.
struct NotchRootView: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        Group {
            if model.placement == .menuBar {
                menuBarBody
            } else {
                notchBody
            }
        }
        .id(model.renderToken)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.placement == .menuBar ? .topTrailing : .top)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: model.mode)
        // List and Cards are different sizes: the shape springs between them as it
        // does between modes, and when the "Showing …" line comes or goes.
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: model.viewMode)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: model.showsWaitingLine)
        // The player comes and goes: the pill stays up while a day is read aloud.
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: model.listening != nil)
        .environment(\.openURL, OpenURLAction { url in
            model.follow(url)
            return .handled
        })
        .contextMenu { NotchMenu(model: model) }
    }

    private var notchBody: some View {
        // Put away while a day is read aloud, it's the pill, not the bare notch.
        let bare = model.mode == .hidden && model.listening == nil
        let size = bare
            ? CGSize(width: model.geometry.notchWidth, height: model.geometry.notchHeight)
            : NotchLayout.size(for: model.mode, model: model)
        let shape = NotchShape(radius: NotchLayout.cornerRadius(for: model.mode, placement: .notch))
        return ZStack(alignment: .top) {
            if !bare || model.geometry.hasNotch {
                shape.fill(Color.black)
            }
            content
                .transition(.opacity.animation(.easeOut(duration: 0.15)))
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
    }

    @ViewBuilder
    private var menuBarBody: some View {
        if model.mode == .peek || model.mode == .expanded {
            let size = NotchLayout.size(for: model.mode, model: model)
            let radius = NotchLayout.cornerRadius(for: model.mode, placement: .menuBar)
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack(alignment: .top) {
                shape.fill(Color.black)
                content
                    .transition(.opacity.animation(.easeOut(duration: 0.15)))
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .overlay(shape.stroke(Theme.border, lineWidth: 1))
        }
    }

    @ViewBuilder private var content: some View {
        if let feed = model.feed {
            if let listening = model.listening, model.placement == .notch, model.mode == .hidden || model.mode == .pill {
                // One view for both, so hovering it doesn't fade it out and in again.
                ListenPill(model: model, listening: listening)
            } else {
                modeContent(feed)
            }
        }
    }

    @ViewBuilder private func modeContent(_ feed: Feed) -> some View {
        switch model.mode {
        case .hidden: Color.clear
        case .pill: PillView(model: model, day: feed.latest)
        case .peek: PeekView(model: model, day: feed.latest)
        case .expanded:
            if let day = model.day { ExpandedView(model: model, feed: feed, day: day) }
        }
    }
}

/// Right-click anywhere on the panel (or on the menu bar icon in Menu Bar mode).
/// The app has no Dock icon, so this is where Quit lives.
struct NotchMenu: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        Button("Check for news now") { Task { await model.refresh() } }
        if let day = model.day {
            Button("Open \(DayFormat.weekday(day.date)) on the blog") { model.open(day.url) }
        }
        if let listening = model.listening {
            Button(listening.isPaused ? "Resume Listening" : "Pause Listening") { model.toggleListening() }
            Button("Stop Listening") { model.stopListening() }
        } else if let day = model.day {
            Button("Listen to \(DayFormat.weekday(day.date))") { model.listen() }
        }
        Toggle("Open at login", isOn: Binding(get: { LoginItem.isEnabled }, set: { LoginItem.setEnabled($0) }))
        Button(model.movePlacementTitle) {
            model.setPlacement(model.placement == .menuBar ? .notch : .menuBar)
        }
        NaturalArrowKeysToggle(model: model)
        Divider()
        Button("About \(Product.name)") { model.showAbout() }
        if let updates = model.updates, updates.isRunning {
            UpdatesMenuItem(model: model, updates: updates)
        }
        if Product.repository != nil {
            Button("Report a bug…") { model.reportBug() }
        }
        Divider()
        Button("Quit \(Product.name)") { NSApp.terminate(nil) }
    }
}

/// "Natural arrow keys", ticked by default: ↑ brings the next card, as a finger
/// pushes a feed up. Unticked, ↓ does. Worded like the Mac's "Natural scrolling",
/// with a line under it saying what it means where menus can show one.
struct NaturalArrowKeysToggle: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        let natural = Binding(
            get: { model.cardArrowKeys == .upForNext },
            set: { model.cardArrowKeys = $0 ? .upForNext : .downForNext }
        )
        if #available(macOS 14.4, *) {
            Toggle(isOn: natural) {
                Text(CardArrowKeys.menuTitle)
                Text(CardArrowKeys.menuSubtitle)
            }
        } else {
            Toggle(CardArrowKeys.menuTitle, isOn: natural)
        }
    }
}

/// "Check for updates…", or "Update to X…" once a scheduled check has found
/// a version it's waiting to show.
struct UpdatesMenuItem: View {
    let model: NotchModel
    @ObservedObject var updates: Updates

    var body: some View {
        Button(updates.waiting.map { "Update to \($0)…" } ?? "Check for updates…") { model.checkForUpdates() }
    }
}

// MARK: - Pill

/// The notch grows small wings: today's section colours on the left, the count
/// on the right. Hover it to see it, click to pull the day down.
struct PillView: View {
    @ObservedObject var model: NotchModel
    let day: Feed.Day

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(day.sections.filter { !$0.isPrompts }) { section in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color(hex: section.mark))
                        .frame(width: 8, height: 8)
                }
            }
            Spacer(minLength: model.geometry.hasNotch ? model.geometry.notchWidth + 8 : 12)
            HStack(spacing: 6) {
                if model.isUnread {
                    Circle().fill(Theme.unreadDot).frame(width: 6, height: 6)
                    Text("\(day.count) new")
                } else if model.waitingStatus?.isYesterday == true {
                    Text("Yesterday")
                } else {
                    Text(DayFormat.weekdayShort(day.date))
                }
            }
            .lineLimit(1)
            .font(Theme.heading(12, .semibold))
            .foregroundStyle(Theme.headline)
        }
        .padding(.horizontal, 14)
        .frame(height: model.geometry.notchHeight)
        .contentShape(Rectangle())
        .onTapGesture { model.expand() }
        // Leaving the pill is decided from where the pointer really is, in
        // NotchController.mouseMoved, not with onHover: rebuilding the views
        // (renderToken) reports a hover end with the pointer still on the pill,
        // which hid it under a resting pointer and made it flicker.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily AI news, \(day.count) stories for \(DayFormat.weekday(day.date))")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Peek

/// Once a day: the top story only, the way List shows an item but a step smaller
/// (`ItemSizes.peek`), so the 4 lines reach the source. The panel
/// is as tall as this view's content, so a shorter story gives a shorter peek
/// with the buttons the same distance below it.
struct PeekView: View {
    @ObservedObject var model: NotchModel
    let day: Feed.Day

    /// The peek's height for the model's latest day: this view's own height at
    /// the peek's width. Measured once per top story (see NotchModel.peekHeight).
    static func height(model: NotchModel, day: Feed.Day) -> CGFloat {
        let host = NSHostingView(rootView: PeekView(model: model, day: day).frame(width: NotchLayout.peekWidth))
        return ceil(host.fittingSize.height)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("DAILY · TOP STORY").kerning(0.6)
                Spacer()
                if day.count > 1 {
                    Text("+\(day.count - 1) more").font(Theme.body(12))
                }
            }
            .font(Theme.body(12, .semibold))
            .foregroundStyle(Theme.muted)

            if let top = day.topStory ?? day.cards.first {
                // At most 4 lines, then "…". The same room above the buttons at any length.
                ItemRow(model: model, item: top.item, colour: top.section.mark, panel: top.section.shades.first, sizes: .peek)
                    .lineLimit(4)
                    .padding(.bottom, 12)
            }
            HStack(spacing: 8) {
                Spacer()
                Button { model.hideForToday() } label: {
                    Text("Hide for today")
                        .font(Theme.body(12))
                        .foregroundStyle(Theme.gist)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .overlay(Capsule().stroke(Theme.border))
                        .contentShape(Capsule())
                }
                Button { model.expand() } label: {
                    Text("See all \(day.count)")
                        .font(Theme.body(12, .semibold))
                        .foregroundStyle(Theme.segmentBackground)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(Theme.headline))
                        .contentShape(Capsule())
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.top, model.topInset + 10)
        .padding(.bottom, 16)
    }
}

// MARK: - Pulled down

struct ExpandedView: View {
    @ObservedObject var model: NotchModel
    let feed: Feed
    let day: Feed.Day

    var body: some View {
        VStack(spacing: 0) {
            DayNav(model: model, feed: feed)
                .padding(.top, model.topInset + NotchLayout.Cards.navTop)
                .padding(.bottom, NotchLayout.Cards.navBottom)
            switch model.viewMode {
            case .list:
                DailyList(model: model, day: day)
                if let listening = model.listening {
                    PlayerBar(model: model, listening: listening)
                        .padding(.horizontal, NotchLayout.Cards.inset)
                        .padding(.top, 6)
                        .padding(.bottom, NotchLayout.Cards.inset - 6)
                }
            case .cards: DailyCards(model: model, day: day)
            }
        }
        .id(day.date)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.18), value: day.date)
    }
}

/// The blog's day links either side of the List | Cards switch: "‹ Sat" to the
/// day before, "Mon ›" to the day after, and "Today" once two or more days back.
/// The last week pages inside the notch; before that, "‹" opens the blog.
struct DayNav: View {
    @ObservedObject var model: NotchModel
    let feed: Feed

    var body: some View {
        ZStack {
            HStack {
                older
                Spacer()
                HStack(spacing: 14) {
                    if model.listening == nil {
                        ListenButton(model: model, compact: model.viewMode == .cards && model.dayIndex >= 2)
                    }
                    if let newer = feed.newer(than: model.dayIndex) {
                        link("\(DayFormat.weekdayShort(feed.days[newer].date)) ›", help: "Next day, \(label(feed.days[newer].date)) (→)") { model.showNewerDay() }
                    }
                    if model.dayIndex >= 2 {
                        let title = model.waitingStatus != nil ? "Latest" : "Today"
                        let help = model.waitingStatus != nil ? "Back to latest (T)" : "Back to today (T)"
                        link(title, help: help) { model.showToday() }
                    }
                }
            }
            HStack(spacing: 2) {
                segment(.list, "List")
                segment(.cards, "Cards")
            }
            .padding(3)
            .background(Capsule().fill(Theme.segmentBackground))
            .overlay(Capsule().stroke(Theme.border))
        }
        .frame(height: NotchLayout.Cards.navHeight)
        .padding(.horizontal, NotchLayout.Cards.inset)
    }

    @ViewBuilder private var older: some View {
        switch feed.older(than: model.dayIndex) {
        case .day(let index):
            link("‹ \(DayFormat.weekdayShort(feed.days[index].date))", help: "Previous day, \(label(feed.days[index].date)) (←)") { model.showOlderDay() }
        case .blog(let earlier):
            link("‹ \(DayFormat.weekdayShort(earlier.date)) ↗", help: "\(label(earlier.date)) on the blog (←)") { model.showOlderDay() }
        case .none:
            EmptyView()
        }
    }

    private func label(_ date: String) -> String { "\(DayFormat.weekday(date)) \(DayFormat.dayMonth(date))" }

    private func link(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(Theme.body(12))
            .foregroundStyle(Theme.muted)
            .help(help)
    }

    private func segment(_ mode: ViewMode, _ label: String) -> some View {
        let on = model.viewMode == mode
        return Button { model.viewMode = mode } label: {
            Text(label)
                .font(Theme.body(12))
                .foregroundStyle(on ? Theme.headline : Theme.muted)
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(Capsule().fill(on ? Theme.segmentOn : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// List: the day as bulleted paragraphs under section labels.
///
/// The stack is eager, not lazy: a day is about 20 paragraphs, laid out once
/// when it opens. A `LazyVStack` laid each paragraph out again as it scrolled
/// into view, 10 to 18 ms a time, which dropped frames on a 60 Hz screen. The
/// labels scroll with the text, since only a lazy stack can pin them.
struct DailyList: View {
    @ObservedObject var model: NotchModel
    let day: Feed.Day
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.snapshotListEnd) private var snapshotListEnd

    var body: some View {
        if isSnapshot {
            // The panel's height (less the player's, while a day is read aloud),
            // with the List's start or end in it
            GeometryReader { space in
                content.fixedSize(horizontal: false, vertical: true)
                    .frame(width: space.size.width, height: space.size.height, alignment: snapshotListEnd ? .bottom : .top)
            }
            .clipped()
        } else {
            // Follows the story being read aloud, as Cards does.
            ResponsiveScrollView(scrollTo: model.listening?.current?.card) { content }
        }
    }

    /// The card number of each section's first item.
    private var sectionStarts: [String: Int] {
        var starts: [String: Int] = [:]
        var count = 0
        for section in day.sections {
            starts[section.heading] = count
            count += section.items.count
        }
        return starts
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: 0) {
                // The blog's 14.5px from the label's baseline to the top of the day's
                // capitals: 4pt of spacing plus the fonts' own 10pt (the label's
                // descent and the room above the day's capitals).
                VStack(alignment: .leading, spacing: 4) {
                    if model.dayIndex == 0, let waiting = model.waitingStatus {
                        HStack {
                            Text("Showing")
                                .font(Theme.body(12, .medium))
                                .foregroundStyle(Theme.muted)
                            Spacer()
                            HStack(spacing: 6) {
                                Circle().fill(Theme.unreadDot.opacity(0.8)).frame(width: 6, height: 6)
                                Text(waiting.label)
                            }
                            .font(Theme.body(11.5))
                            .foregroundStyle(Theme.muted)
                        }
                    } else {
                        Text("DAILY · AI NEWS").kerning(0.6)
                            .font(Theme.body(12, .semibold))
                            .foregroundStyle(Theme.muted)
                    }
                    Button { model.open(day.url) } label: {
                        // The blog's 30px semibold, tracked -0.03em, and its 18px date
                        Text(DayFormat.weekday(day.date)).font(Theme.body(30, .semibold)).kerning(-0.9).foregroundColor(Theme.headline)
                            + Text("  \(DayFormat.dayMonth(day.date))").font(Theme.body(18)).foregroundColor(Theme.muted)
                    }
                    .buttonStyle(.plain)
                    .help("Open on the blog")
                }
                .padding(.bottom, 16)

                let starts = sectionStarts
                let reading = model.listening?.current?.card
                ForEach(day.sections) { section in
                    Section {
                        // IDs must be unique across the whole stack, not just the section,
                        // or SwiftUI draws only one of two rows that share one:
                        // the card's number in the day.
                        ForEach(section.items.indices.map { ((starts[section.heading] ?? 0) + $0, section.items[$0]) }, id: \.0) { card, item in
                            // 32pt between posts, and 45pt from a post to the
                            // next section's label, as on the blog
                            ItemRow(model: model, item: item, colour: section.mark, panel: section.shades.first, isBeingRead: card == reading)
                                .padding(.bottom, 32)
                                .responsiveScrollTarget(card)
                        }
                    } header: {
                        Text(section.heading.uppercased()).kerning(0.6)
                            .font(Theme.body(12, .semibold))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 13)
                            .padding(.bottom, 14)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
    }
}

/// A vertical scroller for SwiftUI content that scrolls the way other Mac apps
/// do. SwiftUI's own `ScrollView` opts out of AppKit's responsive scrolling
/// (`isCompatibleWithResponsiveScrolling` is false for it), so it moves with
/// each scroll event as it arrives instead of in step with the display, and
/// the List judders a little next to Messages. This is a plain `NSScrollView`,
/// which keeps responsive scrolling, with the content hosted inside it.
struct ResponsiveScrollView<Content: View>: NSViewRepresentable {
    let content: Content
    /// The row (marked with `responsiveScrollTarget`) to bring into view, a
    /// quarter of the way down: the story being read aloud.
    var target: Int?

    init(scrollTo target: Int? = nil, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.target = target
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.contentView = FlippedClipView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.horizontalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false

        let host = FirstMouseHostingView(rootView: AnyView(EmptyView()))
        host.sizingOptions = [.intrinsicContentSize]
        host.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(host)
        scroll.documentView = document
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            host.topAnchor.constraint(equalTo: document.topAnchor),
            host.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
        ])

        // The content is laid out at the scroller's width, so its height is
        // right for that width. Follow the width when the panel resizes.
        scroll.contentView.postsFrameChangedNotifications = true
        context.coordinator.observe(scroll)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.content = AnyView(content.environment(\.self, context.environment))
        context.coordinator.update(scroll)
        context.coordinator.scroll(scroll, to: target)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator {
        var content = AnyView(EmptyView())
        private var observer: NSObjectProtocol?
        /// Each marked row's top in the content, as last laid out.
        private var tops: [Int: CGFloat] = [:]
        private var target: Int?
        /// The target last scrolled to, so the view moves only when it changes.
        private var shown: Int?
        private weak var scroll: NSScrollView?
        private var animation: Timer?

        func observe(_ scroll: NSScrollView) {
            observer = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: scroll.contentView, queue: .main
            ) { [weak self, weak scroll] _ in
                MainActor.assumeIsolated {
                    guard let self, let scroll else { return }
                    self.update(scroll)
                }
            }
        }

        func update(_ scroll: NSScrollView) {
            guard let host = scroll.documentView?.subviews.first as? FirstMouseHostingView<AnyView> else { return }
            let width = scroll.contentView.bounds.width
            host.rootView = AnyView(
                content.frame(width: max(width, 1))
                    .coordinateSpace(name: ScrollTargetTops.space)
                    .onPreferenceChange(ScrollTargetTops.self) { [weak self] tops in
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            self.tops = tops
                            // Laid out after the target changed (the first layout):
                            // scroll now, outside this layout pass.
                            if self.shown != self.target {
                                DispatchQueue.main.async { [weak self] in
                                    guard let self, let scroll = self.scroll else { return }
                                    self.scroll(scroll, to: self.target)
                                }
                            }
                        }
                    }
            )
        }

        /// Brings `target`'s row a quarter of the way down, easing there unless
        /// it's the first time (the List just opened) or Reduce Motion is on.
        func scroll(_ scroll: NSScrollView, to target: Int?) {
            self.scroll = scroll
            self.target = target
            guard let target, target != shown, let top = tops[target] else { return }
            let first = shown == nil
            shown = target
            let visible = scroll.contentView.bounds.height
            let height = scroll.documentView?.frame.height ?? 0
            let y = min(max(0, top - visible * 0.25), max(0, height - visible))
            animation?.invalidate()
            animation = nil
            let clip = scroll.contentView
            if first || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                clip.setBoundsOrigin(NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(clip)
                return
            }
            // An ease of its own: the clip view's animator doesn't move it here.
            // About 21 ticks, then the timer is gone.
            let start = clip.bounds.origin.y
            let began = CACurrentMediaTime()
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self, weak scroll] timer in
                MainActor.assumeIsolated {
                    guard let scroll else { timer.invalidate(); return }
                    let t = min(1, (CACurrentMediaTime() - began) / 0.35)
                    let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
                    scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: start + (y - start) * eased))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    if t >= 1 {
                        timer.invalidate()
                        self?.animation = nil
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            animation = timer
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            animation?.invalidate()
        }
    }
}

/// Where each row marked with `responsiveScrollTarget` starts in the content.
struct ScrollTargetTops: PreferenceKey {
    static let space = "ResponsiveScrollView"
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks a row that `ResponsiveScrollView(scrollTo:)` can bring into view.
    func responsiveScrollTarget(_ id: Int) -> some View {
        background(GeometryReader { row in
            Color.clear.preference(key: ScrollTargetTops.self, value: [id: row.frame(in: .named(ScrollTargetTops.space)).minY])
        })
    }
}

/// Lays the scrolled content out from the top, as SwiftUI's `ScrollView` does.
final class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}

/// The scrolled document: a plain view around the hosted content. It must be
/// plain: `NSHostingView` overrides `scrollWheel(with:)`, and with it as the
/// document view AppKit turns responsive scrolling off again.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// One item in List: stories are bulleted paragraphs; a prompt is its summary
/// and @handle as the bullet, then the prompt, without quotes, on a panel of
/// the section's dark colour with a small Copy icon at its end.
struct ItemRow: View {
    @ObservedObject var model: NotchModel
    let item: Feed.Item
    let colour: String
    /// The section's base shade, darkened as the blog does in dark mode, behind a
    /// prompt: the colour of the section's first poster in Cards.
    var panel: String? = nil
    var sizes: ItemSizes = .list
    /// Being read aloud: its bullet is a waveform in the section's colour.
    var isBeingRead = false

    var body: some View {
        if item.isPrompt {
            promptBlock
        } else {
            storyRow
        }
    }

    private var storyRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            bullet
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + sizes.bulletLift }
            Text(paragraph)
                .tint(Theme.muted)
                .lineSpacing(sizes.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.open(item.url) }
    }

    /// The section's dot, or while it's read aloud a waveform in the section's
    /// own colour, as wide as the dot so the text doesn't move.
    @ViewBuilder private var bullet: some View {
        if isBeingRead {
            Image(systemName: "waveform")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color(hex: colour))
                .frame(width: 6, height: 6)
        } else {
            Circle()
                .fill(Theme.dark(colour))
                .frame(width: 6, height: 6)
        }
    }

    private var promptBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                bullet
                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + sizes.bulletLift }
                Text(promptGistHeader)
                    .tint(Theme.muted)
                    .lineSpacing(sizes.promptLineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.open(item.url) }

            promptPanel
                .padding(.leading, 16)
        }
    }

    /// The prompt on a borderless panel in the section's dark colour, as the
    /// prompt card sits on it, with a small Copy icon at its end: on the last
    /// line, or beside "Show full prompt" when the prompt is folded.
    private var promptPanel: some View {
        // No quotes: the panel marks where the prompt starts and ends, as a
        // code block does. (The card, with no box, keeps them.)
        let prompt = item.title
        let size = sizes.prompt, spacing = sizes.promptLineSpacing
        // The panel's column, less its padding and the Copy icon's
        let width = sizes.promptColumn.map { $0 - Self.panelLeading - Self.panelTrailing - Self.iconTarget - Self.iconGap }
        let isLong = width.map { WrapWidths.lineCount(prompt, size: size, width: $0) > PromptType.maxLines } ?? false
        let isOpen = model.openListPrompts.contains(item.title)
        let text = Text(styled(prompt, font: Theme.body(size), code: .system(size: sizes.promptCode, design: .monospaced)))
            .foregroundStyle(Theme.gist)
            .lineSpacing(spacing)
            .fixedSize(horizontal: false, vertical: true)
        return VStack(alignment: .leading, spacing: 0) {
            if isLong, let width {
                Group {
                    if isOpen {
                        text
                    } else {
                        // Down to the last line shown's descenders, as on the card
                        let lines = CGFloat(WrapWidths.linesShown(prompt, size: size, width: width, limit: PromptType.maxLines))
                        text
                            .frame(height: ceil(lines * WrapWidths.naturalLineHeight(size: size) + (lines - 0.5) * spacing), alignment: .top)
                            .clipped()
                            .mask(
                                VStack(spacing: 0) {
                                    Color.black
                                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                        .frame(height: 40)
                                }
                            )
                    }
                }
                .frame(width: width, alignment: .leading)
                HStack(spacing: Self.iconGap) {
                    Button { model.toggleListPrompt(item.title) } label: {
                        Text(isOpen ? "Show less" : "Show full prompt")
                            .font(Theme.body(13, .semibold))
                            .foregroundStyle(Color(RGB(hex: colour).withLightness(0.82, chromaScale: 1.15)))
                            .frame(height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isOpen ? "Fold the prompt" : "Show the whole prompt")
                    Spacer(minLength: 0)
                    listCopyIcon
                }
                .padding(.top, 4)
                .padding(.bottom, -6)
            } else {
                HStack(alignment: .lastTextBaseline, spacing: Self.iconGap) {
                    text
                        .frame(maxWidth: .infinity, alignment: .leading)
                    listCopyIcon
                        // Centred on the lowercase letters of the last line
                        .alignmentGuide(.lastTextBaseline) { d in d[VerticalAlignment.center] + size * 0.3 }
                }
            }
        }
        .padding(.leading, Self.panelLeading)
        .padding(.trailing, Self.panelTrailing)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.dark(panel ?? colour)))
    }

    private static let panelLeading: CGFloat = 14
    private static let panelTrailing: CGFloat = 7
    private static let iconTarget: CGFloat = 30
    private static let iconGap: CGFloat = 6

    private var promptGistHeader: AttributedString {
        // Semibold and tracked like a story's headline
        var text = styled(item.gist ?? "", font: Theme.body(sizes.promptGist, .semibold), code: .system(size: sizes.promptCode, weight: .bold, design: .monospaced))
        text.kern = -0.008 * sizes.promptGist
        text.foregroundColor = Theme.headline
        var source = AttributedString(text.characters.isEmpty ? "@\(item.handle)\u{00A0}↗" : "  @\(item.handle)\u{00A0}↗")
        source.font = Theme.body(sizes.source)
        source.foregroundColor = Theme.muted
        text += source
        text += links
        return text
    }

    /// A small Copy icon, muted like the @handle, that turns into a green tick
    /// for 2 seconds. Its 30pt target hangs over the panel's padding, so it adds
    /// no height to a one-line prompt.
    private var listCopyIcon: some View {
        let copied = model.copiedPrompt == item.title
        return Button { model.copyPrompt(item.title) } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: sizes.copyIcon, weight: copied ? .bold : .medium))
                .foregroundStyle(copied ? Theme.copiedGreen : Theme.muted)
                .frame(width: Self.iconTarget, height: Self.iconTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -7)
        .help(copied ? "Copied" : "Copy prompt")
        .accessibilityLabel(copied ? "Copied" : "Copy prompt")
    }

    /// The links after the handle, an em space apart, with no dots. The spaces
    /// inside a link don't break, so a link moves to the next line whole.
    private var links: AttributedString {
        var text = AttributedString()
        for extra in item.extras {
            var gap = AttributedString("\u{2003}")
            gap.font = Theme.body(sizes.source)
            var link = AttributedString("\(extra.label) ↗".replacingOccurrences(of: " ", with: "\u{00A0}"))
            link.font = Theme.body(sizes.source)
            link.link = extra.url
            text += gap + link
        }
        return text
    }

    private var paragraph: AttributedString {
        // The headline is the gist's own font at semibold, tracked -0.008em as on
        // the blog. (It was Helvetica Bold beside a system-font gist.)
        var text = styled(item.title, font: Theme.body(sizes.text, .semibold), code: .system(size: sizes.code, weight: .bold, design: .monospaced))
        text.kern = -0.008 * sizes.text
        text.foregroundColor = Theme.headline
        if let gist = item.gist {
            var run = styled(" " + gist, font: Theme.body(sizes.text), code: .system(size: sizes.code, design: .monospaced))
            run.foregroundColor = Theme.gist
            text += run
        }
        var source = AttributedString("  @\(item.handle)")
        source.font = Theme.body(sizes.source)
        source.foregroundColor = Theme.muted
        text += source
        text += links
        return text
    }
}

/// The sizes an item is set at.
struct ItemSizes {
    /// Headline and gist, and the extra space between their lines
    let text: CGFloat
    let lineSpacing: CGFloat
    /// The @handle and links
    let source: CGFloat
    /// `code` in a headline or gist
    let code: CGFloat
    /// How far the bullet's bottom edge sits above the first line's baseline
    let bulletLift: CGFloat
    /// A prompt's lead-in line, the prompt on its panel, and `code` in either
    let promptGist: CGFloat
    let prompt: CGFloat
    let promptCode: CGFloat
    let promptLineSpacing: CGFloat
    /// The prompt panel's width, to fold a long prompt at 7 lines. Nil where the
    /// prompt is never folded (the peek stops at 4 lines anyway).
    let promptColumn: CGFloat?
    /// The prompt's Copy icon
    let copyIcon: CGFloat

    /// List: the blog's List, point for pixel. 16px text on 25.6px lines in the
    /// same 616-wide column, so a line holds about 75 characters as it does there;
    /// 14px sources; prompts at 16 and 15px, on a panel as wide as the text
    /// column.
    static let list = ItemSizes(text: 16, lineSpacing: 6.5, source: 14, code: 14.5, bulletLift: 4,
                                promptGist: 16, prompt: 15, promptCode: 14, promptLineSpacing: 5.5,
                                promptColumn: 616, copyIcon: 13)

    /// The peek: a glance of at most 4 lines in a narrower panel, so it stays a
    /// step smaller.
    static let peek = ItemSizes(text: 14, lineSpacing: 5, source: 12, code: 13, bulletLift: 3,
                                promptGist: 13.5, prompt: 13.5, promptCode: 12.5, promptLineSpacing: 4.5,
                                promptColumn: nil, copyIcon: 11.5)
}

/// Text with `backticks` shown as code, the one formatting Daily allows.
/// An unmatched trailing backtick is kept literally in the base font.
func styled(_ text: String, font: Font, code: Font) -> AttributedString {
    var out = AttributedString()
    for span in CodeSpans.split(text) {
        var run = AttributedString(span.text)
        run.font = span.isCode ? code : font
        out += run
    }
    return out
}

/// The widths a poster sets its headline and gist at, worked out once per text
/// and size: a poster's body runs on every frame of a drag.
@MainActor
enum WrapWidths {
    private static var cache: [String: CGFloat] = [:]

    /// A headline in the system font at `size` and `weight`, balanced.
    static func headline(_ text: String, size: CGFloat, codeSize: CGFloat, weight: Font.Weight, kerning: CGFloat, maxWidth: CGFloat) -> CGFloat {
        let nsWeight: NSFont.Weight = switch weight {
            case .medium: .medium
            case .semibold: .semibold
            default: .bold
        }
        return cached("h|\(size)|\(codeSize)|\(nsWeight.rawValue)|\(kerning)|\(maxWidth)|\(text)") {
            TextWrap(text,
                     font: NSFont.systemFont(ofSize: size, weight: nsWeight),
                     code: NSFont.monospacedSystemFont(ofSize: codeSize, weight: nsWeight),
                     kerning: kerning)
                .balancedWidth(maxWidth: maxWidth)
        }
    }

    /// A gist in the regular system font at `size`, kept from ending on one word.
    static func gist(_ text: String, size: CGFloat, maxWidth: CGFloat) -> CGFloat {
        cached("g|\(size)|\(maxWidth)|\(text)") {
            TextWrap(text,
                     font: NSFont.systemFont(ofSize: size),
                     code: NSFont.monospacedSystemFont(ofSize: size - 1, weight: .regular))
                .prettyWidth(maxWidth: maxWidth)
        }
    }

    /// How many lines text in the regular system font at `size` takes at `width`.
    static func lineCount(_ text: String, size: CGFloat, width: CGFloat) -> Int {
        Int(cached("n|\(size)|\(width)|\(text)") { Double(body(text, size: size).layout(width: width).lines) })
    }

    /// How many lines to show of text cut at `limit` lines (`TextWrap.linesShown`).
    static func linesShown(_ text: String, size: CGFloat, width: CGFloat, limit: Int) -> Int {
        Int(cached("s|\(size)|\(width)|\(limit)|\(text)") { Double(body(text, size: size).linesShown(limit: limit, width: width)) })
    }

    private static func body(_ text: String, size: CGFloat) -> TextWrap {
        TextWrap(text, font: NSFont.systemFont(ofSize: size), code: NSFont.monospacedSystemFont(ofSize: size - 1, weight: .regular))
    }

    /// The `.lineSpacing` that sets system text at `size` on lines `lineHeight`
    /// times its size, as CSS `line-height` does. SwiftUI adds it to its own
    /// line height, which it rounds to whole points (19pt for 15pt text, where
    /// the font's metrics say 17.7), so that's measured rather than worked out.
    static func lineSpacing(size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        max(0, size * lineHeight - naturalLineHeight(size: size))
    }

    /// SwiftUI's line height for the system font at `size`, with no extra
    /// spacing. Measured once per size: there are only a handful.
    static func naturalLineHeight(size: CGFloat) -> CGFloat {
        if let hit = naturalLineHeights[size] { return hit }
        func height(_ text: String) -> CGFloat {
            NSHostingView(rootView: Text(text).font(Theme.body(size)).fixedSize()).fittingSize.height
        }
        let value = height("A\nA") - height("A")
        naturalLineHeights[size] = value
        return value
    }

    private static var naturalLineHeights: [CGFloat: CGFloat] = [:]

    /// How far below the top of system text at `size` its capitals start:
    /// SwiftUI's first baseline less the font's cap height. Bigger text starts
    /// lower in its box, but not in proportion (SwiftUI rounds the baseline to
    /// whole points), so it's measured once per size, like the line height.
    static func capTop(size: CGFloat) -> CGFloat {
        if let hit = capTops[size] { return hit }
        let view = NSHostingView(rootView: Text("H").font(Theme.body(size)).fixedSize())
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        let value = view.firstBaselineOffsetFromTop - NSFont.systemFont(ofSize: size).capHeight
        capTops[size] = value
        return value
    }

    private static var capTops: [CGFloat: CGFloat] = [:]

    private static func cached(_ key: String, _ width: () -> Double) -> CGFloat {
        if let hit = cache[key] { return hit }
        // A few days of cards at most; start over rather than grow.
        if cache.count > 200 { cache.removeAll() }
        let value = CGFloat(width())
        cache[key] = value
        return value
    }
}

/// Cards: one poster at a time in its section's colour.
struct DailyCards: View {
    @ObservedObject var model: NotchModel
    let day: Feed.Day

    var body: some View {
        let cards = day.cards
        VStack(spacing: NotchLayout.Cards.spacing) {
            if model.showsWaitingLine, let waiting = model.waitingStatus {
                HStack {
                    HStack(spacing: 4) {
                        Text("Showing").foregroundStyle(Theme.muted)
                        Text(DayFormat.weekday(day.date)).fontWeight(.semibold).foregroundStyle(Theme.headline)
                    }
                    .font(Theme.body(12))
                    Spacer()
                    HStack(spacing: 6) {
                        Circle().fill(Theme.unreadDot.opacity(0.8)).frame(width: 6, height: 6)
                        Text(waiting.label)
                    }
                    .font(Theme.body(11.5))
                    .foregroundStyle(Theme.muted)
                }
                .frame(width: Poster.size.width, height: NotchLayout.Cards.waitingLineHeight)
            }
            ZStack {
                if cards.indices.contains(model.cardIndex) {
                    // Like a phone feed: the next card comes up from below, the previous
                    // one back down from above.
                    Poster(model: model, card: cards[model.cardIndex])
                        .id(model.cardIndex)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 24 * CGFloat(model.cardStep))), removal: .opacity))
                }
            }
            .frame(width: Poster.size.width, height: Poster.size.height)
            .animation(.easeOut(duration: 0.22), value: model.cardIndex)
            if let listening = model.listening {
                PlayerBar(model: model, listening: listening)
                    .frame(width: Poster.size.width)
            } else {
                KeyHint(model: model)
            }
        }
    }
}

/// What the arrow keys do, under the poster, as on the blog: "↑ ↓ cards  ← → days".
/// A key with nowhere to go (↓ on the first card, → on the newest day) is dimmed,
/// as macOS dims a menu item it can't use, so the row never moves. Which of ↑ and ↓
/// is the next card follows `CardArrowKeys`, so the dimming swaps with the keys.
struct KeyHint: View {
    @ObservedObject var model: NotchModel

    private static let dimmed = 0.3

    var body: some View {
        let state = model.state
        let keys = model.cardArrowKeys
        let up = state.canMoveCard(by: keys.move(for: .up) == .next ? 1 : -1)
        let down = state.canMoveCard(by: keys.move(for: .down) == .next ? 1 : -1)
        let older = state.hasOlderDay, newer = state.hasNewerDay
        HStack(spacing: 6) {
            key("↑", up)
            key("↓", down)
            Text("cards").opacity(up || down ? 1 : Self.dimmed)
            key("←", older).padding(.leading, 8)
            key("→", newer)
            Text("days").opacity(older || newer ? 1 : Self.dimmed)
        }
        .font(Theme.heading(12, .regular))
        .foregroundStyle(Theme.muted)
        .frame(height: NotchLayout.Cards.keyHintHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Up and down arrows change cards, left and right arrows change days")
    }

    private func key(_ symbol: String, _ enabled: Bool) -> some View {
        Text(symbol)
            .font(Theme.heading(11, .regular))
            .padding(.horizontal, 3)
            .frame(minWidth: 18, minHeight: 18)
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.border))
            .opacity(enabled ? 1 : Self.dimmed)
    }
}

struct Poster: View {
    static let size = CGSize(width: 420, height: 490)
    /// The poster's text inset, left and right.
    static let padding: CGFloat = 20

    @ObservedObject var model: NotchModel
    let card: Card
    @Environment(\.isSnapshot) private var isSnapshot
    private enum DragState: Equatable {
        case idle
        /// Pressed down, still within the 6pt click slop.
        case pressing
        /// Actively dragging; value is the vertical offset in points (down is positive).
        case dragging(CGFloat)
        /// Released past the move threshold; holds its offset while this poster fades out.
        case moved(CGFloat)

        var offset: CGFloat {
            switch self {
            case .idle, .pressing: 0
            case .dragging(let y), .moved(let y): y
            }
        }
    }

    @State private var drag: DragState = .idle
    @State private var dragToken = 0
    @State private var promptFrame: CGRect = .zero
    @GestureState private var isGestureActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The prompt sheet slides up like the mock's `cubic-bezier(.2, .8, .2, 1)`.
    private static let sheetMotion = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.32)

    var body: some View {
        let ink = Color(hex: card.section.ink)
        let layout = CardLayout.of(card.item)
        ZStack(alignment: .bottomTrailing) {
            Text(card.number)
                .font(Theme.heading(96, .heavy))
                .kerning(-5)
                .foregroundStyle(ink.opacity(layout == .prompt || layout == .denseHeadline ? 0.08 : 0.12))
                .padding(.trailing, 16)
                .offset(y: 12)
                .accessibilityHidden(true)

            Group {
                switch layout {
                case .prompt:
                    promptBody(ink: ink)
                case .standard, .compactHeadline, .denseHeadline:
                    standardBody(ink: ink, layout: layout)
                }
            }
            .padding(.horizontal, Self.padding)
            .padding(.vertical, 18)
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)

            if layout == .prompt, model.isPromptSheetOpen {
                promptSheet(ink: ink)
                    .frame(width: Self.size.width, height: Self.size.height)
                    .background(Color(card.poster))
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
        }
        // However it opens or closes (its buttons, Esc), the sheet slides; with
        // Reduce motion it just appears and goes.
        .animation(reduceMotion ? nil : Self.sheetMotion, value: model.isPromptSheetOpen)
        .foregroundStyle(ink)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(card.poster)))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .coordinateSpace(name: "poster")
        .onPreferenceChange(PromptFrameKey.self) { promptFrame = $0 }
        .offset(y: drag.offset)
        // With the sheet up, only its own buttons and scrolling take input: no
        // click through to the post, no dragging the card from under it.
        .gesture(pressOrDrag, including: model.isPromptSheetOpen ? .subviews : .all)
        .onChange(of: isGestureActive) { _, active in
            guard !active else { return }
            let token = dragToken
            // Defer one turn so a normal `.onEnded` finishes first; if the gesture
            // was cancelled without `.onEnded`, spring back to idle.
            DispatchQueue.main.async {
                guard dragToken == token else { return }
                switch drag {
                case .dragging:
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { drag = .idle }
                case .pressing:
                    drag = .idle
                case .idle, .moved:
                    break
                }
            }
        }
    }

    private var quotedPrompt: String { "“\(card.item.title)”" }

    private var headerRow: some View {
        HStack {
            Text(card.section.heading.uppercased())
            Spacer()
            Text(card.position)
        }
        .font(Theme.heading(10, .semibold))
        .kerning(0.8)
    }

    /// Story card: a 21pt Semibold headline over a 16pt Regular gist in system
    /// sans, with compact and dense step-downs if a story headline is unusually
    /// long. Semibold, not Bold: next to the blog's Cards, which set headlines in
    /// Inter at 650, a Bold system-font headline read heavier.
    /// As on the blog's Cards, the headline's lines are balanced and the gist
    /// never ends on a word of its own.
    private func standardBody(ink: Color, layout: CardLayout) -> some View {
        let (titleSize, codeSize, titleWeight, tracking, titleLeading, gistSize, spacing):
            (CGFloat, CGFloat, Font.Weight, CGFloat, CGFloat, CGFloat, CGFloat) = switch layout {
            case .compactHeadline:
                (18, 16.5, .semibold, -0.3, 2.5, 15.5, 11)
            case .denseHeadline:
                (15, 14, .medium, -0.15, 3, 14.5, 10)
            case .standard, .prompt:
                (21, 19, .semibold, -0.4, 2.5, 16, 12)
            }
        let textWidth = Self.size.width - 2 * Self.padding

        return VStack(alignment: .leading, spacing: 0) {
            headerRow
                .layoutPriority(2)
            Spacer(minLength: 10)
            VStack(alignment: .leading, spacing: spacing) {
                Text(styled(card.item.title,
                            font: Theme.body(titleSize, titleWeight),
                            code: .system(size: codeSize, weight: titleWeight, design: .monospaced)))
                    .kerning(tracking)
                    .lineSpacing(titleLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: WrapWidths.headline(card.item.title, size: titleSize, codeSize: codeSize, weight: titleWeight,
                                                      kerning: tracking, maxWidth: textWidth),
                           alignment: .leading)
                if let gist = card.item.gist {
                    Text(styled(gist, font: Theme.body(gistSize, .regular), code: .system(size: gistSize - 1, design: .monospaced)))
                        .foregroundStyle(ink.opacity(card.section.hasDarkInk ? 1 : 0.88))
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: WrapWidths.gist(gist, size: gistSize, maxWidth: textWidth), alignment: .leading)
                }
                sourceRow(ink: ink)
            }
            Spacer(minLength: 10)
        }
    }

    /// Prompt card, laid out like a story card: the gist is the headline (18.5pt
    /// Semibold, balanced) and the prompt the body under it, in quotes, with no
    /// box. The prompt's size steps down with its length (`PromptType`). Then
    /// "@handle  link ↗" with the Copy icon at the end of that row. Like a story,
    /// the group sits in the middle of the card.
    /// A prompt longer than 7 lines stops there under a fade, with "Show full
    /// prompt" opening the whole of it in a sheet over the card. The card itself
    /// never scrolls, so a swipe anywhere on it pages to the next card.
    private func promptBody(ink: Color) -> some View {
        let textWidth = Self.size.width - 2 * Self.padding
        // The headline's last line to the prompt's first capitals is the same
        // whatever the prompt's size: 12pt to a 15pt prompt's box, less for
        // bigger type, which starts lower in its box.
        let promptSize = CGFloat(PromptType.of(card.item.title).size)
        let headlineGap = 12 + WrapWidths.capTop(size: 15) - WrapWidths.capTop(size: promptSize)
        return VStack(alignment: .leading, spacing: 0) {
            headerRow
                .layoutPriority(2)
            Spacer(minLength: 12)

            if let gist = card.item.gist {
                let size: CGFloat = 18.5, kerning = -0.025 * size
                Text(styled(gist, font: Theme.body(size, .semibold), code: .system(size: size - 1, weight: .semibold, design: .monospaced)))
                    .kerning(kerning)
                    .lineSpacing(WrapWidths.lineSpacing(size: size, lineHeight: 1.24))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: WrapWidths.headline(gist, size: size, codeSize: size - 1, weight: .semibold,
                                                      kerning: kerning, maxWidth: textWidth),
                           alignment: .leading)
                    .padding(.bottom, headlineGap)
            }

            promptText(ink: ink, width: textWidth)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: PromptFrameKey.self, value: proxy.frame(in: .named("poster")))
                    }
                )

            HStack(alignment: .center, spacing: 12) {
                attributionLinks(ink: ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                copyButton(ink: ink)
            }
            .padding(.top, 12)

            Spacer(minLength: 12)
        }
    }

    /// The prompt as the card's body: regular weight, 88% ink. Up to 7 lines it
    /// shows whole; past that, the first 7 under a 40pt fade, and "Show full
    /// prompt" in the section's bright colour under them.
    private func promptText(ink: Color, width: CGFloat) -> some View {
        let type = PromptType.of(card.item.title)
        let size = CGFloat(type.size)
        let spacing = WrapWidths.lineSpacing(size: size, lineHeight: type.lineHeight)
        let lines = WrapWidths.lineCount(quotedPrompt, size: size, width: width)
        let isCut = lines > PromptType.maxLines
        // Never wrap a 7-line prompt to 8 for the sake of its last line.
        let textWidth = lines >= PromptType.maxLines ? width : WrapWidths.gist(quotedPrompt, size: size, maxWidth: width)
        let text = Text(styled(quotedPrompt, font: Theme.body(size), code: .system(size: size - 1, design: .monospaced)))
            .lineSpacing(spacing)
            .foregroundStyle(ink.opacity(card.section.hasDarkInk ? 1 : 0.88))
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: textWidth, alignment: .leading)
        return VStack(alignment: .leading, spacing: 0) {
            if isCut {
                // Down to the last line shown's descenders, short of the next
                // line's tops. That's the 7th, unless the cut falls on a blank
                // line between paragraphs: then the one with words above it.
                let lines = CGFloat(WrapWidths.linesShown(quotedPrompt, size: size, width: width, limit: PromptType.maxLines))
                let height = ceil(lines * WrapWidths.naturalLineHeight(size: size) + (lines - 0.5) * spacing)
                text
                    .frame(height: height, alignment: .top)
                    .clipped()
                    .mask(
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                .frame(height: 40)
                        }
                    )
                Button { model.openPromptSheet() } label: {
                    Text("Show full prompt")
                        .font(Theme.body(13, .semibold))
                        .foregroundStyle(Color(card.section.highlight))
                        .frame(height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
                .padding(.bottom, -4)
                .help("Show the whole prompt")
            } else {
                text
            }
        }
    }

    /// The whole prompt, over the card in its colour: "PROMPT" and × where the
    /// card's header row was, the prompt at 15pt scrolling in the room between,
    /// and a full-width Copy prompt button at the foot.
    private func promptSheet(ink: Color) -> some View {
        let size: CGFloat = 15
        let copied = model.copiedPrompt == card.item.title
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PROMPT")
                    .font(Theme.heading(10, .semibold))
                    .kerning(0.8)
                    .foregroundStyle(ink.opacity(0.66))
                Spacer()
                Button { model.closePromptSheet() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -9)
                .padding(.trailing, -8)
                .help("Close (Esc)")
                .accessibilityLabel("Close")
            }
            .frame(height: 12)

            sheetText(ink: ink, size: size)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Button { model.copyPrompt(card.item.title) } label: {
                HStack(spacing: 7) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                    Text(copied ? "Copied" : "Copy prompt")
                        .font(Theme.body(13, .semibold))
                }
                .foregroundStyle(Color(card.poster))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(card.section.highlight)))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copied ? "Copied" : "Copy prompt")
        }
        .padding(.horizontal, Self.padding)
        .padding(.top, 18)
        .padding(.bottom, 18)
    }

    @ViewBuilder
    private func sheetText(ink: Color, size: CGFloat) -> some View {
        let text = Text(styled(card.item.title, font: Theme.body(size), code: .system(size: size - 1, design: .monospaced)))
            .lineSpacing(WrapWidths.lineSpacing(size: size, lineHeight: 1.55))
            .foregroundStyle(ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        if isSnapshot {
            // ImageRenderer draws nothing inside a ScrollView: show the top of it.
            GeometryReader { space in
                text.frame(width: space.size.width, height: space.size.height, alignment: .top).clipped()
            }
        } else {
            ScrollView(.vertical) {
                // Room on the right for the scroller, which overlays the text.
                text.padding(.trailing, 8)
            }
            .padding(.trailing, -8)
            .scrollIndicators(.automatic)
        }
    }

    /// "@handle  link ↗  link ↗", the items set apart by space rather than dots.
    /// When it's too long for one line, a link that doesn't fit moves to the
    /// next line whole, as on the blog's Cards. In an `HStack` each link wrapped
    /// inside its own narrow column instead.
    private func attributionLinks(ink: Color) -> some View {
        WrappingRow(spacing: 12, lineSpacing: 5) {
            Text("@\(card.item.handle)")
            ForEach(Array(card.item.extras.enumerated()), id: \.offset) { _, extra in
                Button { model.open(extra.url) } label: { Text("\(extra.label) ↗").underline() }
                    .buttonStyle(.plain)
            }
        }
        .font(Theme.body(11.5, .medium))
        .foregroundStyle(ink.opacity(card.section.hasDarkInk ? 1 : 0.76))
    }

    private func sourceRow(ink: Color) -> some View {
        attributionLinks(ink: ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
    }

    /// Icon only, at the end of the handle's row: on a prompt card there's one
    /// thing to copy. A tick for 2 seconds once copied, as on the blog's Cards.
    /// Its 30pt target reaches past the row, so it doesn't push the row apart.
    private func copyButton(ink: Color) -> some View {
        let copied = model.copiedPrompt == card.item.title
        return Button { model.copyPrompt(card.item.title) } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 13, weight: copied ? .bold : .medium))
                .foregroundStyle(ink.opacity(0.85))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -7)
        .padding(.trailing, -7)
        .help(copied ? "Copied" : "Copy prompt")
        .accessibilityLabel(copied ? "Copied" : "Copy prompt")
    }

    /// A click opens the post. A drag moves the poster with the mouse, as on the
    /// blog: up for the next card, down for the one before. Let go past a sixth
    /// of the poster, or flick it, and it moves one card; short of that it
    /// springs back. Trackpad swipes are scroll events, handled by NotchController.
    /// The poster's own links and Copy button are buttons, which take their
    /// clicks first.
    private var pressOrDrag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isGestureActive) { _, active, _ in active = true }
            .onChanged { value in
                let dy = value.translation.height
                if case .idle = drag {
                    dragToken += 1
                }
                if case .dragging = drag {
                    // Already dragging: keep following the pointer.
                } else if abs(dy) < 6, abs(value.translation.width) < 6 {
                    drag = .pressing
                    return
                }
                // Past the first or last card there's nowhere to go: it gives a little, then stops.
                let canMove = dy < 0 ? model.cardIndex < model.cards.count - 1 : model.cardIndex > 0
                drag = .dragging(canMove ? dy : dy / 4)
            }
            .onEnded { value in
                guard case .dragging(let offset) = drag else {
                    drag = .idle
                    // A click on the prompt reads it rather than leaving for X.
                    if !promptFrame.contains(value.startLocation) {
                        model.open(card.item.url)
                    }
                    return
                }
                let dy = value.translation.height
                // A flick: over 0.4 points per millisecond, the way the drag went.
                let flick = abs(value.velocity.height) > 400 && (value.velocity.height < 0) == (dy < 0)
                let moved = (abs(dy) > Self.size.height / 6 || flick) && (dy < 0 ? model.nextCard() : model.previousCard())
                if moved {
                    // Moved: this poster fades out where it was let go.
                    drag = .moved(offset)
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { drag = .idle }
                }
            }
    }
}

private struct PromptFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// Lays its children out left to right and starts a new line when the next one
/// won't fit, like the blog's `flex-wrap`, so a link never breaks in two.
struct WrappingRow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(width: proposal.width ?? .infinity, subviews)
        let width = lines.map { $0.width }.max() ?? 0
        let height = lines.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for (index, size) in line.items {
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Line] {
        var lines = [Line()]
        for (index, subview) in subviews.enumerated() {
            let ideal = subview.sizeThatFits(.unspecified)
            // One item wider than the row (a very long label) wraps inside itself.
            let size = ideal.width > width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if let last = lines.last, !last.items.isEmpty, last.width + spacing + size.width > width {
                lines.append(Line())
            }
            var line = lines.removeLast()
            line.width += (line.items.isEmpty ? 0 : spacing) + size.width
            line.height = max(line.height, size.height)
            line.items.append((index, size))
            lines.append(line)
        }
        return lines
    }
}
