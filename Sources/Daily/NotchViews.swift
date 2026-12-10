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
        .environment(\.openURL, OpenURLAction { url in
            model.follow(url)
            return .handled
        })
        .contextMenu { NotchMenu(model: model) }
    }

    private var notchBody: some View {
        let size = model.mode == .hidden
            ? CGSize(width: model.geometry.notchWidth, height: model.geometry.notchHeight)
            : NotchLayout.size(for: model.mode, model: model)
        let shape = NotchShape(radius: NotchLayout.cornerRadius(for: model.mode, placement: .notch))
        return ZStack(alignment: .top) {
            if model.mode != .hidden || model.geometry.hasNotch {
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
            switch model.mode {
            case .hidden: Color.clear
            case .pill: PillView(model: model, day: feed.latest)
            case .peek: PeekView(model: model, day: feed.latest)
            case .expanded:
                if let day = model.day { ExpandedView(model: model, feed: feed, day: day) }
            }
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
                ItemRow(model: model, item: top.item, colour: top.section.mark, sizes: .peek)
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
            case .list: DailyList(model: model, day: day)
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

/// List: the day as bulleted paragraphs under sticky section labels.
struct DailyList: View {
    @ObservedObject var model: NotchModel
    let day: Feed.Day
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.snapshotListEnd) private var snapshotListEnd

    var body: some View {
        if isSnapshot {
            if snapshotListEnd {
                // The panel's height, with the List's end at the bottom of it
                GeometryReader { space in
                    content.fixedSize(horizontal: false, vertical: true)
                        .frame(width: space.size.width, height: space.size.height, alignment: .bottom)
                }
                .clipped()
            } else {
                content.frame(maxHeight: .infinity, alignment: .top).clipped()
            }
        } else {
            ScrollView { content }.scrollIndicators(.never)
        }
    }

    private var content: some View {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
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

                ForEach(day.sections) { section in
                    Section {
                        // IDs must be unique across the whole stack, not just the section,
                        // or the lazy stack draws only one of two rows that share one.
                        ForEach(section.items.indices.map { ("\(section.heading)-\($0)", section.items[$0]) }, id: \.0) { _, item in
                            // 32pt between posts, and 45pt from a post to the
                            // next section's label, as on the blog
                            ItemRow(model: model, item: item, colour: section.mark)
                                .padding(.bottom, 32)
                        }
                    } header: {
                        Text(section.heading.uppercased()).kerning(0.6)
                            .font(Theme.body(12, .semibold))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 13)
                            .padding(.bottom, 14)
                            .background(Color.black)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
    }
}

/// One item in List: stories are bulleted paragraphs, while prompts use a
/// contained Prompt Block (gist + @author lead as the bullet, full prompt inside
/// a bordered surface with the Copy prompt pill inline on 1-line prompts and
/// bottom-right on longer prompts).
struct ItemRow: View {
    @ObservedObject var model: NotchModel
    let item: Feed.Item
    let colour: String
    var sizes: ItemSizes = .list

    var body: some View {
        Group {
            if item.isPrompt {
                promptBlock
            } else {
                storyRow
            }
        }
        // Dragged out, it stays where it is, faded, as Finder leaves an icon.
        .opacity(model.draggedItem == item ? DragOutLook.sourceOpacity : 1)
        .animation(.easeOut(duration: 0.15), value: model.draggedItem == item)
        .simultaneousGesture(dragOut)
    }

    /// Past a few points of movement, in any direction, the row leaves the
    /// notch as a drag (List doesn't page with the mouse). A click still opens
    /// the story: the drag never starts without movement. Once the drag starts,
    /// the mouse-up goes to it, not to the row, so it doesn't open anything.
    private var dragOut: some Gesture {
        DragGesture(minimumDistance: DragIntent.slop)
            .onChanged { _ in
                guard model.draggedItem == nil, let card = model.cards.first(where: { $0.item == item }) else { return }
                model.beginDragOut(card, from: "list")
            }
    }

    private var storyRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(Theme.dark(colour))
                .frame(width: 6, height: 6)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + sizes.bulletLift }
            Text(paragraph)
                .tint(Theme.muted)
                .lineSpacing(sizes.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.open(item.url) }
    }

    private var promptBlock: some View {
        let isInline = CardLayout.isInlineListPrompt(item)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle()
                    .fill(Theme.dark(colour))
                    .frame(width: 6, height: 6)
                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + sizes.bulletLift }
                Text(promptGistHeader)
                    .tint(Theme.muted)
                    .lineSpacing(sizes.promptLineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.open(item.url) }

            Group {
                if isInline {
                    HStack(alignment: .center, spacing: 12) {
                        promptCopyText
                            .frame(maxWidth: .infinity, alignment: .leading)
                        listCopyPill
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        promptCopyText
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack {
                            Spacer(minLength: 8)
                            listCopyPill
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.segmentBackground))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.border, lineWidth: 1))
            .padding(.leading, 16)
        }
    }

    private var promptGistHeader: AttributedString {
        var text = styled(item.gist ?? "", font: Theme.body(sizes.promptGist, .medium), code: .system(size: sizes.promptCode, design: .monospaced))
        text.foregroundColor = Theme.headline
        var source = AttributedString(text.characters.isEmpty ? "@\(item.handle)\u{00A0}↗" : "  @\(item.handle)\u{00A0}↗")
        source.font = Theme.body(sizes.source)
        source.foregroundColor = Theme.muted
        text += source
        text += links
        return text
    }

    private var promptCopyText: some View {
        Text(styled("“\(item.title)”",
                    font: Theme.body(sizes.prompt, .regular),
                    code: .system(size: sizes.promptCode, design: .monospaced)))
            .foregroundStyle(Theme.gist)
            .lineSpacing(sizes.promptLineSpacing)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var listCopyPill: some View {
        let copied = model.copiedPrompt == item.title
        return Button { model.copyPrompt(item.title) } label: {
            HStack(spacing: 5) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: sizes.pillIcon, weight: .semibold))
                Text(copied ? "Copied" : "Copy prompt")
                    .font(Theme.body(sizes.pillText, .semibold))
            }
            .foregroundStyle(copied ? Theme.copiedGreen : Theme.headline)
            .padding(.horizontal, 10)
            .frame(height: sizes.pillHeight)
            .background(Capsule().fill(copied ? Theme.copiedGreen.opacity(0.14) : Theme.segmentOn))
            .overlay(Capsule().stroke(copied ? Theme.copiedGreen.opacity(0.45) : Theme.border, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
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
    /// A prompt's lead-in line, the prompt in its box, and `code` in either
    let promptGist: CGFloat
    let prompt: CGFloat
    let promptCode: CGFloat
    let promptLineSpacing: CGFloat
    /// The Copy prompt pill
    let pillHeight: CGFloat
    let pillText: CGFloat
    let pillIcon: CGFloat

    /// List: the blog's List, point for pixel. 16px text on 25.6px lines in the
    /// same 616-wide column, so a line holds about 75 characters as it does there;
    /// 14px sources; prompts at 16 and 15px with a 30px Copy pill.
    static let list = ItemSizes(text: 16, lineSpacing: 6.5, source: 14, code: 14.5, bulletLift: 4,
                                promptGist: 16, prompt: 15, promptCode: 14, promptLineSpacing: 5.5,
                                pillHeight: 30, pillText: 13, pillIcon: 12)

    /// The peek: a glance of at most 4 lines in a narrower panel, so it stays a
    /// step smaller.
    static let peek = ItemSizes(text: 14, lineSpacing: 5, source: 12, code: 13, bulletLift: 3,
                                promptGist: 13.5, prompt: 13.5, promptCode: 12.5, promptLineSpacing: 4.5,
                                pillHeight: 26, pillText: 11.5, pillIcon: 10.5)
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
            KeyHint(model: model)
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
    /// What this press has turned out to be: a click, paging, or a drag out.
    @State private var intent: DragIntent = .press
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragToken = 0
    @State private var promptBoxFrame: CGRect = .zero
    @GestureState private var isGestureActive = false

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
        }
        .foregroundStyle(ink)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(card.poster)))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .coordinateSpace(name: "poster")
        .onPreferenceChange(PromptBoxFrameKey.self) { promptBoxFrame = $0 }
        .offset(y: drag.offset)
        .opacity(model.draggedItem == card.item ? DragOutLook.sourceOpacity : 1)
        .animation(.easeOut(duration: 0.15), value: model.draggedItem == card.item)
        .gesture(pressOrDrag)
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

    /// Prompt Reading Card (every prompt): the gist leads as a semibold summary, then
    /// the prompt in a subtle inset surface with a Copy icon in its bottom-right
    /// corner, then "@handle  link ↗" under the box, where story cards put it.
    /// Like a story, the group sits in the middle of the card when it fits; a prompt
    /// too long to fit fills the room left and its text scrolls above an icon that
    /// stays put, with the links still in view below.
    private func promptBody(ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            headerRow
                .layoutPriority(2)
            Spacer(minLength: 12)

            if let gist = card.item.gist {
                Text(styled(gist, font: Theme.body(15, .semibold), code: .system(size: 14, weight: .semibold, design: .monospaced)))
                    .kerning(-0.3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
                    .layoutPriority(2)
            }

            ViewThatFits(in: .vertical) {
                // Fits completely: hugs the prompt tightly with no ScrollView, so
                // trackpad swipes anywhere on the card page straight to the next card.
                // The Copy icon gets a row of its own under the text, as in a long
                // prompt; on the last line of text it gets lost.
                VStack(alignment: .trailing, spacing: 4) {
                    promptText(ink: ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding([.horizontal, .top], 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    copyButton(ink: ink)
                        .padding(.trailing, 9)
                        .padding(.bottom, 11)
                }
                .background(promptBoxBackground(ink: ink))

                // Overflows the card height: fills the space left between the gist
                // and the links, and scrolls the prompt text without ever moving the
                // Copy icon or clipping chrome.
                overflowingPromptBox(ink: ink)
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: PromptBoxFrameKey.self, value: proxy.frame(in: .named("poster")))
                }
            )
            .layoutPriority(1)

            attributionLinks(ink: ink)
                .padding(.top, 12)
                .layoutPriority(2)

            Spacer(minLength: 12)
        }
    }

    private func promptText(ink: Color) -> some View {
        Text(styled(quotedPrompt,
                    font: Theme.body(13, .medium),
                    code: .system(size: 12, weight: .medium, design: .monospaced)))
            .lineSpacing(3.5)
            .foregroundStyle(ink.opacity(0.95))
    }

    private func promptBoxBackground(ink: Color) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(ink.opacity(0.10))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(ink.opacity(0.16), lineWidth: 1)
            )
    }

    private func overflowingPromptBox(ink: Color) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            scrollingPromptText(ink: ink)
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            copyButton(ink: ink)
                .padding(.trailing, 9)
                .padding(.bottom, 11)
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(promptBoxBackground(ink: ink))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Only the prompt text scrolls; the Copy icon below it stays in view.
    @ViewBuilder
    private func scrollingPromptText(ink: Color) -> some View {
        if isSnapshot {
            // ImageRenderer draws nothing inside a ScrollView, so snapshot mode
            // renders the top of the prompt inside a bounded GeometryReader with
            // a soft bottom fade and scroll thumb so it never expands past the card.
            ZStack(alignment: .topTrailing) {
                GeometryReader { space in
                    promptText(ink: ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 14)
                        .padding(.trailing, 20)
                        .padding(.top, 14)
                        .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
                        .clipped()
                        .mask(
                            VStack(spacing: 0) {
                                Color.black
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 36)
                            }
                        )
                }
                Capsule()
                    .fill(ink.opacity(0.32))
                    .frame(width: 3, height: 84)
                    .padding(.top, 12)
                    .padding(.trailing, 6)
            }
        } else {
            ScrollView(.vertical) {
                promptText(ink: ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding([.horizontal, .top], 14)
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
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

    /// Icon only: the box around the prompt already says what it copies. A tick
    /// for 2 seconds once copied, as on the blog's Cards.
    private func copyButton(ink: Color) -> some View {
        let copied = model.copiedPrompt == card.item.title
        return Button { model.copyPrompt(card.item.title) } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 12.5, weight: copied ? .bold : .medium))
                .foregroundStyle(ink.opacity(0.85))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(copied ? "Copied" : "Copy prompt")
        .accessibilityLabel(copied ? "Copied" : "Copy prompt")
    }

    /// A click opens the post. A drag moves the poster with the mouse, as on the
    /// blog: up for the next card, down for the one before. Let go past a sixth
    /// of the poster, or flick it, and it moves one card; short of that it
    /// springs back. Trackpad swipes are scroll events, handled by NotchController.
    /// A drag sideways, or one that carries the poster past the panel's edge,
    /// takes the card out of the notch instead (`DragIntent`): into Notes, Mail,
    /// Slack or Finder. The poster's own links and Copy button are buttons,
    /// which take their clicks first.
    private var pressOrDrag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isGestureActive) { _, active, _ in active = true }
            .onChanged { value in
                // Out of the notch already: the drag session has the mouse now,
                // and the poster stays at rest whatever SwiftUI still reports.
                guard !model.isDraggingOut else { return }
                let dy = value.translation.height
                if case .idle = drag {
                    dragToken += 1
                    intent = .press
                }
                guard intent != .dragOut else { return }
                intent = DragIntent.of(dx: value.translation.width, dy: dy,
                                       isOutsidePanel: !model.isPointerOverPanel(),
                                       pages: true, current: intent)
                switch intent {
                case .press:
                    drag = .pressing
                    return
                case .dragOut:
                    // Sideways, or carried down past the panel's edge: the card
                    // leaves as a drag, and the poster settles back where it was.
                    if model.beginDragOut(card, from: "cards") {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) { drag = .idle }
                    } else {
                        intent = .page
                    }
                    return
                case .page:
                    break
                }
                // Past the first or last card there's nowhere to go: it gives a little, then stops.
                let canMove = dy < 0 ? model.cardIndex < model.cards.count - 1 : model.cardIndex > 0
                drag = .dragging(canMove ? dy : dy / 4)
            }
            .onEnded { value in
                // Taken out of the notch: the drop or cancel is the drag session's.
                if intent == .dragOut || model.isDraggingOut {
                    intent = .press
                    return
                }
                guard case .dragging(let offset) = drag else {
                    drag = .idle
                    if !promptBoxFrame.contains(value.startLocation) {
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

/// How a story or prompt looks while it's being dragged out of the notch.
enum DragOutLook {
    /// The item left behind, faded, so it's clear which one is on its way out.
    static let sourceOpacity = 0.45
}

private struct PromptBoxFrameKey: PreferenceKey {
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
