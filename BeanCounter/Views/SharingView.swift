import CloudKit
import CoreData
import SwiftUI
import UIKit

/// Invite people to the household (CloudKit share over Messages), manage who's
/// in, and switch between my household and ones shared with me.
struct SharingCard: View {
    @Environment(\.persistence) private var persistence
    @EnvironmentObject private var identity: Identity
    @ObservedObject var household: Household
    let households: [Household]

    @State private var preparing = false
    @State private var error: String?

    var body: some View {
        let shared = persistence.isInSharedStore(household)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "person.2")
                    .foregroundStyle(Theme.crema)
                    .frame(width: 40, height: 40)
                    .background(Theme.crema.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(household.displayName).font(.headline)
                    Text(shared ? "Shared with you" : "You are the owner here").font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if persistence.canShare, let id = persistence.cloudKitContainerID {
                if !shared {
                    ShareLink(
                        item: HouseholdInvite(householdID: household.objectID, containerID: id),
                        preview: SharePreview("Join \(household.displayName) on BeanCounter")
                    ) {
                        Label("Invite people", systemImage: "person.badge.plus")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.cash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.white)
                    }
                }
                if persistence.existingShare(for: household) != nil {
                    Button(preparing ? "Opening…" : (shared ? "See who's in / leave" : "Manage people")) {
                        Task { await manage() }
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(preparing)
                }
                Text("Invites go through Messages or Mail, and everyone needs iCloud. The household's cups and photos are stored in its creator's iCloud.")
                    .font(.caption).foregroundStyle(Theme.muted)
            } else {
                Label("Sign in to iCloud in the Settings app to share with your household.", systemImage: "icloud.slash")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            if households.count > 1 {
                Rectangle().fill(Theme.line).frame(height: 1)
                Eyebrow("Switch household")
                ForEach(households, id: \.objectID) { h in
                    Button {
                        identity.activeHouseholdID = h.uuid?.uuidString ?? ""
                    } label: {
                        HStack {
                            Text(h.displayName).font(.subheadline.weight(h == household ? .semibold : .regular))
                            Spacer()
                            Text(persistence.isInSharedStore(h) ? "SHARED" : "MINE")
                                .font(.system(size: 10, weight: .medium)).tracking(0.5).foregroundStyle(Theme.muted)
                            if h == household { Image(systemName: "checkmark").font(.caption).foregroundStyle(Theme.cash) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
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
