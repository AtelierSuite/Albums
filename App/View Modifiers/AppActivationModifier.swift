import SwiftUI

struct AppActivationModifier: ViewModifier {

    let action: () -> Void

    #if os(macOS)
    func body(content: Content) -> some View {
        // scenePhase never changes inside an AppKit-owned NSHostingController.
        content.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            action()
        }
    }
    #else
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase) { _, newValue in
            if newValue == .active {
                action()
            }
        }
    }
    #endif
}

extension View {
    func onAppActivation(perform action: @escaping () -> Void) -> some View {
        modifier(AppActivationModifier(action: action))
    }
}
