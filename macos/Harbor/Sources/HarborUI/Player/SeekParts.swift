import HarborKit
import SwiftUI

// The seek bar's own settings (seek-bar-section.tsx).

/// The bar as it is now, to try: it is dragged like the real one.
struct SeekPreviewPart: View {
    let model: AppModel
    @State private var at: CGFloat = 0.55
    @State private var hovered = false
    @State private var dragged = false

    var body: some View {
        let look = SeekLook(settings: model.settings)
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(white: 0.24), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
            GeometryReader { g in RemoteImage(model.home.hero.first?.backdrop, width: g.size.width, height: g.size.height).frame(width: g.size.width, height: g.size.height).clipped() }
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            GeometryReader { g in
                SeekTrack(look: look, played: at, ahead: min(1, at + 0.13), hovered: hovered, dragged: dragged) { _, _ in EmptyView() }
                    .contentShape(Rectangle())
                    .onHover { hovered = $0 }
                    .gesture(DragGesture(minimumDistance: 0).onChanged { dragged = true; at = min(max($0.location.x / g.size.width, 0), 1) }.onEnded { _ in dragged = false })
            }
            .frame(height: 44).padding(.horizontal, 28).padding(.bottom, 12)
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: 180)
        .clipShape(.rect(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}

struct SeekColorPart: View {
    let model: AppModel
    private static let colors = ["", "#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#5ac8fa", "#007aff", "#af52de", "#ff2d92", "#ffffff"]

    var body: some View {
        let now = (model.setting("seekBarColor")?.text ?? "").lowercased()
        SettingLines {
            SettingLine(id: "seekBarColor", title: tr("Bar color"), desc: tr("The filled part of the timeline. White unless you pick a color.")) {
                HStack(spacing: 7) {
                    ForEach(Self.colors, id: \.self) { c in
                        Button { model.change("seekBarColor", .string(c)) } label: {
                            ZStack {
                                Circle().fill(c.isEmpty ? Theme.raised : Color(css: c))
                                if c.isEmpty { Image(systemName: "slash.circle").font(.system(size: 13)).foregroundStyle(Theme.inkMuted) }
                                Circle().strokeBorder(Theme.ink, lineWidth: 2).padding(-4).opacity(now == c ? 1 : 0)
                            }
                            .frame(width: 22, height: 22).padding(4).contentShape(Circle())
                        }
                        .buttonStyle(.plain).help(c.isEmpty ? tr("Default (white)") : c.uppercased()).accessibilityLabel(c.isEmpty ? tr("Default (white)") : c.uppercased())
                        .accessibilityAddTraits(now == c ? .isSelected : [])
                    }
                    ColorPicker(tr("Custom"), selection: Binding(get: { Color(css: now.isEmpty ? "#FFFFFF" : now) }, set: { if let hex = $0.hex { model.change("seekBarColor", .string(hex)) } }), supportsOpacity: false)
                        .labelsHidden().help(tr("Custom"))
                }
                .animation(Motion.quick, value: now)
            }
        }
    }
}

/// A picture of the viewer's own for the bar or its dot.
struct SeekImagePart: View {
    let model: AppModel
    let dot: Bool
    @State private var busy = false
    @State private var why: String?

    var body: some View {
        let field = dot ? "seekDotImage" : "seekBarImage", now = model.setting(field)?.text ?? ""
        SettingLines {
            SettingLine(id: field, title: dot ? tr("Dot image") : tr("Bar image"), desc: why ?? (dot
                ? tr("Swap the handle for a sticker, a cat, anything you like.") + " " + tr("PNG, JPEG, WebP, or SVG (auto-shrunk if huge). Animated GIFs up to 2 MB play live.")
                : tr("Tile your own artwork across the timeline instead of a plain fill.") + " " + tr("Tiles horizontally; the bar's height crops it vertically. Animated GIFs up to 2 MB play.")), press: bring) {
                if !now.isEmpty { DataPicture(address: now).frame(width: 40, height: 40).transition(.scale(scale: 0.7).combined(with: .opacity)) }
            } control: {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small).tint(Theme.ink) }
                    if !now.isEmpty {
                        SettingIcon(symbol: "xmark", label: tr("Remove image"), danger: true) {
                            why = nil
                            withAnimation(Motion.quick) {
                                model.change(field, "")
                                let shape = dot ? "seekDotShape" : "seekBarStyle"
                                if model.setting(shape) == "image" { model.change(shape, dot ? "circle" : "flat") }
                            }
                        }
                    }
                    Button(busy ? tr("Processing") : now.isEmpty ? tr("Upload") : tr("Replace"), action: bring).buttonStyle(.setting).disabled(busy)
                }
            }
        }
    }

    private func bring() {
        guard !busy else { return }
        Task {
            guard let url = await PictureChoice.file() else { return }
            busy = true
            defer { busy = false }
            why = nil
            do throws(PictureChoice.Refused) {
                let address = try await PictureChoice.seekPicture(url, most: dot ? 512 : 256, quality: dot ? 0.9 : 0.88)
                withAnimation(Motion.quick) {
                    model.change(dot ? "seekDotImage" : "seekBarImage", .string(address))
                    model.change(dot ? "seekDotShape" : "seekBarStyle", "image")
                }
            } catch { withAnimation(Motion.quick) { why = error.words } }
        }
    }
}

@MainActor
extension SettingsCatalog {
    static let bandwidth: [SettingsSection] = [
        SettingsSection(rows: [
            SettingsRow(id: "bandwidthMbps", label: trKey("Internet speed"), control: .menu { _ in
                [SettingsOption(value: 0, label: trKey("No limit"))] + [25, 50, 100, 300, 500].map { SettingsOption(value: JSON($0), label: "\($0) Mbps", plain: true) } + [SettingsOption(value: 1000, label: "1 Gbps", plain: true)]
            }, get: { JSON(Int($0.setting("bandwidthMbps")?.double ?? 0)) }, says: { model in
                let cap = Int(model.setting("bandwidthMbps")?.double ?? 0)
                return tr("Pick the cap your connection can sustain. Streams that need more than this rank lower, so Harbor stops offering you files you cannot actually play.") + "\n"
                    + (cap == 0 ? tr("No filter. All bitrates considered equally.") : tr("Streams over {cap} Mbps will rank lower, even when cached.", ["cap": cap]))
            }),
        ]),
        SettingsSection(rows: [toggle("speedTest", trKey("Measure this connection"))], view: .player(.speedTest)),
    ]

    static let layoutHead: [SettingsSection] = [
        SettingsSection(subtitle: trKey("The button set your layout is built on. Your customizations are kept separately for each style."), rows: [
            SettingsRow(id: "playerChromeTheme", label: trKey("Player style"), control: .segments([SettingsOption(value: "default", label: trKey("Default")), SettingsOption(value: "stremio", label: "Stremio", plain: true)]),
                        get: { .string($0.layoutStyle.rawValue) }, says: { $0.layoutStyle == .stremio ? tr("Familiar Stremio button order.") : tr("Harbor's native player chrome.") }),
        ]),
        SettingsSection(rows: [toggle("layout.edit", trKey("Edit player layout"), trKey("A live preview of your player. Open the editor to move, hide, or reorder any control.")), toggle("layout.profiles", trKey("Profiles"))], view: .player(.layouts)),
        SettingsSection(rows: [
            toggle("playerMenuBlack", trKey("True black menus"), trKey("Force player menus and panels to pure black, ignoring your theme tint.")),
            toggle("playerScreenLockEnabled", trKey("Player screen lock"),
                   trKey("Show a lock control in the player that blocks mouse, keyboard, remote, and media-key input until you unlock it.")),
        ]),
    ]

    private static let clockOn: @MainActor (AppModel) -> Bool = { $0.flag("fullscreenClockEnabled") }
    static let filmClock: [SettingsSection] = [
        SettingsSection(title: trKey("Fullscreen clock"), subtitle: trKey("Keep your local time visible during fullscreen playback and choose how it looks."), rows: [
            toggle("fullscreenClockEnabled", trKey("Show fullscreen clock"), trKey("The clock appears with the player controls.")),
        ]),
        SettingsSection(view: .player(.clock), shown: clockOn),
        SettingsSection(rows: [
            segments("fullscreenClockFormat", trKey("Clock format"), nil, [("system", trKey("System")), ("12h", trKey("12-hour")), ("24h", trKey("24-hour"))], shown: clockOn),
            toggle("fullscreenClockShowSeconds", trKey("Show seconds"), trKey("Update the clock every second."), shown: clockOn),
            toggle("fullscreenClockWindowed", trKey("Show in windowed mode"), trKey("Keep the clock on screen when the player is not fullscreen."), shown: clockOn),
            toggle("fullscreenClockShowEndTime", trKey("Show estimated finish time"), trKey("Display the local time when the current video is expected to end."), shown: clockOn),
            slider("fullscreenClockSizePx", trKey("Clock size"), nil, 11...24, step: 1, unit: .points, shown: clockOn),
        ]),
        SettingsSection(group: trKey("Clock style"), view: .choices("fullscreenClockStyle", [
            SettingsChoice(value: "glass", label: trKey("Glass"), desc: trKey("Soft blur with a floating pill.")),
            SettingsChoice(value: "minimal", label: trKey("Minimal"), desc: trKey("Time only, with a subtle shadow.")),
            SettingsChoice(value: "solid", label: trKey("Solid"), desc: trKey("High-contrast panel for busy scenes.")),
            SettingsChoice(value: "accent", label: trKey("Accent"), desc: trKey("Uses your theme's accent color.")),
        ]), shown: clockOn),
    ]

    static let seekBar: [SettingsSection] = [
        SettingsSection(title: trKey("Seek bar"), subtitle: trKey("Style the timeline at the bottom of the player. Swap the dot for a sticker, change the bar height, recolor it. Settings live-preview right here."), rows: [
            toggle("seekPreviewEnabled", trKey("Show thumbnail preview on hover"),
                   trKey("Generates a frame on the fly as you scrub the seek bar. Works on debrid streams and local files.")),
        ]),
        SettingsSection(view: .keys([
            KeyRow(field: "seekrApiKey", label: trKey("Seekr · preview thumbnails"),
                   desc: trKey("Optional. Paste your own free Seekr API key to show Seekr's preview thumbnails first and fall back to local FFmpeg trickplay when Seekr has no match. Leave it blank to use local previews only."),
                   placeholder: "sk_live_…", page: (trKey("Get a key at seekr.tv"), "https://seekr.tv/join")),
        ])),
        SettingsSection(view: .player(.seekPreview)),
        SettingsSection(group: trKey("Bar style"), view: .choices("seekBarStyle", [
            SettingsChoice(value: "flat", label: trKey("Flat"), desc: trKey("Solid fill, no texture. Cleanest baseline.")),
            SettingsChoice(value: "glass", label: trKey("Glass"), desc: trKey("Subtle Apple-like sheen on the filled portion.")),
            SettingsChoice(value: "pinstripe", label: trKey("Pinstripe"), desc: trKey("Diagonal stripes across the fill, retro vibe.")),
            SettingsChoice(value: "rainbow", label: trKey("Rainbow"), desc: trKey("Six horizontal stripes. Pairs with nyan cat dot.")),
        ])),
        SettingsSection(view: .note(trKey("Image bar active. Pick a style above to switch back, or clear the image below.")), shown: { $0.setting("seekBarStyle") == "image" }),
        SettingsSection(group: trKey("Bar"), rows: [
            slider("seekBarHeight", trKey("Bar height"), trKey("How thick the timeline sits at the bottom of the player."), 3...14, step: 1, unit: .points),
        ]),
        SettingsSection(rows: [toggle("seekBarColor", trKey("Bar color"))], view: .player(.seekColor)),
        SettingsSection(rows: [toggle("seekBarImage", trKey("Bar image"))], view: .player(.seekBarImage)),
        SettingsSection(rows: [
            toggle("seekDotHover", trKey("Reveal the dot on hover"), trKey("The dot stays out of the way and appears when you point at the bar. Turn this off to keep it on screen the whole time.")),
            toggle("seekBarFill", trKey("Buffer fill"), trKey("Shows a lighter fill for how much is buffered or downloaded ahead. It hides itself once a stream is fully cached (green dot).")),
            slider("seekBarFillOpacity", trKey("Buffer fill brightness"), trKey("How strongly the buffered part stands out against the rest of the bar."), 0.05...1, step: 0.05, unit: .percent, shown: { $0.flag("seekBarFill") }),
        ]),
        SettingsSection(group: trKey("Seek dot shape"), view: .choices("seekDotShape", [
            SettingsChoice(value: "circle", label: trKey("Circle"), desc: trKey("The default round dot.")),
            SettingsChoice(value: "square", label: trKey("Square"), desc: trKey("Rounded square in the same color.")),
            SettingsChoice(value: "image", label: trKey("Custom image"), desc: trKey("PNG, GIF, WebP, or SVG. Animated GIFs play.")),
            SettingsChoice(value: "hidden", label: trKey("Hidden"), desc: trKey("No dot, just the bar.")),
        ])),
        SettingsSection(group: trKey("Seek dot"), rows: [
            slider("seekDotSize", trKey("Dot size"), trKey("How big the handle sits on the timeline while you scrub."), 8...64, step: 1, unit: .points, shown: { !["image", "hidden"].contains($0.setting("seekDotShape")?.text) }),
            slider("seekDotSize", trKey("Image size"), trKey("How big the handle sits on the timeline while you scrub."), 8...200, step: 1, unit: .points, shown: { $0.setting("seekDotShape") == "image" }),
        ]),
        SettingsSection(rows: [toggle("seekDotImage", trKey("Dot image"))], view: .player(.seekDotImage)),
    ]
}
