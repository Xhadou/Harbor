import HarborKit
import SwiftUI

/// Three questions any adult can answer, before adult addons are shown (age-gate-modal.tsx).
struct AgeCheck: View {
    let model: AppModel
    let desk: AddonDesk
    @State private var questions = Array(AgeQuestion.all.shuffled().prefix(3))
    @State private var picks: [Int?] = [nil, nil, nil]
    @State private var wrong = false
    @State private var passed = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).onTapGesture { if !passed { close() } }
            VStack(alignment: .leading, spacing: 22) {
                if passed {
                    VStack(spacing: 14) {
                        Image(systemName: "checkmark").font(.system(size: 26, weight: .semibold)).frame(width: 64, height: 64).background(Theme.fill, in: .circle)
                        Text(tr("You're verified")).font(.system(size: 18, weight: .bold))
                    }
                    .foregroundStyle(Theme.ink).frame(maxWidth: .infinity).padding(.vertical, 40).transition(.opacity)
                } else {
                    asking.transition(.opacity)
                }
            }
            .padding(28).frame(width: 560)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
            .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
        }
        .animation(Motion.pick(Motion.open, reduce: model.reduceMotion), value: passed)
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }
        .onKeyPress(.escape) { close(); return .handled }
    }

    private var asking: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Quick age check")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                Text(tr("A quick age check before adult add-ons unlock. Answer three everyday questions any adult would know, and you're in."))
                    .font(Typeface.body).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 20) {
                ForEach(Array(questions.enumerated()), id: \.element.words) { i, q in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(i + 1)  \(tr(q.words))").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                            ForEach(Array(q.options.enumerated()), id: \.offset) { o, words in option(i, o, words) }
                        }
                    }
                }
            }
            .id(questions.first?.words).transition(.opacity)
            HStack(spacing: 10) {
                Text(tr("That's not it. Try a fresh round in a moment.")).font(Typeface.body).foregroundStyle(Theme.danger).opacity(wrong ? 1 : 0)
                Spacer()
                Button(tr("Cancel"), action: close).buttonStyle(PillButton(large: true))
                Button(tr("Continue"), action: go).buttonStyle(PillButton(on: true, large: true)).disabled(picks.contains(nil) || wrong).opacity(picks.contains(nil) ? 0.45 : 1).keyboardShortcut(.defaultAction)
            }
        }
        .animation(Motion.quick, value: wrong)
    }

    private func option(_ i: Int, _ o: Int, _ words: String) -> some View {
        let on = picks[i] == o, bad = wrong && on && o != questions[i].right
        return Button { if !wrong { withAnimation(Motion.quick) { picks[i] = o } } } label: {
            Text(tr(words)).font(Typeface.body).foregroundStyle(bad ? Theme.danger : on ? .black : Theme.ink).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 4)
                .background(on && !bad ? Theme.ink : Theme.fillWell, in: .rect(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func close() { desk.asksAge = false }

    private func go() {
        guard zip(picks, questions).allSatisfy({ $0 == $1.right }) else {
            wrong = true
            Task {
                try? await Task.sleep(for: .milliseconds(1400))
                withAnimation(Motion.quick) { questions = Array(AgeQuestion.all.shuffled().prefix(3)); picks = [nil, nil, nil]; wrong = false }
            }
            return
        }
        passed = true
        model.change("showAdultAddons", true)
        desk.restart()
        Task { try? await Task.sleep(for: .milliseconds(1700)); close() }
    }
}
