import AppKit
import SwiftUI

/// The project's button style for non-button-trigger surfaces (rows, cards,
/// tabs, menu items): it draws the label and nothing else. SwiftUI's own
/// `.plain` dims the label while the mouse is held down, so surfaces outside
/// the button pressed whitelist use this style to keep their appearance static.
struct StaticButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .cueSeekerInteractiveControl()
    }
}

/// Button style for whitelisted button triggers that expose a pressed state.
/// Suppresses SwiftUI's default label dimming while forwarding `configuration.isPressed`
/// into `@Binding var isPressed`, and clears `@Binding var isHovered` when the pointer
/// is dragged outside the button while the primary mouse button remains held down.
struct PressableButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool
    var isHovered: Binding<Bool>?

    init(isPressed: Binding<Bool>, isHovered: Binding<Bool>? = nil) {
        self._isPressed = isPressed
        self.isHovered = isHovered
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .cueSeekerInteractiveControl()
            .syncButtonPressHover(configuration.isPressed, isHovered: isHovered) {
                isPressed = $0
            }
            .background {
                if isPressed {
                    Color.clear
                        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerMousePressEnded)) { notification in
                            isPressed = false
                            if (notification.userInfo?["clearsHover"] as? Bool) == true {
                                isHovered?.wrappedValue = false
                            }
                        }
                }
            }
            .onDisappear {
                if isPressed {
                    isPressed = false
                }
            }
    }
}

private struct SyncButtonPressHoverModifier: ViewModifier {
    let isPressed: Bool
    let isHovered: Binding<Bool>?
    let onPressChange: ((Bool) -> Void)?
    @Environment(\.interfaceLayers) private var interfaceLayers

    func body(content: Content) -> some View {
        content.onChange(of: isPressed) { newValue in
            onPressChange?(newValue)
            let isBlocked = PointerHoverScrollState.shared.isHoverBlocked(
                for: interfaceLayers?.tooltipSurface ?? .main
            )
            if newValue {
                if !isBlocked {
                    isHovered?.wrappedValue = true
                }
            } else if isBlocked || PointerHoverSession.hasActivePrimaryButtonPress() {
                isHovered?.wrappedValue = false
            }
        }
    }
}

extension View {
    func syncButtonPressHover(
        _ isPressed: Bool,
        isHovered: Binding<Bool>?,
        onPressChange: ((Bool) -> Void)? = nil
    ) -> some View {
        modifier(
            SyncButtonPressHoverModifier(
                isPressed: isPressed,
                isHovered: isHovered,
                onPressChange: onPressChange
            )
        )
    }
}
