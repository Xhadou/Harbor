import HarborKit
import SwiftUI

/// Live sync at the side of the film (text-sync-overlay.tsx, text-sync-list.tsx).
struct LinesPanel: View {
    let lines: LinesSync
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(lines.bySection ? tr("Fix one section") : tr("Live sync")).font(.system(size: 21, weight: .semibold)).contentTransition(.opacity)
                Spacer()
                Button { lines.discard() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 34, height: 34)
                        .background(Circle().fill(.white.opacity(0.12))).contentShape(Circle())
                }
                .buttonStyle(.plain).help(tr("Close")).accessibilityLabel(tr("Close"))
            }
            .padding(.horizontal, 22).padding(.top, 26).padding(.bottom, 12)
            switch lines.stage {
            case .ready: ready
            case .unread:
                VStack(spacing: 16) {
                    Text(tr("Could not read this subtitle track. Pick a different subtitle, then try again."))
                        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                    SyncButton(tr("Close")) { lines.discard() }
                }
                .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                VStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text(tr("Reading subtitles...")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 440)
        .foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 24).fill(.black.opacity(0.5)))
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .padding(12)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: lines.stage)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: lines.bySection)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: lines.isDirty)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: lines.failed)
        // A click here isn't one on the film.
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture {}
    }

    private var hint: String {
        if lines.bySection {
            return lines.from == nil ? tr("Tap the first line of the section you want to fix.") : lines.to == nil ? tr("Now tap the last line of that section.")
                : tr("Play until you hear a line inside this section, tap it, then choose Align to now.")
        }
        return switch lines.points.count {
        case 0: tr("Play until you hear a line. Tap that same line below, then choose Align to now.")
        case 1: tr("Timing is aligned. If it becomes early or late later, repeat this at another line.")
        default: tr("Timing and drift are corrected. Check playback, then save.")
        }
    }

    @ViewBuilder private var ready: some View {
        Text(hint).font(.system(size: 13)).lineSpacing(2).foregroundStyle(.white.opacity(0.7))
            .frame(height: 38, alignment: .topLeading).contentTransition(.opacity)
            .padding(.horizontal, 22).padding(.bottom, 10)
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.5))
            TextField("", text: Binding(get: { lines.query }, set: { lines.query = $0 }), prompt: Text(tr("Search a line by its words")).foregroundStyle(.white.opacity(0.45)))
                .textFieldStyle(.plain).font(.system(size: 14)).focused($typing)
            if !lines.query.isEmpty {
                Button { lines.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5)) }
                    .buttonStyle(.plain).help(tr("Clear search")).accessibilityLabel(tr("Clear search"))
            }
        }
        .padding(.horizontal, 13).frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 11).fill(.white.opacity(0.1)))
        .padding(.horizontal, 22).padding(.bottom, 14)
        .task { try? await Task.sleep(for: .milliseconds(80)); typing = true }
        LinesList(lines: lines)
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                SyncButton("−0.1") { lines.nudge(by: -0.1) }
                Text((lines.delta >= 0 ? "+" : "−") + String(format: "%.2f", abs(lines.delta)) + " s")
                    .font(.system(size: 16, weight: .semibold).monospacedDigit()).contentTransition(.numericText())
                    .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: lines.delta)
                    .frame(width: 84)
                SyncButton("+0.1") { lines.nudge(by: 0.1) }
                Spacer(minLength: 0)
                SyncButton(tr("Fix one section"), icon: "scissors", main: lines.bySection) { lines.toggleSection() }
            }
            .environment(\.layoutDirection, .leftToRight)
            if lines.isDirty {
                Button { lines.reset() } label: {
                    Label(lines.parts.isEmpty ? tr("Reset") : tr("{n} section fixes. Reset all", ["n": lines.parts.count]), systemImage: "arrow.counterclockwise")
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.7)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading).transition(.opacity)
            }
            if lines.failed {
                Text(tr("Couldn't save the synced subtitle. Try again.")).font(Typeface.small).foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading).transition(.opacity)
            }
            HStack(spacing: 10) {
                foot(lines.isPlaying ? tr("Pause") : tr("Play"), main: false) { lines.playPause() }
                foot(lines.saving ? tr("Saving...") : tr("Save"), main: true) { lines.save() }
                    .disabled(!lines.isDirty || lines.saving).opacity(lines.isDirty && !lines.saving ? 1 : 0.4)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
    }

    private func foot(_ title: String, main: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 42)
                .foregroundStyle(main ? .black : .white)
                .background(RoundedRectangle(cornerRadius: 13).fill(.white.opacity(main ? 0.95 : 0.12))).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct LinesList: View {
    let lines: LinesSync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let words = lines.words, range = lines.range
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(lines.cues.indices, id: \.self) { i in
                        LineRow(cue: lines.cues[i], words: words, isNow: lines.now == i, isLit: lines.lit == i,
                                isIn: range?.contains(i) ?? (lines.from == i), isFixed: lines.parts.contains { $0.lines.contains(i) },
                                point: lines.points.firstIndex { $0.line == lines.cues[i].start },
                                press: { lines.press(i) }, align: { lines.align(i); lines.lit = nil }, jump: { lines.seek(to: i) })
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
            }
            .onScrollPhaseChange { _, phase in if phase == .interacting || phase == .tracking { lines.following = false } }
            .onAppear { if let i = lines.now ?? nearest { reader.scrollTo(i, anchor: .center) } }
            .onChange(of: lines.now) { _, i in if let i, lines.following { go(reader, i) } }
            .onChange(of: lines.lit) { _, i in if let i, !lines.following { go(reader, i) } }
            .overlay(alignment: .bottom) {
                if !lines.following, words.isEmpty, let i = lines.now {
                    SyncButton(tr("Jump to now"), icon: "arrow.down", main: true) { lines.lit = nil; lines.following = true; go(reader, i) }
                        .shadow(color: .black.opacity(0.4), radius: 10, y: 4).padding(.bottom, 12).transition(.opacity)
                }
            }
            .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: lines.following)
            .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: lines.lit)
        }
        .background(alignment: .top) { edge }
        .background(alignment: .bottom) { edge }
    }

    /// Where the film is while nobody speaks.
    private var nearest: Int? { lines.moved.firstIndex { $0.start >= lines.position } }
    private var edge: some View { Rectangle().fill(.white.opacity(0.1)).frame(height: 1) }
    private func go(_ r: ScrollViewProxy, _ i: Int) { withAnimation(Motion.pick(Motion.liftOut, reduce: reduceMotion)) { r.scrollTo(i, anchor: .center) } }
}

private struct LineRow: View {
    let cue: SubCue
    let words: String
    let isNow, isLit, isIn, isFixed: Bool
    let point: Int?
    let press, align, jump: () -> Void
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(String(format: "%02d:%02d", Int(cue.start) / 60, Int(cue.start) % 60))
                    .font(.system(size: 12, weight: isNow ? .semibold : .regular).monospacedDigit()).foregroundStyle(.white.opacity(isNow ? 0.95 : 0.45))
                    .frame(width: 44, alignment: .leading)
                Text(marked).font(.system(size: 14.5, weight: isNow ? .medium : .regular)).lineSpacing(2)
                    .foregroundStyle(.white.opacity(isNow || isLit ? 1 : 0.7)).frame(maxWidth: .infinity, alignment: .leading)
                if let point { tag(point == 0 ? tr("Aligned") : tr("Drift fixed"), main: false).help(point == 0 ? tr("Aligned here") : tr("Drift fixed")) }
                if isNow { tag(tr("Now"), main: true) } else if isFixed { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.6)) }
            }
            if isLit {
                HStack(spacing: 8) {
                    SyncButton(tr("Align to now"), icon: "checkmark", main: true, action: align)
                    SyncButton(tr("Jump here"), icon: "play.fill", action: jump)
                }
                .padding(.leading, 58).transition(.opacity)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 11).fill(.white.opacity(isLit ? 0.14 : isNow ? 0.12 : isIn ? 0.1 : over ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onTapGesture(perform: press)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isNow || isLit ? [.isButton, .isSelected] : .isButton)
    }

    private func tag(_ s: String, main: Bool) -> some View {
        Text(s).font(.system(size: 10, weight: .bold)).lineLimit(1).fixedSize().foregroundStyle(main ? .black : .white)
            .padding(.horizontal, 8).frame(height: 18).background(Capsule().fill(.white.opacity(main ? 0.95 : 0.18)))
    }

    private var marked: AttributedString {
        var s = AttributedString(cue.text)
        guard !words.isEmpty else { return s }
        var from = s.startIndex
        while let r = s[from...].range(of: words, options: .caseInsensitive) {
            s[r].backgroundColor = .white.opacity(0.3)
            from = r.upperBound
        }
        return s
    }
}
