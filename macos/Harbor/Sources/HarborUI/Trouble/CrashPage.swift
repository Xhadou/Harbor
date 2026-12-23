import HarborKit
import SwiftUI

/// The last run ended in a crash (components/error-view.tsx): what is known of it, and a report for
/// whoever wants to send one. Nothing leaves this Mac before that button is pressed.
struct CrashPage: View {
    let model: AppModel
    let crash: CrashReport
    @State private var open = false
    @State private var copied = false
    @State private var lit: Int?
    @State private var keys = CardKeys()
    @Environment(\.windowWidth) private var width
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var desk: TroubleDesk { .shared }

    var body: some View {
        let beside = width >= 1024
        ZStack(alignment: .topLeading) {
            Theme.canvas.ignoresSafeArea()
            if beside {
                HStack(spacing: 0) {
                    art.frame(width: width * 0.46).offset(x: -width * 0.03)
                    Spacer(minLength: 0)
                    words(large: true).frame(maxWidth: 560, alignment: .leading).padding(.horizontal, 32).padding(.trailing, width * 0.06)
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        art.frame(maxWidth: 400).frame(maxWidth: .infinity)
                        words(large: false)
                    }
                    .frame(maxWidth: 560).padding(.horizontal, 28).padding(.top, 84).padding(.bottom, 40)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 10) {
                HarborMark(size: 30)
                Text(verbatim: "Harbor").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .padding(.leading, 92).padding(.top, 13).ignoresSafeArea()
            .accessibilityHidden(true)
        }
        .onAppear { keys.start(yes: press, no: away, step: step) }
        .onDisappear { keys.stop() }
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder private var art: some View {
        if let i = BundledArt.image("snip404.svg") { Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).accessibilityHidden(true) }
    }

    // MARK: Words

    private func words(large: Bool) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(tr("Oops..")).font(.system(size: large ? 104 : 72, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.5)
            Text(tr(TroubleDesk.crashWords)).font(Typeface.lead).foregroundStyle(Theme.inkMuted).lineSpacing(4).frame(maxWidth: 460, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            detail
            HStack(spacing: 10) {
                Button(action: away) { Label(tr("Take me back"), systemImage: "arrow.backward") }.buttonStyle(PillButton(on: true, large: true, lit: lit == 2))
                Button { desk.sendCrash(model) } label: { Label(sendWords, systemImage: sent == nil ? "ladybug" : "checkmark").contentTransition(.opacity) }
                    .buttonStyle(PillButton(large: true, lit: lit == 3)).disabled(sent != nil || desk.sending == .going)
                Button(action: again) { Image(systemName: "arrow.clockwise") }.buttonStyle(PillButton(large: true, lit: lit == 4)).help(tr("Reload")).accessibilityLabel(tr("Reload"))
            }
            foot.font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
        }
    }

    private var sent: String? { if case .sent(let id) = desk.sending { id } else { nil } }

    private var sendWords: String {
        switch desk.sending {
        case .no: tr("Submit report")
        case .going: tr("Sending…")
        case .sent: tr("Report sent")
        case .failed: tr("Try again")
        }
    }

    private var foot: Text {
        switch desk.sending {
        case .sent(let id): Text(tr("Thanks. Tracked as {id}.", ["id": id]))
        case .failed(let why): Text(tr("Could not send: {message}", ["message": why])).foregroundStyle(Theme.danger)
        default: Text(tr("Sends the context above straight to the Harbor team. No keys or library data."))
        }
    }

    // MARK: Technical detail

    private var detail: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.forward").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0))
                    Text(tr("Technical detail"))
                }
            }
            .buttonStyle(QuietButtonStyle()).foregroundStyle(lit == 0 ? Theme.ink : Theme.inkMuted)
            .accessibilityAddTraits(open ? .isSelected : [])
            if open {
                ScrollView {
                    Text(report).font(.system(size: 12, design: .monospaced)).lineSpacing(4).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16).padding(.trailing, 34)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 260)
                .background(Theme.surface, in: .rect(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    SettingIcon(symbol: copied ? "checkmark" : "doc.on.doc", label: copied ? tr("Copied") : tr("Copy to clipboard"), action: copy).environment(\.keyLit, lit == 1).padding(8)
                }
                .transition(.opacity)
            }
        }
    }

    /// The same as what is sent.
    private var report: String {
        let about = TroubleDesk.about(model)
        return [
            tr("Code: {code}", ["code": "NativePanic"]), tr("Title: {title}", ["title": tr(TroubleDesk.crashTitle)]), tr("Message: {message}", ["message": tr(TroubleDesk.crashWords)]),
            "", tr("Detail:"), crash.detail, "",
            tr("Time: {time}", ["time": isoOf(Int(desk.crashTime.timeIntervalSince1970 * 1000))]), tr("Version: {version}", ["version": about.version]),
            tr("Platform: {platform}", ["platform": "macOS \(about.osVersion)"]), tr("User-Agent: {agent}", ["agent": about.agent]),
        ].joined(separator: "\n")
    }

    private func copy() {
        Clipboard.copy(report)
        withAnimation(Motion.quick) { copied = true }
        Task { try? await Task.sleep(for: .milliseconds(1600)); withAnimation(Motion.quick) { copied = false } }
    }

    // MARK: Keys

    private func toggle() { withAnimation(reduceMotion ? Motion.reduced : Motion.open) { open.toggle() } }
    private func away() { desk.putAwayCrash(reduce: reduceMotion) }
    private func again() { away(); model.startAgain() }

    private func step(_ by: Int) {
        let all = open ? [0, 1, 2, 3, 4] : [0, 2, 3, 4]
        let i = lit.flatMap(all.firstIndex) ?? (by > 0 ? 0 : 1)
        withAnimation(Motion.quick) { lit = all[min(max(lit == nil ? i : i + by, 0), all.count - 1)] }
    }

    private func press() {
        switch lit {
        case 0: toggle()
        case 1: copy()
        case 3: desk.sendCrash(model)
        case 4: again()
        default: away()
        }
    }
}
