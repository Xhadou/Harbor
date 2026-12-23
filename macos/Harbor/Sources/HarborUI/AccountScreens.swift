import AppKit
import HarborKit
import SwiftUI

/// Harbor's mark: the app's own icon.
struct HarborMark: View {
    var size: CGFloat = 56
    var body: some View {
        if let own = StartupArt.shared.image(.launch) { MovingPicture(image: own).frame(width: size, height: size) } else {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        }
    }
}

// MARK: Who's watching

/// A profile's picture: its own image when it has one that can be fetched, else its initial on its colour.
struct Avatar: View {
    let profile: Profile
    var size: CGFloat = 96

    var body: some View {
        ZStack {
            Circle().fill(Color(css: profile.color))
            if let own = OwnPictures.shared.image(profile.syncId) {
                Image(nsImage: own).resizable().interpolation(.high).scaledToFill().frame(width: size, height: size).clipShape(Circle())
            } else if let url = profile.avatar, url.hasPrefix("http") {
                RemoteImage(url, width: size, height: size).clipShape(Circle())
            } else if let picture = profile.avatar.flatMap(BundledAvatars.image) {
                Image(nsImage: picture).resizable().interpolation(.high).scaledToFill().frame(width: size, height: size).clipShape(Circle())
            } else {
                Text(profile.name.prefix(2).uppercased())
                    .font(.system(size: size * 0.35, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The pictures that come with the apps, by the address the roster keeps ("/avatars/harbor_cat_01.webp").
@MainActor
enum BundledAvatars {
    private static var read: [String: NSImage] = [:]

    static func image(_ address: String) -> NSImage? {
        guard address.hasPrefix("/avatars/") || address.hasPrefix("/kids/avatars/"), !address.contains("..") else { return nil }
        if let known = read[address] { return known }
        guard let file = Bundle.main.resourceURL?.appending(path: String(address.dropFirst())), let image = NSImage(contentsOf: file) else { return nil }
        read[address] = image
        return image
    }

    /// What the picker offers, a child's own set for a kids profile.
    static func offered(kid: Bool) -> [String] {
        let folder = kid ? "kids/avatars" : "avatars"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.resourceURL?.appending(path: folder).path ?? "")) ?? []
        return files.filter { $0.hasSuffix(".webp") && !$0.hasPrefix("harbor_face_") && $0 != "harbor_misc_02.webp" }.sorted().map { "/\(folder)/\($0)" }
    }
}

struct WhoView: View {
    let model: AppModel
    @State private var focus = 0
    @State private var shown = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 40) {
            VStack(spacing: 10) {
                Text(tr("Who's watching?"))
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text(tr("Pick a profile to continue."))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.inkMuted)
            }
            if model.profiles.isEmpty {
                WaitingMark(size: 72, spinner: .regular)
            } else {
                HStack(alignment: .top, spacing: 40) {
                    ForEach(Array(model.profiles.enumerated()), id: \.element.syncId) { i, p in
                        tile(p, index: i)
                            .opacity(shown || reduceMotion ? 1 : 0)
                            .offset(y: shown || reduceMotion ? 0 : 14)
                            .animation(Motion.liftIn.delay(Double(i) * 0.055), value: shown)
                    }
                }
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
            shown = true
            Timing.mark("who's watching shown")
        }
        .onSideKeys(move)
        .onKeyPress(.return) { pick() }
        .onKeyPress(.space) { pick() }
    }

    private func move(_ by: Int) -> KeyPress.Result {
        guard !model.profiles.isEmpty else { return .ignored }
        withAnimation(Motion.liftIn) { focus = min(max(focus + by, 0), model.profiles.count - 1) }
        return .handled
    }

    private func pick() -> KeyPress.Result {
        guard model.profiles.indices.contains(focus) else { return .ignored }
        model.choose(model.profiles[focus])
        return .handled
    }

    private func tile(_ p: Profile, index: Int) -> some View {
        let lit = focus == index
        return Button { model.choose(p) } label: {
            VStack(spacing: 14) {
                Avatar(profile: p, size: 96)
                    .padding(3)
                    .overlay(Circle().strokeBorder(Color(css: p.color).opacity(lit ? 1 : 0), lineWidth: 3))
                    .overlay(alignment: .bottomTrailing) {
                        if model.hasPin(p) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .frame(width: 28, height: 28)
                                .glassEffect(.regular, in: .circle)
                                .accessibilityLabel(tr("PIN"))
                        }
                    }
                    .scaleEffect(lit ? 1.04 : 1)
                    .shadow(color: .black.opacity(lit ? 0.5 : 0), radius: 14, y: 8)
                Text(p.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(lit ? Theme.ink : Theme.inkMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { withAnimation(Motion.liftIn) { focus = index } } }
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
    }
}

// MARK: PIN

/// The lock in front of a profile: its PIN, or the Harbor password when it is forgotten.
struct PinView: View {
    let model: AppModel
    let profile: Profile
    @State private var forgot = false

    var body: some View {
        VStack(spacing: 28) {
            Avatar(profile: profile, size: 72)
            if forgot {
                ForgotPin(model: model, profile: profile, done: { model.enter(profile) }, back: { forgot = false }).transition(.opacity)
            } else {
                VStack(spacing: 28) {
                    VStack(spacing: 8) {
                        Text(tr("Enter {name}'s PIN", ["name": profile.name]))
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text(tr("Profile is locked. Enter the 4-digit PIN to continue."))
                            .font(Typeface.lead)
                            .foregroundStyle(Theme.inkMuted)
                    }
                    PinEntry(check: { model.tryPin(profile, $0) }, waitMs: { model.pinWaitMs(profile) })
                    HStack(spacing: 28) {
                        Button(tr("common.back"), action: model.cancelPin).keyboardShortcut(.cancelAction)
                        Button(tr("Forgot PIN?")) { forgot = true }
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                .transition(.opacity)
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.quick, value: forgot)
    }
}
