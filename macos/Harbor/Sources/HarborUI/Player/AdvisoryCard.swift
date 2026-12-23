import HarborKit
import Observation
import SwiftUI

/// What a film holds, said as it starts: the titles nobody wants to hear it of again, and whether this
/// Mac was asked about it (content-advisory-ignore.ts, onboarding.tsx).
@MainActor
@Observable
final class AdvisoryDesk {
    @ObservationIgnored private let store: Store
    @ObservationIgnored let advisories: Advisories
    private(set) var ignored: [String]

    private static let key = "harbor.advisory.ignored.v1"

    init(app: AppModel) {
        store = app.store
        advisories = Advisories(http: app.outside)
        ignored = store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.array?.compactMap(\.string).filter { !$0.isEmpty } ?? []
    }

    var asked: Bool {
        get { store.string("advisory.asked") != nil }
        set { if newValue { store.set("1", for: "advisory.asked") } else { store.remove("advisory.asked") } }
    }

    func ignore(_ id: String) { if !ignored.contains(id) { keep(ignored + [id]) } }
    func restore() { keep([]) }

    private func keep(_ list: [String]) {
        ignored = list
        store.set(JSON.array(list.map(JSON.string)).serialized, for: Self.key)
    }
}

extension PlayerModel {
    /// The film's or the show's.
    var imdb: String? {
        [request.meta?.imdbId, request.title.id, request.videoId, app?.browse?.ids.imdb(request.title.id)].lazy
            .compactMap { $0?.firstMatch(of: /^tt\d+/).map { String($0.output) } }.first
    }
}

/// The card, or once on a new Mac the question whether to show it.
struct AdvisoryLayer: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var found: ContentAdvisory?
    @State private var asking = false
    @State private var hovered = false
    @State private var hold = 8.0

    private struct Film: Equatable { var id: UUID, up: Bool, on: Bool }
    private struct Wait: Equatable { var card: Bool, asking: Bool, hovered: Bool }

    private var on: Bool { model.app?.flag("contentAdvisoryToast") == true }

    var body: some View {
        ZStack {
            if model.pip.on { EmptyView() }
            else if asking { question.transition(comes) }
            else if let found {
                AdvisoryCard(rows: found.shown.map(AdvisoryCard.Row.init), badge: found.badge, colored: model.app?.setting("contentAdvisoryTheme") == "colored",
                             dismiss: { hide() }, ignore: ignore)
                    .transition(comes)
            }
        }
        .onHover { over in
            // Once looked at it goes a moment after the pointer.
            if !over, hovered { hold = 2.5 }
            hovered = over
        }
        .padding(.horizontal, 28).padding(.top, underChip ? 156 : 110)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place)
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: underChip)
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: place)
        .task(id: Film(id: model.request.id, up: model.cameUp, on: on)) { await begin() }
        .task(id: Wait(card: found != nil, asking: asking, hovered: hovered)) {
            guard !hovered, found != nil || asking else { return }
            try? await Task.sleep(for: .seconds(asking ? 12 : hold))
            if !Task.isCancelled { hide() }
        }
    }

    private var comes: AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -10)).combined(with: .scale(scale: 0.965, anchor: .top)) }

    /// The statistics are read at the left, the console at the right.
    private var place: Alignment { !model.tools.stats ? .topLeading : model.tools.console ? .top : .topTrailing }
    private var underChip: Bool { place == .topLeading && model.controlsShown && model.swarm != nil && model.extras.peerChip }

    private func show(_ change: () -> Void) { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion), change) }
    private func hide() { show { found = nil; asking = false } }

    private func begin() async {
        hide()
        guard let app = model.app, model.cameUp, !model.request.isLive, let id = model.imdb else { return }
        let desk = app.extras.advisories
        guard on else {
            // Seen is enough: leaving the film must not bring it back. A child's settings aren't its own.
            guard !desk.asked, !model.kid else { return }
            desk.asked = true
            show { asking = true }
            return
        }
        desk.asked = true
        guard !desk.ignored.contains(id), let what = await desk.advisories.of(imdb: id), !what.isEmpty, !Task.isCancelled else { return }
        hold = 8
        show { found = what }
    }

    private var ignore: (() -> Void)? {
        guard let app = model.app, !model.kid, app.setting("contentAdvisoryShowIgnore")?.bool != false, let id = model.imdb else { return nil }
        return { app.extras.advisories.ignore(id); hide() }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Show content ratings?")).font(.system(size: 14, weight: .semibold))
            Text(tr("Age ratings and content notes when playback starts.")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button { model.app?.change("contentAdvisoryToast", true); hide() } label: {
                    Text(tr("Turn on")).padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(.white.opacity(0.18))).contentShape(Capsule())
                }
                Button { hide() } label: { Text(tr("Not now")).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle()) }
            }
            .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).padding(.top, 10)
        }
        .foregroundStyle(.white)
        .padding(16).frame(width: 300, alignment: .leading)
        .darkGlass(in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
    }
}

struct AdvisoryCard: View {
    struct Row: Identifiable {
        let icon: String, label: String, severity: ContentAdvisory.Severity
        var id: String { label }

        init(icon: String, label: String, severity: ContentAdvisory.Severity) { self.icon = icon; self.label = label; self.severity = severity }
        init(_ item: ContentAdvisory.Item) {
            severity = item.severity
            (icon, label) = switch item.kind {
            case .violence: ("figure.fencing", trKey("Violence & Gore"))
            case .sex: ("heart", trKey("Sex & Nudity"))
            case .profanity: ("exclamationmark.bubble", trKey("Profanity"))
            case .substances: ("wineglass", trKey("Alcohol, Drugs & Smoking"))
            }
        }
    }

    let rows: [Row]
    let badge: String?
    let colored: Bool
    var dismiss: (() -> Void)?
    var ignore: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.shield").font(.system(size: 12, weight: .semibold))
                Text(tr("Content advisory")).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(1.2)
                Spacer(minLength: 14)
                if let badge { Text(badge).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 7).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.14))) }
                if let dismiss {
                    Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel(tr("Dismiss"))
                }
            }
            .foregroundStyle(.white.opacity(0.6))
            ForEach(rows) { r in
                HStack(spacing: 9) {
                    Image(systemName: r.icon).font(.system(size: 13)).foregroundStyle(tone(r.severity)).frame(width: 18)
                    Text(tr(r.label)).font(.system(size: 13)).foregroundStyle(.white.opacity(0.92))
                    Spacer(minLength: 18)
                    HStack(spacing: 3) {
                        ForEach(1..<4) { n in Capsule().fill(n <= r.severity.rawValue ? tone(r.severity) : .white.opacity(0.12)).frame(width: 4, height: 12) }
                    }
                    .accessibilityHidden(true)
                    Text(tr(r.severity.label)).font(.system(size: 12, weight: .semibold)).foregroundStyle(tone(r.severity))
                }
                .accessibilityElement(children: .combine)
            }
            if let ignore {
                Button(action: ignore) {
                    Label(tr("Ignore this title"), systemImage: "eye.slash").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                        .frame(maxWidth: .infinity).frame(height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(tr("Never show the content advisory for this title again"))
                .overlay(alignment: .top) { if !rows.isEmpty { Rectangle().fill(.white.opacity(0.1)).frame(height: 1).offset(y: -3) } }
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 13)
        .frame(minWidth: 290)
        .fixedSize()
        .darkGlass(in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Content advisory"))
    }

    private func tone(_ s: ContentAdvisory.Severity) -> Color {
        switch s {
        case .severe: colored ? Theme.danger : .white.opacity(0.9)
        case .moderate: colored ? Theme.accent : .white.opacity(0.65)
        default: .white.opacity(0.45)
        }
    }
}

/// The card as it will look, over the picture at the top of Home.
struct AdvisoryPreviewPart: View {
    let model: AppModel

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.24), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
            GeometryReader { g in RemoteImage(model.home.hero.first?.backdrop, width: g.size.width, height: g.size.height).frame(width: g.size.width, height: g.size.height).clipped() }
            Color.black.opacity(0.25)
            AdvisoryCard(rows: [
                .init(.init(.violence, .severe)), .init(.init(.profanity, .moderate)),
                .init(icon: "eye.trianglebadge.exclamationmark", label: trKey("Frightening & Intense Scenes"), severity: .mild),
            ], badge: "15+", colored: model.setting("contentAdvisoryTheme") == "colored", ignore: model.setting("contentAdvisoryShowIgnore")?.bool == false ? nil : {})
        }
        .frame(maxWidth: 460).frame(height: 230)
        .clipShape(.rect(cornerRadius: 14))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

@MainActor
extension SettingsCatalog {
    static let advisory: [SettingsSection] = [
        SettingsSection(title: trKey("While you watch"), subtitle: trKey("Optional overlays that appear over the video."), rows: [
            SettingsRow(id: "contentAdvisoryToast", label: trKey("Content advisory on start"),
                        desc: trKey("When a movie or episode starts, briefly show its IMDb parental guide (violence, profanity, substances, frightening scenes and more) with severity. Fades on its own."),
                        set: { model, v in model.extras.advisories.asked = true; model.change("contentAdvisoryToast", v) }),
            segments("contentAdvisoryTheme", trKey("Content advisory theme"),
                     trKey("Choose whether the content advisory appears in full color or a restrained monochrome tone."),
                     [("colored", trKey("Colored")), ("monochrome", trKey("Monochrome"))], shown: { $0.flag("contentAdvisoryToast") }),
            toggle("contentAdvisoryShowIgnore", trKey("Show ignore title button"),
                   trKey("Display a button on the content advisory card to permanently ignore the title."), shown: { $0.flag("contentAdvisoryToast") }),
            SettingsRow(id: "advisory.ignored", label: trKey("Ignored titles"), control: .button(trKey("Restore")) { $0.extras.advisories.restore() },
                        shown: { $0.flag("contentAdvisoryToast") && $0.flag("contentAdvisoryShowIgnore") },
                        says: { model in
                            let n = model.extras.advisories.ignored.count
                            return n == 0 ? tr("Titles you ignore on the advisory card never show it again.") : tr("{count} titles will never show the content advisory again.", ["count": n])
                        },
                        rests: { $0.extras.advisories.ignored.isEmpty }),
        ]),
        SettingsSection(view: .player(.advisory), shown: { $0.flag("contentAdvisoryToast") }),
    ]
}

/// The parts of Settings the player's own pages bring.
enum PlayerPart { case advisory, speedTest, layouts, clock, seekPreview, seekColor, seekBarImage, seekDotImage }

struct PlayerPartView: View {
    let model: AppModel
    let part: PlayerPart

    var body: some View {
        switch part {
        case .advisory: AdvisoryPreviewPart(model: model)
        case .speedTest: SpeedTestPart()
        case .layouts: LayoutPart(model: model)
        case .clock: ClockPreviewPart(model: model)
        case .seekPreview: SeekPreviewPart(model: model)
        case .seekColor: SeekColorPart(model: model)
        case .seekBarImage: SeekImagePart(model: model, dot: false)
        case .seekDotImage: SeekImagePart(model: model, dot: true)
        }
    }
}
