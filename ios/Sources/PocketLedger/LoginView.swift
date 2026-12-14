import SwiftUI
import LedgerCore

struct LoginView: View {
    enum Mode: Identifiable { case signIn, signUp, reset; var id: Self { self } }
    @State var mode: Mode?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "creditcard.fill")
                .font(.system(size: 44, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 96, height: 96)
                .background(LinearGradient(colors: [Color(hex: "#2f80ff"), Color(hex: "#0b5cd5")], startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
            Text("Welcome to\nPocket Ledger").font(.largeTitle.bold()).multilineTextAlignment(.center).padding(.top, 24).padding(.bottom, 32)
            VStack(alignment: .leading, spacing: 22) {
                Feature(symbol: "bolt.fill", title: "Automatic", text: "Apple Pay taps and bank alert emails are logged for you.")
                Feature(symbol: "creditcard", title: "Every card", text: "See what each card has spent this month, at a glance.")
                Feature(symbol: "chart.pie", title: "Budgets", text: "Get notified at 80% and 100% of every budget.")
            }
            .padding(.horizontal, 8)
            Spacer()
            Button { mode = .signUp } label: { Text("Create Account").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            Button("Sign In") { mode = .signIn }.font(.headline).padding(.top, 14)
        }
        .padding(.horizontal, 28).padding(.bottom, 20)
        .sheet(item: $mode) { m in AuthForm(mode: m) }
    }

    struct Feature: View {
        let symbol: String, title: String, text: String
        var body: some View {
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: symbol).font(.title).foregroundStyle(.blue).frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(text).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct AuthForm: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @State var mode: LoginView.Mode
    @State var email = ""
    @State var password = ""
    @State var busy = false
    @State var error: String?
    @State var info: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email", text: $email).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    if mode != .reset {
                        SecureField(mode == .signUp ? "Password (8+ characters)" : "Password", text: $password)
                            .textContentType(mode == .signUp ? .newPassword : .password)
                    }
                } footer: {
                    if let info { Text(info).foregroundStyle(.green) }
                    else if let error { Text(error).foregroundStyle(.red) }
                    else if mode == .reset { Text("We’ll email you a link to choose a new password. Open it in Safari, then sign in here.") }
                }
                Section {
                    Button { Task { await submit() } } label: {
                        HStack { Spacer(); if busy { ProgressView() } else { Text(title).bold() }; Spacer() }
                    }
                    .disabled(busy || email.isEmpty || (mode != .reset && password.count < (mode == .signUp ? 8 : 1)))
                }
                if mode == .signIn {
                    Section {
                        Button("Forgot Password?") { mode = .reset; error = nil; info = nil }
                        Button("Create Account") { mode = .signUp; error = nil; info = nil }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var title: String {
        switch mode {
        case .signIn: return "Sign In"
        case .signUp: return "Create Account"
        case .reset: return "Reset Password"
        }
    }

    private func submit() async {
        busy = true; error = nil; info = nil
        defer { busy = false }
        let e = email.trimmingCharacters(in: .whitespaces)
        do {
            switch mode {
            case .signIn:
                try await store.signIn(email: e, password: password)
                dismiss()
            case .signUp:
                if try await store.signUp(email: e, password: password) { dismiss() }
                else { info = "Check your email and tap the confirmation link, then sign in here."; mode = .signIn }
            case .reset:
                try await store.resetPassword(email: e)
                info = "If that account exists, a reset link is on its way."
            }
        } catch let err {
            let m = err.localizedDescription
            error = m.lowercased().contains("confirm") ? "Confirm your email first: open the link we sent, then sign in." : m
        }
    }
}
