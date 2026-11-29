import CloudKit
import CoreData
import Foundation

/// Keeps the last few iCloud sync events so problems are visible in Settings
/// instead of failing silently. Holds no user content, only event types and errors.
final class SyncLog: ObservableObject {
    static let shared = SyncLog()

    struct Entry: Identifiable {
        let id = UUID()
        let date: Date
        let title: String
        let detail: String
        let ok: Bool
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var accountStatus = "Checking…"
    private var observer: NSObjectProtocol?

    func start(_ cloudKit: NSPersistentCloudKitContainer, sharedStoreID: String?, containerID: String) {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: cloudKit, queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event, event.endDate != nil else { return }
            let kind: String
            switch event.type {
            case .setup: kind = "Setup"
            case .import: kind = "Download"
            case .export: kind = "Upload"
            @unknown default: kind = "Sync"
            }
            let store = event.storeIdentifier == sharedStoreID ? "shared" : "private"
            self?.add("\(kind) (\(store))", ok: event.succeeded, error: event.error)
        }
        do {
            CKContainer(identifier: containerID).accountStatus { [weak self] status, error in
                let text: String
                switch status {
                case .available: text = "Signed in"
                case .noAccount: text = "Not signed in"
                case .restricted: text = "Restricted"
                case .temporarilyUnavailable: text = "Temporarily unavailable"
                case .couldNotDetermine: text = "Unknown" + (error.map { ": \($0.localizedDescription)" } ?? "")
                @unknown default: text = "Unknown"
                }
                DispatchQueue.main.async { self?.accountStatus = text }
            }
        }
    }

    /// Domain, code, reason and any underlying errors, so wrapper errors like
    /// Core Data's 134060 show their real cause.
    static func describe(_ e: NSError, depth: Int = 0) -> String {
        var lines = ["\(e.domain) \(e.code): \(e.localizedDescription)"]
        let full = String(describing: e)
        if depth == 0, full.contains("server message") || full.contains("partial errors") {
            lines.append(full)
        }
        if let reason = e.localizedFailureReason { lines.append("reason: \(reason)") }
        for (key, value) in e.userInfo where key != NSUnderlyingErrorKey && key != NSLocalizedDescriptionKey {
            if let s = value as? String {
                lines.append("\(key): \(s)")
            } else if let ex = value as? NSException {
                lines.append("\(key): \(ex.name.rawValue) \(ex.reason ?? "")")
            } else if !(value is NSError), !(value is [NSError]) {
                lines.append("\(key): \(String(String(describing: value).prefix(400)))")
            }
        }
        if depth < 3 {
            var underlying: [NSError] = []
            if let u = e.userInfo[NSUnderlyingErrorKey] as? NSError { underlying.append(u) }
            if let many = e.userInfo["NSMultipleUnderlyingErrorsKey"] as? [NSError] { underlying += many }
            if let partial = e.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: NSError] {
                underlying += partial.values.prefix(3)
            }
            for u in underlying { lines.append("↳ " + describe(u, depth: depth + 1)) }
        }
        return lines.joined(separator: "\n")
    }

    func add(_ title: String, ok: Bool, error: Error? = nil) {
        let detail = error.map { String(SyncLog.describe($0 as NSError).prefix(2500)) } ?? (ok ? "OK" : "Failed")
        let entry = Entry(date: Date(), title: title, detail: detail, ok: ok)
        if Thread.isMainThread {
            entries = Array(([entry] + entries).prefix(30))
        } else {
            DispatchQueue.main.async { self.entries = Array(([entry] + self.entries).prefix(30)) }
        }
    }
}
