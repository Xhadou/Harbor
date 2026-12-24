import SwiftUI

/// What stands over the whole app and asks something: the form for a new profile, and the pictures.
struct OverApp: ViewModifier {
    let model: AppModel
    @State private var open: CGFloat = 0
    @State private var stands: AddingProfile?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if let adding = stands {
                    ZStack {
                        Color.black.opacity(0.62 * open).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { model.adding = nil }
                        NewProfilePanel(model: model, cancel: { model.adding = nil }) { p, from in
                            model.comeIn(p, from: from, .change)
                            model.adding = nil
                        }
                        .modifier(GrowsOut(from: reduceMotion ? nil : adding.from, open: open))
                        .scaleEffect(reduceMotion || adding.from != nil ? 1 : 0.95 + 0.05 * open)
                    }
                }
            }
            .overlay {
                ZStack {
                    if let r = model.picturing {
                        Color.black.opacity(0.62).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { model.picturing = nil }.transition(.opacity)
                        GeometryReader { g in
                            AvatarPicker(model: model, request: r) { model.picturing = nil }
                                .frame(width: min(1040, g.size.width - 40), height: min(760, g.size.height * 0.86))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .id(r.id)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.95)))
                    }
                }
                .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: model.picturing?.id)
            }
            .overlay {
                ZStack {
                    if let p = model.viewing {
                        PictureZoom(model: model, picture: p) { model.viewing = nil }.id(p.id).transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
                .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: model.viewing)
            }
            .onChange(of: model.adding) { _, now in
                let how = Motion.pick(Motion.open, reduce: reduceMotion)
                if let now {
                    stands = now
                    model.nextFrame { withAnimation(how) { open = 1 } }
                } else {
                    withAnimation(how) { open = 0 } completion: { if model.adding == nil { stands = nil } }
                }
            }
    }
}
