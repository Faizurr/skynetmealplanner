import RedditCore
import SwiftUI

/// The right-hand pane: pick what to scroll, search, and sign out. Everything is one tap.
struct SourcePane: View {
    @Bindable var feed: FeedModel
    var onClose: () -> Void
    var onSignOut: () -> Void

    @State private var query = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                header

                TextField("Search clips", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        feed.search(query)
                        query = ""
                        onClose()
                    }

                if !feed.recentSearches.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(feed.recentSearches, id: \.self) { recent in
                                Button(recent) { pick(.search(recent)) }
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.white.opacity(0.1), in: .capsule)
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollClipDisabled()
                }

                SectionLabel("Feeds")
                SourceRow(symbol: "sparkles", title: "For You", isSelected: feed.source == .forYou) {
                    pick(.forYou)
                }
                SourceRow(symbol: "square.stack.fill", title: "Subscribed", isSelected: feed.source == .subscribed) {
                    pick(.subscribed)
                }
                if case .search(let text) = feed.source {
                    SourceRow(symbol: "magnifyingglass", title: text, isSelected: true) { onClose() }
                }

                SectionLabel("Communities")
                if feed.isLoadingSubscriptions && feed.subscriptions.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 6)
                } else if feed.visibleSubscriptions.isEmpty {
                    Text("No subscriptions")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 6)
                }
                ForEach(feed.visibleSubscriptions) { subreddit in
                    SourceRow(
                        icon: subreddit.iconURL,
                        fallback: subreddit.name,
                        title: subreddit.name,
                        isSelected: feed.source == .subreddit(subreddit.name)
                    ) {
                        pick(.subreddit(subreddit.name))
                    }
                }

                Toggle(isOn: $feed.hideNSFW) {
                    Label("Hide NSFW", systemImage: "eye.slash")
                        .font(.footnote)
                }
                .tint(Theme.accent)
                .padding(.top, 8)

                Button(role: .destructive, action: onSignOut) {
                    Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                        .font(Theme.rounded(.footnote))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .tint(.red)
                .padding(.top, 4)
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Palette.deep.opacity(0.55))
                .ignoresSafeArea()
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button(action: onClose) {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Back to clips")

            Emblem(size: 18)
            Text(AppConfig.appName)
                .font(Theme.rounded(.headline, weight: .bold))
                .lineLimit(1)
        }
        .padding(.bottom, 2)
    }

    private func pick(_ source: FeedSource) {
        feed.select(source)
        onClose()
    }
}

private struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 6)
            .padding(.top, 8)
    }
}

private struct SourceRow: View {
    var symbol: String?
    var icon: URL?
    var fallback: String?
    let title: String
    let isSelected: Bool
    let action: () -> Void

    init(symbol: String, title: String, isSelected: Bool, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.isSelected = isSelected
        self.action = action
    }

    init(icon: URL?, fallback: String, title: String, isSelected: Bool, action: @escaping () -> Void) {
        self.icon = icon
        self.fallback = fallback
        self.title = title
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                leading
                    .frame(width: 24, height: 24)
                Text(title)
                    .font(Theme.rounded(.footnote))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if isSelected {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 38)
            .background(
                isSelected ? AnyShapeStyle(Theme.accent.opacity(0.28)) : AnyShapeStyle(.white.opacity(0.08)),
                in: .capsule
            )
            .contentShape(.capsule)
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var leading: some View {
        if let symbol {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isSelected ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(.white))
        } else {
            AsyncImage(url: icon) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Monogram(text: fallback ?? "?")
            }
            .clipShape(Circle())
        }
    }
}

/// A coloured initial for communities without an icon (hue derived from the name).
private struct Monogram: View {
    let text: String

    var body: some View {
        let hue = Double(text.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 360) / 360
        Circle()
            .fill(Color(hue: hue, saturation: 0.55, brightness: 0.75))
            .overlay(
                Text(text.prefix(1).uppercased())
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            )
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Theme.snappy, value: configuration.isPressed)
    }
}
