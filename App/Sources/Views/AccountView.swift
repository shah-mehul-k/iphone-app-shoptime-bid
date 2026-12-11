import SwiftUI
import WebKit
import ShopTimeBidKit

struct AccountView: View {
    @Environment(AppModel.self) private var model
    @State private var showSignIn = false
    @State private var showRegister = false
    @State private var safariURL: IdentifiableURL?
    @State private var confirmSignOut = false
    @State private var confirmDelete = false

    var body: some View {
        List {
            Section {
                if model.isSignedIn {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill").font(.largeTitle).foregroundStyle(Theme.accent)
                        VStack(alignment: .leading) {
                            Text(model.user?.shortName ?? "Signed in").font(.headline)
                            if let email = model.user?.email { Text(email).font(.subheadline).foregroundStyle(.secondary) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("signedInHeader")
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Join free to make offers").font(.headline)
                        Text("Browsing and watching items works without an account.").font(.subheadline).foregroundStyle(.secondary)
                        HStack {
                            Button("Sign in") { showSignIn = true }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("accountSignInButton")
                            Button("Create account") { showRegister = true }
                                .buttonStyle(.bordered)
                        }
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("ShopTimeBid") {
                link("Our story", "book", AppConfig.aboutURL)
                link("Journal", "newspaper", AppConfig.journalURL)
                NavigationLink { HowItWorksView() } label: { Label("How offers work", systemImage: "questionmark.circle") }
            }

            Section("Support & legal") {
                if let mail = URL(string: "mailto:\(AppConfig.supportEmail)") {
                    Link(destination: mail) { Label("Contact support", systemImage: "envelope") }
                }
                link("Privacy policy", "hand.raised", AppConfig.privacyPolicyURL)
                link("Terms of use", "doc.text", AppConfig.termsURL)
            }

            if model.isSignedIn {
                Section {
                    Button("Sign out", role: .destructive) { confirmSignOut = true }
                        .accessibilityIdentifier("signOutButton")
                    Button("Delete account", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Deleting your account removes your ShopTimeBid profile and offer history.")
                }
            }

            Section {
                Text(versionString).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
        }
        .navigationTitle("Account")
        .sheet(isPresented: $showSignIn) { NavigationStack { SignInView(onDone: { showSignIn = false }) } }
        .sheet(isPresented: $showRegister) {
            NavigationStack { WebAuthView(startURL: AppConfig.registerURL, title: "Create account", onDone: { showRegister = false }) }
        }
        .safariSheet($safariURL)
        .confirmationDialog("Sign out of ShopTimeBid?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await model.signOut() } }
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Continue to delete account", role: .destructive) { safariURL = IdentifiableURL(url: AppConfig.accountDeletionURL) }
        } message: {
            Text("You'll confirm deletion on ShopTimeBid. This can't be undone.")
        }
    }

    private func link(_ title: String, _ symbol: String, _ url: URL) -> some View {
        Button { safariURL = IdentifiableURL(url: url) } label: { Label(title, systemImage: symbol) }
            .foregroundStyle(.primary)
    }

    private var versionString: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "ShopTimeBid \(v) (\(b))"
    }
}

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onDone: () -> Void = {}

    @State private var email = ""
    @State private var password = ""
    @State private var working = false
    @State private var errorText: String?
    @State private var showWebSignIn = false
    @State private var showRegister = false

    var body: some View {
        Form {
            Section {
                TextField("Email", text: $email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("emailField")
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .accessibilityIdentifier("passwordField")
            } footer: {
                if let errorText { Text(errorText).foregroundStyle(Theme.urgent).accessibilityIdentifier("signInError") }
            }
            Section {
                Button {
                    Task { await signIn() }
                } label: {
                    HStack { Spacer(); if working { ProgressView() } else { Text("Sign in").font(.headline) }; Spacer() }
                }
                .disabled(working || email.isEmpty || password.isEmpty)
                .accessibilityIdentifier("signInSubmit")
            }
            Section {
                Button("New here? Create a free account") { showRegister = true }
                Button("Sign in on the website instead") { showWebSignIn = true }
            }
        }
        .navigationTitle("Sign in")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { finish() } } }
        .sheet(isPresented: $showWebSignIn) {
            NavigationStack { WebAuthView(startURL: AppConfig.loginURL, title: "Sign in", onDone: { showWebSignIn = false; if model.isSignedIn { finish() } }) }
        }
        .sheet(isPresented: $showRegister) {
            NavigationStack { WebAuthView(startURL: AppConfig.registerURL, title: "Create account", onDone: { showRegister = false; if model.isSignedIn { finish() } }) }
        }
    }

    private func signIn() async {
        working = true
        errorText = nil
        defer { working = false }
        do {
            try await model.signIn(email: email, password: password)
            finish()
        } catch {
            errorText = errorMessage(error)
        }
    }

    private func finish() {
        onDone()
        dismiss()
    }
}

/// Runs the website's own sign-in or registration page, then adopts its session in the app.
struct WebAuthView: View {
    @Environment(AppModel.self) private var model
    let startURL: URL
    let title: String
    let onDone: () -> Void
    @State private var checking = false
    @State private var note: String?

    var body: some View {
        AuthWebView(url: startURL) { url in
            // Leaving /login or /register means the site finished the flow.
            let path = url.path.lowercased()
            guard url.host?.contains("shoptimebid.com") == true, !path.hasPrefix("/login"), !path.hasPrefix("/register") else { return }
            Task { await adopt() }
        }
        .overlay { if checking { ProgressView("Signing you in…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .safeAreaInset(edge: .bottom) {
            if let note { Text(note).font(.footnote).padding().frame(maxWidth: .infinity).background(.bar) }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { onDone() } } }
    }

    private func adopt() async {
        checking = true
        defer { checking = false }
        if await model.adoptWebSession() {
            onDone()
        } else {
            note = "Finish signing in on the page above."
        }
    }
}

private struct AuthWebView: UIViewRepresentable {
    let url: URL
    let onNavigate: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onNavigate: onNavigate) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onNavigate: (URL) -> Void
        init(onNavigate: @escaping (URL) -> Void) { self.onNavigate = onNavigate }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            // Keep the web view on shoptimebid.com; open anything else in Safari.
            guard let url = action.request.url else { return .cancel }
            if let host = url.host, !host.hasSuffix("shoptimebid.com"), action.navigationType == .linkActivated {
                _ = await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let url = webView.url { onNavigate(url) }
        }
    }
}

struct HowItWorksView: View {
    var body: some View {
        List {
            Section {
                row("magnifyingglass", "Spot the item", "ShopTimeBid lists live merchandise from well-known merchants, with the current price and any markdown.")
                row("timer", "Start the clock", "Each listing runs a timed offer. The leading offer when the clock ends wins.")
                row("hand.raised", "Make an offer", "Offers are free to place. You need a free account to make one.")
                row("cart", "Buy from the merchant", "If you win, you complete the purchase on the merchant's site. ShopTimeBid adds no service charge.")
                row("bell", "Never miss the end", "Add items to your Watchlist and turn on a reminder 5 minutes before the clock ends.")
            }
        }
        .navigationTitle("How offers work")
    }

    private func row(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
