import CoreData
import PhotosUI
import SwiftUI

struct LogView: View {
    @Environment(\.persistence) private var persistence
    @EnvironmentObject private var identity: Identity
    @ObservedObject var household: Household

    @AppStorage("log.lastMachine") private var lastMachine = ""
    @AppStorage("log.lastBean") private var lastBean = ""
    @AppStorage("log.detailed") private var detailed = false

    @State private var draft = BrewDraft()
    @State private var backdate = false
    @State private var toast: String?
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                TodayHeader(household: household)

                if !persistence.canEdit(household) {
                    Section {
                        Label("You can view this household but not log cups. Ask its owner for edit access.", systemImage: "eye")
                            .foregroundStyle(.secondary)
                    }
                } else if household.activeMachines.isEmpty {
                    Section {
                        NavigationLink {
                            MachineEditor(household: household, machine: nil)
                        } label: {
                            Label("Add your machine to start logging", systemImage: "plus.circle.fill")
                        }
                    }
                } else {
                    quickSection
                    if detailed { DetailedShotSection(draft: $draft, photoItem: $photoItem) }
                    extrasSection
                    Section {
                        Button(action: save) {
                            Text(buttonTitle)
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
            }
            .navigationTitle("Log")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Toggle(isOn: $detailed.animation()) {
                        Label("Detailed shot", systemImage: "scalemass")
                    }
                    .toggleStyle(.button)
                }
            }
            .overlay(alignment: .top) {
                if let toast {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.thinMaterial, in: Capsule())
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .padding(.top, 4)
                }
            }
            .onAppear(perform: prefill)
            .onChange(of: draft.bean) { _, bean in
                if let d = bean?.dose { draft.dose = d }
            }
            .onChange(of: photoItem) { _, item in
                Task {
                    guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
                    draft.photo = ImageTools.encode(data)
                }
            }
        }
    }

    private var buttonTitle: String {
        let cups = draft.count == 1 ? "1 cup" : "\(draft.count) cups"
        if Shot.isDumped(draft.outcome) { return "Log dumped shot" }
        return "Log \(cups)"
    }

    private var quickSection: some View {
        Section {
            if household.activeMachines.count > 1 {
                Picker("Machine", selection: $draft.machine) {
                    ForEach(household.activeMachines, id: \.objectID) { m in
                        Text(m.displayName).tag(Optional(m))
                    }
                }
            }
            if household.activeBrewers.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Who made it").font(.subheadline).foregroundStyle(.secondary)
                    FlowLayout {
                        ForEach(household.activeBrewers, id: \.objectID) { b in
                            Chip(title: b.displayName, selected: draft.brewer == b) { draft.brewer = b }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Drink").font(.subheadline).foregroundStyle(.secondary)
                FlowLayout {
                    ForEach(Shot.drinks, id: \.self) { d in
                        Chip(title: d, selected: draft.drink == d) { draft.drink = draft.drink == d ? "" : d }
                    }
                }
            }
            .padding(.vertical, 4)
            Stepper(value: $draft.count, in: 1...Limits.maxCups) {
                LabeledContent("Cups", value: "\(draft.count)")
            }
            let beans = household.sortedBeans.filter { !$0.archived }
            if !beans.isEmpty {
                Picker("Beans", selection: $draft.bean) {
                    Text("None").tag(Bean?.none)
                    ForEach(beans, id: \.objectID) { b in
                        Text(b.displayName).tag(Optional(b))
                    }
                }
            }
        }
    }

    private var extrasSection: some View {
        Section {
            TextField("Note", text: $draft.note, axis: .vertical)
                .lineLimit(1...4)
            Toggle("Made earlier", isOn: $backdate.animation())
            if backdate {
                DatePicker("When", selection: $draft.date, in: ...Date())
            }
        }
    }

    private func prefill() {
        let machines = household.activeMachines
        if draft.machine == nil || !(draft.machine.map { m in machines.contains(m) } ?? false) {
            draft.machine = machines.first { $0.uuid?.uuidString == lastMachine } ?? machines.first
        }
        if draft.brewer == nil {
            draft.brewer = HouseStore.me(in: household, memberID: identity.userID) ?? household.activeBrewers.first
        }
        if draft.bean == nil, let b = household.sortedBeans.first(where: { !$0.archived && $0.uuid?.uuidString == lastBean }) {
            draft.bean = b
        }
        if detailed && draft.method.isEmpty { draft.method = "Espresso" }
    }

    private func save() {
        var d = draft
        if !backdate { d.date = Date() }
        if !detailed {
            d.method = ""
            d.yield = nil
            d.seconds = nil
            d.preinfusion = nil
            d.tempC = nil
            d.grind = ""
            d.tds = nil
            d.rating = 0
            d.flavors = []
            d.outcome = ""
            d.photo = nil
        }
        let brew = HouseStore.log(d, in: household, by: identity.userID, persistence: persistence)
        lastMachine = d.machine?.uuid?.uuidString ?? ""
        lastBean = d.bean?.uuid?.uuidString ?? ""
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        show(brew.isDumped ? "Dumped shot logged" : "Saved · \(Fmt.money(brew.savingsCents, household.symbol, sign: true))")

        let keep = draft
        draft = BrewDraft()
        draft.machine = keep.machine
        draft.brewer = keep.brewer
        draft.bean = keep.bean
        draft.method = keep.method
        draft.drink = keep.drink
        draft.dose = keep.bean?.dose ?? keep.dose
        draft.grind = keep.grind
        photoItem = nil
        backdate = false
    }

    private func show(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { toast = nil }
        }
    }
}

/// Today's cups and savings at the top of the log screen.
private struct TodayHeader: View {
    @ObservedObject var household: Household
    @FetchRequest private var today: FetchedResults<Brew>

    init(household: Household) {
        self.household = household
        let r = NSFetchRequest<Brew>(entityName: "Brew")
        r.predicate = NSPredicate(format: "household == %@ AND brewedAt >= %@", household, Calendar.current.startOfDay(for: Date()) as NSDate)
        r.sortDescriptors = [NSSortDescriptor(key: "brewedAt", ascending: false)]
        _today = FetchRequest(fetchRequest: r)
    }

    var body: some View {
        let kept = today.filter { !$0.isDumped }
        let cups = kept.reduce(0) { $0 + $1.cups }
        let saved = kept.reduce(0) { $0 + $1.savingsCents }
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Today").font(.caption).foregroundStyle(.secondary)
                    Text(cups == 1 ? "1 cup" : "\(cups) cups").font(.title2.bold())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Saved").font(.caption).foregroundStyle(.secondary)
                    Text(Fmt.money(saved, household.symbol)).font(.title2.bold()).foregroundStyle(Theme.cash)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct DetailedShotSection: View {
    @Binding var draft: BrewDraft
    @Binding var photoItem: PhotosPickerItem?

    var body: some View {
        Section("Shot") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Method").font(.subheadline).foregroundStyle(.secondary)
                FlowLayout {
                    ForEach(Shot.methods, id: \.self) { m in
                        Chip(title: m, selected: draft.method == m) { draft.method = m }
                    }
                }
            }
            .padding(.vertical, 4)
            ShotTimer(seconds: $draft.seconds, preinfusion: $draft.preinfusion)
            NumberField(title: "Dose", value: $draft.dose, unit: "g")
            NumberField(title: "Yield", value: $draft.yield, unit: "g")
            if let r = Shot.ratio(dose: draft.dose, yield: draft.yield) {
                LabeledContent("Ratio", value: "1:\(String(format: "%.1f", r))")
            }
            NumberField(title: "Time", value: $draft.seconds, unit: "s")
            HStack {
                Text("Grind")
                Spacer()
                TextField("–", text: $draft.grind)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110)
            }
            NumberField(title: "Temperature", value: $draft.tempC, unit: "°C")
            NumberField(title: "TDS", value: $draft.tds, unit: "%")
            if let ey = Shot.extractionYield(tds: draft.tds, dose: draft.dose, yield: draft.yield) {
                LabeledContent("Extraction", value: String(format: "%.1f%%", ey))
            }
        }
        Section("How was it?") {
            StarRating(rating: $draft.rating)
            FlowLayout {
                ForEach(Shot.Outcome.allCases) { o in
                    Chip(title: o.label, selected: draft.outcome == o.rawValue) {
                        draft.outcome = draft.outcome == o.rawValue ? "" : o.rawValue
                    }
                }
            }
            .padding(.vertical, 4)
            FlowLayout {
                ForEach(Shot.flavors, id: \.self) { f in
                    Chip(title: f, selected: draft.flavors.contains(f)) {
                        if let i = draft.flavors.firstIndex(of: f) { draft.flavors.remove(at: i) } else { draft.flavors.append(f) }
                    }
                }
            }
            .padding(.vertical, 4)
            if let tip = Shot.tip(method: draft.method, dose: draft.dose, yield: draft.yield, seconds: draft.seconds,
                                  rating: draft.rating, outcome: draft.outcome) {
                Label(tip.text, systemImage: tip.tone == .good ? "checkmark.seal.fill" : "lightbulb.fill")
                    .foregroundStyle(tip.tone == .good ? Theme.cash : Theme.amber)
                    .font(.subheadline)
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(draft.photo == nil ? "Add a photo" : "Change photo", systemImage: "camera")
            }
            if let thumb = draft.photo?.thumbnail, let img = UIImage(data: thumb) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}

/// Big tap-to-time shot timer. "First drip" splits pre-infusion off the
/// running clock without stopping it.
struct ShotTimer: View {
    @Binding var seconds: Double?
    @Binding var preinfusion: Double?
    @State private var started: Date?

    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
                let value = started.map { ctx.date.timeIntervalSince($0) } ?? (seconds ?? 0)
                Text(String(format: "%.1f s", value))
                    .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(started == nil ? Color.primary : Theme.crema)
                    .frame(maxWidth: .infinity)
            }
            HStack {
                Button {
                    toggle()
                } label: {
                    Label(started == nil ? "Start" : "Stop", systemImage: started == nil ? "play.fill" : "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                if started != nil {
                    Button {
                        if let s = started { preinfusion = (Date().timeIntervalSince(s) * 10).rounded() / 10 }
                    } label: {
                        Text("First drip").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else if seconds != nil {
                    Button("Reset") {
                        seconds = nil
                        preinfusion = nil
                    }
                    .buttonStyle(.bordered)
                }
            }
            if let p = preinfusion {
                Text("Pre-infusion \(String(format: "%.1f", p)) s").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func toggle() {
        if let s = started {
            seconds = (Date().timeIntervalSince(s) * 10).rounded() / 10
            started = nil
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } else {
            preinfusion = nil
            started = Date()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}
