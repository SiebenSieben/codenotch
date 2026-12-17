import Foundation

extension LimitWindow {
    /// Keep provider labels intact for archives and provider-specific matching.
    /// Only the presentation layer needs a common vocabulary for quota periods.
    var displayLabel: String {
        guard usedFraction != nil, money == nil, !id.hasSuffix(".primary"),
              id != DailyPace.windowID else { return label }

        // Calendar quotas can have no exact duration. Ollama also attaches
        // the activity range to each row, even when the quota is weekly.
        switch id {
        case "daily": return L10n.t("Daily limit")
        case "weekly", "core.weekly": return L10n.t("Weekly limit")
        case "monthly", "core.monthly", "monthly-total": return L10n.t("Monthly limit")
        case "monthly-code": return L10n.t("Monthly limit") + " · Code"
        case "mcp": return L10n.t("Monthly limit") + " · MCP"
        case "fiveHour", "core.fiveHour": return L10n.t("5h limit")
        case "session" where label == L10n.t("Session usage"): return label
        default: break
        }

        // Some providers reuse a slot for different plans (e.g. Codex primary
        // and Qianwen week). Prefer the reported period over the slot name.
        guard let period = quotaPeriodLabel else {
            if id == "weekly_all" { return L10n.t("Weekly limit") }
            if id.hasPrefix("weekly_") { return L10n.t("Weekly limit") + " · " + label }
            if label == L10n.t("5-hour Limit") { return L10n.t("5h limit") }
            if label == L10n.t("Weekly Limit") { return L10n.t("Weekly limit") }
            return label
        }
        switch id {
        case "session", "window", "weekly_all", "week", "primary", "secondary",
             "rolling", "spark", "spark-secondary", "code-review":
            return period
        default:
            if label == period || label == L10n.t("5-hour Limit") || label == L10n.t("Weekly Limit") {
                return period
            }
            // Model-specific Claude limits and separate resource pools such
            // as Cursor's Auto and API must remain distinguishable.
            return period + " · " + label
        }
    }

    private var quotaPeriodLabel: String? {
        guard let duration, duration.isFinite else { return nil }
        if isFiveHour { return L10n.t("5h limit") }
        if abs(duration - 3600) < 60 { return L10n.t("Hourly limit") }
        if abs(duration - 86400) < 60 { return L10n.t("Daily limit") }
        if abs(duration - 7 * 86400) < 60 { return L10n.t("Weekly limit") }
        // Calendar months vary in length and can include a DST change.
        if (671...745).contains(duration / 3600) {
            return L10n.t("Monthly limit")
        }
        return nil
    }
}
