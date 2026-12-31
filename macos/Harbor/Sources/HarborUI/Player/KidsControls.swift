import HarborKit
import HarborPlayer
import SwiftUI

/// The player a child gets (transport-kids.tsx): big buttons, the film and nothing else to open but
/// its own subtitles and sources.
struct KidsControls: View {
    let model: PlayerModel
    @State private var height: CGFloat = 0
    @State private var bottomHeight: CGFloat = 0
    private var state: PlayerState { model.state }
    @Environment(\.barsShown) private var barsShown
    @State private var shownAt = LastShown<Double>()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { model.askToLeave() } label: {
                    Label(tr("common.back"), systemImage: "arrow.backward").font(.system(size: 15, weight: .semibold)).padding(.horizontal, 18).frame(height: 44).contentShape(Capsule())
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                Spacer()
                Text(model.request.title.name).font(.system(size: 17, weight: .semibold)).lineLimit(1).shadow(radius: 4)
                Spacer()
                Color.clear.frame(width: 110, height: 1)
            }
            .padding(.leading, 90).padding(.trailing, 28).padding(.top, 24).padding(.bottom, 48)
            .background(LinearGradient(colors: [.black.opacity(0.65), .black.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom))
            Spacer()
            bottom.environment(\.layoutDirection, .leftToRight)
        }
        .foregroundStyle(.white)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0; measure() }
    }

    private func measure() { if height > 0 { model.coverShare = (bottomHeight + 20) / height } }

    private var bottom: some View {
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                Text(clockText(model.scrubbing ?? shownAt(barsShown) { state.position })).frame(width: 60, alignment: .leading)
                SeekBar(model: model)
                Text(clockText(state.duration ?? 0)).frame(width: 60, alignment: .trailing)
            }
            .font(.system(size: 14, weight: .medium).monospacedDigit())
            HStack {
                VolumeControl(model: model).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 24) {
                    round("gobackward.10", tr("Back {n}s", ["n": 10])) { model.seek(by: -10) }
                    Button { model.togglePause() } label: {
                        Image(systemName: state.paused ? "play.fill" : "pause.fill").font(.system(size: 32)).foregroundStyle(.black)
                            .contentTransition(.symbolEffect(.replace)).frame(width: 78, height: 78).background(Circle().fill(.white)).contentShape(Circle())
                    }
                    .buttonStyle(.plain).help(state.paused ? tr("Play") : tr("Pause"))
                    round("goforward.10", tr("Forward {n}s", ["n": 10])) { model.seek(by: 10) }
                }
                HStack(spacing: 12) {
                    if !state.subtitleTracks.isEmpty {
                        let on = state.subtitleTracks.contains(where: \.selected)
                        round(on ? "captions.bubble.fill" : "captions.bubble", tr("Subtitles")) { model.pickSubtitle(on ? nil : state.subtitleTracks.first) }
                    }
                    if model.request.hasOthers {
                        Button { model.tools.toggle(.sources, from: .sources) } label: {
                            Label(tr("Switch"), systemImage: "shuffle").font(.system(size: 15, weight: .semibold)).padding(.horizontal, 20).frame(height: 56).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                        .anchorPreference(key: ControlPlaces.self, value: .bounds) { [.sources: $0] }
                    }
                    round("arrow.up.left.and.arrow.down.right", tr("Fullscreen")) { FullScreen.shared.toggle() }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { bottomHeight = $0; measure() }
        .padding(.horizontal, 32).padding(.top, 56).padding(.bottom, 28)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.5), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
    }

    private func round(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 22, weight: .medium)).frame(width: 56, height: 56).contentShape(Circle()) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).help(label).accessibilityLabel(label)
    }
}
