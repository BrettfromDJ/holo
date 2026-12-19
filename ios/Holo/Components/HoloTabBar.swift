import SwiftUI

/// The bottom bar: Overview, Collection, Search, Explore, Deal, floating on Liquid Glass.
struct HoloTabBar<Tab: Hashable>: View {
    struct Item {
        var tab: Tab
        var title: String
        var icon: String
        /// Some symbols draw larger than others at the same size; this evens them out.
        var iconSize: CGFloat = 21
    }

    var items: [Item]
    @Binding var selection: Tab
    /// The add menu is open: Search turns into a ×.
    var plusOpen = false
    var onPlus: () -> Void
    /// Every tap on a tab, including the one already showing.
    var onTap: (Tab) -> Void = { _ in }
    /// Taps on the tab already showing (back to the top), each one a little lime spark.
    @State private var sparks: [Int: Int] = [:]
    /// Taps that switch to a tab: its icon gives a little bounce.
    @State private var bumps: [Int: Int] = [:]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.prefix(items.count - items.count / 2).enumerated()), id: \.offset) { _, item in button(item) }
            // Search, a plain item like the rest (a × while the add menu is open).
            Button(action: onPlus) {
                VStack(spacing: 6) {
                    Group {
                        if plusOpen {
                            Image(systemName: "xmark").font(.system(size: 17, weight: .medium))
                        } else {
                            V2LensIcon(size: 20).foregroundStyle(Self.idle)
                        }
                    }
                    .foregroundStyle(plusOpen ? .white : Self.idle)
                    .frame(width: 20, height: 20)
                    Text(plusOpen ? "Close" : "Search").font(.inter(11.7)).tracking(-0.23).foregroundStyle(plusOpen ? .white : Self.idle)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(plusOpen ? "Close" : "Search")
            .accessibilityIdentifier("tab-search")
            ForEach(Array(items.suffix(items.count / 2).enumerated()), id: \.offset) { _, item in button(item) }
        }
        .padding(.horizontal, 16)
        .frame(height: 63)
        // The owner's Coradex-V2 bar: a dark slate fill, a hairline edge, a faint light along the top.
        .background(
            Capsule().fill(LinearGradient(colors: [Color(hex: 0x1D1E29), Color(hex: 0x13141B)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
        )
        .overlay {
            ZStack {
                Capsule().strokeBorder(Color.white.opacity(20 / 255), lineWidth: 1)
                Capsule().strokeBorder(Color.white.opacity(24 / 255), lineWidth: 1).padding(1)
                    .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.12)))
            }
            .allowsHitTesting(false)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 2)
        .ignoresSafeArea(.keyboard)
    }

    /// Labels and icons not selected (the design's #bdb7ca).
    static var idle: Color { Color(hex: 0xBDB7CA) }

    /// Room to leave under each page so its last card scrolls clear of the bar.
    static var clearance: CGFloat { 96 }

    private func button(_ item: Item) -> some View {
        let on = selection == item.tab
        let key = item.tab.hashValue
        return Button {
            if on { sparks[key, default: 0] += 1 } else { bumps[key, default: 0] += 1 }
            withAnimation(.easeOut(duration: 0.2)) { selection = item.tab }
            onTap(item.tab)
        } label: {
            VStack(spacing: 6) {
                Group {
                    if item.icon == "v2.tiles" {
                        V2TilesIcon(size: 20)
                    } else {
                        Image(systemName: item.icon).font(.system(size: item.iconSize, weight: .medium))
                    }
                }
                .foregroundStyle(on ? V2.accent : Self.idle)
                .frame(width: 20, height: 20)
                .keyframeAnimator(initialValue: CGFloat(1), trigger: bumps[key] ?? 0) { icon, scale in
                    icon.scaleEffect(scale)
                } keyframes: { _ in
                    SpringKeyframe(1.28, duration: 0.14, spring: .snappy)
                    SpringKeyframe(0.94, duration: 0.14)
                    SpringKeyframe(1, duration: 0.3, spring: .bouncy)
                }
                .overlay {
                    SparkBurst(trigger: sparks[key] ?? 0, count: 10, spread: 22)
                        .frame(width: 70, height: 70)
                }
                Text(item.title).font(.inter(11.7)).tracking(-0.23).foregroundStyle(on ? V2.accent : Self.idle)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Leaves room under a pushed page's content for the floating tab bar. Root pages get this
    /// from the tab view; a page pushed onto a navigation stack has to ask for it itself.
    func tabBarClearance() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: HoloTabBar<Int>.clearance) }
    }
}
