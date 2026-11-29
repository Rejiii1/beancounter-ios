import CloudKit
import CoreData
import SwiftUI
import UIKit

/// Invite people to the household (CloudKit share over Messages), manage who's
/// in, and switch between my household and ones shared with me.
struct SharingSection: View {
    @Environment(\.persistence) private var persistence
    @EnvironmentObject private var identity: Identity
    @ObservedObject var household: Household
    let households: [Household]

    @State private var preparing = false
    @State private var error: String?

    var body: some View {
        Section {
            if households.count > 1 {
                Picker("Showing", selection: Binding(
                    get: { household.uuid?.uuidString ?? "" },
                    set: { identity.activeHouseholdID = $0 }
                )) {
                    ForEach(households, id: \.objectID) { h in
                        Text(h.displayName + (persistence.isInSharedStore(h) ? " (shared with you)" : ""))
                            .tag(h.uuid?.uuidString ?? "")
                    }
                }
            }
            if persistence.canShare, let id = persistence.cloudKitContainerID {
                if !persistence.isInSharedStore(household) {
                    ShareLink(
                        item: HouseholdInvite(householdID: household.objectID, containerID: id),
                        preview: SharePreview("Join \(household.displayName) on BeanCounter")
                    ) {
                        Label("Invite people", systemImage: "person.badge.plus")
                    }
                }
                if persistence.existingShare(for: household) != nil {
                    Button {
                        Task { await manage() }
                    } label: {
                        Label(preparing ? "Opening…" : (persistence.isInSharedStore(household) ? "See who's in / leave" : "Manage people"),
                              systemImage: "person.2.badge.gearshape")
                    }
                    .disabled(preparing)
                }
            } else {
                Label("Sign in to iCloud in the Settings app to share with your household.", systemImage: "icloud.slash")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Sharing")
        } footer: {
            Text("Invites go through Messages or Mail, and everyone needs iCloud. The household's cups and photos are stored in its creator's iCloud.")
        }
        .alert("Couldn't open sharing", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    @MainActor
    private func manage() async {
        preparing = true
        defer { preparing = false }
        do {
            let (share, container) = try await persistence.share(household)
            CloudSharing.present(share: share, container: container, household: household, persistence: persistence)
        } catch {
            SyncLog.shared.add("Open sharing", ok: false, error: error)
            self.error = "Check that you're signed in to iCloud and online, then try again."
        }
    }
}

/// What the Invite button hands to the system share sheet. The share is only
/// created (or reused) when the person actually picks Messages, Mail or Copy Link.
struct HouseholdInvite: Transferable {
    let householdID: NSManagedObjectID
    let containerID: String

    static var transferRepresentation: some TransferRepresentation {
        CKShareTransferRepresentation { invite in
            let options = CKAllowedSharingOptions(
                allowedParticipantPermissionOptions: .any,
                allowedParticipantAccessOptions: .specifiedRecipientsOnly
            )
            return .prepareShare(container: CKContainer(identifier: invite.containerID), allowedSharingOptions: options) {
                try await HouseholdInvite.makeShare(invite.householdID)
            }
        }
    }

    @MainActor
    static func makeShare(_ id: NSManagedObjectID) async throws -> CKShare {
        let persistence = Persistence.shared
        do {
            guard let household = try persistence.context.existingObject(with: id) as? Household else {
                throw CocoaError(.fileNoSuchFile)
            }
            let (share, _) = try await persistence.share(household)
            SyncLog.shared.add("Create invite: \(share.url == nil ? "no link yet" : "link ready")", ok: share.url != nil)
            return share
        } catch {
            SyncLog.shared.add("Create invite", ok: false, error: error)
            throw error
        }
    }
}

/// Presents Apple's sharing controller for managing who's in.
enum CloudSharing {
    static func present(share: CKShare, container: CKContainer, household: Household, persistence: Persistence) {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowReadWrite, .allowReadOnly, .allowPrivate]
        let delegate = Delegate(household: household, persistence: persistence)
        controller.delegate = delegate
        objc_setAssociatedObject(controller, &Delegate.key, delegate, .OBJC_ASSOCIATION_RETAIN)
        topViewController()?.present(controller, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    final class Delegate: NSObject, UICloudSharingControllerDelegate {
        static var key: UInt8 = 0
        let household: Household
        let persistence: Persistence

        init(household: Household, persistence: Persistence) {
            self.household = household
            self.persistence = persistence
        }

        func itemTitle(for csc: UICloudSharingController) -> String? { household.displayName }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            SyncLog.shared.add("Save share", ok: false, error: error)
        }

        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
            if let share = csc.share { persistence.persistUpdated(share, for: household) }
        }

        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            if let share = csc.share { persistence.stoppedSharing(share, for: household) }
        }
    }
}
