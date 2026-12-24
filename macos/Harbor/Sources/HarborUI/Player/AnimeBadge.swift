import HarborKit
import SwiftUI

/// "Anime4K A" at the top while its shaders really run (anime4k-indicator.tsx). mpv is asked what it
/// drew with, every two seconds and only while the badge could be seen: a chain that didn't compile
/// is still in the list of shaders.
struct AnimeBadge: View {
    let model: PlayerModel
    @State private var runs = false
    private var tools: PlayerTools { model.tools }
    /// What a key said, or the volume, stands in the same place.
    private var cardThere: Bool { model.extras.cardPlace == .top && (tools.volumeShown || tools.flash != nil) }

    var body: some View {
        let picture = model.picture, asks = model.controlsShown && picture.namesAnime4K && !model.awaitingFrame && !cardThere
        ZStack {
            if asks, runs {
                HStack(spacing: 7) {
                    Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
                    Text(verbatim: "Anime4K")
                    Text(verbatim: picture.anime4kMode).foregroundStyle(.white.opacity(0.6)).contentTransition(.opacity)
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 13).frame(height: 30).darkGlass(in: .capsule)
                .transition(.opacity)
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.easeOut(duration: 0.3), value: asks && runs)
        .padding(.top, 52)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .task(id: asks) {
            while asks, !Task.isCancelled {
                let passes = await model.player.property("vo-passes")
                guard !Task.isCancelled else { return }
                runs = passes?.contains("Anime4K") == true
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

extension PictureModel {
    /// The viewer chose Anime4K and wants to see it said. Smart picture runs passes of it unasked.
    var namesAnime4K: Bool { !shaders.smart && shaders.anime4k && shaders.anime4kHere && indicates }

    var anime4kMode: String { shaders.anime4kPick == "auto" ? shaders.autoMode : shaders.anime4kPick == "off" ? tr("Off") : shaders.anime4kPick }
}

extension PlayerModel {
    /// The keys for Anime4K (player.tsx, onToggleAnime4k). With Smart picture on it is that which they switch.
    func anime4K(_ a: PlayerAction) {
        let smart = picture.shaders.smart
        if a != .anime4kOff, !picture.shaders.anime4kReady(anime: picture.anime) {
            return tools.tell(tr("Anime4K isn't set up yet. Turn it on in Settings under Shaders."))
        }
        let on = a == .anime4kOn || (a == .anime4kToggle && picture.shaders.anime4kPick == "off")
        picture.pick(anime4k: on ? "auto" : "off")
        // The badge says it otherwise.
        if smart || !picture.indicates { tools.say("sparkles", smart ? tr("Smart picture") : "Anime4K", on ? tr("On") : tr("Off")) }
    }

    /// Motion smoothing as Settings has it now, also for a film that is playing (motion-interp.ts).
    func smoothMotion() { player.smooth(app?.flag("playerMotionInterp") ?? false, except: ownOptions) }
}

/// Keeps a film that is playing in step with the setting: Settings can be open beside it.
struct SmoothKeeper: ViewModifier {
    let model: PlayerModel
    func body(content: Content) -> some View { content.onChange(of: model.appModel?.flag("playerMotionInterp"), initial: true) { model.smoothMotion() } }
}
