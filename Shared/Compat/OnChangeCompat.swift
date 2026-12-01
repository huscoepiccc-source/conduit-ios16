//  iOS 16 compatibility (fork: conduit-ios16, see docs/fork/iOS16兼容清单.md).
//
//  SwiftUI's two-argument and zero-argument `onChange(of:initial:_:)` are
//  iOS 17+. Upstream uses them everywhere (~440 sites). The codemod
//  (scripts/ios16/codemod.py) rewrites every `.onChange(of:` in the iOS
//  targets to `.onChangeCompat(of:`, which calls SwiftUI's own modifier on
//  iOS 17+ and the iOS 14 one-argument modifier below that.
//
//  On iOS 16 the old value comes from the value captured when the body was
//  last evaluated (`[value]` capture list), the well-known pre-17 idiom.

import SwiftUI

extension View {
    /// `onChange(of:initial:_:)` with the old and new values, back to iOS 14.
    @ViewBuilder
    func onChangeCompat<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void
    ) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            onChange(of: value, initial: initial, action)
        } else {
            modifier(OnChangeCompatModifier(value: value, initial: initial, action: action))
        }
    }

    /// `onChange(of:initial:_:)` with no arguments, back to iOS 14.
    @ViewBuilder
    func onChangeCompat<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping () -> Void
    ) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            onChange(of: value, initial: initial, action)
        } else {
            modifier(OnChangeCompatModifier(value: value, initial: initial, action: { _, _ in action() }))
        }
    }
}

private struct OnChangeCompatModifier<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void

    func body(content: Content) -> some View {
        content
            .onAppear {
                if initial { action(value, value) }
            }
            .onChange(of: value) { [value] newValue in
                action(value, newValue)
            }
    }
}
