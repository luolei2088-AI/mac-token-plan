import Foundation

final class AntigravityProvider: QuotaProvider {
    let id = "antigravity"
    let displayName = "Antigravity"

    func fetchQuota() async throws -> [QuotaBucket] {
        try Self.parse(await AntigravityLocalClient().fetch())
    }

    static func parse(_ data: Data) throws -> [QuotaBucket] {
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let response = root["response"] as? [String: Any] ?? root
        var buckets: [QuotaBucket] = []
        if let groups = response["groups"] as? [[String: Any]] {
            for group in groups {
                guard let name = group["displayName"] as? String else { continue }
                let source = name == "Gemini Models" ? "Gemini" : (name == "Claude and GPT models" ? "Claude/GPT" : name)
                for bucket in group["buckets"] as? [[String: Any]] ?? [] {
                    let remaining = bucket["remaining"] as? [String: Any] ?? [:]
                    guard let fraction = fraction(bucket["remainingFraction"] ?? remaining["remainingFraction"]) else { continue }
                    let window = (bucket["window"] as? String ?? bucket["bucketId"] as? String ?? "").lowercased()
                    let label: String
                    if window.contains("weekly") { label = "7天" }
                    else if window.contains("5h") || window.contains("five_hour") { label = "5小时" }
                    else { label = bucket["displayName"] as? String ?? window }
                    guard !label.isEmpty else { continue }
                    buckets.append(QuotaBucket(label: label, used: (1 - fraction) * 100, limit: 100,
                                               percentOnly: true, resetTime: date(bucket["resetTime"]), source: source))
                }
            }
        }
        if buckets.isEmpty {
            let status = root["userStatus"] as? [String: Any] ?? response["userStatus"] as? [String: Any] ?? [:]
            let config = status["cascadeModelConfigData"] as? [String: Any] ?? [:]
            for model in config["clientModelConfigs"] as? [[String: Any]] ?? [] {
                guard let quota = model["quotaInfo"] as? [String: Any],
                      let remaining = fraction(quota["remainingFraction"]),
                      let name = model["label"] as? String ?? model["modelName"] as? String else { continue }
                buckets.append(QuotaBucket(label: "额度", used: (1 - remaining) * 100, limit: 100,
                                           percentOnly: true, resetTime: date(quota["resetTime"]), source: name))
            }
        }
        var seen = Set<String>()
        buckets = buckets.filter { seen.insert($0.id).inserted }
        guard !buckets.isEmpty else { throw ProviderError.apiError("Antigravity 未返回可用额度") }
        return buckets
    }

    private static func fraction(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let result = number.doubleValue
        return result.isFinite && (0...1).contains(result) ? result : nil
    }

    private static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        if let result = formatter.date(from: text) { return result }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: text)
    }
}
