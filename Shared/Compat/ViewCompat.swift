//  iOS 16 compatibility (fork: conduit-ios16, see docs/fork/iOS16兼容清单.md).
//
//  Small shims for iOS 17+ view modifiers. Each one calls SwiftUI's own
//  modifier on iOS 17+ and degrades gracefully (usually to nothing) on 16.

import SwiftUI

extension View {
    /// Applies `transform` to the view. Used to wrap an iOS 17+ modifier in
    /// an `if #available` at the call site without breaking the chain:
    ///
    ///     .compatModify { view in
    ///         if #available(iOS 17, *) { view.symbolEffect(.pulse) } else { view }
    ///     }
    @ViewBuilder
    func compatModify<Content: View>(@ViewBuilder _ transform: (Self) -> Content) -> some View {
        transform(self)
    }

    /// `safeAreaPadding(_:_:)` (iOS 17+); plain padding on iOS 16.
    @ViewBuilder
    func safeAreaPaddingCompat(_ edges: Edge.Set = .all, _ length: CGFloat? = nil) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            safeAreaPadding(edges, length)
        } else {
            padding(edges, length)
        }
    }

    /// `scrollClipDisabled(_:)` (iOS 17+); no-op on iOS 16.
    @ViewBuilder
    func scrollClipDisabledCompat(_ disabled: Bool = true) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            scrollClipDisabled(disabled)
        } else {
            self
        }
    }

    /// `defaultScrollAnchor(_:)` (iOS 17+); no-op on iOS 16.
    @ViewBuilder
    func defaultScrollAnchorCompat(_ anchor: UnitPoint?) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            defaultScrollAnchor(anchor)
        } else {
            self
        }
    }

    /// `scrollIndicatorsFlash(trigger:)` (iOS 17+); no-op on iOS 16.
    @ViewBuilder
    func scrollIndicatorsFlashCompat<V: Equatable>(trigger value: V) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            scrollIndicatorsFlash(trigger: value)
        } else {
            self
        }
    }

    /// `scrollTargetLayout()` (iOS 17+); no-op on iOS 16.
    @ViewBuilder
    func scrollTargetLayoutCompat(isEnabled: Bool = true) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            scrollTargetLayout(isEnabled: isEnabled)
        } else {
            self
        }
    }
}

extension ToolbarItemPlacement {
    /// `.topBarTrailing` is iOS 17+; `.navigationBarTrailing` is the same
    /// slot on iOS 14+.
    static var topBarTrailingCompat: ToolbarItemPlacement {
        #if os(iOS)
        if #available(iOS 17.0, *) { return .topBarTrailing }
        return .navigationBarTrailing
        #else
        return .automatic
        #endif
    }

    /// `.topBarLeading` is iOS 17+; `.navigationBarLeading` on iOS 14+.
    static var topBarLeadingCompat: ToolbarItemPlacement {
        #if os(iOS)
        if #available(iOS 17.0, *) { return .topBarLeading }
        return .navigationBarLeading
        #else
        return .automatic
        #endif
    }
}

extension View {
    /// `navigationDestination(item:destination:)` (iOS 17+); on iOS 16 the
    /// same push through `navigationDestination(isPresented:)`.
    @ViewBuilder
    func navigationDestinationCompat<D: Hashable, C: View>(
        item: Binding<D?>,
        @ViewBuilder destination: @escaping (D) -> C
    ) -> some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            navigationDestination(item: item, destination: destination)
        } else {
            navigationDestination(isPresented: Binding(
                get: { item.wrappedValue != nil },
                set: { if !$0 { item.wrappedValue = nil } }
            )) {
                if let value = item.wrappedValue {
                    destination(value)
                }
            }
        }
    }
}

#if canImport(WidgetKit) && os(iOS)
import WidgetKit

extension View {
    /// `containerBackground(_:for: .widget)` (iOS 17+); iOS 16 widgets draw
    /// their own background.
    @ViewBuilder
    func widgetBackgroundCompat() -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(.background, for: .widget)
        } else {
            background(Color(uiColor: .systemBackground))
        }
    }
}
#endif
