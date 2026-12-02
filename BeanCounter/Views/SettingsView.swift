import CloudKit
import CoreData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.canEdit) private var canEdit
    @EnvironmentObject private var identity: Identity
    @EnvironmentObject private var nav: AppNav
    @ObservedObject var household: Household
    @FetchRequest(fetchRequest: HouseStore.householdsRequest) private var households: FetchedResults<Household>

    @State private var importing = false
    @State private var message: String?
    @State private var exportURL: URL?
    @State private var editingMachine: Machine?
    @State private var addingMachine = false
    @State private var editingComparison: Comparison?
    @State private var addingComparison = false
    @State private var addingBrewer = false
    @State private var renamingBrewer: Brewer?
    @State private var renamingHousehold = false
    @State private var newName = ""
    @State private var showSync = false
    @State private var confirmErase = false

    var body: some View {
        Screen {
            Eyebrow("You").padding(.leading, 4)
            youCard

            HStack {
                Eyebrow("Household")
                Spacer()
                if canEdit {
                    Button("Rename") {
                        newName = household.name ?? ""
                        renamingHousehold = true
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.cash)
                }
            }
            .padding(.horizontal, 4)
            SharingCard(household: household, households: Array(households))

            HouseholdSettingsCard(household: household, canEdit: canEdit)

            listHeader("Machines", canAdd: canEdit) { addingMachine = true }
            ListCard(items: household.sortedMachines, empty: "No machines yet.") { m in
                RowButton(title: m.displayName + (m.isActive ? "" : " (retired)"),
                          subtitle: machineSubtitle(m), enabled: canEdit) { editingMachine = m }
            }

            listHeader("Comparison prices", canAdd: canEdit) { addingComparison = true }
            ListCard(items: household.sortedComparisons, empty: "Add what a cup costs out.") { c in
                RowButton(title: c.displayLabel, trailing: Fmt.money(Int(c.priceCents), household.symbol), enabled: canEdit) {
                    editingComparison = c
                }
            }

            listHeader("Who makes coffee", canAdd: canEdit) { addingBrewer = true }
            ListCard(items: household.sortedBrewers, empty: "Nobody yet.") { b in
                brewerRow(b, canEdit: canEdit)
            }
            Text("People who join a shared household are added on their own. Add someone here to log cups for them without an invite.")
                .font(.caption).foregroundStyle(Theme.muted).padding(.horizontal, 4)

            Eyebrow("Data").padding(.leading, 4)
            VStack(spacing: 10) {
                Button("Export JSON backup", action: export).buttonStyle(OutlineButtonStyle())
                if canEdit {
                    Button("Import backup or web export") { importing = true }.buttonStyle(OutlineButtonStyle())
                }
            }
            .card(padding: 16)
            Text("Everything lives on your phone and in your iCloud, with no server. The export is a portable copy of this household, and the web app's JSON export imports here once.")
                .font(.caption).foregroundStyle(Theme.muted).padding(.horizontal, 4)

            Eyebrow("Help").padding(.leading, 4)
            VStack(spacing: 0) {
                LinkRow(title: "Help & support", systemImage: "questionmark.circle", url: AppLinks.support)
                Rectangle().fill(Theme.line).frame(height: 1)
                LinkRow(title: "Privacy policy", systemImage: "hand.raised", url: AppLinks.privacy)
                Rectangle().fill(Theme.line).frame(height: 1)
                RowButton(title: "Sync details", subtitle: storageText, enabled: true) { showSync = true }
            }
            .card(padding: 0)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Button("Erase all my data") { confirmErase = true }
                .buttonStyle(OutlineButtonStyle(tint: Theme.red))
                .padding(.top, 8)

            Text("BeanCounter v\(version)")
                .font(.caption)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { importFile(url) }
        }
        .sheet(item: Binding(get: { exportURL.map(ExportItem.init) }, set: { exportURL = $0?.url })) { item in
            ShareSheet(items: [item.url])
        }
        .sheet(item: $editingMachine) { m in NavigationStack { MachineEditor(household: household, machine: m) } }
        .sheet(isPresented: $addingMachine) { NavigationStack { MachineEditor(household: household, machine: nil) } }
        .sheet(item: $editingComparison) { c in
            NavigationStack { ComparisonEditor(household: household, comparison: c) }.presentationDetents([.medium])
        }
        .sheet(isPresented: $addingComparison) {
            NavigationStack { ComparisonEditor(household: household, comparison: nil) }.presentationDetents([.medium])
        }
        .sheet(isPresented: $showSync) { NavigationStack { SyncDetailsView() } }
        .alert("Add a person", isPresented: $addingBrewer) {
            TextField("Name", text: $newName)
            Button("Add") {
                if !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                    HouseStore.addBrewer(named: newName, to: household, in: persistence)
                }
                newName = ""
            }
            Button("Cancel", role: .cancel) { newName = "" }
        }
        .alert("Rename", isPresented: Binding(get: { renamingBrewer != nil }, set: { if !$0 { renamingBrewer = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") {
                if let b = renamingBrewer, !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                    HouseStore.rename(b, to: newName, in: persistence.context)
                    if b.memberID == identity.userID { identity.displayName = Clean.text(newName, max: Limits.nameChars) }
                }
                newName = ""
            }
            Button("Cancel", role: .cancel) { newName = "" }
        }
        .alert("Rename household", isPresented: $renamingHousehold) {
            TextField("Household name", text: $newName)
            Button("Save") {
                let n = Clean.text(newName, max: Limits.nameChars)
                if !n.isEmpty {
                    household.name = n
                    HouseStore.save(persistence.context)
                }
                newName = ""
            }
            Button("Cancel", role: .cancel) { newName = "" }
        }
        .confirmationDialog("Erase all your data?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase everything", role: .destructive) {
                // Leave this screen first, then delete, so nothing on it reads a deleted object.
                identity.activeHouseholdID = ""
                UserDefaults.standard.set(false, forKey: OnboardingView.doneKey)
                DispatchQueue.main.async { HouseStore.eraseMyData(in: persistence) }
            }
        } message: {
            Text("Deletes your household's cups, beans, machines and photos from this iPhone and from your iCloud on all your devices. People you invited lose access too. Households others shared with you aren't touched; leave those from Sharing. This can't be undone, so export a backup first if you might want it.")
        }
        .alert("Import", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .onAppear(perform: openRequestedMachine)
        .onChange(of: nav.addMachine) { _, _ in openRequestedMachine() }
    }

    private func openRequestedMachine() {
        guard nav.addMachine else { return }
        nav.addMachine = false
        addingMachine = true
    }

    private var youCard: some View {
        let me = HouseStore.me(in: household, memberID: identity.userID)
        return Button {
            newName = me?.name ?? identity.displayName
            renamingBrewer = me
        } label: {
            HStack(spacing: 12) {
                BrewerBadge(name: me?.displayName ?? identity.name, colorHex: me?.colorHex)
                VStack(alignment: .leading, spacing: 2) {
                    Text(me?.displayName ?? identity.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(persistence.isInSharedStore(household) ? "member · signed in with iCloud" : "owner · signed in with iCloud")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.muted.opacity(0.6))
            }
            .card(padding: 16)
        }
        .buttonStyle(PressStyle())
        .disabled(me == nil)
    }

    private func listHeader(_ title: String, canAdd: Bool, add: @escaping () -> Void) -> some View {
        HStack {
            Eyebrow(title)
            Spacer()
            if canAdd {
                Button(action: add) { Label("Add", systemImage: "plus").font(.subheadline.weight(.medium)) }
                    .foregroundStyle(Theme.cash)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    @ViewBuilder
    private func brewerRow(_ b: Brewer, canEdit: Bool) -> some View {
        HStack(spacing: 12) {
            BrewerBadge(name: b.displayName, colorHex: b.colorHex, size: 30)
            Text(b.displayName).font(.subheadline.weight(.medium))
            if b.memberID == identity.userID { Text("(you)").font(.caption).foregroundStyle(Theme.muted) }
            Spacer()
            if !b.isActive { Text("hidden").font(.caption).foregroundStyle(Theme.muted) }
            if canEdit {
                Menu {
                    Button("Rename") {
                        newName = b.name ?? ""
                        renamingBrewer = b
                    }
                    Button(b.isActive ? "Hide from the log screen" : "Show on the log screen") {
                        b.isActive.toggle()
                        HouseStore.save(persistence.context)
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Theme.muted).frame(width: 32, height: 32)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func machineSubtitle(_ m: Machine) -> String {
        var s = Fmt.money(m.totalCostCents, household.symbol)
        if let d = m.purchaseDate { s += " · since \(d.formatted(date: .abbreviated, time: .omitted))" }
        return s
    }

    private var storageText: String {
        switch persistence.mode {
        case .iCloud: return persistence.isInSharedStore(household) ? "iCloud, shared with you" : "iCloud"
        case .localOnly: return "This iPhone only (sign in to iCloud to sync)"
        case .inMemory: return "Temporary"
        }
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    private func export() {
        do {
            let data = try HouseStore.exportFile(household)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("beancounter-backup-\(Date().formatted(.iso8601.year().month().day())).json")
            try data.write(to: url, options: .atomic)
            exportURL = url
        } catch {
            message = "Couldn't make the backup file."
        }
    }

    private func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= Limits.fileBytes else { throw BackupFile.ImportError.tooLarge }
            let data = try Data(contentsOf: url)
            let isWeb = WebImport.isWebExport(data)
            let file = try (isWeb ? WebImport.convert(data) : BackupFile.decode(data))
            let fresh = (household.brews ?? []).isEmpty
            let r = HouseStore.importFile(file, into: household, applySettings: fresh || isWeb, in: persistence)
            var text = "Added \(r.brews) cups, \(r.beans) bags and \(r.machines) machines."
            if r.skipped > 0 { text += " \(r.skipped) cups were already here." }
            message = text
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "That file couldn't be read."
        }
    }
}

enum AppLinks {
    static let support = URL(string: "https://rejiii1.github.io/beancounter-ios/support.html")!
    static let privacy = URL(string: "https://rejiii1.github.io/beancounter-ios/privacy.html")!
}

struct LinkRow: View {
    let title: String
    let systemImage: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                Image(systemName: systemImage).foregroundStyle(Theme.cash).frame(width: 22)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Theme.muted.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A card holding rows separated by hairlines.
struct ListCard<Item: NSManagedObject, Row: View>: View {
    let items: [Item]
    let empty: String
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            if items.isEmpty {
                Text(empty).font(.subheadline).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            ForEach(Array(items.enumerated()), id: \.element.objectID) { i, item in
                if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                row(item)
            }
        }
        .card(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct RowButton: View {
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let subtitle { Text(subtitle).font(.caption.monospacedDigit()).foregroundStyle(Theme.muted) }
                }
                Spacer()
                if let trailing { Text(trailing).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.muted) }
                if enabled { Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.muted.opacity(0.6)) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

private struct ExportItem: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

private struct HouseholdSettingsCard: View {
    @Environment(\.persistence) private var persistence
    @ObservedObject var household: Household
    let canEdit: Bool

    @State private var symbol = ""
    @State private var homeCost: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Eyebrow("Settings")
            HStack(spacing: 12) {
                FieldBlock(label: "Currency") {
                    TextField("$", text: $symbol).inputBox().onSubmit(save)
                }
                .frame(width: 100)
                FieldBlock(label: "Home cost per cup") {
                    MoneyInput(cents: $homeCost, symbol: household.symbol)
                }
            }
            Text("Beans, milk, power. Used when a cup has no priced bag and its machine has no cost of its own.")
                .font(.caption).foregroundStyle(Theme.muted).padding(.top, -12)
            FieldBlock(label: "Compare savings against", hint: "Your usual 'what it replaces'. It drives the headline number.") {
                Menu {
                    ForEach(household.sortedComparisons, id: \.objectID) { c in
                        Button("\(c.displayLabel) (\(Fmt.money(Int(c.priceCents), household.symbol)))") {
                            household.baselineComparisonID = c.uuid?.uuidString
                            HouseStore.save(persistence.context)
                        }
                    }
                } label: {
                    HStack {
                        Text(household.baseline.map { "\($0.displayLabel) (\(Fmt.money(Int($0.priceCents), household.symbol)))" } ?? "Pick one")
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.muted)
                    }
                    .inputBox()
                }
            }
        }
        .card()
        .disabled(!canEdit)
        .onAppear {
            symbol = household.symbol
            homeCost = Int(household.defaultHomeCostCents)
        }
        .onDisappear(perform: save)
        .onChange(of: homeCost) { _, _ in save() }
    }

    private func save() {
        guard canEdit else { return }
        let s = Clean.text(symbol, max: Limits.symbolChars)
        if !s.isEmpty && s != household.currencySymbol { household.currencySymbol = s }
        if let c = Clean.cents(homeCost), Int64(c) != household.defaultHomeCostCents { household.defaultHomeCostCents = Int64(c) }
        HouseStore.save(persistence.context)
    }
}

extension Comparison: Identifiable {
    public var id: NSManagedObjectID { objectID }
}

extension Machine: Identifiable {
    public var id: NSManagedObjectID { objectID }
}

struct ComparisonEditor: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var household: Household
    let comparison: Comparison?
    @State private var label = ""
    @State private var price: Int?
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                FieldBlock(label: "What") { TextField("Coffee shop latte", text: $label).inputBox() }
                FieldBlock(label: "Price per cup") { MoneyInput(cents: $price, symbol: household.symbol) }
                Button("Save") {
                    let c = comparison ?? HouseStore.addComparison(to: household, in: persistence)
                    c.label = Clean.text(label, max: Limits.nameChars)
                    c.priceCents = Int64(Clean.cents(price) ?? 0)
                    HouseStore.save(persistence.context)
                    dismiss()
                }
                .buttonStyle(CashButtonStyle(enabled: !label.trimmingCharacters(in: .whitespaces).isEmpty && price != nil))
                .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty || price == nil)
                if let comparison, household.sortedComparisons.count > 1 {
                    Button("Delete") {
                        HouseStore.delete(comparison, in: persistence.context)
                        dismiss()
                    }
                    .buttonStyle(OutlineButtonStyle(tint: Theme.red))
                }
            }
            .padding(20)
        }
        .background(Theme.paper)
        .keyboardDoneButton()
        .navigationTitle(comparison == nil ? "New comparison" : "Edit comparison")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.tint(Theme.muted) } }
        .onAppear {
            label = comparison?.label ?? ""
            price = comparison.map { Int($0.priceCents) }
        }
    }
}

struct MachineEditor: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var household: Household
    let machine: Machine?

    @State private var name = ""
    @State private var kind = ""
    @State private var price: Int?
    @State private var accessories: Int?
    @State private var hasDate = false
    @State private var date = Date()
    @State private var homeCost: Int?
    @State private var notes = ""
    @State private var active = true
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                FieldBlock(label: "Name") { TextField("Breville Bambino", text: $name).inputBox() }
                FieldBlock(label: "Type") { TextField("Espresso, drip, pod…", text: $kind).inputBox() }
                HStack(spacing: 12) {
                    FieldBlock(label: "Price") { MoneyInput(cents: $price, symbol: household.symbol) }
                    FieldBlock(label: "Accessories") { MoneyInput(cents: $accessories, symbol: household.symbol) }
                }
                Text("Grinder, scale, tamper: anything you bought to make coffee at home counts toward payback.")
                    .font(.caption).foregroundStyle(Theme.muted).padding(.top, -12)
                FieldBlock(label: "Purchase date") {
                    Toggle("Known", isOn: $hasDate).font(.subheadline)
                    if hasDate { DatePicker("Bought", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden() }
                }
                FieldBlock(label: "Home cost per cup",
                           hint: "Optional. Empty uses the household's \(Fmt.money(Int(household.defaultHomeCostCents), household.symbol)). Cups with a priced bag use the real bean cost.") {
                    MoneyInput(cents: $homeCost, symbol: household.symbol, placeholder: "Household default")
                }
                FieldBlock(label: "Notes") {
                    TextField("Optional", text: $notes, axis: .vertical).lineLimit(1...4).padding(.vertical, 12).inputBox()
                }
                if machine != nil {
                    Toggle("Still using it", isOn: $active).font(.subheadline.weight(.medium))
                }
                Button(machine == nil ? "Add machine" : "Save", action: save).buttonStyle(CashButtonStyle())
                if machine != nil {
                    Button("Delete machine") { confirmDelete = true }.buttonStyle(OutlineButtonStyle(tint: Theme.red))
                }
            }
            .padding(20)
        }
        .background(Theme.paper)
        .keyboardDoneButton()
        .navigationTitle(machine == nil ? "New machine" : "Edit machine")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.tint(Theme.muted) } }
        .onAppear(perform: load)
        .confirmationDialog("Delete this machine?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let machine { HouseStore.delete(machine, in: persistence.context) }
                dismiss()
            }
        } message: {
            Text("Its cups stay in your history and total savings, but its payoff tracking goes away. To keep it, turn off \"Still using it\" instead.")
        }
    }

    private func load() {
        guard let m = machine else { return }
        name = m.name ?? ""
        kind = m.kind ?? ""
        price = Int(m.purchasePriceCents)
        accessories = Int(m.accessoriesCents)
        hasDate = m.purchaseDate != nil
        date = m.purchaseDate ?? Date()
        homeCost = m.homeCostCents?.intValue
        notes = m.notes ?? ""
        active = m.isActive
    }

    private func save() {
        let m = machine ?? HouseStore.addMachine(to: household, in: persistence)
        let n = Clean.text(name, max: Limits.nameChars)
        m.name = n.isEmpty ? "My machine" : n
        m.kind = Clean.text(kind, max: Limits.nameChars)
        m.purchasePriceCents = Int64(Clean.cents(price) ?? 0)
        m.accessoriesCents = Int64(Clean.cents(accessories) ?? 0)
        m.purchaseDate = hasDate ? date : nil
        m.homeCostCents = Clean.cents(homeCost).map { NSNumber(value: $0) }
        m.notes = Clean.text(notes, max: Limits.noteChars, multiline: true)
        m.isActive = active
        HouseStore.save(persistence.context)
        dismiss()
    }
}
