import CoreData
import PhotosUI
import SwiftUI

struct BeansView: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.canEdit) private var canEdit
    @EnvironmentObject private var nav: AppNav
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
        let active = beans.filter { !$0.archived }
        let archived = beans.filter(\.archived)
        Screen {
            HStack {
                Eyebrow("Bean library")
                Spacer()
                if canEdit {
                    Button { adding = true } label: {
                        Label("Add bean", systemImage: "plus").font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(Theme.cash)
                }
            }
            if active.isEmpty {
                VStack(spacing: 8) {
                    BeanIcon(size: 28).foregroundStyle(Theme.muted)
                        .frame(width: 56, height: 56)
                        .background(Theme.line.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
                        .padding(.bottom, 4)
                    Text("No bags yet").font(.headline)
                    Text(canEdit ? "Add a bag to track freshness, inventory, and real cost per cup." : "The household's owner can add bags here.")
                        .font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .card(padding: 24)
            }
            ForEach(active, id: \.objectID) { b in
                BeanCard(bean: b, sym: household.symbol, canEdit: canEdit) { editing = b }
            }
            if !archived.isEmpty {
                Button { withAnimation { showArchived.toggle() } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.right").font(.caption2).rotationEffect(.degrees(showArchived ? 90 : 0))
                        Text("\(archived.count) archived \(archived.count == 1 ? "bag" : "bags")")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
                if showArchived {
                    ForEach(archived, id: \.objectID) { b in
                        BeanCard(bean: b, sym: household.symbol, canEdit: canEdit) { editing = b }.opacity(0.75)
                    }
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

extension Bean: Identifiable {
    public var id: NSManagedObjectID { objectID }
}

struct BeanCard: View {
    @ObservedObject var bean: Bean
    let sym: String
    let canEdit: Bool
    let onTap: () -> Void

    var body: some View {
        let days = Freshness.days(since: bean.roastDate)
        let stage = Freshness.stage(days: days)
        let remaining = bean.remainingGrams
        let perCup = bean.centsPerGram.flatMap { cpg in bean.dose.map { Int((cpg * $0).rounded()) } }
        let rating = BeanStats.rating(for: bean)
        let empty = (remaining ?? 1) <= 0
        let low = Inventory.isLow(remaining: remaining, dose: bean.dose)
        Button(action: { if canEdit { onTap() } }) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Group {
                        if let t = bean.thumbnail, let img = UIImage(data: t) {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            BeanIcon(size: 22).foregroundStyle(Theme.muted.opacity(0.6))
                        }
                    }
                    .frame(width: 56, height: 56)
                    .background(Theme.line.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        if let r = bean.roaster, !r.isEmpty {
                            Text(r).font(.caption).foregroundStyle(Theme.muted)
                        }
                        Text(bean.displayName).font(.headline).foregroundStyle(Theme.ink)
                        FlowLayout(spacing: 6) {
                            if let p = bean.process, !p.isEmpty { Pill(text: p) }
                            if let o = bean.origin, !o.isEmpty { Pill(text: o) }
                            if bean.decaf { Pill(text: "Decaf") }
                            if let stage, let days {
                                Pill(text: "\(days)d · \(Freshness.label(stage))", tint: Theme.color(for: stage),
                                     fill: Theme.color(for: stage).opacity(0.12))
                            }
                        }
                        if let rating {
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Theme.crema)
                                Text("\(String(format: "%.1f", rating.average).replacingOccurrences(of: ".0", with: "")) · \(rating.shots) shots")
                                    .font(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    if canEdit {
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.muted.opacity(0.6))
                    }
                }
                if let remaining, bean.bagGrams > 0 {
                    HStack(spacing: 10) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.line)
                                Capsule().fill(low ? Theme.crema : Theme.cash)
                                    .frame(width: g.size.width * min(1, remaining / bean.bagGrams))
                            }
                        }
                        .frame(height: 6)
                        Text("\(Fmt.grams(remaining.rounded())) left" + (perCup.map { " · \(Fmt.money($0, sym))/cup" } ?? ""))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.muted)
                            .fixedSize()
                    }
                } else if let perCup {
                    Text("\(Fmt.money(perCup, sym))/cup").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                }
                if !bean.archived && (empty || low) {
                    Text(empty ? "Empty — restock to start a new bag and keep the history." : lowText(remaining ?? 0))
                        .font(.caption)
                        .foregroundStyle(Theme.crema)
                }
            }
            .card()
        }
        .buttonStyle(PressStyle())
    }
}

private func lowText(_ grams: Double) -> String {
    "Running low: about \(grams.rounded().formatted())g left."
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
    @State private var removePhoto = false
    @State private var photoItem: PhotosPickerItem?
    @State private var confirmDelete = false

    static let processes = ["Washed", "Natural", "Honey", "Anaerobic", "Other"]
    static let roasts = ["Light", "Medium-light", "Medium", "Medium-dark", "Dark"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                FieldBlock(label: "Photo") {
                    PhotoRow(item: $photoItem, thumbnail: photo?.thumbnail ?? (removePhoto ? nil : bean?.thumbnail),
                             onRemove: { photo = nil; removePhoto = true; photoItem = nil })
                }
                FieldBlock(label: "Roaster") { TextField("Onyx, local shop…", text: $roaster).inputBox() }
                FieldBlock(label: "Name") { TextField("Required", text: $name).inputBox() }
                FieldBlock(label: "Origin") { TextField("Ethiopia, blend…", text: $origin).inputBox() }
                FieldBlock(label: "Process") {
                    FlowLayout {
                        ForEach(Self.processes, id: \.self) { p in
                            Chip(title: p, selected: process == p) { process = process == p ? "" : p }
                        }
                    }
                }
                FieldBlock(label: "Roast") {
                    FlowLayout {
                        ForEach(Self.roasts, id: \.self) { r in
                            Chip(title: r, selected: roastLevel == r) { roastLevel = roastLevel == r ? "" : r }
                        }
                    }
                }
                Toggle("Decaf", isOn: $decaf).font(.subheadline.weight(.medium))
                FieldBlock(label: "Roast date", hint: "Drives the freshness badge: resting, in the window, fading.") {
                    Toggle("Known", isOn: $hasRoastDate).font(.subheadline)
                    if hasRoastDate {
                        DatePicker("Roasted", selection: $roastDate, in: ...Date(), displayedComponents: .date).labelsHidden()
                    }
                }
                HStack(spacing: 12) {
                    FieldBlock(label: "Bag size (g)") { NumberInput(placeholder: "340", value: $bag) }
                    FieldBlock(label: "Price") { MoneyInput(cents: $price, symbol: household.symbol) }
                }
                FieldBlock(label: "Dose per cup (g)", hint: "With a bag size and price, each cup's cost is the real bean cost.") {
                    NumberInput(placeholder: "18", value: $dose)
                }
                if bean != nil && (bag ?? 0) > 0 {
                    FieldBlock(label: "Left in the bag (g)", hint: "Goes down by the dose with every cup logged against this bag.") {
                        NumberInput(placeholder: "0", value: $remaining)
                    }
                }
                FieldBlock(label: "Tasting notes") { TextField("Blueberry, jasmine…", text: $tasting, axis: .vertical).lineLimit(1...4).padding(.vertical, 12).inputBox() }
                FieldBlock(label: "Notes") { TextField("Anything else", text: $notes, axis: .vertical).lineLimit(1...4).padding(.vertical, 12).inputBox() }

                Button(bean == nil ? "Add bean" : "Save", action: save)
                    .buttonStyle(CashButtonStyle(enabled: !name.trimmingCharacters(in: .whitespaces).isEmpty))
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)

                if let bean {
                    Button("Repurchase (new bag, same beans)") {
                        HouseStore.restock(bean, in: persistence)
                        dismiss()
                    }
                    .buttonStyle(OutlineButtonStyle(tint: Theme.cash))
                    Button(bean.archived ? "Move back to active" : "Archive this bag") {
                        bean.archived.toggle()
                        HouseStore.save(persistence.context)
                        dismiss()
                    }
                    .buttonStyle(OutlineButtonStyle())
                    Button("Delete bag") { confirmDelete = true }
                        .buttonStyle(OutlineButtonStyle(tint: Theme.red))
                }
            }
            .padding(20)
        }
        .background(Theme.paper)
        .keyboardDoneButton()
        .navigationTitle(bean == nil ? "New bean" : "Edit bean")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.tint(Theme.muted) }
        }
        .onAppear(perform: load)
        .onChange(of: photoItem) { _, item in
            Task {
                guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
                photo = await ImageTools.encodeInBackground(data)
                removePhoto = false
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
        } else if removePhoto {
            b.photo = nil
            b.thumbnail = nil
        }
        if bean != nil, let remaining, b.bagGrams > 0, remaining.rounded() != (b.remainingGrams ?? 0).rounded() {
            b.gramsAdjustment = Inventory.adjustment(toReach: max(0, remaining), bag: b.bagGrams, used: b.usedGrams)
        }
        HouseStore.save(persistence.context)
        dismiss()
    }
}
