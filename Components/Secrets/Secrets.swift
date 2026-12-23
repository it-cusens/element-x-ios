// SENS: no analytics, crash reports or maps from Element's services.
nonisolated enum Secrets {
    static let sentryDSN: String? = nil
    static let sentryRustDSN: String? = nil
    static let postHogHost: String? = nil
    static let postHogAPIKey: String? = nil
    static let rageshakeURL: String? = nil
    static let mapLibreAPIKey: String? = nil
}
