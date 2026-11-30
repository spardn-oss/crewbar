import Foundation
import Security
import os

private let log = Logger(subsystem: "dev.crewbar", category: "usage")

/// Live plan limits, as a fallback for when no terminal `claude` session has
/// reported them through the status line (the documented source).
///
/// This asks the same usage endpoint Claude Code's `/usage` uses
/// (`api.anthropic.com/api/oauth/usage`, undocumented), signed in with the
/// Claude Code login that's already in the Keychain. It is read-only and
/// careful: the token is never refreshed, saved or logged; it's asked for at
/// most every 5 minutes, and it backs off when the server says "too many".
/// Off unless `"liveUsage": true` is set in config.json.
final class UsageAPI {
    enum Outcome {
        case limits(PlanLimits)
        case notSignedIn      // no Claude Code login on this Mac
        case denied           // you declined the Keychain dialog
        case expired          // login expired: Claude Code refreshes it next time it runs
        case rateLimited
        case failed
    }

    static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    static let minInterval: TimeInterval = 5 * 60   // the endpoint rate-limits faster polling
    private(set) var lastOutcome: Outcome?
    private var nextAllowed = Date.distantPast
    private var lastTry = Date.distantPast
    private var backoff: TimeInterval = minInterval
    private var inFlight = false

    /// Asks for fresh limits unless it's too soon (or `force` and at least 2 min since the last try).
    func refresh(force: Bool = false, now: Date = Date(), completion: @escaping (Outcome) -> Void) {
        guard !inFlight else { return }
        // On schedule, or on a tap if the last try was 2+ min ago (never right after a 429).
        let tapAllowed = force && now.timeIntervalSince(lastTry) >= 120
            && { if case .rateLimited? = lastOutcome { return false }; return true }()
        guard now >= nextAllowed || tapAllowed else { return }
        lastTry = now
        inFlight = true
        // The Keychain read can wait on a macOS "Allow" dialog, so keep it off the main thread.
        DispatchQueue.global(qos: .utility).async {
            let login = Self.login()
            DispatchQueue.main.async {
                self.inFlight = false
                guard let login = login else { return self.finish(Self.lastReadDenied ? .denied : .notSignedIn, now, completion) }
                if login.expired { return self.finish(.expired, now, completion) }
                self.request(token: login.token, completion: completion)
            }
        }
    }

    private func request(token: String, completion: @escaping (Outcome) -> Void) {
        var req = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        inFlight = true
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let outcome: Outcome
            switch status {
            case 200: outcome = data.flatMap(Self.parse).map { .limits($0) } ?? .failed
            case 401, 403: outcome = .expired
            case 429: outcome = .rateLimited
            default: outcome = .failed
            }
            DispatchQueue.main.async {
                self.inFlight = false
                self.finish(outcome, Date(), completion)
            }
        }.resume()
    }

    private func finish(_ o: Outcome, _ now: Date, _ completion: (Outcome) -> Void) {
        lastOutcome = o
        log.info("live usage: \(String(describing: o).prefix(40), privacy: .public)")
        switch o {
        case .rateLimited, .failed:
            backoff = min(backoff * 2, 60 * 60)        // too many / flaky: wait longer
        case .denied:
            backoff = 6 * 60 * 60                      // you said no: don't keep asking
        default:
            backoff = Self.minInterval
        }
        nextAllowed = now.addingTimeInterval(backoff)
        completion(o)
    }

    /// The Claude Code login from the Keychain (item "Claude Code-credentials").
    /// macOS asks once whether CrewBar may read it.
    private static var lastReadDenied = false

    static func login() -> (token: String, expired: Bool)? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        var status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecAuthFailed {
            // Denied without asking (the item trusts a different CrewBar build): ask
            // through the classic Keychain call, which shows macOS's "Allow" dialog.
            var len: UInt32 = 0
            var bytes: UnsafeMutableRawPointer?
            let service = "Claude Code-credentials"
            status = SecKeychainFindGenericPassword(nil, UInt32(service.utf8.count), service, 0, nil, &len, &bytes, nil)
            if status == errSecSuccess, let b = bytes {
                out = Data(bytes: b, count: Int(len)) as CFData
                SecKeychainItemFreeContent(nil, b)
            }
        }
        lastReadDenied = status == errSecAuthFailed || status == errSecUserCanceled
        if status != errSecSuccess { log.info("keychain read status \(status)") }
        // Shape only (key names), never values: helps tell "no login" from a changed format.
        if status == errSecSuccess, let data = out as? Data {
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let inner = (obj?["claudeAiOauth"] as? [String: Any]).map { Array($0.keys).sorted().joined(separator: ",") } ?? "-"
            log.info("keychain item keys: \((obj.map { Array($0.keys).sorted().joined(separator: ",") } ?? "not JSON"), privacy: .public) | claudeAiOauth: \(inner, privacy: .public)")
        }
        guard status == errSecSuccess, let data = out as? Data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        let expires = (oauth["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return (token, expires.map { $0 < Date() } ?? false)
    }

    /// `{"five_hour":{"utilization":30,"resets_at":"2026-12-01T03:00:00Z"},"seven_day":{…}}`
    static func parse(_ data: Data) -> PlanLimits? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func window(_ key: String) -> PlanLimits.Window? {
            guard let w = json[key] as? [String: Any],
                  let used = (w["utilization"] as? NSNumber)?.doubleValue,
                  let reset = (w["resets_at"] as? String).flatMap(isoDate) else { return nil }
            return .init(used: used, resetsAt: reset)
        }
        let limits = PlanLimits(fiveHour: window("five_hour"), weekly: window("seven_day"))
        return limits.isEmpty ? nil : limits
    }

    private static func isoDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}
