import Foundation
import UserNotifications
import UIKit

/// Kalendář z PC -> místní upozornění v iPhonu. Naplánují se dopředu, takže zazní, i když je appka
/// zavřená nebo PC vypnuté. Připomínka ("řekni mi v 19:25…") přesně v čas, událost čtvrt hodiny předem.
final class ForegroundNotifications: NSObject, UNUserNotificationCenterDelegate {
    // i když je appka otevřená, upozornění se ukáže a zazvoní
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    // ťuknutí na upozornění s akcí (navigace) -> otevřít Waze
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) {
            DispatchQueue.main.async { UIApplication.shared.open(url) }
        }
        completionHandler()
    }
}

enum Reminders {
    private static let prefix = "atlas-"
    private static let delegate = ForegroundNotifications()

    static func requestPermission() {
        UNUserNotificationCenter.current().delegate = delegate
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func notifyAction(url: URL, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.userInfo = ["url": url.absoluteString]
        let req = UNNotificationRequest(identifier: "akce-\(UUID().uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    static func sync() async {
        guard Settings.shared.configured, let events = try? await AtlasClient.calendar() else { return }
        await schedule(events)
    }

    static func schedule(_ events: [CalendarEvent]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })

        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.dateFormat = "yyyy-MM-dd HH:mm"
        let now = Date()

        for ev in events {
            guard let cas = ev.cas, !cas.isEmpty, let start = parse.date(from: "\(ev.datum) \(cas)") else { continue }
            let reminder = ev.pripominka == true || ev.co.lowercased().hasPrefix("připom")
            let fire = reminder ? start : start.addingTimeInterval(-15 * 60)
            guard fire > now else { continue }

            let content = UNMutableNotificationContent()
            let what = ev.co.replacingOccurrences(of: "Připomínka: ", with: "")
            var extra: [String] = []
            if let s = ev.s_kym, !s.isEmpty { extra.append("s \(s)") }
            if let k = ev.kde, !k.isEmpty { extra.append(k) }
            content.title = reminder ? "Atlas · \(cas)" : "Za 15 minut · \(cas)"
            content.body = ([what] + extra).joined(separator: ", ")
            if let p = ev.poznamka, !p.isEmpty { content.body += "\n\(p)" }
            content.sound = .default
            content.interruptionLevel = .active

            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: prefix + ev.id, content: content, trigger: trigger))
        }
    }
}
