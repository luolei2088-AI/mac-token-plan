import Foundation

struct AntigravityDetailSnapshot {
    struct Group: Identifiable {
        var id: String { name }
        let name: String
        let models: [String]
        let description: String?
        let buckets: [QuotaBucket]
    }
    let groups: [Group]
    let fetchedAt: Date
}

final class AntigravityProvider: QuotaProvider {
    let id = "antigravity"
    let displayName = "Antigravity"

    func fetchQuota() async throws -> [QuotaBucket] {
        try Self.parse(await AntigravityLocalClient().fetch())
    }

    func fetchDetails() async throws -> AntigravityDetailSnapshot {
        try Self.parseDetails(await AntigravityLocalClient().fetch())
    }

    static func parseDetails(_ data: Data) throws -> AntigravityDetailSnapshot {
        let buckets = try parse(data)
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let response = root["response"] as? [String: Any] ?? root
        let rawGroups = response["groups"] as? [[String: Any]] ?? []
        let sources = buckets.reduce(into: [String]()) { result, bucket in
            let source = bucket.source ?? "模型额度"
            if !result.contains(source) { result.append(source) }
        }
        let groups = sources.map { source in
            let raw = rawGroups.first { group in
                guard let name = group["displayName"] as? String else { return false }
                return shortName(name) == source
            }
            let description = raw?["description"] as? String
            let prefix = "Models within this group:"
            let models: [String]
            if let description, description.hasPrefix(prefix) {
                models = description.dropFirst(prefix.count).split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            } else { models = [] }
            return AntigravityDetailSnapshot.Group(name: source, models: models,
                description: models.isEmpty ? description : nil,
                buckets: buckets.filter { ($0.source ?? "模型额度") == source })
        }
        return AntigravityDetailSnapshot(groups: groups, fetchedAt: Date())
    }

    private static func shortName(_ name: String) -> String {
        name == "Gemini Models" ? "Gemini" : (name == "Claude and GPT models" ? "Claude/GPT" : name)
    }

    static func parse(_ data: Data) throws -> [QuotaBucket] {
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let response = root["response"] as? [String: Any] ?? root
        var buckets: [QuotaBucket] = []
        if let groups = response["groups"] as? [[String: Any]] {
            for group in groups {
                guard let name = group["displayName"] as? String else { continue }
                let source = shortName(name)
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
