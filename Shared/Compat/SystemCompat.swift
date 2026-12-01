//  iOS 16 compatibility (fork: conduit-ios16, see docs/fork/iOS16兼容清单.md).
//
//  Shims for iOS 17+ system APIs found by the first cloud compile:
//  accessibility announcements, animation completion, dismissWindow,
//  scroll indicator flash on appear, CASpringAnimation(perceptualDuration:).

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import QuartzCore

// MARK: Accessibility announcements

/// `AccessibilityNotification.Announcement(text).post()` (iOS 17+). The
/// codemod rewrites `AccessibilityNotification.Announcement(` to
/// `AccessibilityAnnouncementCompat(`; iOS 16 posts UIAccessibility's
/// `.announcement`.
struct AccessibilityAnnouncementCompat {
    private let text: String

    init(_ text: String) { self.text = text }
    init(_ text: Substring) { self.text = String(text) }
    init(_ text: AttributedString) { self.text = String(text.characters) }

    func post() {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            AccessibilityNotification.Announcement(text).post()
        } else {
            #if os(iOS) || os(tvOS)
            UIAccessibility.post(notification: .announcement, argument: text)
            #endif
        }
    }
}

// MARK: withAnimation(completion:)

/// `withAnimation(_:_:completion:)` (iOS 17+). iOS 16 runs the completion
/// after `fallbackDuration`, about how long the app's springs take.
@MainActor
func withAnimationCompat(
    _ animation: Animation? = .default,
    fallbackDuration: TimeInterval = 0.5,
    _ body: () -> Void,
    completion: @escaping () -> Void
) {
    if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
        withAnimation(animation, body, completion: completion)
    } else {
        withAnimation(animation, body)
        DispatchQueue.main.asyncAfter(deadline: .now() + fallbackDuration, execute: completion)
    }
}

// MARK: dismissWindow

/// `@Environment(\.dismissWindow)` (iOS 17+) can't be a stored property on
/// iOS 16. The codemod rewrites it to `@Environment(\.dismissWindowCompat)`;
/// on iOS 16 calling it does nothing (an iPhone has one window).
struct DismissWindowCompatAction {
    fileprivate let action: Any?

    @MainActor
    func callAsFunction() {
        if #available(iOS 17.0, macOS 14.0, *) {
            #if os(iOS) || os(macOS) || os(visionOS)
            (action as? DismissWindowAction)?()
            #endif
        }
    }
}

extension EnvironmentValues {
    var dismissWindowCompat: DismissWindowCompatAction {
        if #available(iOS 17.0, macOS 14.0, *) {
            #if os(iOS) || os(macOS) || os(visionOS)
            return DismissWindowCompatAction(action: dismissWindow)
            #else
            return DismissWindowCompatAction(action: nil)
            #endif
        }
        return DismissWindowCompatAction(action: nil)
    }
}

// MARK: Scroll indicators flash on appear

extension View {
    /// `scrollIndicatorsFlash(onAppear:)` (iOS 17+); no-op on iOS 16.
    @ViewBuilder
    func scrollIndicatorsFlashCompat(onAppear: Bool) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            scrollIndicatorsFlash(onAppear: onAppear)
        } else {
            self
        }
    }
}

// MARK: CASpringAnimation(perceptualDuration:bounce:)

extension CASpringAnimation {
    /// `CASpringAnimation(perceptualDuration:bounce:)` (iOS 17+). iOS 16
    /// derives stiffness and damping the same way SwiftUI's `Spring` does
    /// (mass 1), and lasts until it settles.
    static func compat(perceptualDuration: TimeInterval, bounce: CGFloat) -> CASpringAnimation {
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, *) {
            return CASpringAnimation(perceptualDuration: perceptualDuration, bounce: bounce)
        }
        let animation = CASpringAnimation()
        let omega = 2 * Double.pi / max(perceptualDuration, 0.01)
        let dampingRatio = bounce >= 0 ? 1 - Double(bounce) : 1 / (1 + Double(bounce))
        animation.mass = 1
        animation.stiffness = omega * omega
        animation.damping = 2 * dampingRatio * omega
        animation.duration = animation.settlingDuration
        return animation
    }
}
