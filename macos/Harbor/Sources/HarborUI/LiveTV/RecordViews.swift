import AppKit
import HarborKit
import SwiftUI

/// The record button of the player: red while this channel is being recorded.
struct RecordButton: View {
    let seat: LiveSeat
    let label: String

    var body: some View {
        let r = seat.recorder.of(seat.channel.id), on = r?.state == .recording
        let label = on ? tr("Recording · {pct}% · {remaining} · click to manage", ["pct": "\(Int((r!.share * 100).rounded()))", "remaining": Self.left(r!.left)]) : label
        Button { seat.toggleRecording() } label: {
            Image(systemName: on ? "record.circle.fill" : "record.circle").font(.system(size: 18, weight: .medium)).foregroundStyle(on ? Theme.danger : .white).contentTransition(.symbolEffect(.replace))
                .background {
                    if on, let r {
                        ZStack {
                            Circle().stroke(.white.opacity(0.18), lineWidth: 2)
                            Circle().trim(from: 0, to: r.share).stroke(Theme.danger, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
                        }
                        .frame(width: 32, height: 32)
                        .animation(.linear(duration: 1), value: r.share)
                        .transition(.opacity)
                    }
                }
        }
        .buttonStyle(BarButton(lit: seat.recording)).help(label).accessibilityLabel(on ? tr("Manage recording") : label)
    }

    private static func left(_ s: Int) -> String { s < 60 ? tr("{s}s left", ["s": "\(s)"]) : LiveWords.left(s * 1000, 0) ?? "" }
}

/// Over the picture: what to record and where to, or how the recording is doing (dvr-modal).
struct RecordSheet: View {
    let seat: LiveSeat
    let recorder: Recorder

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).contentShape(Rectangle()).onTapGesture { seat.recording = false }
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    ChannelLogo(channel: seat.channel, width: 64, height: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Record from live TV")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                        Text(verbatim: seat.channel.name).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button { seat.recording = false } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }.buttonStyle(PillButton()).accessibilityLabel(tr("Close"))
                }
                if let r = recorder.of(seat.channel.id), r.state != .failed { RecordingState(r: r, recorder: recorder) } else { RecordForm(seat: seat, recorder: recorder) }
            }
            .padding(26)
            .frame(width: 500)
            .background(Theme.surface, in: .rect(cornerRadius: 22))
            .shadow(color: .black.opacity(0.5), radius: 40, y: 16)
        }
    }
}

private struct RecordForm: View {
    let seat: LiveSeat
    let recorder: Recorder
    @State private var kind = RecordingPlan.Kind.custom
    @State private var choices: [RecordingPlan.Choice] = []
    @State private var minutes = 60
    @State private var name = ""
    @State private var folder = URL(filePath: "/")
    @State private var why: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("What to record")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                ForEach(choices) { row($0) }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Save to")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                HStack(spacing: 8) {
                    Text(verbatim: (folder.path as NSString).abbreviatingWithTildeInPath).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(1).truncationMode(.head)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 36).background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
                    Button(tr("Browse"), action: browse).buttonStyle(PillButton(large: true))
                }
                TextField(tr("Filename"), text: $name).textFieldStyle(.plain).font(Typeface.body).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12).frame(height: 36).background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
            }
            HStack {
                Text(verbatim: why ?? tr("Saved as .ts (works in mpv, VLC, ffmpeg)")).font(Typeface.small).foregroundStyle(why == nil ? Theme.inkSubtle : Theme.danger).lineLimit(2)
                Spacer(minLength: 12)
                Button { start() } label: { Label(tr("Start recording"), systemImage: "record.circle") }.buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            let now = nowMs(), on = seat.live.guide?.now(seat.channel, now)
            choices = RecordingPlan.choices(current: on?.current, next: on?.next, nowMs: now)
            kind = choices.first?.kind ?? .custom
            name = RecordingPlan.fileName(channel: seat.channel.name, programme: on?.current?.title, at: Date())
            folder = recorder.folder
        }
    }

    private func row(_ c: RecordingPlan.Choice) -> some View {
        let on = kind == c.kind
        return Button { withAnimation(Motion.quick) { kind = c.kind } } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 15)).foregroundStyle(on ? Theme.ink : Theme.inkSubtle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title(c)).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink)
                    Text(verbatim: caption(c)).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if c.kind == .custom, on {
                    Stepper(value: $minutes, in: RecordingPlan.minutes, step: 5) { Text(verbatim: RecordingPlan.length(minutes * 60)).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.ink) }.transition(.opacity)
                }
            }
            .padding(.horizontal, 12).frame(height: 50)
            .background(on ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func title(_ c: RecordingPlan.Choice) -> String {
        switch c.kind {
        case .current: tr("This show: {title}", ["title": c.named ?? ""])
        case .currentNext: tr("This and next: + {title}", ["title": c.named ?? ""])
        case .next: tr("Just the next show: {title}", ["title": c.named ?? ""])
        case .custom: tr("Custom length")
        }
    }

    private func caption(_ c: RecordingPlan.Choice) -> String {
        guard let end = c.endMs else { return tr("Set how many minutes to record") }
        if let start = c.startMs { return tr("{start} to {end} · {dur}", ["start": LiveWords.clock(start), "end": LiveWords.clock(end), "dur": RecordingPlan.length(c.length)]) }
        return tr("Until {time} · {dur}", ["time": LiveWords.clock(end), "dur": RecordingPlan.length(c.length)])
    }

    private func browse() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = folder
        p.begin { answer in
            guard answer == .OK, let url = p.url else { return }
            MainActor.assumeIsolated { folder = url; recorder.use(folder: url) }
        }
    }

    private func start() {
        let c = choices.first { $0.kind == kind }
        why = recorder.start(seat.channel, name: name.trimmingCharacters(in: .whitespaces).isEmpty ? seat.channel.name : name, programme: c?.title,
                             seconds: kind == .custom ? minutes * 60 : c?.seconds ?? 3600)
        if why == nil { seat.recording = false }
    }
}

/// How far a recording is, where it goes, and its end.
private struct RecordingState: View {
    let r: Recording
    let recorder: Recorder

    var body: some View {
        let running = r.state == .recording
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Circle().fill(running ? Theme.danger : Theme.inkSubtle).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(running ? tr("Recording now") : tr("Recording finished")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    Text(verbatim: r.programme ?? r.channel).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                }
                Spacer(minLength: 0)
                if running { Text(verbatim: clockText(Double(r.left))).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkMuted) }
            }
            if running { OnBar(done: r.share, height: 5).clipShape(.capsule) }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow { Text(tr("Size")).foregroundStyle(Theme.inkSubtle); Text(verbatim: r.bytes.formatted(.byteCount(style: .file))).monospacedDigit().foregroundStyle(Theme.inkMuted) }
                GridRow { Text(tr("File")).foregroundStyle(Theme.inkSubtle); Text(verbatim: (r.file.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(Theme.inkMuted).lineLimit(1).truncationMode(.middle) }
            }
            .font(Typeface.body)
            HStack(spacing: 10) {
                Spacer()
                Button(tr("Show in folder")) { recorder.reveal(r) }.buttonStyle(PillButton(large: true))
                if running { Button(tr("Stop recording")) { recorder.stop(r.id) }.buttonStyle(PillButton(on: true, large: true)) }
                else { Button(tr("Record")) { recorder.dismiss(r.id) }.buttonStyle(PillButton(on: true, large: true)) }
            }
        }
    }
}

/// What is being recorded, from anywhere in the app (recording-pill.tsx).
struct RecordingPill: View {
    let recorder: Recorder
    @State private var open = false

    var body: some View {
        ZStack {
            if !recorder.all.isEmpty {
                let running = recorder.active
                Button { open.toggle() } label: {
                    HStack(spacing: 8) {
                        Circle().fill(running.isEmpty ? Theme.inkSubtle : Theme.danger).frame(width: 8, height: 8)
                        Text(running.isEmpty ? tr("Done") : tr("Rec")).fontWeight(.semibold)
                        if running.count > 1 { Text(verbatim: "\(running.count)").monospacedDigit().foregroundStyle(Theme.inkMuted) }
                        else if let r = running.first { Text(verbatim: "\(Int(r.share * 100))%").monospacedDigit().foregroundStyle(Theme.inkMuted) }
                    }
                    .font(.system(size: 13)).foregroundStyle(Theme.ink).padding(.horizontal, 16).frame(height: 36).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel(tr("Recordings"))
                .panelPopover(isPresented: $open) { list }
                .transition(.opacity.combined(with: .offset(y: 12)))
            }
        }
        .padding(24)
        .animation(Motion.quick, value: recorder.all.isEmpty)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Recordings")).font(Typeface.heading).foregroundStyle(Theme.ink)
            ForEach(recorder.all.sorted { ($0.state == .recording ? 0 : 1, $1.started) < ($1.state == .recording ? 0 : 1, $0.started) }) { r in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: r.programme ?? r.channel).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text(verbatim: r.state == .failed ? tr("Recording failed") : r.channel).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(verbatim: r.state == .recording ? clockText(Double(r.left)) : r.bytes.formatted(.byteCount(style: .file))).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                    }
                    if r.state == .recording { OnBar(done: r.share).clipShape(.capsule) }
                    HStack(spacing: 8) {
                        if r.state == .recording { Button(tr("Stop recording")) { recorder.stop(r.id) } } else { Button(tr("Dismiss")) { recorder.dismiss(r.id) } }
                        if r.bytes > 0 { Button(tr("Show in folder")) { recorder.reveal(r) } }
                    }
                    .buttonStyle(PillButton())
                }
                .padding(12).background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
            }
        }
        .padding(18)
        .frame(width: 340)
    }
}
