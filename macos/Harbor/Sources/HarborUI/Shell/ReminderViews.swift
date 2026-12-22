import HarborKit
import SwiftUI

/// "Remind me" on a show's page (reminder-button.tsx).
struct ReminderButton: View {
    let model: AppModel
    let id: CardID
    let nav: CardNav
    let title: TitleRef
    @State private var open = false

    var body: some View {
        let on = model.extras.reminders.all[title.id] != nil
        let _ = nav.pressing(id) { open.toggle() }
        Button { open.toggle() } label: {
            Image(systemName: on ? "alarm.fill" : "alarm")
                .font(.system(size: 14.5, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 38, height: 38).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .glassEffect(.regular.interactive(), in: .circle)
        .lift(nav.lit(id).on, width: 80)
        .onHover { nav.hover(id, $0) }
        .animation(Motion.quick, value: on)
        .help(on ? tr("Reminder on") : tr("Remind me"))
        .accessibilityLabel(on ? tr("Edit reminder") : tr("Set reminder"))
        .popover(isPresented: $open, arrowEdge: .bottom) { ReminderForm(desk: model.extras.reminders, title: title) { open = false } }
        .id(id.key)
    }
}

private struct ReminderForm: View {
    let desk: ReminderDesk
    let close: () -> Void
    @State private var draft: Reminder
    private let was: Bool

    init(desk: ReminderDesk, title: TitleRef, close: @escaping () -> Void) {
        self.desk = desk; self.close = close
        let held = desk.all[title.id]
        was = held != nil
        _draft = State(initialValue: held ?? Reminder(id: title.id, name: title.name, poster: title.poster))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(tr("Remind me about")).font(.system(size: 15, weight: .semibold))
                Spacer()
                if was { Button(tr("Remove"), role: .destructive) { desk.remove(draft.id); close() }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.danger) }
            }
            choice(tr("New episodes"), tr("When a new episode airs"), $draft.episodes)
            choice(tr("New seasons"), tr("When a new season premieres"), $draft.seasons)
            HStack {
                Text(tr("Tone")).font(Typeface.body)
                Spacer()
                PillPicker([(Reminder.Tone.chime, tr("Chime")), (.pulse, tr("Pulse")), (.silent, tr("Silent"))], value: Binding(get: { draft.tone }, set: { draft.tone = $0; desk.play($0) }))
            }
            Button { desk.set(draft); close() } label: { Text(was ? tr("Save changes") : tr("Set reminder")).frame(maxWidth: .infinity) }
                .buttonStyle(PillButton(on: true, large: true))
                .disabled(!draft.episodes && !draft.seasons)
                .opacity(draft.episodes || draft.seasons ? 1 : 0.4)
                .animation(Motion.quick, value: draft)
                .keyboardShortcut(.defaultAction)
            Text(tr("Harbor checks a few times a day while it's open and lets you know here.")).font(Typeface.small).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.ink)
        .padding(18).frame(width: 340)
        .preferredColorScheme(.dark)
    }

    private func choice(_ name: String, _ about: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Typeface.body)
                Text(about).font(Typeface.small).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(InkToggleStyle())
    }
}

/// Every reminder the profile has, on the Calendar (reminders-manager.tsx).
struct RemindersMenu: View {
    let model: AppModel
    @State private var open = false

    var body: some View {
        let desk = model.extras.reminders
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "alarm").font(.system(size: 13, weight: .semibold))
                if !desk.all.isEmpty { Text("\(desk.all.count)").monospacedDigit().contentTransition(.numericText()) }
            }
        }
        .buttonStyle(PillButton(large: true))
        .animation(Motion.quick, value: desk.all.count)
        .help(tr("Reminders")).accessibilityLabel(tr("Reminders"))
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Reminders")).font(.system(size: 15, weight: .semibold)).padding(.horizontal, 8)
                if desk.all.isEmpty {
                    Text(tr("No reminders yet. Use the clock on a show's page to get told about new episodes and seasons."))
                        .font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8).transition(.opacity)
                } else {
                    ScrollView {
                        VStack(spacing: 2) { ForEach(desk.list) { r in ReminderLine(reminder: r, remove: { withAnimation(Motion.quick) { desk.remove(r.id) } }) { open = false; model.nextFrame { model.open(TitleRef(id: r.id, type: "series", name: r.name, poster: r.poster)) } }.transition(.opacity) } }
                    }
                    .frame(maxHeight: 340).fixedSize(horizontal: false, vertical: desk.all.count < 7)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(12).padding(.top, 4).frame(width: 340)
            .animation(Motion.quick, value: desk.all.count)
            .preferredColorScheme(.dark)
        }
    }
}

private struct ReminderLine: View {
    let reminder: Reminder
    let remove: () -> Void
    let open: () -> Void
    @State private var over = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    ZStack {
                        Theme.fillWell
                        if let art = reminder.poster { RemoteImage(art, width: 36, height: 54) } else { Image(systemName: "alarm").font(.system(size: 14)).foregroundStyle(Theme.inkSubtle) }
                    }
                    .frame(width: 36, height: 54).clipShape(.rect(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reminder.name).font(Typeface.body.weight(.medium)).lineLimit(1)
                        Text(about).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            Button(action: remove) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 26, height: 26).contentShape(Circle()) }
                .foregroundStyle(Theme.inkMuted)
                .help(tr("Remove reminder")).accessibilityLabel(tr("Remove reminder"))
        }
        .buttonStyle(.plain)
        .padding(8)
        .background(over ? Theme.fillWell : .clear, in: .rect(cornerRadius: 10))
        .animation(Motion.quick, value: over)
        .onHover { over = $0 }
    }

    private var about: String {
        let what = [reminder.episodes ? tr("Episodes") : nil, reminder.seasons ? tr("Seasons") : nil].compactMap { $0 }.joined(separator: " + ")
        let tone = switch reminder.tone { case .chime: tr("Chime"); case .pulse: tr("Pulse"); case .silent: tr("Silent") }
        return "\(what) · \(tone)"
    }
}
