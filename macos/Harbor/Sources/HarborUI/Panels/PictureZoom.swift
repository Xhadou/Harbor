import AppKit
import HarborKit
import SwiftUI

struct ZoomedPicture: Identifiable, Equatable {
    let id = UUID()
    let address: String
    let name: String
}

extension AppModel {
    func viewLarge(_ address: String, name: String) { viewing = ZoomedPicture(address: address, name: name) }
}

/// One picture over the whole window, to look at closely (context-image-viewer.tsx): + and − or the wheel,
/// the arrows or a drag to move about, 0 or a double click for all of it again.
struct PictureZoom: View {
    let model: AppModel
    let picture: ZoomedPicture
    let close: () -> Void
    @State private var image: NSImage?
    @State private var failed = false
    @State private var look = PictureZoomRules()
    @State private var from: CGSize?
    @State private var wheel: Any?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let size = fitted(in: CGSize(width: g.size.width - 80, height: g.size.height - 170))
            ZStack {
                Color.black.opacity(0.86).ignoresSafeArea().contentShape(Rectangle()).onTapGesture(perform: close)
                if let image {
                    Image(nsImage: image).resizable().interpolation(.high).frame(width: size.width, height: size.height)
                        .clipShape(.rect(cornerRadius: 12 / look.scale))
                        .scaleEffect(look.scale).offset(look.pan)
                        .onTapGesture(count: 2) { move { $0.reset() } }
                        .gesture(DragGesture(minimumDistance: 2).onChanged { d in
                            let start = from ?? look.pan
                            from = start
                            look.push(to: CGSize(width: start.width + d.translation.width, height: start.height + d.translation.height), size: size)
                        }.onEnded { _ in from = nil })
                        .panelMenu { PictureMenuItems(model: model, picture: picture.address, name: picture.name, large: false) }
                        .accessibilityLabel(picture.name.isEmpty ? tr("Image viewer") : picture.name)
                        .transition(.opacity)
                } else {
                    Text(failed ? tr("Could not load image.") : tr("Loading image…")).font(Typeface.lead).foregroundStyle(.white.opacity(0.8))
                }
            }
            .overlay(alignment: .top) { bar(size) }
            .focusable().focusEffectDisabled().focused($focused)
            .onKeyPress(.escape) { close(); return .handled }
            .onKeyPress(characters: CharacterSet(charactersIn: "+=-0")) { k in
                switch k.characters {
                case "-": zoom(0.8, size)
                case "0": move { $0.reset() }
                default: zoom(1.25, size)
                }
                return .handled
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { k in
                let step: CGFloat = 40, p = look.pan
                let to = k.key == .leftArrow ? CGSize(width: p.width + step, height: p.height) : k.key == .rightArrow ? CGSize(width: p.width - step, height: p.height)
                    : k.key == .upArrow ? CGSize(width: p.width, height: p.height + step) : CGSize(width: p.width, height: p.height - step)
                move { $0.push(to: to, size: size) }
                return .handled
            }
            .onAppear { watchWheel { by in look.zoom(by: by, size: size) } }
        }
        .environment(\.layoutDirection, .leftToRight)
        .task { await claimKeys($focused) }
        .task {
            let data = await ImageCache.shared.file(of: PictureActions.full(picture.address)), made = data.flatMap(NSImage.init(data:))
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { image = made; failed = made == nil }
        }
        .onDisappear { wheel.map(NSEvent.removeMonitor); wheel = nil }
    }

    private func bar(_ size: CGSize) -> some View {
        HStack(spacing: 8) {
            round("minus", tr("Zoom out"), on: image != nil && look.scale > 1) { zoom(0.8, size) }
            Text(verbatim: "\(look.percent)%").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(.white).contentTransition(.numericText()).frame(minWidth: 48)
            round("plus", tr("Zoom in"), on: image != nil && look.scale < 8) { zoom(1.25, size) }
            round("arrow.counterclockwise", tr("Reset zoom"), on: image != nil) { move { $0.reset() } }
            round("doc.on.doc", tr("Copy image"), on: image != nil) { PictureActions.copy(picture.address, model) }
            round("square.and.arrow.down", tr("Save image"), on: image != nil) { PictureActions.save(picture.address, name: picture.name, model) }
            Spacer(minLength: 12)
            round("xmark", tr("Close"), on: true, close)
        }
        .padding(.leading, Chrome.afterLights + 8).padding(.trailing, 20).padding(.top, 14 + Chrome.shared.bar)
    }

    private func round(_ symbol: String, _ label: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 34, height: 34).background(.white.opacity(0.14), in: .circle).contentShape(Circle()) }
            .buttonStyle(.plain).foregroundStyle(.white).disabled(!on).opacity(on ? 1 : 0.4).help(label).accessibilityLabel(label)
    }

    private func fitted(in room: CGSize) -> CGSize {
        guard let s = image?.size, s.width > 0, s.height > 0 else { return .zero }
        // Not blown up at 100 % beyond what it has.
        let k = min(room.width / s.width, room.height / s.height, max(1, 480 / max(s.width, s.height)))
        return CGSize(width: s.width * k, height: s.height * k)
    }

    private func zoom(_ by: Double, _ size: CGSize) { move { $0.zoom(by: by, size: size) } }
    private func move(_ change: (inout PictureZoomRules) -> Void) { withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { change(&look) } }

    private func watchWheel(_ turn: @escaping (Double) -> Void) {
        guard wheel == nil else { return }
        wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            let y = e.scrollingDeltaY, fine = e.hasPreciseScrollingDeltas
            guard y != 0 else { return nil }
            MainActor.assumeIsolated { turn(fine ? exp(Double(y) * 0.006) : y > 0 ? 1.15 : 1 / 1.15) }
            return nil
        }
    }
}
