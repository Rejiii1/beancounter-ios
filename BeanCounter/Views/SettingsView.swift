import CloudKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.persistence) private var persistence
    @EnvironmentObject private var identity: Identity
    @ObservedObject var household: Household
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "createdAt", ascending: true)]) private var households: FetchedResults<Household>

    @State private var importing = false
    @State private var message: String?
    @State private var exportURL: URL?
    @State private var newBrewer = ""
    @State private var addingBrewer = false

    var body: some View {
        let canEdit = persistence.canEdit(household)
        NavigationStack {
            Form {
                Section("You") {
                    TextField("Your name", text: $identity.displayName)
                        .onSubmit(renameMe)
                }

                HouseholdSection(household: household, canEdit: canEdit)

                Section {
                    ForEach(household.sortedMachines, id: \.objectID) { m in
                        NavigationLink {
                            MachineEditor(household: household, machine: m)
                        } label: {
                            LabeledContent(m.displayName + (m.isActive ? "" : " (retired)"),
                                           value: Fmt.dollars(m.totalCostCents, household.symbol))
                        }
                        .disabled(!canEdit)
                    }
                    if canEdit {
                        NavigationLink {
                            MachineEditor(household: household, machine: nil)
                        } label: {
                            Label("Add machine", systemImage: "plus")
                        }
                    }
                } header: {
                    Text("Machines")
                } footer: {
                    Text("Price plus accessories is what each machine has to pay back.")
                }

                ComparisonsSection(household: household, canEdit: canEdit)

                Section {
                    ForEach(household.sortedBrewers, id: \.objectID) { b in
                        HStack {
                            BrewerBadge(name: b.displayName, colorHex: b.colorHex, size: 24)
                            Text(b.displayName)
                            if b.memberID == identity.userID { Text("(you)").foregroundStyle(.secondary) }
                            Spacer()
                            if !b.isActive { Text("hidden").foregroundStyle(.secondary) }
                        }
                        .swipeActions {
                            if canEdit {
                                Button(b.isActive ? "Hide" : "Show") {
                                    b.isActive.toggle()
                                    HouseStore.save(persistence.context)
                                }
                            }
                        }
                    }
                    if canEdit {
                        Button { addingBrewer = true } label: { Label("Add a person", systemImage: "person.badge.plus") }
                    }
                } header: {
                    Text("Who makes coffee")
                } footer: {
                    Text("People in a shared household are added when they join. Add someone here to log cups for them without an invite.")
                }

                SharingSection(household: household, households: Array(households))

                Section("Data") {
                    Button {
                        do {
                            let data = try HouseStore.exportFile(household)
                            let url = FileManager.default.temporaryDirectory
                                .appendingPathComponent("beancounter-backup-\(Date().formatted(.iso8601.year().month().day())).json")
                            try data.write(to: url, options: .atomic)
                            exportURL = url
                        } catch {
                            message = "Couldn't make the backup file."
                        }
                    } label: {
                        Label("Export backup", systemImage: "square.and.arrow.up")
                    }
                    if canEdit {
                        Button { importing = true } label: {
                            Label("Import backup or web export", systemImage: "square.and.arrow.down")
                        }
                    }
                }

                Section {
                    NavigationLink("Sync details") { SyncDetailsView() }
                    LabeledContent("Storage", value: storageText)
                } footer: {
                    Text("No accounts and no servers: everything is on your phone and in your iCloud. Nothing is collected.")
                }
            }
            .navigationTitle("Settings")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { importFile(url) }
            }
            .sheet(item: Binding(get: { exportURL.map(ExportItem.init) }, set: { exportURL = $0?.url })) { item in
                ShareSheet(items: [item.url])
            }
            .alert("Add a person", isPresented: $addingBrewer) {
                TextField("Name", text: $newBrewer)
                Button("Add") {
                    if !newBrewer.trimmingCharacters(in: .whitespaces).isEmpty {
                        HouseStore.addBrewer(named: newBrewer, to: household, in: persistence)
                    }
                    newBrewer = ""
                }
                Button("Cancel", role: .cancel) { newBrewer = "" }
            }
            .alert("Import", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
            .onDisappear(perform: renameMe)
        }
    }

    private var storageText: String {
        switch persistence.mode {
        case .iCloud: persistence.isInSharedStore(household) ? "iCloud (shared with you)" : "iCloud"
        case .localOnly: "This iPhone only"
        case .inMemory: "Temporary"
        }
    }

    private func renameMe() {
        guard let me = HouseStore.me(in: household, memberID: identity.userID) else { return }
        let name = Clean.text(identity.displayName, max: Limits.nameChars)
        if !name.isEmpty && name != me.name { HouseStore.rename(me, to: name, in: persistence.context) }
    }

    private func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= Limits.fileBytes else { throw BackupFile.ImportError.tooLarge }
            let data = try Data(contentsOf: url)
            let isWeb = WebImport.isWebExport(data)
            let file = isWeb ? try WebImport.convert(data) : try BackupFile.decode(data)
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

private struct HouseholdSection: View {
    @Environment(\.persistence) private var persistence
    @ObservedObject var household: Household
    let canEdit: Bool

    @State private var name = ""
    @State private var symbol = ""
    @State private var homeCost: Int?

    var body: some View {
        Section {
            TextField("Household name", text: $name)
                .onSubmit(save)
            HStack {
                Text("Currency symbol")
                Spacer()
                TextField("$", text: $symbol)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 60)
                    .onSubmit(save)
            }
            MoneyField(title: "Home cost per cup", cents: $homeCost, symbol: household.symbol)
            Picker("Compare against", selection: Binding(
                get: { household.baseline?.uuid?.uuidString ?? "" },
                set: { household.baselineComparisonID = $0; HouseStore.save(persistence.context) }
            )) {
                ForEach(household.sortedComparisons, id: \.objectID) { c in
                    Text(c.displayLabel).tag(c.uuid?.uuidString ?? "")
                }
            }
        } header: {
            Text("Household")
        } footer: {
            Text("Home cost is used when a cup has no bag of beans with a price. Every cup saves the difference between the comparison and what it cost you. Changes apply to cups logged from now on.")
        }
        .disabled(!canEdit)
        .onAppear {
            name = household.name ?? ""
            symbol = household.symbol
            homeCost = Int(household.defaultHomeCostCents)
        }
        .onDisappear(perform: save)
        .onChange(of: homeCost) { _, _ in save() }
    }

    private func save() {
        guard canEdit else { return }
        let n = Clean.text(name, max: Limits.nameChars)
        if !n.isEmpty { household.name = n }
        let s = Clean.text(symbol, max: Limits.symbolChars)
        if !s.isEmpty { household.currencySymbol = s }
        if let c = Clean.cents(homeCost) { household.defaultHomeCostCents = Int64(c) }
        HouseStore.save(persistence.context)
    }
}

private struct ComparisonsSection: View {
    @Environment(\.persistence) private var persistence
    @ObservedObject var household: Household
    let canEdit: Bool
    @State private var editing: Comparison?
    @State private var adding = false

    var body: some View {
        Section {
            ForEach(household.sortedComparisons, id: \.objectID) { c in
                Button { if canEdit { editing = c } } label: {
                    LabeledContent(c.displayLabel, value: Fmt.money(Int(c.priceCents), household.symbol))
                }
                .foregroundStyle(.primary)
                .swipeActions {
                    if canEdit && household.sortedComparisons.count > 1 {
                        Button("Delete", role: .destructive) { HouseStore.delete(c, in: persistence.context) }
                    }
                }
            }
            if canEdit {
                Button { adding = true } label: { Label("Add comparison", systemImage: "plus") }
            }
        } header: {
            Text("Buying it out")
        } footer: {
            Text("What a cup would cost you elsewhere.")
        }
        .sheet(item: $editing) { c in
            NavigationStack { ComparisonEditor(household: household, comparison: c) }
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $adding) {
            NavigationStack { ComparisonEditor(household: household, comparison: nil) }
                .presentationDetents([.medium])
        }
    }
}

extension Comparison: Identifiable {
    public var id: NSManagedObjectID { objectID }
}

struct ComparisonEditor: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var household: Household
    let comparison: Comparison?
    @State private var label = ""
    @State private var price: Int?

    var body: some View {
        Form {
            TextField("Like \"Coffee shop latte\"", text: $label)
            MoneyField(title: "Price", cents: $price, symbol: household.symbol)
        }
        .navigationTitle(comparison == nil ? "New comparison" : "Edit comparison")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let c = comparison ?? HouseStore.addComparison(to: household, in: persistence)
                    c.label = Clean.text(label, max: Limits.nameChars)
                    c.priceCents = Int64(Clean.cents(price) ?? 0)
                    HouseStore.save(persistence.context)
                    dismiss()
                }
                .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty || price == nil)
            }
        }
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
        Form {
            Section {
                TextField("Name", text: $name)
                TextField("Type (espresso, drip, pod…)", text: $kind)
            }
            Section {
                MoneyField(title: "Price", cents: $price, symbol: household.symbol)
                MoneyField(title: "Accessories", cents: $accessories, symbol: household.symbol)
                Toggle("Purchase date", isOn: $hasDate)
                if hasDate { DatePicker("Bought", selection: $date, in: ...Date(), displayedComponents: .date) }
            } footer: {
                Text("Grinder, scale, tamper: anything you bought to make coffee at home counts toward payback.")
            }
            Section {
                MoneyField(title: "Cost per cup", cents: $homeCost, symbol: household.symbol)
            } footer: {
                Text("Optional. Leave empty to use the household's \(Fmt.money(Int(household.defaultHomeCostCents), household.symbol)). Cups with a priced bag of beans use the real bean cost instead.")
            }
            Section {
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...4)
                if machine != nil { Toggle("Still using it", isOn: $active) }
            }
            if machine != nil {
                Section {
                    Button("Delete machine", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .navigationTitle(machine == nil ? "New machine" : "Edit machine")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
        }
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
