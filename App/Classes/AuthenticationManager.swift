import LocalAuthentication
import SwiftUI

@MainActor @Observable
class AuthenticationManager {

    var isUnlocked: Bool = false
    var isAuthenticating: Bool = false
    @ObservationIgnored private var hasPromptedOnActivation: Bool = false

    #if os(macOS)
    private let policy: LAPolicy = .deviceOwnerAuthentication
    #else
    // Biometric evaluation is unavailable during a lockout or when Face ID is denied.
    private var policy: LAPolicy {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
            ? .deviceOwnerAuthenticationWithBiometrics
            : .deviceOwnerAuthentication
    }
    #endif

    var canAuthenticate: Bool {
        LAContext().canEvaluatePolicy(policy, error: nil)
    }

    var biometryType: LABiometryType {
        let context = LAContext()
        var error: NSError?
        context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        return context.biometryType
    }

    func authenticate() {
        guard !isAuthenticating else { return }
        let policy = policy
        let context = LAContext()
        context.localizedFallbackTitle = ""
        var error: NSError?

        guard context.canEvaluatePolicy(policy, error: &error) else {
            if (error as? LAError)?.code == .passcodeNotSet {
                isUnlocked = true
            }
            return
        }

        isAuthenticating = true
        let reason = String(localized: "Auth.Reason")

        context.evaluatePolicy(policy,
                               localizedReason: reason) { success, _ in
            DispatchQueue.main.async {
                self.isAuthenticating = false
                if success {
                    self.isUnlocked = true
                }
            }
        }
    }

    func authenticateOnActivation() {
        guard !hasPromptedOnActivation else { return }
        hasPromptedOnActivation = true
        authenticate()
    }

    func lock() {
        isUnlocked = false
        hasPromptedOnActivation = false
    }
}
