import CoreData
import PhotosUI
import SwiftUI

struct BeansView: View {
    @Environment(\.persistence) private var persistence
    @ObservedObject var household: Household
    @FetchRequest private var beans: FetchedResults<Bean>
    @State private var editing: Bean?
    @State private var adding = false
    @State private var showArchived = false

    init(household: Household) {
        self.household = household
        let r = NSFetchRequest<Bean>(entityName: "Bean")
        r.predicate = NSPredicate(format: "household == %@", household)
        r.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        _beans = FetchRequest(fetchRequest: r)
    }

    var body: some View {
        let canEdit = persistence.canEdit(household)
        let active = beans.filter { !$0.archived }
        let archived = beans.filter(\.archived)
        NavigationStack {
            List {
                if active.isEmpty {
                    ContentUnavailableView("No bags yet", systemImage: "leaf",
                                           description: Text("Add a bag to track freshness, how much is left, and what each cup really costs."))
                }
                ForEach(active, id: \.objectID) { b in
                    Button { if canEdit { editing = b } } label: { BeanRow(bean: b, sym: household.symbol) }
                        .buttonStyle(.plain)
                        .swipeActions {
                            if canEdit {
                                Button("Restock") { HouseStore.restock(b, in: persistence) }.tint(Theme.cash)
                                Button("Archive") {
                                    b.archived = true
                                    HouseStore.save(persistence.context)
                                }
                            }
                        }
                }
                if !archived.isEmpty {
                    Section {
                        DisclosureGroup("\(archived.count) finished \(archived.count == 1 ? "bag" : "bags")", isExpanded: $showArchived) {
                            ForEach(archived, id: \.objectID) { b in
                                Button { if canEdit { editing = b } } label: { BeanRow(bean: b, sym: household.symbol) }
                                    .buttonStyle(.plain)
                                    .opacity(0.7)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Beans")
            .toolbar {
                if canEdit {
                    ToolbarItem(placement: .primaryAction) {
                        Button { adding = true } label: { Label("Add bag", systemImage: "plus") }
                    }
                }
            }
            .sheet(item: $editing) { b in
                NavigationStack { BeanEditor(household: household, bean: b) }
            }
            .sheet(isPresented: $adding) {
                NavigationStack { BeanEditor(household: household, bean: nil) }
            }
        }
    }
}

extension Bean: Identifiable {
    public var id: NSManagedObjectID { objectID }
}

struct BeanRow: View {
    @ObservedObject var bean: Bean
    let sym: String

    var body: some View {
        let stage = Freshness.stage(days: Freshness.days(since: bean.roastDate))
        let remaining = bean.remainingGrams
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let t = bean.thumbnail, let img = UIImage(data: t) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Image(systemName: "leaf.fill").foregroundStyle(.secondary)
                }
            }
            .frame(width: 52, height: 52)
            .background(Color(.tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(bean.displayName).font(.headline)
                let sub = [bean.roaster, bean.origin].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(.secondary) }
                HStack(spacing: 8) {
                    if let stage, let days = Freshness.days(since: bean.roastDate) {
                        Text("\(days)d · \(Freshness.label(stage))")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.color(for: stage).opacity(0.15), in: Capsule())
                            .foregroundStyle(Theme.color(for: stage))
                    }
                    if let cpg = bean.centsPerGram, let dose = bean.dose {
                        Text("\(Fmt.money(Int((cpg * dose).rounded()), sym))/cup").font(.caption).foregroundStyle(.secondary)
                    }
                    if bean.decaf { Text("decaf").font(.caption).foregroundStyle(.secondary) }
                }
                if let remaining, bean.bagGrams > 0 {
                    ProgressView(value: min(1, remaining / bean.bagGrams))
                        .tint(Inventory.isLow(remaining: remaining, dose: bean.dose) ? Theme.red : Theme.cash)
                    Text("\(Fmt.grams(remaining.rounded())) left of \(Fmt.grams(bean.bagGrams))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct BeanEditor: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var household: Household
    let bean: Bean?

    @State private var name = ""
    @State private var roaster = ""
    @State private var origin = ""
    @State private var process = ""
    @State private var roastLevel = ""
    @State private var hasRoastDate = false
    @State private var roastDate = Date()
    @State private var decaf = false
    @State private var bag: Double?
    @State private var price: Int?
    @State private var dose: Double?
    @State private var remaining: Double?
    @State private var tasting = ""
    @State private var notes = ""
    @State private var photo: ImageTools.Encoded?
    @State private var photoItem: PhotosPickerItem?
    @State private var confirmDelete = false

    static let processes = ["Washed", "Natural", "Honey", "Anaerobic", "Other"]
    static let roasts = ["Light", "Medium-light", "Medium", "Medium-dark", "Dark"]

    var body: some View {
        Form {
            Section {
                TextField("Name (required)", text: $name)
                TextField("Roaster", text: $roaster)
                TextField("Origin", text: $origin)
                Picker("Process", selection: $process) {
                    Text("–").tag("")
                    ForEach(Self.processes, id: \.self) { Text($0).tag($0) }
                }
                Picker("Roast", selection: $roastLevel) {
                    Text("–").tag("")
                    ForEach(Self.roasts, id: \.self) { Text($0).tag($0) }
                }
                Toggle("Decaf", isOn: $decaf)
            }
            Section {
                Toggle("Roast date", isOn: $hasRoastDate)
                if hasRoastDate {
                    DatePicker("Roasted", selection: $roastDate, displayedComponents: .date)
                }
            }
            Section {
                NumberField(title: "Bag size", value: $bag, unit: "g")
                MoneyField(title: "Price", cents: $price, symbol: household.symbol)
                NumberField(title: "Dose per cup", value: $dose, unit: "g")
                if bean != nil && (bag ?? 0) > 0 {
                    NumberField(title: "Left in the bag", value: $remaining, unit: "g")
                }
            } footer: {
                Text("With a bag size, price and dose, each cup's cost is the real bean cost. Grams left go down with every cup logged against this bag.")
            }
            Section("Notes") {
                TextField("Tasting notes", text: $tasting, axis: .vertical).lineLimit(1...4)
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...4)
            }
            Section {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(photo == nil && bean?.thumbnail == nil ? "Add a photo" : "Change photo", systemImage: "camera")
                }
                if let t = photo?.thumbnail ?? bean?.thumbnail, let img = UIImage(data: t) {
                    Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            if let bean {
                Section {
                    Button(bean.archived ? "Move back to active" : "Finished this bag") {
                        bean.archived.toggle()
                        HouseStore.save(persistence.context)
                        dismiss()
                    }
                    Button("Restock (new bag, same beans)") {
                        HouseStore.restock(bean, in: persistence)
                        dismiss()
                    }
                    Button("Delete bag", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .navigationTitle(bean == nil ? "New bag" : "Edit bag")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear(perform: load)
        .onChange(of: photoItem) { _, item in
            Task {
                guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
                photo = ImageTools.encode(data)
            }
        }
        .confirmationDialog("Delete this bag?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let bean { HouseStore.delete(bean, in: persistence.context) }
                dismiss()
            }
        } message: {
            Text("Cups logged with it stay in your history and savings.")
        }
    }

    private func load() {
        guard let b = bean else { return }
        name = b.name ?? ""
        roaster = b.roaster ?? ""
        origin = b.origin ?? ""
        process = b.process ?? ""
        roastLevel = b.roastLevel ?? ""
        hasRoastDate = b.roastDate != nil
        roastDate = b.roastDate ?? Date()
        decaf = b.decaf
        bag = b.bagGrams > 0 ? b.bagGrams : nil
        price = b.price
        dose = b.dose
        remaining = b.remainingGrams.map { $0.rounded() }
        tasting = b.tastingNotes ?? ""
        notes = b.notes ?? ""
    }

    private func save() {
        let b = bean ?? HouseStore.addBean(to: household, in: persistence)
        b.name = Clean.text(name, max: Limits.nameChars)
        b.roaster = Clean.text(roaster, max: Limits.nameChars)
        b.origin = Clean.text(origin, max: Limits.nameChars)
        b.process = process
        b.roastLevel = roastLevel
        b.roastDate = hasRoastDate ? roastDate : nil
        b.decaf = decaf
        b.bagGrams = Clean.grams(bag) ?? 0
        b.priceCents = Clean.cents(price).map { NSNumber(value: $0) }
        b.defaultDoseGrams = Clean.grams(dose) ?? 0
        b.tastingNotes = Clean.text(tasting, max: Limits.noteChars, multiline: true)
        b.notes = Clean.text(notes, max: Limits.noteChars, multiline: true)
        if let photo {
            b.photo = photo.photo
            b.thumbnail = photo.thumbnail
        }
        if bean != nil, let remaining, b.bagGrams > 0, remaining.rounded() != (b.remainingGrams ?? 0).rounded() {
            b.gramsAdjustment = Inventory.adjustment(toReach: max(0, remaining), bag: b.bagGrams, used: b.usedGrams)
        }
        HouseStore.save(persistence.context)
        dismiss()
    }
}
