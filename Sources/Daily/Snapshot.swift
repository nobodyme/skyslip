import AppKit
import DailyCore
import SwiftUI

/// `Daily --snapshot <dir> [--feed <file or url>]` renders each state of the
/// notch over a stand-in menu bar to PNGs, for checking a change (and for PR
/// screenshots) without screen-recording permission.
@MainActor
enum Snapshot {
    static func run(arguments: [String]) -> Int32 {
        guard let dir = arguments.first(where: { !$0.hasPrefix("--") }) else {
            print("usage: Daily --snapshot <dir> [--feed <path or url>]")
            return 2
        }
        let source: URL
        if let index = arguments.firstIndex(of: "--feed"), arguments.indices.contains(index + 1) {
            let value = arguments[index + 1]
            source = URL(string: value).flatMap { $0.scheme == nil ? nil : $0 } ?? URL(fileURLWithPath: value)
        } else {
            source = Preferences().feedURL
        }

        let feed: Feed
        do {
            feed = try Feed.decode(Data(contentsOf: source))
        } catch {
            print("Couldn't read the feed at \(source): \(error)")
            return 1
        }

        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let today = feed.latest.cards
        let last = today.count - 1
        let builders = today.firstIndex { $0.section.heading == "Builders" } ?? 0
        let oldest = feed.days.count - 1
        // name, mode, view, card, day, unread, a prompt just copied, the List's end
        let shots: [(String, NotchModel.Mode, ViewMode, Int, Int, Bool, Bool, Bool)] = [
            ("1-pill-unread", .pill, .cards, 0, 0, true, false, false),
            ("1b-pill-read-hover", .pill, .cards, 0, 0, false, false, false),
            ("2-peek", .peek, .cards, 0, 0, true, false, false),
            ("3a-list", .expanded, .list, 0, 0, false, false, false),
            ("3a2-list-prompts", .expanded, .list, 0, 0, false, false, true),
            ("3a3-list-prompt-copied", .expanded, .list, 0, 0, false, true, true),
            ("3b-cards-top-story", .expanded, .cards, 0, 0, false, false, false),
            ("3c-cards-builders", .expanded, .cards, builders, 0, false, false, false),
            ("3d-cards-prompt", .expanded, .cards, last, 0, false, false, false),
            ("3d2-cards-prompt-copied", .expanded, .cards, last, 0, false, true, false),
            ("4a-list-yesterday", .expanded, .list, 0, 1, false, false, false),
            ("4b-cards-oldest-day", .expanded, .cards, 0, oldest, false, false, false),
        ]
        for (name, mode, viewMode, index, day, unread, copied, listEnd) in shots {
            let model = NotchModel.preview(feed: feed, mode: mode, viewMode: viewMode, cardIndex: index, dayIndex: day, unread: unread, copied: copied)
            let size = NotchLayout.size(for: mode, geometry: model.geometry)
            let view = ZStack(alignment: .top) {
                Color(hex: "#3E5F91")
                Color(hex: "#22344F").frame(height: model.geometry.notchHeight)
                NotchRootView(model: model)
            }
            .frame(width: 760, height: size.height + 40)
            .environment(\.colorScheme, .dark)
            .environment(\.isSnapshot, true)
            .environment(\.snapshotListEnd, listEnd)

            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.cgImage else {
                print("Couldn't render \(name)")
                return 1
            }
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            let file = out.appendingPathComponent("\(name).png")
            try? png?.write(to: file)
            print(file.path)
        }
        return 0
    }
}
