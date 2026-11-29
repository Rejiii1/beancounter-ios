import CoreData
import PhotosUI
import SwiftUI

struct HistoryView: View {
    @Environment(\.persistence) private var persistence
    @ObservedObject var household: Household
    @FetchRequest private var brews: FetchedResults<Brew>
    @State private var editing: Brew?

    init(household: Household) {
        self.household = household
        let r = NSFetchRequest<Brew>(entityName: "Brew")
        r.predicate = NSPredicate(format: "household == %@", household)
        r.sortDescriptors = [NSSortDescriptor(key: "brewedAt", ascending: false)]
        r.fetchBatchSize = 50
        _brews = FetchRequest(fetchRequest: r)
    }

    var body: some View {
        let canEdit = persistence.canEdit(household)
        let days = Dictionary(grouping: Array(brews)) { Calendar.current.startOfDay(for: $0.date) }
        let keys = days.keys.sorted(by: >)
        NavigationStack {
            List {
                if brews.isEmpty {
                    ContentUnavailableView("Nothing logged yet", systemImage: "clock",
                                           description: Text("Every cup you log shows up here."))
                }
                ForEach(keys, id: \.self) { day in
                    let list = days[day] ?? []
                    Section {
                        ForEach(list, id: \.objectID) { b in
                            Button { if canEdit { editing = b } } label: { BrewRow(brew: b, sym: household.symbol) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    if canEdit {
                                        Button("Delete", role: .destructive) { HouseStore.delete(b, in: persistence.context) }
                                    }
                                }
                        }
                    } header: {
                        HStack {
                            Text(heading(day))
                            Spacer()
                            let cups = list.filter { !$0.isDumped }.reduce(0) { $0 + $1.cups }
                            Text(cups == 1 ? "1 cup" : "\(cups) cups")
                        }
                    }
                }
            }
            .navigationTitle("History")
            .sheet(item: $editing) { b in
                NavigationStack { BrewEditor(household: household, brew: b) }
            }
        }
    }

    private func heading(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

struct BrewRow: View {
    @ObservedObject var brew: Brew
    let sym: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BrewerBadge(name: brew.brewer?.displayName ?? "?", colorHex: brew.brewer?.colorHex, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title).font(.headline)
                    if brew.cups > 1 { Text("×\(brew.cups)").foregroundStyle(.secondary) }
                    Spacer()
                    if brew.isDumped {
                        Text("dumped").font(.caption.weight(.semibold)).foregroundStyle(Theme.red)
                    } else {
                        Text(Fmt.money(brew.savingsCents, sym, sign: true)).font(.subheadline).foregroundStyle(Theme.cash)
                    }
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                let shot = Shot.summary(dose: brew.dose, yield: brew.yield, seconds: brew.time, grind: brew.grind)
                if !shot.isEmpty || brew.rating > 0 {
                    HStack(spacing: 6) {
                        if !shot.isEmpty { Text(shot).font(.caption.monospacedDigit()) }
                        if brew.rating > 0 {
                            Text(String(repeating: "★", count: Int(brew.rating))).font(.caption).foregroundStyle(Theme.gold)
                        }
                    }
                }
                if let n = brew.note, !n.isEmpty { Text(n).font(.caption).lineLimit(2) }
            }
            if let t = brew.thumbnail, let img = UIImage(data: t) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var title: String {
        if let d = brew.drink, !d.isEmpty { return d }
        if let m = brew.method, !m.isEmpty { return m }
        return "Coffee"
    }

    private var subtitle: String {
        var parts = [brew.date.formatted(date: .omitted, time: .shortened)]
        if let m = brew.machine?.displayName { parts.append(m) }
        if let b = brew.bean?.displayName { parts.append(b) }
        return parts.joined(separator: " · ")
    }
}

struct BrewEditor: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var household: Household
    let brew: Brew

    @State private var draft = BrewDraft()
    @State private var loaded = false
    @State private var photoItem: PhotosPickerItem?
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                DatePicker("When", selection: $draft.date, in: ...Date())
                Stepper(value: $draft.count, in: 1...Limits.maxCups) {
                    LabeledContent("Cups", value: "\(draft.count)")
                }
                Picker("Machine", selection: $draft.machine) {
                    Text("None").tag(Machine?.none)
                    ForEach(household.sortedMachines, id: \.objectID) { m in Text(m.displayName).tag(Optional(m)) }
                }
                Picker("Who", selection: $draft.brewer) {
                    Text("Nobody").tag(Brewer?.none)
                    ForEach(household.sortedBrewers, id: \.objectID) { b in Text(b.displayName).tag(Optional(b)) }
                }
                Picker("Beans", selection: $draft.bean) {
                    Text("None").tag(Bean?.none)
                    ForEach(household.sortedBeans, id: \.objectID) { b in Text(b.displayName).tag(Optional(b)) }
                }
                Picker("Drink", selection: $draft.drink) {
                    Text("–").tag("")
                    ForEach(Shot.drinks, id: \.self) { Text($0).tag($0) }
                }
                TextField("Note", text: $draft.note, axis: .vertical).lineLimit(1...4)
            } footer: {
                Text("This cup was worth \(Fmt.money(Int(brew.baselineCents), household.symbol)) out and cost \(Fmt.money(Int(brew.costCents), household.symbol)) to make. Those prices are fixed when you log it.")
            }
            DetailedShotSection(draft: $draft, photoItem: $photoItem)
            if brew.thumbnail != nil && draft.photo == nil {
                Section {
                    Toggle("Remove photo", isOn: $draft.removePhoto)
                }
            }
            Section {
                Button("Delete this cup", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle("Edit cup")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    HouseStore.update(brew, with: draft, in: persistence.context)
                    dismiss()
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            draft = BrewDraft(brew)
            loaded = true
        }
        .onChange(of: photoItem) { _, item in
            Task {
                guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
                draft.photo = ImageTools.encode(data)
            }
        }
        .confirmationDialog("Delete this cup?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                HouseStore.delete(brew, in: persistence.context)
                dismiss()
            }
        }
    }
}
