//  iOS 16 compatibility (fork: conduit-ios16, see docs/fork/iOS16兼容清单.md).
//
//  `ContentUnavailableView` is iOS 17+. The codemod rewrites every use to
//  `ContentUnavailableViewCompat`, which draws SwiftUI's own view on iOS 17+
//  and a close look-alike below that. The initializers mirror SwiftUI's.

import SwiftUI

struct ContentUnavailableViewCompat<LabelContent: View, Description: View, Actions: View>: View {
    private let label: LabelContent
    private let description: Description
    private let actions: Actions

    init(
        @ViewBuilder label: () -> LabelContent,
        @ViewBuilder description: () -> Description = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.label = label()
        self.description = description()
        self.actions = actions()
    }

    var body: some View {
        if #available(iOS 17.0, macOS 14.0, watchOS 10.0, tvOS 17.0, *) {
            ContentUnavailableView {
                label
            } description: {
                description
            } actions: {
                actions
            }
        } else {
            VStack(spacing: 12) {
                label
                    .labelStyle(ContentUnavailableCompatLabelStyle())
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                description
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                actions
                    .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct ContentUnavailableCompatLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 12) {
            configuration.icon
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            configuration.title
        }
    }
}

extension ContentUnavailableViewCompat where LabelContent == Label<Text, Image>, Description == Text?, Actions == EmptyView {
    init(_ title: LocalizedStringKey, systemImage name: String, description: Text? = nil) {
        self.init(label: { Label(title, systemImage: name) }, description: { description })
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, systemImage name: String, description: Text? = nil) {
        self.init(label: { Label(title, systemImage: name) }, description: { description })
    }

    init(_ title: LocalizedStringKey, image name: String, description: Text? = nil) {
        self.init(label: { Label(title, image: name) }, description: { description })
    }

    /// `ContentUnavailableView.search`.
    static var search: Self {
        Self("No Results", systemImage: "magnifyingglass", description: Text("Check the spelling or try a new search."))
    }

    /// `ContentUnavailableView.search(text:)`.
    static func search(text: String) -> Self {
        Self(label: { Label("No Results for \u{201C}\(text)\u{201D}", systemImage: "magnifyingglass") },
             description: { Text("Check the spelling or try a new search.") })
    }
}
