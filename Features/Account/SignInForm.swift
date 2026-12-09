import AuthenticationServices
import SwiftUI
import PelagicKit

/// Sign in with Apple, or with email and password (sign in, create an
/// account, or reset a forgotten password).
struct SignInForm: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var colorScheme
    @State private var email = ""
    @State private var password = ""
    @State private var creatingAccount = false
    /// Raw nonce for the Apple request in flight.
    @State private var nonce = ""

    private var auth: AuthService { env.auth }
    private var canSubmit: Bool { email.contains("@") && password.count >= 6 && !auth.isWorking }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath.icloud")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                    Text("Back up and sync your dives").font(.title2.weight(.bold)).multilineTextAlignment(.center)
                    Text("Sign in to keep your log, gear and photos safe and on all your devices. You can keep logging without an account.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 12)

                SignInWithAppleButton(.continue) { request in
                    nonce = AppleSignInNonce.make()
                    request.requestedScopes = [.fullName, .email]
                    request.nonce = AppleSignInNonce.sha256(nonce)
                } onCompletion: { result in
                    handleApple(result)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 50)
                .disabled(auth.isWorking)

                HStack {
                    VStack { Divider() }
                    Text("or").font(.footnote).foregroundStyle(.secondary)
                    VStack { Divider() }
                }

                emailFields
                messages
            }
            .padding(20)
        }
        .overlay {
            if auth.isWorking { ProgressView().controlSize(.large) }
        }
        .onDisappear { auth.clearMessages() }
    }

    private var emailFields: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(14)
                Divider().padding(.leading, 14)
                SecureField(creatingAccount ? "Password (6 or more characters)" : "Password", text: $password)
                    .textContentType(creatingAccount ? .newPassword : .password)
                    .padding(14)
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Button {
                Task {
                    if creatingAccount {
                        await auth.signUp(email: email, password: password)
                    } else {
                        await auth.signIn(email: email, password: password)
                    }
                }
            } label: {
                Text(creatingAccount ? "Create account" : "Sign in with email")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSubmit)

            HStack {
                Button(creatingAccount ? "I have an account" : "Create an account") {
                    creatingAccount.toggle()
                    auth.clearMessages()
                }
                Spacer()
                if !creatingAccount {
                    Button("Forgot password?") { Task { await auth.sendPasswordReset(email: email) } }
                        .disabled(!email.contains("@") || auth.isWorking)
                }
            }
            .font(.footnote)
        }
    }

    @ViewBuilder private var messages: some View {
        if let error = auth.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let notice = auth.notice {
            Label(notice, systemImage: "envelope")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, any Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let token = String(data: tokenData, encoding: .utf8) else {
                auth.report(String(localized: "Apple didn't return a sign-in token. Please try again."))
                return
            }
            // Apple shares the name only the first time: keep it for the profile.
            if env.diver.profile.name.isEmpty, let name = credential.fullName {
                let formatted = PersonNameComponentsFormatter.localizedString(from: name, style: .default)
                if !formatted.isEmpty { env.diver.update { $0.name = formatted } }
            }
            let rawNonce = nonce
            Task { await auth.signInWithApple(idToken: token, rawNonce: rawNonce) }
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            auth.report(error.localizedDescription)
        }
    }
}

#Preview("Sign in") {
    SignInForm().environment(AppEnvironment.preview())
}

#Preview("Sign in, dark") {
    SignInForm().environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}
