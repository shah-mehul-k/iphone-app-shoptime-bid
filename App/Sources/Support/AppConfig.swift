import Foundation

/// Values to confirm before App Store submission. See APP_STORE_SUBMISSION.md.
enum AppConfig {
    static let baseURL = URL(string: "https://shoptimebid.com")!
    static let aboutURL = URL(string: "https://shoptimebid.com/about")!
    static let journalURL = URL(string: "https://shoptimebid.com/blog")!
    static let registerURL = URL(string: "https://shoptimebid.com/register?next=%2F")!
    static let loginURL = URL(string: "https://shoptimebid.com/login?next=%2F")!

    /// TODO(before submission): host PRIVACY_POLICY.md at this address (App Store requires a working link).
    static let privacyPolicyURL = URL(string: "https://shoptimebid.com/privacy")!
    /// TODO(before submission): terms of use page.
    static let termsURL = URL(string: "https://shoptimebid.com/terms")!
    /// TODO(before submission): a page or flow where a signed-in user can delete their account
    /// (App Store guideline 5.1.1(v)). The app opens it from Account > Delete account.
    static let accountDeletionURL = URL(string: "https://shoptimebid.com/account/delete")!
    /// TODO(before submission): support contact shown in the app and in App Store Connect.
    static let supportEmail = "support@shoptimebid.com"

    static var isUITesting: Bool { ProcessInfo.processInfo.arguments.contains("-UITestMockAPI") }
}
