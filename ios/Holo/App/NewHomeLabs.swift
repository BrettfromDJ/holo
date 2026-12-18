import SwiftUI

/// Home is about what's happening across the hobby (`MarketHomeView`); Collection has a
/// Summary | Cards switch at the top: Summary is what Overview showed (`HomeView`), Cards is the
/// grid (`CollectionView`). The switch's choice is kept on the phone.
enum CollectionMode {
    static let key = "collection-mode"

    /// Screenshot and speed runs (`-HoloDemo`) set it every launch, so one test's choice never
    /// carries into the next (the simulator keeps settings between launches):
    /// `-HoloCollectionMode summary|cards` if given; Summary for `-HoloPage` (its pages open from
    /// Summary's menu); Cards for `-HoloTab collection` (the grid); else Summary.
    /// Outside those runs the app always opens on Summary (the owner's call: Portfolio opens on
    /// Summary at launch; switching to Cards holds only until the app is closed).
    static func applyLaunchArguments() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-HoloDemo") else {
            UserDefaults.standard.set("summary", forKey: key)
            return
        }
        let mode = Demo.value("-HoloCollectionMode")
            ?? (Demo.value("-HoloPage") != nil ? "summary" : Demo.value("-HoloTab") == "collection" ? "cards" : "summary")
        UserDefaults.standard.set(mode, forKey: key)
    }
}

/// The Collection tab: Summary (what Overview showed) or Cards (the grid).
struct CollectionTabRoot: View {
    var onScan: () -> Void
    @AppStorage(CollectionMode.key) private var mode = "summary"

    var body: some View {
        if mode == "summary" { HomeView(onScan: onScan) } else { CollectionView(onScan: onScan) }
    }
}

/// Summary and Cards as tabs centred at the top of the page (the owner's call; were two big
/// titles): one glass capsule, the one you're on filled white with dark text, like our chips.
/// The page's own buttons sit on the right.
struct CollectionTitles<Trailing: View>: View {
    @AppStorage(CollectionMode.key) private var mode = "summary"
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var trailing: Trailing

    init(@ViewBuilder trailing: () -> Trailing) { self.trailing = trailing() }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                ForEach([("summary", "Summary"), ("cards", "Cards")], id: \.0) { value, title in
                    let on = mode == value
                    Button {
                        guard !on else { return }
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { mode = value }
                    } label: {
                        Text(title).font(.geist(15, .semibold))
                            .foregroundStyle(on ? Theme.background : Color.white.opacity(0.75))
                            .frame(width: 92, height: 34)
                            .background {
                                if on {
                                    Capsule().fill(Color.white).matchedGeometryEffect(id: "pill", in: pill)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(3)
            .liquidGlass(in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 1).allowsHitTesting(false))
            HStack {
                Spacer(minLength: 0)
                trailing
            }
        }
        .frame(minHeight: 44)
        .padding(.top, 4)
        .sensoryFeedback(.selection, trigger: mode)
    }
}

extension CollectionTitles where Trailing == EmptyView {
    init() { self.trailing = EmptyView() }
}

extension View {
    /// Collection's top: no bar (the Summary / Cards titles are in the page, like Home's).
    func collectionPageTitle() -> some View {
        toolbar(.hidden, for: .navigationBar)
    }
}
