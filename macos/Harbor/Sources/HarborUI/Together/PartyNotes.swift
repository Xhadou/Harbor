import HarborKit
import SwiftUI

/// What a watch party says over the whole window, player included: someone started a film, asks
/// you over, wrote, or left (the released app's together-*-toast.tsx).
struct PartyNotes: View {
    let app: AppModel
    let party: Party
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            VStack(spacing: 10) {
                if let c = party.call { CallCard(party: party, call: c).id(c.id).transition(drop) }
                if !app.playerCovers, !app.center.isOpen {
                    if let o = party.offer {
                        NoteCard(art: o.film?.poster, title: tr("Rejoin watch party"), detail: o.film?.title ?? o.room, yes: tr("Rejoin"), accept: party.rejoin, dismiss: party.dismissOffer).transition(drop)
                    }
                    if let (name, s) = party.summons {
                        NoteCard(art: s.film?.poster, title: tr("{name} wants you here", ["name": name]), detail: s.film?.title ?? s.label ?? tr("a title"), yes: tr("Sure"),
                                 accept: { party.answerSummons(true) }, dismiss: { party.answerSummons(false) }).transition(drop)
                    }
                }
                if let p = party.gone {
                    HStack(spacing: 9) { PersonFace(person: p, size: 22); Text(tr("{name} left the room", ["name": p.name])).font(.system(size: 13, weight: .medium)) }
                        .foregroundStyle(.white).padding(.leading, 9).padding(.trailing, 15).frame(height: 38).darkGlass(in: .capsule).transition(drop)
                }
                ForEach(app.playerCovers ? [] : party.bubbles) { m in bubble(m).transition(drop) }
            }
            .padding(.top, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if let l = party.leaving { LeavingCard(party: party, leaving: l).transition(.opacity) }
        }
    }

    private var drop: AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -26)).combined(with: .scale(scale: 0.96, anchor: .top)) }

    private func bubble(_ m: RoomMessage) -> some View {
        let person = party.room.people.first { $0.id == m.from } ?? RoomPerson(id: m.from, name: m.name)
        return Button { party.panelOpen = true } label: {
            HStack(alignment: .top, spacing: 10) {
                PersonFace(person: person, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.name).font(Typeface.caption.weight(.semibold)).foregroundStyle(PersonFace.tint(person))
                    Text(m.text).font(.system(size: 13)).foregroundStyle(.white).lineLimit(3).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(11).frame(width: 320).darkGlass(in: .rect(cornerRadius: 16)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A film to follow someone into: joined by itself in four seconds, unless put away.
private struct CallCard: View {
    let party: Party
    let call: Party.Call
    @State private var full = false

    var body: some View {
        let i = call.invite, pick = i.guestPick
        NoteCard(art: i.background ?? i.film.poster, wide: true,
                 title: pick ? tr("Pick your source") : tr("{name} started watching", ["name": call.name]),
                 detail: [i.film.title ?? "", i.film.episode.map { tr("S{s} E{e}", ["s": $0.shown.season, "e": $0.shown.episode]) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
                 yes: pick ? tr("Choose") : tr("Join"), busy: call.opening, accept: party.acceptCall, dismiss: party.dismissCall)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { g in Rectangle().fill(.white.opacity(0.7)).frame(width: full ? g.size.width : 0, height: 2.5).frame(maxHeight: .infinity, alignment: .bottom) }
                    .opacity(call.opening ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .clipShape(.rect(cornerRadius: 18))
            .onAppear { withAnimation(.linear(duration: 4)) { full = true } }
    }
}

private struct NoteCard: View {
    let art: String?
    var wide = false
    let title: String
    let detail: String
    let yes: String
    var busy = false
    let accept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        let w: CGFloat = wide ? 92 : 38, h: CGFloat = wide ? 52 : 54
        HStack(spacing: 13) {
            if let art { RemoteImage(art, width: w, height: h).frame(width: w, height: h).background(.white.opacity(0.1)).clipShape(.rect(cornerRadius: 8)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typeface.small).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                Text(detail).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: accept) {
                ZStack {
                    Text(yes).opacity(busy ? 0 : 1)
                    if busy { ProgressView().controlSize(.small).tint(.black).environment(\.colorScheme, .light) }
                }
                .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).frame(height: 32).foregroundStyle(.black).background(Capsule().fill(.white)).contentShape(Capsule())
            }
            .buttonStyle(.plain).disabled(busy)
            IconChip(icon: "xmark", label: tr("Dismiss"), action: dismiss)
        }
        .padding(11)
        .frame(width: 440)
        .darkGlass(in: .rect(cornerRadius: 18))
        .contentShape(Rectangle())
        .onTapGesture {}
    }
}

/// The host is out of the film: along, or go on here.
private struct LeavingCard: View {
    let party: Party
    let leaving: Party.Leaving
    @State private var always = false
    @State private var keys = CardKeys()

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(spacing: 0) {
                Text(tr("{name} left the video", ["name": leaving.name])).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                Text(tr("Follow them out?")).font(.system(size: 22, weight: .bold)).padding(.top, 6)
                Text(leaving.others ? tr("You'll stay in the room either way. Keep watching with the others, or step out of the player.") : tr("You'll stay in the room either way. Keep watching alone, or step out of the player."))
                    .font(.system(size: 14)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                Toggle(tr("Remember my choice"), isOn: $always).toggleStyle(.checkbox).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.top, 18)
                HStack(spacing: 12) {
                    Button { party.answerLeaving(out: true, always: always) } label: { face(tr("Leave the video"), bright: false) }
                    Button { party.answerLeaving(out: false, always: always) } label: { face(tr("Keep watching"), bright: true) }
                }
                .buttonStyle(.plain).font(.system(size: 15, weight: .semibold)).padding(.top, 22)
            }
            .foregroundStyle(Theme.ink)
            .padding(28).frame(width: 420)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.surface))
            .shadow(color: .black.opacity(0.5), radius: 40, y: 16)
        }
        .onAppear { keys.start(yes: { party.answerLeaving(out: false, always: always) }, no: { party.answerLeaving(out: false, always: always) }) }
        .onDisappear { keys.stop() }
    }

    private func face(_ title: String, bright: Bool) -> some View {
        Text(title).lineLimit(1).frame(maxWidth: .infinity).frame(height: 44).foregroundStyle(bright ? .black : Theme.ink)
            .background(RoundedRectangle(cornerRadius: 11).fill(bright ? Theme.ink : Theme.raised)).contentShape(Rectangle())
    }
}
