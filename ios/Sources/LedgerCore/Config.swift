import Foundation

/// Public project settings. The publishable key is meant to be public:
/// row-level security in Postgres keeps every account's data private.
public enum LedgerConfig {
    public static let supabaseURL = URL(string: "https://vysztgubotvftrzrwqnw.supabase.co")!
    public static let supabaseKey = "sb_publishable_PJOKFuaC-VCbl4qCDIAHMA_AIHa52az"
    public static var walletEndpoint: URL { supabaseURL.appendingPathComponent("functions/v1/wallet") }
    public static let webAppURL = URL(string: "https://darsh-soni.github.io/Budget-Tracker-Personal/")!
}
