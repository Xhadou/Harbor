import Foundation
import HarborKit

/// Says that an event is about to begin: through Notification Center, and to Discord or Telegram
/// where the viewer set those up (sports-reminder-loop.tsx). No address is kept with a reminder.
@MainActor
struct SportsBell {
    let app: AppModel
    let stores: SportsStores

    /// Those set up in the profile's settings, by their names in a reminder.
    static func destinations(_ app: AppModel) -> [String] { ["discord", "telegram"].filter { address($0, app) != nil } }

    private static func address(_ channel: String, _ app: AppModel) -> String? {
        app.settings?["webhooks"]?.object?["\(channel)Url"]?.string.flatMap { $0.hasPrefix("http") ? $0 : nil }
    }

    func ring(_ keep: ([SportsReminder]) -> Void) async {
        for r in stores.reminders() {
            let now = nowMs()
            if r.isDueHere(now) {
                let min = max(0, (r.startMs - now + 59_999) / 60_000)
                let words = min == 0 ? tr("Starting now") : tr("Starts in {n} minutes", ["n": min])
                app.notices.tell(r.name, words, about: SharedTitle(type: "sports", id: r.id))
                if app.inView { app.say("\(r.name): \(words)", "alarm") }
                change(r, keep) { $0.shownAt = now }
            }
            for channel in r.due(now) {
                guard let url = Self.address(channel, app) else { continue }
                change(r, keep) { $0.attempted[channel] = now }
                let sent = await send(r, channel, url, now)
                change(r, keep) {
                    $0.failed.removeAll { $0 == channel }
                    if sent { $0.sent[channel] = nowMs() } else { $0.failed.append(channel) }
                }
            }
        }
    }

    /// To what is kept now: the viewer may have changed or cancelled it meanwhile.
    private func change(_ r: SportsReminder, _ keep: ([SportsReminder]) -> Void, _ edit: (inout SportsReminder) -> Void) {
        var list = stores.reminders()
        guard let i = list.firstIndex(where: { $0.id == r.id }), list[i].startMs == r.startMs else { return }
        edit(&list[i])
        keep(list)
    }

    private func send(_ r: SportsReminder, _ channel: String, _ url: String, _ now: Int) async -> Bool {
        let text = r.message(now: now, locale: Locale(identifier: Words.current.language))
        var body: JSON.Object
        if channel == "discord" { body = ["username": "Harbor", "content": .string(text)] } else {
            let chat = URLComponents(string: url)?.queryItems?.first { $0.name == "chat_id" }?.value ?? ""
            body = ["chat_id": .string(chat), "text": .string(text.replacing(/[_*`\[]/) { "\\" + $0.output }), "parse_mode": "Markdown", "disable_web_page_preview": true]
        }
        var q = HTTPRequest("POST", url)
        q.headers["Content-Type"] = "application/json"
        q.body = JSON.object(body).data
        return ((try? await app.outside.send(q))?.status).map { (200..<300).contains($0) } ?? false
    }
}
