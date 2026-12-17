import Foundation

/// A dashboard on the SSH host owns Claude authentication, polling and backoff.
/// The Mac has no HTTP client or credential loader on this path.
actor ClaudeDashboardProvider: UsageProvider {
    nonisolated let host: RemoteHost
    nonisolated var id: String { host.providerID }
    nonisolated var displayName: String { host.displayName }
    nonisolated let glyph = ProviderGlyph.claude
    private let run: RemoteSSH.Runner
    private var cached: (snapshot: ProviderSnapshot, at: Date)?

    init(host: RemoteHost, run: @escaping RemoteSSH.Runner = RemoteSSH.run) {
        self.host = host
        self.run = run
    }

    // Build new rows on the server from fixed IDs, validated numbers and ISO dates.
    // Never print the response, error text, plan, account data or arbitrary model names.
    // jq's halt_error writes its input to stderr, so always pass null to it.
    static let filter = #"""
    def fail($code): null | halt_error($code);
    def row($kind):
      if . == null then empty
      elif (.percent | type) != "number" or .percent < 0 or .percent > 100 then fail(42)
      elif .resetsAt != null and
        (.resetsAt | type != "string" or
          (test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$") | not))
      then fail(42)
      else {kind: $kind, percent: .percent, resets_at: .resetsAt} end;
    if length != 1 then fail(42) else .[0] end |
    if .error == "token_expired" then fail(41)
    elif .error == "no_credentials" or .error == "unauthorized" then fail(40)
    elif .ok != true or .stale == true then fail(42)
    else [
      (.session | row("session")),
      (.week | row("weekly_all")),
      (.models[]? | if .name == "Opus" then row("weekly_opus")
                    elif .name == "Sonnet" then row("weekly_sonnet") else empty end)
    ] end
    """#

    // Disable curl config, proxies and redirects. A broken dashboard must never
    // cause a direct Anthropic request or a fallback to reading the login.
    static let command = """
    /usr/bin/curl -q --noproxy '*' -fs --max-time 15 http://127.0.0.1:3000/api/usage |
    /usr/bin/jq -ces '\(filter)' 2>/dev/null
    """

    static func windows(from result: RemoteSSH.CommandResult) throws -> [LimitWindow] {
        switch result.exitCode {
        case 0: break
        case 40: throw UsageProviderError.needsAuth
        case 41: throw UsageProviderError.credentialExpired
        default: throw UsageProviderError.apiError(L10n.t("Claude dashboard unavailable or stale"))
        }
        guard let rows = try? UsageResponse.decoder.decode([UsageResponse.Limit].self, from: result.stdout),
              rows.count <= 4, Set(rows.map(\.kind)).count == rows.count,
              rows.allSatisfy({ ["session", "weekly_all", "weekly_opus", "weekly_sonnet"].contains($0.kind)
                  && (0...100).contains($0.percent) })
        else { throw UsageProviderError.badResponse(status: 0) }
        guard !rows.isEmpty else {
            throw UsageProviderError.nothingMetered(L10n.t("Claude dashboard reported no limits"))
        }
        // An unused five-hour window can have a real 0% and no reset yet.
        return rows.map {
            LimitWindow(id: $0.kind, label: UsageResponse.label(forKind: $0.kind),
                        usedFraction: $0.percent / 100, resetsAt: $0.resetsAt,
                        duration: UsageResponse.duration(forKind: $0.kind))
        }.sorted(by: UsageResponse.displayOrder)
    }

    func fetchSnapshot() async throws -> ProviderSnapshot {
        try await fetchSnapshot(freshness: .standard)
    }

    func fetchSnapshot(freshness: UsageFreshness) async throws -> ProviderSnapshot {
        let now = Date()
        if freshness != .fromSource, let cached, now.timeIntervalSince(cached.at) < 120,
           !ClaudeOAuthProvider.hasExpiredWindow(cached.snapshot.windows, at: now) {
            return cached.snapshot
        }
        let result: RemoteSSH.CommandResult
        do {
            result = try run(host, Self.command)
        } catch is RemoteSSH.TimeoutError {
            throw UsageProviderError.timedOut
        }
        guard !RemoteSSH.isTransportFailure(result) else {
            throw UsageProviderError.apiError(L10n.t("SSH connection to the Claude dashboard failed"))
        }
        let windows = try Self.windows(from: result)
        let snapshot = ProviderSnapshot(
            id: id, displayName: displayName, glyph: glyph, fidelity: .official,
            status: .ok, windows: windows, headlineID: windows.first?.id, weeklyID: "weekly_all"
        )
        cached = (snapshot, Date())
        return snapshot
    }

    nonisolated func forgetCachedCredential() {}
    nonisolated func account() -> ProviderAccount? {
        ProviderAccount(label: nil, plan: nil, source: "Claude dashboard on \(host.host)", manageURL: nil)
    }
    nonisolated var signInRoute: SignInRoute {
        .guidance(L10n.t("Check the dashboard and Claude Code login on \(host.destination)."))
    }
}
