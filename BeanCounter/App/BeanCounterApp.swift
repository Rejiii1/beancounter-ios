import CloudKit
import CoreData
import SwiftUI
import UIKit

@main
struct BeanCounterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var identity = Identity.shared
    private let persistence = Persistence.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.managedObjectContext, persistence.context)
                .environment(\.persistence, persistence)
                .environmentObject(identity)
                .tint(Theme.crema)
                .task { await identity.resolve(using: persistence) }
        }
    }
}

struct RootView: View {
    @Environment(\.persistence) private var persistence
    @EnvironmentObject private var identity: Identity
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "createdAt", ascending: true)]) private var households: FetchedResults<Household>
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
                Color(.systemBackground)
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

struct MainTabs: View {
    @ObservedObject var household: Household

    var body: some View {
        TabView {
            LogView(household: household)
                .tabItem { Label("Log", systemImage: "cup.and.saucer.fill") }
            StatsView(household: household)
                .tabItem { Label("Savings", systemImage: "chart.line.uptrend.xyaxis") }
            BeansView(household: household)
                .tabItem { Label("Beans", systemImage: "leaf.fill") }
            HistoryView(household: household)
                .tabItem { Label("History", systemImage: "clock.fill") }
            SettingsView(household: household)
                .tabItem { Label("Settings", systemImage: "gearshape") }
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
