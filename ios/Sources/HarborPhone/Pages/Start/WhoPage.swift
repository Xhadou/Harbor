import HarborKit
import SwiftUI

/// Who is watching: at every start, except with one profile without a PIN.
struct WhoPage: View {
    @Environment(AppModel.self) private var app
    /// Chosen while a child's profile is held by its parent's PIN.
    @State private var asking: Profile?
    @State private var adds = false
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ZStack {
            if let next = asking, let child = app.heldChild {
                PinPad(profile: child, title: tr("Grown-ups only"), text: tr("Ask a grown-up to enter the parent PIN."), cancel: { ask(nil) }) { _ in app.choose(next, parentAllowed: true) }.transition(.opacity)
            } else if app.profiles.isEmpty { Roster().transition(.opacity) } else { all.transition(.opacity) }
        }
        .animation(Motion.quick, value: app.profiles.isEmpty)
        .sheet(isPresented: $adds) { NewProfileSheet { app.choose($0, parentAllowed: true) }.environment(app) }
    }

    private var all: some View {
        ScrollView {
            VStack(spacing: 40) {
                Text(tr("Who's watching?")).font(.largeTitle.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                let big = type.isAccessibilitySize, cells = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20)) : AnyLayout(CentredRows(cell: 132, gap: 24, lines: 28))
                cells {
                    ForEach(app.profiles, id: \.syncId) { p in
                        Button { app.asksParent(before: p) ? ask(p) : app.choose(p) } label: {
                            Cell(name: p.name, locked: app.hasPin(p)) { Face(profile: p, size: big ? 76 : 104) }
                        }
                        .buttonStyle(.sinks).accessibilityLabel(p.name)
                    }
                    if app.canAddHere {
                        Button { adds = true } label: {
                            Cell(name: tr("Add profile")) { Image(systemName: "plus").font(.largeTitle).foregroundStyle(Theme.inkMuted).frame(width: big ? 76 : 104, height: big ? 76 : 104).background(Theme.surface, in: .circle) }
                                .foregroundStyle(Theme.inkMuted)
                        }
                        .buttonStyle(.sinks)
                    }
                }
                .frame(maxWidth: 620)
            }
            .padding(.vertical, 24).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden).padding(.horizontal, 28)
    }

    private func ask(_ p: Profile?) { withAnimation(Motion.quick) { asking = p } }
}

/// Signed in, but the account's profiles haven't been read yet: never a page without a way on.
private struct Roster: View {
    @Environment(AppModel.self) private var app
    @State private var lost = false

    var body: some View {
        ZStack {
            if lost {
                VStack(spacing: 8) {
                    Nothing(symbol: "wifi.slash", title: tr("Couldn't load this page"), text: tr("Couldn't reach Harbor. Check your connection and try again."), action: tr("Try again")) { lost = false }.fixedSize(horizontal: false, vertical: true)
                    Button(tr("Sign out")) { Task { await app.signOut() } }.buttonStyle(QuietWords())
                }
                .transition(.opacity)
            } else { ProgressView().controlSize(.large).transition(.opacity) }
        }
        .animation(Motion.quick, value: lost)
        .task(id: lost) { if !lost { await app.refreshAccount(); lost = app.profiles.isEmpty } }
    }
}

/// A picture with its name under it; beside it where the words are largest and would be cut.
private struct Cell<Picture: View>: View {
    let name: String
    var locked = false
    @ViewBuilder let picture: Picture
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let big = type.isAccessibilitySize, stack = big ? AnyLayout(HStackLayout(spacing: 18)) : AnyLayout(VStackLayout(spacing: 12))
        stack {
            picture
            HStack(spacing: 5) {
                Text(name).font(.callout.weight(.medium)).lineLimit(big ? 2 : 1).multilineTextAlignment(big ? .leading : .center)
                if locked { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.inkSubtle) }
            }
        }
        .frame(maxWidth: big ? .infinity : nil, alignment: .leading).contentShape(.rect)
    }
}

/// Cells of one width in rows, each row in the middle: also the last one, which may not be full.
struct CentredRows: Layout {
    let cell: CGFloat, gap: CGFloat, lines: CGFloat

    private func rows(_ width: CGFloat, _ views: Subviews) -> [(cells: ArraySlice<LayoutSubview>, height: CGFloat)] {
        let all = Array(views), n = max(1, Int((width + gap) / (cell + gap)))
        return stride(from: 0, to: all.count, by: n).map { i in
            let part = all[i..<min(i + n, all.count)]
            return (part, part.map { $0.sizeThatFits(.init(width: cell, height: nil)).height }.max() ?? 0)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: cell, height: 0)).width, r = rows(width, subviews)
        return CGSize(width: width, height: r.map(\.height).reduce(0, +) + lines * CGFloat(max(0, r.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            let n = CGFloat(row.cells.count)
            var x = bounds.midX - (n * cell + (n - 1) * gap) / 2
            for v in row.cells { v.place(at: CGPoint(x: x + cell / 2, y: y), anchor: .top, proposal: .init(width: cell, height: row.height)); x += cell + gap }
            y += row.height + lines
        }
    }
}

/// A profile that opens only with its PIN.
struct PinPage: View {
    let profile: Profile
    @Environment(AppModel.self) private var app

    var body: some View {
        PinPad(profile: profile, title: tr("Enter {name}'s PIN", ["name": profile.name]), text: tr("Profile is locked. Enter the 4-digit PIN to continue."), cancel: app.cancelPin) { typed in
            app.comeIn(profile)
            // Asked once, and never where the PIN is a parent's.
            guard typed, !app.hasParentPin(profile), let kind = FaceDoor.kind, !FaceDoor.shared.isOn(app, profile), app.store.string(asked) == nil else { return }
            app.store.set("1", for: asked)
            let app = app, profile = profile
            Task {
                // Asked over its Home, in its language: both are there once its settings are read.
                for _ in 0..<100 where app.browse == nil { try? await Task.sleep(for: .milliseconds(100)) }
                guard app.active?.syncId == profile.syncId else { return }
                app.desk.question = Question(title: tr("Open {name} with {face}?", ["name": profile.name, "face": kind.name]), text: tr("Everyone whose face or finger opens this device could open the profile too."),
                                             action: tr("Use {face}", ["face": kind.name]), dismiss: tr("Not now")) { FaceDoor.shared.allow(app, profile) }
            }
        }
    }

    private var asked: String { "faceAsked.\(profile.syncId)" }
}
