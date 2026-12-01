import CoreData
import PhotosUI
import SwiftUI

struct HistoryView: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.canEdit) private var canEdit
    @EnvironmentObject private var nav: AppNav
    @ObservedObject var household: Household
    @FetchRequest private var brews: FetchedResults<Brew>
    @State private var editing: Brew?
    @State private var deleting: Brew?
    @State private var limit = 100

    init(household: Household) {
        self.household = household
        let r = NSFetchRequest<Brew>(entityName: "Brew")
        r.predicate = NSPredicate(format: "household == %@", household)
        r.sortDescriptors = [NSSortDescriptor(key: "brewedAt", ascending: false)]
        r.fetchBatchSize = 50
        r.relationshipKeyPathsForPrefetching = ["machine", "brewer", "bean"]
        _brews = FetchRequest(fetchRequest: r)
    }

    var body: some View {
        let shown = Array(brews.prefix(limit))
        let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
        let keys = days.keys.sorted(by: >)
        Screen {
            if brews.isEmpty {
                EmptyCard(systemImage: "clock", title: "Nothing logged yet", message: "Every cup you log shows up here.")
            }
            ForEach(keys, id: \.self) { day in
                let list = days[day] ?? []
                let cups = list.filter { !$0.isDumped }.reduce(0) { $0 + $1.cups }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Eyebrow(heading(day))
                        Spacer()
                        Text(cups == 1 ? "1 cup" : "\(cups) cups").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 4)
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.objectID) { i, b in
                            if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                            BrewRow(brew: b, sym: household.symbol, canEdit: canEdit,
                                    onTap: { editing = b }, onDelete: { deleting = b })
                        }
                    }
                    .card(padding: 0)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            if brews.count > limit {
                Button("Show more") { limit += 100 }
                    .buttonStyle(OutlineButtonStyle())
            }
            if !brews.isEmpty {
                Text("Showing \(min(limit, brews.count)) of \(brews.count.formatted())")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
            }
        }
        .sheet(item: $editing) { b in
            NavigationStack { BrewEditor(household: household, brew: b) }
        }
        .confirmationDialog("Delete this cup?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let b = deleting { HouseStore.delete(b, in: persistence.context) }
                deleting = nil
            }
        } message: {
            Text("Its savings come off the ledger.")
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
    let canEdit: Bool
    let onTap: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: { if canEdit { onTap() } }) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        Text("\(brew.cups)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color(hexString: brew.brewer?.colorHex, fallback: Theme.cash), in: Circle())
                        if let t = brew.thumbnail, let img = UIImage(data: t) {
                            Image(uiImage: img).resizable().scaledToFill()
                                .frame(width: 18, height: 18)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Theme.card, lineWidth: 2))
                                .offset(x: 3, y: 3)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        (Text(title).fontWeight(.semibold).foregroundStyle(Theme.ink)
                         + Text(brew.brewer.map { " · \($0.displayName)" } ?? "").foregroundStyle(Theme.muted))
                            .font(.subheadline)
                            .lineLimit(1)
                        Text(subtitle).font(.caption.monospacedDigit()).foregroundStyle(Theme.muted).lineLimit(1)
                        if brew.isDetailed {
                            HStack(spacing: 6) {
                                if brew.rating > 0 { StarsReadOnly(rating: Int(brew.rating)) }
                                if let r = Shot.ratio(dose: brew.dose, yield: brew.yield) { Pill(text: "1:\(String(format: "%.1f", r))") }
                                if let s = brew.time { Pill(text: "\(Int(s.rounded()))s") }
                                if brew.isDumped {
                                    Pill(text: "dump · \(brew.outcome ?? "")", tint: Theme.red, fill: Theme.red.opacity(0.1))
                                }
                            }
                        }
                        if let n = brew.note, !n.isEmpty {
                            Text(n).font(.caption).foregroundStyle(Theme.ink.opacity(0.8)).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityHint(canEdit ? "Opens the cup to edit it" : "")
            }
            .buttonStyle(.plain)
            if canEdit {
                Button(action: onDelete) {
                    Image(systemName: "trash").font(.subheadline).foregroundStyle(Theme.muted)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var title: String {
        if let d = brew.drink, !d.isEmpty { return d }
        if let m = brew.method, !m.isEmpty { return m }
        return "Coffee"
    }

    private var subtitle: String {
        var parts = [brew.date.formatted(.dateTime.month(.abbreviated).day().hour().minute())]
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
    @State private var showWhen = true
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 20) {
                    FieldBlock(label: "Cups") { CupStepper(value: $draft.count) }
                    Text("This cup was worth \(Fmt.money(Int(brew.baselineCents), household.symbol)) out and cost \(Fmt.money(Int(brew.costCents), household.symbol)) to make. Those prices were fixed when it was logged.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .card()
                DetailedShotForm(household: household, draft: $draft, photoItem: $photoItem, showWhen: $showWhen,
                                 existingThumbnail: brew.thumbnail)
                Button("Save changes") {
                    HouseStore.update(brew, with: draft, in: persistence.context)
                    dismiss()
                }
                .buttonStyle(CashButtonStyle())
                Button("Delete this cup") { confirmDelete = true }
                    .buttonStyle(OutlineButtonStyle(tint: Theme.red))
            }
            .padding(16)
        }
        .background(Theme.paper)
        .keyboardDoneButton()
        .navigationTitle("Edit cup")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.tint(Theme.muted) }
        }
        .onAppear {
            guard !loaded else { return }
            draft = BrewDraft(brew)
            loaded = true
        }
        .onChange(of: photoItem) { _, item in
            Task {
                guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
                draft.photo = await ImageTools.encodeInBackground(data)
                draft.removePhoto = false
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
