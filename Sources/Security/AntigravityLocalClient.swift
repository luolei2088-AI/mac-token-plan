import Foundation

/// Read-only discovery. Credentials remain in memory and are never passed in curl argv.
struct AntigravityLocalClient {
    static func flag(_ name: String, in command: String) -> String? {
        let pattern = "(?:^|\\s)" + NSRegularExpression.escapedPattern(for: name) + "(?:=|\\s+)([^\\s]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: command, range: NSRange(command.startIndex..., in: command)),
              let range = Range(match.range(at: 1), in: command) else { return nil }
        return String(command[range])
    }

    static func candidates(_ listing: String) -> [(String, String)] {
        listing.split(separator: "\n").compactMap { line in
            let parts = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard parts.count == 2, Int(parts[0]) != nil else { return nil }
            let command = String(parts[1])
            let executable = command.components(separatedBy: " --").first?.lowercased() ?? ""
            guard executable.contains("antigravity"),
                  command.range(of: #"^/[^\n]*/(?:language_server|language-server)[^/\s]*(?:\s|$)"#, options: .regularExpression) != nil else { return nil }
            return (String(parts[0]), command)
        }
    }

    private func run(_ path: String, _ arguments: [String], input: Data? = nil) async throws -> CLIResult {
        try await CLIProcess().run(URL(fileURLWithPath: path), arguments: arguments,
                                  environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"],
                                  timeout: 8, input: input)
    }

    func fetch() async throws -> Data {
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        let listing = try await run("/bin/ps", ["-ww", "-u", String(getuid()), "-o", "pid=,command="])
        let candidates = Self.candidates(String(decoding: listing.output, as: UTF8.self))
        guard !candidates.isEmpty else {
            throw ProviderError.apiError("请启动并登录 Antigravity 后刷新")
        }
        for (pid, command) in candidates.prefix(4) {
            try Task.checkCancellation()
            var token = Self.flag("--csrf_token", in: command)
            if token == nil {
                let environment = try await run("/bin/ps", ["eww", "-p", pid, "-o", "command="])
                token = Self.flag("ANTIGRAVITY_SERVER_CSRF_TOKEN", in: String(decoding: environment.output, as: UTF8.self))
            }
            guard let token, !token.isEmpty,
                  token.rangeOfCharacter(from: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.").inverted) == nil else { continue }
            let sockets = try await run("/usr/sbin/lsof", ["-nP", "-a", "-p", pid, "-iTCP", "-sTCP:LISTEN", "-Fn"])
            let ports = Set(String(decoding: sockets.output, as: UTF8.self).split(separator: "\n").compactMap { line -> Int? in
                guard line.hasPrefix("n"), let last = line.split(separator: ":").last,
                      let port = Int(last), (1...65535).contains(port) else { return nil }
                return port
            }).sorted()
            for port in ports.prefix(8) {
                for scheme in ["https", "http"] {
                    for method in ["RetrieveUserQuotaSummary", "GetUserStatus"] {
                        try Task.checkCancellation()
                        guard ContinuousClock.now < deadline else {
                            throw ProviderError.apiError("Antigravity 本机服务响应超时，请稍后刷新")
                        }
                        let body = #"{"metadata":{"ideName":"antigravity","extensionName":"antigravity","locale":"en","ideVersion":"unknown"}}"#
                        let config = "header = \"X-Codeium-Csrf-Token: \(token)\"\n"
                        let result = try await run("/usr/bin/curl", [
                            "--silent", "--fail", "--insecure", "--noproxy", "*",
                            "--connect-timeout", "1", "--max-time", "2",
                            "--config", "-", "--request", "POST",
                            "--header", "Content-Type: application/json",
                            "--header", "Connect-Protocol-Version: 1", "--data", body,
                            "\(scheme)://127.0.0.1:\(port)/exa.language_server_pb.LanguageServerService/\(method)"
                        ], input: Data(config.utf8))
                        if result.status == 0, (try? AntigravityProvider.parse(result.output)) != nil {
                            return result.output
                        }
                    }
                }
            }
        }
        throw ProviderError.apiError("无法读取 Antigravity 额度，请确认已登录并更新至兼容版本")
    }
}
