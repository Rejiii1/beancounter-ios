import CloudKit
import Combine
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
                .preferredColorScheme(Demo.appearance)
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
        if let kept = HouseStore.mergeDuplicates(in: persistence),
           !households.contains(where: { $0.uuid?.uuidString == identity.activeHouseholdID && persistence.isInSharedStore($0) }) {
            identity.activeHouseholdID = kept
        }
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
    /// Bumped (debounced) whenever saved data changes, so screens that read
    /// through relationships redraw too.
    @Published var revision = 0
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
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var household: Household
    @StateObject private var nav = AppNav(tab: Demo.tab ?? .ledger)

    var body: some View {
        let canLog = persistence.canEdit(household)
        TabView(selection: $nav.tab) {
            TabScreen(household: household, title: household.displayName) { LedgerView(household: household) }
                .tabItem { Label("Ledger", systemImage: "chart.bar.fill") }
                .tag(AppTab.ledger)
            if canLog {
                TabScreen(household: household, title: "Log") { LogView(household: household) }
                    .tabItem { Label("Log", systemImage: "cup.and.saucer.fill") }
                    .tag(AppTab.log)
            }
            TabScreen(household: household, title: "Beans") { BeansView(household: household) }
                .tabItem { Label { Text("Beans") } icon: { Image(uiImage: BeanGlyph.image) } }
                .tag(AppTab.beans)
            TabScreen(household: household, title: "History") { HistoryView(household: household) }
                .tabItem { Label("History", systemImage: "clock.fill") }
                .tag(AppTab.history)
            TabScreen(household: household, title: "Setup") { SettingsView(household: household) }
                .tabItem { Label("Setup", systemImage: "slider.vertical.3") }
                .tag(AppTab.setup)
        }
        .tint(Theme.ink)
        .overlay(alignment: .bottom) {
            if let t = nav.toast {
                Text(t)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Theme.ink, in: Capsule())
                    .foregroundStyle(Theme.paper)
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                    .padding(.bottom, 100)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .environmentObject(nav)
        .environment(\.canEdit, canLog)
        .onReceive(NotificationCenter.default
            .publisher(for: .NSManagedObjectContextObjectsDidChange, object: persistence.context)
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)) { _ in
            nav.revision &+= 1
            WidgetSync.update(household)
        }
        .onAppear { WidgetSync.update(household) }
        .onChange(of: scenePhase) { _, phase in if phase != .active { WidgetSync.update(household) } }
        .onOpenURL { url in
            // beancounter://log, beancounter://ledger … from widgets.
            if url.scheme == "beancounter", let tab = AppTab(rawValue: url.host ?? "") {
                nav.tab = tab == .log && !canLog ? .ledger : tab
            }
        }
    }
}

/// A tab's navigation stack: large title, the logo on the left and my
/// initial on the right (opens Setup), over the paper background.
struct TabScreen<Content: View>: View {
    @EnvironmentObject private var identity: Identity
    @EnvironmentObject private var nav: AppNav
    @ObservedObject var household: Household
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        let me = HouseStore.me(in: household, memberID: identity.userID)
        NavigationStack {
            content
                .background(Theme.paper.ignoresSafeArea())
                .tint(Theme.cash)
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Image("Logo")
                            .resizable()
                            .frame(width: 30, height: 30)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .accessibilityHidden(true)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { nav.tab = .setup } label: {
                            BrewerBadge(name: me?.displayName ?? identity.name, colorHex: me?.colorHex, size: 30)
                        }
                        .accessibilityLabel("Your profile")
                    }
                }
        }
    }
}

/// The bean drawing as a template image, for the tab bar.
enum BeanGlyph {
    @MainActor static let image: UIImage = {
        let renderer = ImageRenderer(content: BeanIcon(size: 24, lineWidth: 2).foregroundStyle(.black))
        renderer.scale = 3
        return (renderer.uiImage ?? UIImage(systemName: "leaf")!).withRenderingMode(.alwaysTemplate)
    }()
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

private struct CanEditKey: EnvironmentKey {
    static let defaultValue = true
}

private struct PersistenceKey: EnvironmentKey {
    static let defaultValue: Persistence = .shared
}

extension EnvironmentValues {
    /// False for read-only people in a shared household. Worked out once per
    /// change in MainTabs instead of on every screen.
    var canEdit: Bool {
        get { self[CanEditKey.self] }
        set { self[CanEditKey.self] = newValue }
    }

    var persistence: Persistence {
        get { self[PersistenceKey.self] }
        set { self[PersistenceKey.self] = newValue }
    }
}
