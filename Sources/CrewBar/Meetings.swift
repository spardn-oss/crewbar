import EventKit
import AppKit

/// Your next meeting from the Mac's Calendar: Pip brings it 10 minutes before, and again
/// at 1 minute, with Open going straight to the call link (Teams, Meet, Zoom, Webex).
/// Off unless `"meetings": true`; macOS asks once for Calendar access.
final class Meetings {
    var onSoon: ((MessengerView.News) -> Void)?
    private let store = EKEventStore()
    private var timer: Timer?
    private var told: [String: Int] = [:]   // event occurrence → the last heads-up given (10 or 1)

    func start() {
        let go: (Bool, Error?) -> Void = { [weak self] ok, _ in
            guard ok else { return }
            DispatchQueue.main.async {
                // A meeting added or moved in Calendar shows up on the next check.
                NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: self?.store, queue: .main) { [weak self] _ in self?.store.reset() }
                self?.check()
                self?.timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.check() }
            }
        }
        if #available(macOS 14, *) { store.requestFullAccessToEvents(completion: go) }
        else { store.requestAccess(to: .event, completion: go) }
    }

    private func check(now: Date = Date()) {
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-60), end: now.addingTimeInterval(11 * 60), calendars: nil)
        for e in store.events(matching: pred) where !e.isAllDay && e.status != .canceled && !Self.declined(e) {
            // Repeats of one meeting share an identifier, so the start time tells occurrences apart.
            guard let eid = e.eventIdentifier, case let id = eid + "@\(Int(e.startDate.timeIntervalSince1970))", let stage = Self.stage(start: e.startDate, now: now), told[id] != stage else { continue }
            told[id] = stage
            let mins = Int((e.startDate.timeIntervalSince(now) / 60).rounded(.up))
            let link = Self.link(url: e.url, text: [e.location, e.notes].compactMap { $0 }.joined(separator: " "))
            onSoon?(.init(bundleID: "com.apple.iCal", name: e.title ?? "Meeting", added: 0, dot: false,
                          big: mins <= 0 ? "now" : "\(mins) min", line: link == nil ? "starts soon" : "tap Open to join", link: link))
        }
        // Forget occurrences that have started (their key ends in the start time).
        told = told.filter { k, _ in (k.split(separator: "@").last.flatMap { Double($0) }).map { $0 > now.timeIntervalSince1970 - 120 } ?? false }
    }

    /// Which heads-up a meeting is due: 10 (within 10 min), 1 (within 1 min), or none.
    static func stage(start: Date, now: Date) -> Int? {
        let left = start.timeIntervalSince(now)
        if left < -60 || left > 600 { return nil }
        return left <= 60 ? 1 : 10
    }

    static func declined(_ e: EKEvent) -> Bool {
        e.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } == true
    }

    /// The call link: an https Teams / Meet / Zoom / Webex link from the event's URL, location or notes.
    /// Nothing else, so an invite can't make Open launch some other site or app.
    static func link(url: URL?, text: String) -> URL? {
        func known(_ u: URL) -> Bool {
            guard u.scheme == "https", let h = u.host?.lowercased() else { return false }
            return ["teams.microsoft.com", "teams.live.com", "meet.google.com", "zoom.us", "webex.com"].contains { h == $0 || h.hasSuffix("." + $0) }
        }
        if let u = url, known(u) { return u }
        let words = text.split(whereSeparator: { $0.isWhitespace || $0 == "<" || $0 == ">" || $0 == "\"" })
        return words.lazy.compactMap { URL(string: String($0)) }.first(where: known)
    }
}
