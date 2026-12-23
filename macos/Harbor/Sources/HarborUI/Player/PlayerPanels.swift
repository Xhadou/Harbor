import HarborKit
import HarborPlayer
import SwiftUI

/// The open panel, over the button it came from: its far edge on the button's, and grown out of it.
struct PanelHost: View {
    let model: PlayerModel
    let places: [PlayerLayout.Control: Anchor<CGRect>]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            if let panel = model.tools.panel {
                let button = (places[model.tools.origin] ?? places[.more]).map { g[$0] } ?? CGRect(x: g.size.width - 80, y: g.size.height - 70, width: 44, height: 44)
                let high = button.midY < g.size.height / 2
                let start = button.midX < g.size.width / 2
                let width = Self.width(panel)
                let left = start ? min(button.minX, g.size.width - width - 16) : max(16, button.maxX - width)
                let room = high ? g.size.height - button.maxY - 26 : button.minY - 60
                PanelBody(model: model, panel: panel)
                    .frame(width: width)
                    .frame(maxHeight: min(room, 620), alignment: high ? .top : .bottom)
                    .fixedSize(horizontal: false, vertical: true)
                    .darkGlass(in: .rect(cornerRadius: 16))
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: high ? .topLeading : .bottomLeading)
                    .padding(high ? .top : .bottom, high ? button.maxY + 10 : g.size.height - button.minY + 10)
                    .offset(x: max(16, left))
                    .id(panel)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9, anchor: UnitPoint(
                        x: button.midX / g.size.width, y: button.minY / g.size.height))))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    static func width(_ p: PlayerTools.Panel) -> CGFloat {
        switch p {
        case .subtitles: 560
        case .sources: 520
        case .speed: 420
        case .more: 260
        case .party: 340
        default: 340
        }
    }
}

private struct PanelBody: View {
    let model: PlayerModel
    let panel: PlayerTools.Panel
    var body: some View {
        Group {
            switch panel {
            case .audio: AudioPanel(model: model)
            case .subtitles: SubtitlePanel(model: model, finder: model.subtitles)
            case .speed: SpeedPanel(model: model)
            case .chapters: ChapterPanel(model: model)
            case .picture: PicturePanel(model: model)
            case .shaders: ShaderPanel(model: model)
            case .sources: SourcePanel(model: model, list: model.sourceList)
            case .more: MorePanel(model: model)
            case .cast: CastPanel(model: model)
            case .party: if let party = model.party { PartyPanel(party: party) }
            }
        }
        // The app's language runs its own way inside; only the panel's place is fixed.
        .environment(\.layoutDirection, Words.current.language == "ar" ? .rightToLeft : .leftToRight)
        .foregroundStyle(Theme.ink)
    }
}

// MARK: Pieces

struct PanelHeader<Trailing: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 15, weight: .semibold))
            if let count { Text("\(count)").font(Typeface.small.monospacedDigit()).foregroundStyle(.white.opacity(0.55)) }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
    }
}

extension PanelHeader where Trailing == EmptyView {
    init(title: String, count: Int? = nil) { self.init(title: title, count: count) { EmptyView() } }
}

/// A line that can be chosen: light under the pointer, a tick when it is the one.
struct PanelRow<Trailing: View>: View {
    var icon: String?
    let title: String
    var detail: String?
    var chosen = false
    var ticks = true
    var dim = false
    let action: () -> Void
    @ViewBuilder var trailing: Trailing
    @State private var over = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 10) {
                    if ticks { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).opacity(chosen ? 1 : 0).frame(width: 14) }
                    if let icon { Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.75)).frame(width: 20) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: 13, weight: chosen ? .semibold : .regular)).lineLimit(1)
                        if let detail, !detail.isEmpty { Text(detail).font(Typeface.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10).padding(.vertical, 7)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            trailing
        }
        .padding(.trailing, 10)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(over ? 0.13 : chosen ? 0.09 : 0)))
        .opacity(dim ? 0.5 : 1)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
    }
}

extension PanelRow where Trailing == EmptyView {
    init(icon: String? = nil, title: String, detail: String? = nil, chosen: Bool = false, ticks: Bool = true, dim: Bool = false, action: @escaping () -> Void) {
        self.init(icon: icon, title: title, detail: detail, chosen: chosen, ticks: ticks, dim: dim, action: action) { EmptyView() }
    }
}

/// A small pill that is on or off.
struct Chip: View {
    let title: String
    var on = false
    var count: Int?
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                if let count { Text("\(count)").foregroundStyle(on ? .black.opacity(0.55) : .white.opacity(0.5)) }
            }
            .font(.system(size: 12, weight: .medium)).lineLimit(1)
            .padding(.horizontal, 11).frame(height: 27)
            .foregroundStyle(on ? .black : .white)
            .background(Capsule().fill(.white.opacity(on ? 0.95 : over ? 0.2 : 0.11)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
        .animation(.easeOut(duration: 0.14), value: on)
    }
}

struct IconChip: View {
    let icon: String
    let label: String
    var on = false
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28)
                .foregroundStyle(on ? .black : .white)
                .background(Circle().fill(.white.opacity(on ? 0.95 : over ? 0.2 : 0.11)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
    }
}

struct PanelNote: View {
    let text: String
    var body: some View {
        Text(text).font(Typeface.small).foregroundStyle(.white.opacity(0.6))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

struct PanelLine: View { var body: some View { Rectangle().fill(.white.opacity(0.1)).frame(height: 1) } }

/// A list that is as tall as what is in it, up to a limit, and scrolls from there.
struct PanelList<Content: View>: View {
    var most: CGFloat = 420
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0
    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 2) { content }
                .padding(.horizontal, 8).padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        }
        .scrollIndicators(.automatic)
        .frame(height: min(max(height, 1), most))
    }
}

/// − value +, for a delay.
struct DelayStepper: View {
    let label: String
    let value: Double
    var step = 0.1
    let set: (Double) -> Void
    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(Typeface.small).foregroundStyle(.white.opacity(0.7))
            Spacer()
            IconChip(icon: "minus", label: "-\(step)s") { set(value - step) }
            Text(delayText(value)).font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(width: 58)
            IconChip(icon: "plus", label: "+\(step)s") { set(value + step) }
        }
    }
}

/// How a track is written out.
enum TrackWords {
    static func language(_ t: Track) -> String { langKey(t.lang) == "und" ? (t.title ?? tr("Track {n}", ["n": t.number])) : spokenLanguage(t.lang) }

    static func audio(_ t: Track) -> (title: String, detail: String) {
        let lang = language(t)
        let title = t.title.flatMap { $0.isEmpty ? nil : $0 } ?? lang
        var parts = title == lang ? [] : [lang]
        if let c = t.codec { parts.append(c.uppercased()) }
        if let n = t.channels { parts.append(TrackLabels.channelLabel(layout: nil, count: Double(n))) }
        if t.isDefault { parts.append(tr("Default")) }
        return (title, parts.filter { !$0.isEmpty }.joined(separator: " · "))
    }
}

// MARK: Audio

private struct AudioPanel: View {
    let model: PlayerModel
    @State private var find = ""

    var body: some View {
        let all = model.state.audioTracks
        let list = all.filter { t in find.isEmpty || "\(spokenLanguage(t.lang)) \(t.title ?? "")".localizedCaseInsensitiveContains(find) }
        VStack(spacing: 0) {
            PanelHeader(title: tr("Audio"), count: all.count)
            if all.count >= 5 { SearchField(text: $find, prompt: tr("Search audio language")).padding(.horizontal, 12).padding(.bottom, 8) }
            if list.isEmpty {
                PanelNote(text: all.isEmpty ? tr("This file has one audio track.") : tr("No audio track in that language."))
            } else {
                PanelList(most: 340) {
                    ForEach(list) { t in
                        let words = TrackWords.audio(t)
                        PanelRow(title: words.title, detail: words.detail, chosen: t.selected) { model.pickAudio(t) }
                    }
                }
            }
            if all.count == 1 { PanelNote(text: tr("This file has one audio track.")).padding(.top, -6) }
            PanelLine()
            VStack(alignment: .leading, spacing: 8) {
                DelayStepper(label: tr("Sync Offset"), value: model.state.audioDelay) { model.moveAudio(to: $0) }
                if model.state.audioDelay != 0 { Chip(title: tr("Reset sync")) { model.moveAudio(to: 0) } }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }
}

struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var enter: (() -> Void)?
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
            TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 13)).onSubmit { enter?() }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5)) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.1)))
    }
}

// MARK: Speed and sleep

private struct SpeedPanel: View {
    let model: PlayerModel
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                PanelHeader(title: tr("Playback speed"))
                PanelList {
                    ForEach(model.extras.allSpeeds, id: \.self) { s in
                        PanelRow(title: s == 1 ? tr("Normal") : speedText(s), chosen: abs(model.speed - s) < 0.01) { model.setSpeed(s) }
                    }
                }
            }
            .frame(width: 170)
            Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    PanelHeader(title: tr("Sleep timer")) {
                        if let left = model.sleep.left(t.date) { Text(clockText(Double(left))).font(Typeface.small.monospacedDigit()).foregroundStyle(.white.opacity(0.7)) }
                    }
                }
                PanelList {
                    ForEach(SleepTimer.minutes, id: \.self) { m in
                        PanelRow(title: SleepTimer.label(minutes: m), chosen: { if case .at(_, m) = model.sleep { true } else { false } }()) {
                            model.sleep = .at(Date().addingTimeInterval(Double(m) * 60), minutes: m)
                        }
                    }
                    PanelRow(title: model.request.title.isMovie ? tr("End of film") : tr("End of episode"), chosen: model.sleep == .episodes(1)) { model.sleep = .episodes(1) }
                    if !model.request.title.isMovie { PanelRow(title: tr("End of next episode"), chosen: model.sleep == .episodes(2)) { model.sleep = .episodes(2) } }
                    if model.sleep != .off { PanelRow(title: tr("Cancel timer")) { model.sleep = .off } }
                }
            }
        }
    }
}

// MARK: Chapters

private struct ChapterPanel: View {
    let model: PlayerModel
    var body: some View {
        let list = model.state.chapters
        let now = list.lastIndex { $0.startMs <= model.atMs }
        VStack(spacing: 0) {
            PanelHeader(title: tr("Chapters"), count: list.count) {
                IconChip(icon: "ruler", label: tr("Show chapter marks on seekbar"), on: model.extras.chapterMarks) {
                    model.remember("seekBarChapters", .bool(!model.extras.chapterMarks))
                }
            }
            ScrollViewReader { proxy in
                PanelList {
                    ForEach(Array(list.enumerated()), id: \.offset) { i, c in
                        PanelRow(title: c.title.isEmpty ? tr("Chapter {n}", ["n": i + 1]) : c.title, chosen: i == now) {
                            model.go(to: Double(c.startMs) / 1000)
                        } trailing: {
                            Text(clockText(Double(c.startMs) / 1000)).font(Typeface.small.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                        }
                        .id(i)
                    }
                }
                .onAppear { if let now { proxy.scrollTo(now, anchor: .center) } }
            }
        }
    }
}

// MARK: More

private struct MorePanel: View {
    let model: PlayerModel
    var body: some View {
        VStack(spacing: 2) {
            ForEach(model.layout.moreRows.filter(shows), id: \.self) { c in row(c) }
            if model.hasEpisodes {
                PanelRow(icon: "rectangle.stack", title: tr("Episodes"), ticks: false) { model.perform(.episodes) } trailing: { arrow }
            }
            if model.party?.available == true {
                PanelRow(icon: "person.2", title: tr("Watch Together"), ticks: false) { model.tools.swap(.party) } trailing: { arrow }
            }
            LinkRows(model: model)
            if let save = model.saving(model.state.subtitleTracks.first(where: \.selected)) {
                PanelRow(icon: "captions.bubble", title: tr("Download subtitle"), ticks: false) { model.tools.closePanel(); save() }
            }
            PanelLine().padding(.vertical, 4)
            PanelRow(icon: "keyboard", title: tr("Keyboard shortcuts"), ticks: false) { model.tools.closePanel(); model.perform(.shortcuts) }
            PanelRow(icon: "chart.xyaxis.line", title: tr("Stats overlay"), ticks: false) { model.tools.closePanel(); model.perform(.stats) }
            PanelRow(icon: "terminal", title: tr("Playback console"), ticks: false) { model.tools.closePanel(); model.perform(.console) }
            PanelRow(icon: "rectangle.3.group", title: tr("Edit player layout"), ticks: false) { model.editLayout() }
        }
        .padding(8)
    }

    private var arrow: some View { Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.45)) }

    private func shows(_ c: PlayerLayout.Control) -> Bool {
        switch c {
        case .chapters: !model.state.chapters.isEmpty
        case .download: model.canDownload
        default: true
        }
    }

    @ViewBuilder private func row(_ c: PlayerLayout.Control) -> some View {
        switch c {
        case .chapters: PanelRow(icon: "list.bullet.indent", title: tr("Chapters"), ticks: false) { model.tools.swap(.chapters) } trailing: { arrow }
        case .picture:
            PanelRow(icon: "slider.horizontal.3", title: tr("Picture and aspect ratio"), ticks: false) { model.tools.swap(.picture) } trailing: { arrow }
        case .shaders:
            PanelRow(icon: "sparkles", title: model.picture.shaders.smart ? tr("Smart picture") : tr("Shaders"), ticks: false) { model.tools.swap(.shaders) } trailing: { arrow }
        case .screenshot: PanelRow(icon: "camera", title: tr("Screenshot"), ticks: false) { model.tools.closePanel(); model.screenshot() }
        case .download: DownloadRow(model: model)
        default: EmptyView()
        }
    }
}

extension View {
    /// Glass dark enough to read over a white scene. Its own shade rather than the glass's tint,
    /// which goes away while another window is in front.
    func darkGlass(in shape: some InsettableShape) -> some View { modifier(DarkGlass(shape: shape)) }
}

private struct DarkGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.blackMenus) private var black
    func body(content: Content) -> some View {
        content.background(shape.fill(.black.opacity(black ? 1 : 0.45))).glassEffect(black ? .identity : .regular, in: shape)
    }
}

extension EnvironmentValues {
    /// Menus and panels over the film are plain black, not glass.
    @Entry var blackMenus = false
}
