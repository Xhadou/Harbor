import HarborKit
import HarborPlayer
import SwiftUI

/// Lines drawn over the film by everyone in the room (draw-canvas.tsx): each on the same spot of
/// the picture for everybody, whatever the size of their window. They fade by themselves.
struct RoomStrokes: View {
    let model: PlayerModel
    let party: Party

    var body: some View {
        let strokes = party.drawn
        GeometryReader { g in
            if !strokes.isEmpty {
                let box = model.pictureBox(in: g.size)
                TimelineView(.animation) { _ in
                    let now = Date().timeIntervalSince1970 * 1000
                    Canvas { c, _ in
                        c.addFilter(.shadow(color: .black.opacity(0.55), radius: 4))
                        for s in strokes {
                            c.opacity = s.opacity(now: now)
                            c.stroke(Self.path(s.points, box), with: .color(PersonFace.tint(s.color, name: s.name)),
                                     style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // Nothing is left to redraw once the last line is gone.
        .task(id: party.drawing.strokes.last?.id) {
            guard !party.drawing.strokes.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(RoomDrawing.life + 100))
            if !Task.isCancelled { party.fadeDrawing() }
        }
    }

    /// Through the middles between the points, so that a quick hand gives a curve and not corners.
    static func path(_ points: [RoomPoint], _ box: CGRect) -> Path {
        let p = points.map { CGPoint(x: box.minX + $0.x * box.width, y: box.minY + $0.y * box.height) }
        var path = Path()
        guard let first = p.first, let last = p.last else { return path }
        path.move(to: first)
        for i in p.indices.dropFirst().dropLast() {
            path.addQuadCurve(to: CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2), control: p[i])
        }
        // A tap leaves a dot.
        path.addLine(to: p.count == 1 ? CGPoint(x: last.x + 0.01, y: last.y) : last)
        return path
    }
}

/// What the hand draws on, while drawing is on.
struct DrawSurface: View {
    let model: PlayerModel
    let party: Party
    @State private var stroke: String?

    var body: some View {
        GeometryReader { g in
            Color.clear.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in
                        let p = point(v.location, g.size)
                        if let stroke { party.draw(on: stroke, to: p) } else { stroke = party.beginStroke(at: point(v.startLocation, g.size)) }
                    }
                    .onEnded { v in
                        if let stroke { party.endStroke(stroke, at: point(v.location, g.size)) }
                        stroke = nil
                    })
        }
        .pointerStyle(.image(Self.pencil, hotSpot: UnitPoint(x: 0.1, y: 0.9)))
        .accessibilityLabel(tr("Draw on screen"))
    }

    private func point(_ at: CGPoint, _ size: CGSize) -> RoomPoint {
        let box = model.pictureBox(in: size)
        return RoomPoint(x: (at.x - box.minX) / box.width, y: (at.y - box.minY) / box.height)
    }

    private static let pencil = Image(size: CGSize(width: 30, height: 30)) { c in
        let r = CGRect(x: 3, y: 3, width: 24, height: 24)
        var dark = c.resolve(Image(systemName: "pencil")), light = dark
        dark.shading = .color(.black.opacity(0.8))
        light.shading = .color(.white)
        for d in [(-1.2, 0.0), (1.2, 0), (0, -1.2), (0, 1.2)] { c.draw(dark, in: r.offsetBy(dx: d.0, dy: d.1)) }
        c.draw(light, in: r)
    }
}

extension PlayerModel {
    func pictureBox(in view: CGSize) -> CGRect {
        picture.fill.box(in: view, picture: CGSize(width: state.videoWidth ?? 0, height: state.videoHeight ?? 0))
    }
}

extension Party {
    /// What is shown of it.
    var drawn: [RoomStroke] { hidesOthers ? drawing.strokes.filter { $0.author == id } : drawing.strokes }

    private var pen: String? { app.active.flatMap { $0.color.hasPrefix("#") ? $0.color : nil } }
    private var place: String? { player.map { RoomPen.place(Self.film($0.request)) } }

    func beginStroke(at p: RoomPoint) -> String? {
        guard shared, let place else { return nil }
        let stroke = UUID().uuidString.lowercased()
        put(RoomPen(stroke: stroke, phase: .start, point: p, color: pen, place: place))
        return stroke
    }

    func draw(on stroke: String, to p: RoomPoint) {
        guard shared, let place, drawing.moves(stroke, to: p) else { return }
        put(RoomPen(stroke: stroke, phase: .point, point: p, place: place))
    }

    func endStroke(_ stroke: String, at p: RoomPoint) {
        draw(on: stroke, to: p)
        guard let place else { return }
        client?.draw(RoomPen(stroke: stroke, phase: .end, place: place))
    }

    func clearDrawing() {
        guard let place else { return }
        withAnimation(Motion.quick) { put(RoomPen(phase: .clear, place: place)) }
    }

    private func put(_ p: RoomPen) {
        take(p, from: id, name: room.name(id) ?? name)
        client?.draw(p)
    }

    func hear(_ p: RoomPen, from: String, name: String) {
        guard p.place == place else { return }
        if p.phase == .clear { withAnimation(Motion.quick) { take(p, from: from, name: name) } } else { take(p, from: from, name: name) }
    }
}
