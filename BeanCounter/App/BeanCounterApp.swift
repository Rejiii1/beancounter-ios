import CloudKit
import CoreData
import SwiftUI
import UIKit

@main
struct BeanCounterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var identity = Identity.shared
    private let persistence = Persistence.shared

    init() {
        if Demo.isOn { Demo.seed(Persistence.shared, identity: Identity.shared) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.managedObjectContext, persistence.context)
                .environment(\.persistence, persistence)
                .environmentObject(identity)
                .tint(Theme.cash)
                .task { await identity.resolve(using: persistence) }
        }
    }
}

struct RootView: View {
    @Environment(\.persistence) private var persistence
    @EnvironmentObject private var identity: Identity
    @FetchRequest(fetchRequest: HouseStore.householdsRequest) private var households: FetchedResults<Household>
    @AppStorage(OnboardingView.doneKey) private var onboarded = false

    var body: some View {
        Group {
            if let household = HouseStore.active(identity.activeHouseholdID, in: persistence) {
                MainTabs(household: household)
                    .id(household.objectID)
            } else if onboarded {
                ProgressView("Setting up…")
                    .task { HouseStore.createHousehold(in: persistence) }
            } else {
                Theme.paper.ignoresSafeArea()
            }
        }
        .fullScreenCover(isPresented: Binding(get: { !onboarded }, set: { onboarded = !$0 })) {
            OnboardingView()
        }
        .onChange(of: households.count, initial: true) { _, _ in householdsChanged() }
    }

    private func householdsChanged() {
        if UserDefaults.standard.bool(forKey: HouseStore.switchToSharedKey),
           let shared = households.last(where: { persistence.isInSharedStore($0) }) {
            UserDefaults.standard.set(false, forKey: HouseStore.switchToSharedKey)
            identity.activeHouseholdID = shared.uuid?.uuidString ?? ""
        }
        HouseStore.removeEmptyDuplicates(in: persistence, keeping: identity.activeHouseholdID)
        if let h = HouseStore.active(identity.activeHouseholdID, in: persistence) {
            HouseStore.ensureMe(in: h, memberID: identity.userID, name: identity.name, persistence: persistence)
        }
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case ledger, log, beans, history, setup
    var id: String { rawValue }

    var label: String {
        switch self {
        case .ledger: "Ledger"
        case .log: "Log"
        case .beans: "Beans"
        case .history: "History"
        case .setup: "Setup"
        }
    }
}

/// Which tab is showing and the toast at the bottom, shared by every screen.
final class AppNav: ObservableObject {
    @Published var tab: AppTab
    @Published var toast: String?
    @Published var addMachine = false
    private var toastTask: Task<Void, Never>?

    init(tab: AppTab = .ledger) { self.tab = tab }

    func flash(_ text: String) {
        toastTask?.cancel()
        withAnimation(.spring(duration: 0.3)) { toast = text }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation { self.toast = nil }
        }
    }
}

struct MainTabs: View {
    @Environment(\.persistence) private var persistence
    @EnvironmentObject private var identity: Identity
    @ObservedObject var household: Household
    @StateObject private var nav = AppNav(tab: Demo.tab ?? .ledger)

    var body: some View {
        let canLog = persistence.canEdit(household)
        let tabs = AppTab.allCases.filter { $0 != .log || canLog }
        VStack(spacing: 0) {
            AppHeader(household: household)
            ZStack {
                switch nav.tab {
                case .ledger: LedgerView(household: household)
                case .log: LogView(household: household)
                case .beans: BeansView(household: household)
                case .history: HistoryView(household: household)
                case .setup: SettingsView(household: household)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .background(Theme.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TabBar(tabs: tabs, selection: $nav.tab)
        }
        .overlay(alignment: .bottom) {
            if let t = nav.toast {
                Text(t)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.paper)
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                    .padding(.bottom, 90)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .environmentObject(nav)
    }
}

/// Logo + household name on the left, my initial on the right (opens Setup).
struct AppHeader: View {
    @EnvironmentObject private var identity: Identity
    @EnvironmentObject private var nav: AppNav
    @ObservedObject var household: Household

    var body: some View {
        let me = HouseStore.me(in: household, memberID: identity.userID)
        HStack(spacing: 10) {
            Image("Logo")
                .resizable()
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(household.displayName)
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer()
            Button { nav.tab = .setup } label: {
                BrewerBadge(name: me?.displayName ?? identity.name, colorHex: me?.colorHex, size: 36)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Your profile")
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(Theme.paper)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
    }
}

struct TabBar: View {
    let tabs: [AppTab]
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let active = selection == tab
                Button {
                    selection = tab
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    VStack(spacing: 4) {
                        TabIcon(tab: tab, active: active)
                            .frame(height: 24)
                            .scaleEffect(active ? 1.1 : 1)
                        Text(tab.label)
                            .font(.system(size: 10, weight: .medium))
                            .tracking(0.3)
                    }
                    .foregroundStyle(active ? Theme.ink : Theme.muted.opacity(0.6))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .background(.ultraThinMaterial)
        .background(Theme.paper.opacity(0.9))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

private struct TabIcon: View {
    let tab: AppTab
    let active: Bool

    var body: some View {
        let weight: Font.Weight = active ? .regular : .light
        switch tab {
        case .ledger: Image(systemName: "chart.bar").font(.system(size: 20, weight: weight))
        case .log: Image(systemName: "cup.and.saucer").font(.system(size: 20, weight: weight))
        case .beans: BeanIcon(size: 22, lineWidth: active ? 2 : 1.6)
        case .history: Image(systemName: "clock").font(.system(size: 20, weight: weight))
        case .setup: Image(systemName: "slider.vertical.3").font(.system(size: 20, weight: weight))
        }
    }
}

/// Accepting a household invite arrives through the scene delegate, so SwiftUI
/// needs a small UIKit bridge.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Persistence.shared.accept(metadata)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Persistence.shared.accept(cloudKitShareMetadata)
    }
}

private struct PersistenceKey: EnvironmentKey {
    static let defaultValue: Persistence = .shared
}

extension EnvironmentValues {
    var persistence: Persistence {
        get { self[PersistenceKey.self] }
        set { self[PersistenceKey.self] = newValue }
    }
}
