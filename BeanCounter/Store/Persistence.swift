import CloudKit
import CoreData
import Foundation

/// Owns the Core Data stack. With iCloud: a private store (my household) and a
/// shared store (households others shared with me), both mirrored by
/// NSPersistentCloudKitContainer. Without iCloud: one local store at the same
/// path, so signing in later starts syncing what's there.
///
/// The CloudKit schema is not created from the app. schema/cloudkit.ckdb is
/// imported with cktool and deployed to Production before any TestFlight build,
/// because TestFlight always uses Production.
final class Persistence {
    enum Mode: Equatable { case iCloud, localOnly, inMemory }

    let container: NSPersistentContainer
    let mode: Mode
    private(set) var privateStore: NSPersistentStore?
    private(set) var sharedStore: NSPersistentStore?
    let cloudKitContainerID: String?

    var context: NSManagedObjectContext { container.viewContext }
    var cloudKit: NSPersistentCloudKitContainer? { mode == .iCloud ? container as? NSPersistentCloudKitContainer : nil }
    var canShare: Bool { cloudKit != nil && sharedStore != nil }

    static let shared = Persistence(inMemory: Demo.isOn)

    init(inMemory: Bool = false) {
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let id = Bundle.main.object(forInfoDictionaryKey: "CloudKitContainerIdentifier") as? String
        let validID = (id?.isEmpty == false && id?.contains("$(") == false) ? id : nil

        if inMemory || isTesting {
            let c = NSPersistentContainer(name: "BeanCounter", managedObjectModel: CoreDataModel.model)
            let d = NSPersistentStoreDescription()
            d.type = NSInMemoryStoreType
            c.persistentStoreDescriptions = [d]
            c.loadPersistentStores { _, _ in }
            container = c
            mode = .inMemory
            cloudKitContainerID = nil
            privateStore = c.persistentStoreCoordinator.persistentStores.first
            Persistence.configure(c.viewContext)
            return
        }

        let dir = Persistence.storeDirectory()
        if let validID, FileManager.default.ubiquityIdentityToken != nil {
            let c = NSPersistentCloudKitContainer(name: "BeanCounter", managedObjectModel: CoreDataModel.model)
            let priv = Persistence.description(dir.appendingPathComponent("private.sqlite"))
            let privOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: validID)
            privOptions.databaseScope = .private
            priv.cloudKitContainerOptions = privOptions
            let shared = Persistence.description(dir.appendingPathComponent("shared.sqlite"))
            let sharedOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: validID)
            sharedOptions.databaseScope = .shared
            shared.cloudKitContainerOptions = sharedOptions
            c.persistentStoreDescriptions = [priv, shared]
            var failed = false
            c.loadPersistentStores { _, error in
                if let error {
                    failed = true
                    SyncLog.shared.add("Open iCloud store", ok: false, error: error)
                }
            }
            if !failed {
                container = c
                mode = .iCloud
                cloudKitContainerID = validID
                privateStore = c.persistentStoreCoordinator.persistentStore(for: priv.url!)
                sharedStore = c.persistentStoreCoordinator.persistentStore(for: shared.url!)
                SyncLog.shared.start(c, sharedStoreID: sharedStore?.identifier, containerID: validID)
                Persistence.configure(c.viewContext)
                return
            }
        }

        let c = NSPersistentContainer(name: "BeanCounter", managedObjectModel: CoreDataModel.model)
        let local = Persistence.description(dir.appendingPathComponent("private.sqlite"))
        c.persistentStoreDescriptions = [local]
        var failed = false
        c.loadPersistentStores { _, error in if error != nil { failed = true } }
        if failed {
            let d = NSPersistentStoreDescription()
            d.type = NSInMemoryStoreType
            c.persistentStoreDescriptions = [d]
            c.loadPersistentStores { _, _ in }
            mode = .inMemory
        } else {
            mode = .localOnly
        }
        container = c
        cloudKitContainerID = nil
        privateStore = c.persistentStoreCoordinator.persistentStores.first
        Persistence.configure(c.viewContext)
    }

    static var cloudKitEnvironment: String {
        #if DEBUG
        return "Development"
        #else
        return "Production"
        #endif
    }

    private static func storeDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("BeanCounter", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func description(_ url: URL) -> NSPersistentStoreDescription {
        let d = NSPersistentStoreDescription(url: url)
        d.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        d.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        d.setOption(FileProtectionType.completeUntilFirstUserAuthentication as NSObject, forKey: NSPersistentStoreFileProtectionKey)
        return d
    }

    private static func configure(_ context: NSManagedObjectContext) {
        context.automaticallyMergesChangesFromParent = true
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    // MARK: Stores

    func store(of object: NSManagedObject) -> NSPersistentStore? {
        object.objectID.persistentStore ?? privateStore
    }

    func isInSharedStore(_ object: NSManagedObject) -> Bool {
        guard let sharedStore else { return false }
        return object.objectID.persistentStore == sharedStore
    }

    // MARK: Sharing

    func existingShare(for household: Household) -> CKShare? {
        guard let cloudKit, !household.objectID.isTemporaryID else { return nil }
        return (try? cloudKit.fetchShares(matching: [household.objectID]))?[household.objectID]
    }

    /// Read-only participants can look but not log.
    func canEdit(_ household: Household) -> Bool {
        guard isInSharedStore(household), let share = existingShare(for: household) else { return true }
        return share.currentUserParticipant?.permission == .readWrite
            || share.currentUserParticipant?.role == .owner
    }

    func share(_ household: Household) async throws -> (CKShare, CKContainer) {
        guard let cloudKit else { throw CocoaError(.featureUnsupported) }
        if let existing = existingShare(for: household), let id = cloudKitContainerID {
            return (existing, CKContainer(identifier: id))
        }
        let (_, share, ckContainer) = try await cloudKit.share([household], to: nil)
        share[CKShare.SystemFieldKey.title] = household.displayName as CKRecordValue
        share.publicPermission = .none
        return (share, ckContainer)
    }

    func accept(_ metadata: CKShare.Metadata) {
        guard let cloudKit, let sharedStore else { return }
        UserDefaults.standard.set(true, forKey: HouseStore.switchToSharedKey)
        cloudKit.acceptShareInvitations(from: [metadata], into: sharedStore) { _, error in
            SyncLog.shared.add("Accept invite", ok: error == nil, error: error)
        }
    }

    func persistUpdated(_ share: CKShare, for household: Household) {
        guard let cloudKit, let target = store(of: household) else { return }
        cloudKit.persistUpdatedShare(share, in: target) { _, _ in }
    }

    /// Called when sharing stops. A participant who leaves drops the local copy;
    /// the owner keeps everything as private data.
    func stoppedSharing(_ share: CKShare, for household: Household) {
        guard let cloudKit, let sharedStore, isInSharedStore(household) else { return }
        cloudKit.purgeObjectsAndRecordsInZone(with: share.recordID.zoneID, in: sharedStore) { _, _ in }
    }
}
