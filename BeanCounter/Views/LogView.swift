import StoreKit
import CoreData
import PhotosUI
import SwiftUI

struct LogView: View {
    @Environment(\.persistence) private var persistence
    @EnvironmentObject private var identity: Identity
    @EnvironmentObject private var nav: AppNav
    @Environment(\.requestReview) private var requestReview
    @ObservedObject var household: Household

    @AppStorage("log.lastMachine") private var lastMachine = ""
    @AppStorage("log.detailed") private var detailed = false

    @State private var draft = BrewDraft()
    @State private var showWhen = false
    @State private var showDose = false
    @State private var photoItem: PhotosPickerItem?
    @State private var prepared = false

    var body: some View {
        Screen {
            ModeToggle(detailed: $detailed)
            if household.activeMachines.isEmpty {
                EmptyCard(systemImage: "scalemass", title: "Add a machine first",
                          message: "Every cup is logged against a machine so break-even tracking works.",
                          actionTitle: "Add a machine") {
                    nav.addMachine = true
                    nav.tab = .setup
                }
            } else if detailed {
                DetailedShotForm(household: household, draft: $draft, photoItem: $photoItem, showWhen: $showWhen)
                Button("Save shot", action: save).buttonStyle(CashButtonStyle())
            } else {
                quick
                Text("Bump the count to log a whole morning at once — great for catching up.")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
            }
        }
        .onAppear(perform: prepare)
        .onChange(of: detailed) { _, d in if d && draft.method.isEmpty { draft.method = "Espresso" } }
        .onChange(of: photoItem) { _, item in
            Task {
                guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
                draft.photo = await ImageTools.encodeInBackground(data)
            }
        }
    }

    private var quick: some View {
        let machines = household.activeMachines
        let brewers = household.activeBrewers
        let beans = household.sortedBeans.filter { !$0.archived }
        return VStack(alignment: .leading, spacing: 24) {
            if machines.count > 1 {
                FieldBlock(label: "Machine") {
                    FlowLayout {
                        ForEach(machines, id: \.objectID) { m in
                            Chip(title: m.displayName, selected: draft.machine == m) { draft.machine = m }
                        }
                    }
                }
            }
            FieldBlock(label: "How many cups?", hint: "Tap the number to type a total, e.g. 120 to bring in a paper backlog.") {
                CupStepper(value: $draft.count)
            }
            if !brewers.isEmpty {
                FieldBlock(label: "Who made it?", hint: "Optional — tap to select") {
                    BrewerChips(brewers: brewers, selection: $draft.brewer)
                }
            }
            FieldBlock(label: "Drink type", hint: "Optional") {
                FlowLayout {
                    ForEach(Shot.drinks, id: \.self) { d in
                        Chip(title: d, selected: draft.drink == d) { draft.drink = draft.drink == d ? "" : d }
                    }
                }
            }
            if !beans.isEmpty {
                FieldBlock(label: "Beans", hint: beanHint) {
                    BeanChips(beans: beans, selection: $draft.bean)
                    if draft.bean != nil {
                        if showDose {
                            NumberInput(placeholder: "\(Fmt.number(draft.bean?.dose ?? 18)) g per cup", value: $draft.dose)
                                .padding(.top, 4)
                        } else {
                            Button("Adjust grams per cup") { showDose = true }
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                                .padding(.top, 2)
                        }
                    }
                }
            }
            FieldBlock(label: "Note", hint: "Optional") {
                TextField("New beans, guest, etc.", text: $draft.note).inputBox()
            }
            WhenField(show: $showWhen, date: $draft.date)
            Button("Log \(draft.count) \(draft.count == 1 ? "coffee" : "coffees")", action: save)
                .buttonStyle(CashButtonStyle())
        }
        .card()
    }

    private var beanHint: String {
        guard let b = draft.bean else { return "Optional — pick the bag you pulled for real cost & inventory" }
        let dose = draft.dose ?? b.dose
        if let cpg = b.centsPerGram, let dose {
            return "\(Fmt.number(dose))g · \(Fmt.money(Int((cpg * dose).rounded()), household.symbol))/cup · counts down the bag"
        }
        return (dose.map { "\(Fmt.number($0))g · " } ?? "") + "set a price & bag size to cost it"
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        let machines = household.activeMachines
        draft.machine = machines.first { $0.uuid?.uuidString == lastMachine } ?? machines.first
        draft.brewer = HouseStore.me(in: household, memberID: identity.userID)
        if detailed { draft.method = "Espresso" }
    }

    private func save() {
        var d = draft
        if !showWhen { d.date = Date() }
        if d.machine == nil { d.machine = household.activeMachines.first }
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
            d.milk = ""
            d.milkMl = nil
            d.pressureNote = ""
            d.tasting = [:]
            d.photo = nil
            if !showDose { d.dose = nil }
        } else {
            d.count = 1
        }
        let brew = HouseStore.log(d, in: household, by: identity.userID, persistence: persistence)
        lastMachine = d.machine?.uuid?.uuidString ?? ""
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if detailed {
            nav.flash(brew.isDumped ? "Dumped shot logged" : "Shot saved")
        } else {
            nav.flash("Logged \(d.count) \(d.count == 1 ? "coffee" : "coffees")")
        }
        let keep = draft
        draft = BrewDraft()
        draft.machine = keep.machine
        draft.brewer = keep.brewer
        draft.method = keep.method
        photoItem = nil
        showWhen = false
        showDose = false
        nav.tab = .ledger
        askForRatingIfDue()
    }

    /// Apple's rating prompt once per version, after the 15th cup, when the
    /// app has clearly been useful. iOS also limits how often it appears.
    private func askForRatingIfDue() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let key = "review.askedVersion"
        guard !Demo.isOn, UserDefaults.standard.string(forKey: key) != version,
              (household.brews?.count ?? 0) >= 15 else { return }
        UserDefaults.standard.set(version, forKey: key)
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            requestReview()
        }
    }
}

/// Quick | Detailed shot.
struct ModeToggle: View {
    @Binding var detailed: Bool

    var body: some View {
        Picker("Mode", selection: $detailed.animation(.easeOut(duration: 0.15))) {
            Text("Quick").tag(false)
            Text("Detailed shot").tag(true)
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
    }
}

struct BrewerChips: View {
    let brewers: [Brewer]
    @Binding var selection: Brewer?

    var body: some View {
        FlowLayout {
            ForEach(brewers, id: \.objectID) { b in
                Chip(title: b.displayName, selected: selection == b, dot: Color(hexString: b.colorHex)) {
                    selection = selection == b ? nil : b
                }
            }
        }
    }
}

struct BeanChips: View {
    let beans: [Bean]
    @Binding var selection: Bean?

    var body: some View {
        FlowLayout {
            ForEach(beans, id: \.objectID) { b in
                let roaster = b.roaster ?? ""
                Chip(title: roaster.isEmpty ? b.displayName : "\(roaster) · \(b.displayName)", selected: selection == b) {
                    selection = selection == b ? nil : b
                }
            }
        }
    }
}

/// "Logging for now — change time?" that opens a date picker.
struct WhenField: View {
    @Binding var show: Bool
    @Binding var date: Date

    var body: some View {
        if show {
            FieldBlock(label: "When") {
                DatePicker("When", selection: $date, in: ...Date())
                    .labelsHidden()
                    .tint(Theme.cash)
            }
        } else {
            Button("Logging for now — change time?") {
                date = Date()
                show = true
            }
            .font(.subheadline)
            .foregroundStyle(Theme.muted)
        }
    }
}

/// Every detailed-shot field, in the web app's four cards. Also used to edit a cup.
struct DetailedShotForm: View {
    @ObservedObject var household: Household
    @Binding var draft: BrewDraft
    @Binding var photoItem: PhotosPickerItem?
    @Binding var showWhen: Bool
    var existingThumbnail: Data? = nil

    var body: some View {
        methodCard
        extractionCard
        qualityCard
        extrasCard
    }

    private var methodCard: some View {
        let machines = household.activeMachines
        return VStack(alignment: .leading, spacing: 20) {
            FieldBlock(label: "Method") {
                FlowLayout {
                    ForEach(Shot.methods, id: \.self) { m in
                        Chip(title: m, selected: draft.method == m) { draft.method = m }
                    }
                }
            }
            FieldBlock(label: "Drink type", hint: "Optional") {
                FlowLayout {
                    ForEach(Shot.drinks, id: \.self) { d in
                        Chip(title: d, selected: draft.drink == d) { draft.drink = draft.drink == d ? "" : d }
                    }
                }
            }
            if machines.count > 1 {
                FieldBlock(label: "Machine") {
                    FlowLayout {
                        ForEach(machines, id: \.objectID) { m in
                            Chip(title: m.displayName, selected: draft.machine == m) { draft.machine = m }
                        }
                    }
                }
            }
        }
        .card()
    }

    private var extractionCard: some View {
        let beans = household.sortedBeans.filter { !$0.archived || $0 == draft.bean }
        let recipe = draft.bean.flatMap(BeanStats.recipe(for:))
        return VStack(alignment: .leading, spacing: 20) {
            Eyebrow("Extraction")
            HStack(spacing: 12) {
                FieldBlock(label: "Dose in (g)") { NumberInput(placeholder: Fmt.number(draft.bean?.dose ?? 18), value: $draft.dose).accessibilityIdentifier("dose") }
                FieldBlock(label: "Yield out (g)") { NumberInput(placeholder: "36", value: $draft.yield).accessibilityIdentifier("yield") }
            }
            if let r = Shot.ratio(dose: draft.dose, yield: draft.yield) {
                (Text("Ratio ").foregroundStyle(Theme.muted) + Text("1:\(String(format: "%.1f", r))").fontWeight(.semibold))
                    .font(.subheadline.monospacedDigit())
                    .padding(.top, -8)
            }
            ShotTimer(seconds: $draft.seconds)
            if !beans.isEmpty {
                FieldBlock(label: "Bean", hint: beanCostHint) {
                    BeanChips(beans: beans, selection: $draft.bean)
                }
            }
            if let recipe {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LAST DIALED-IN").font(.system(size: 10, weight: .bold)).tracking(0.5).foregroundStyle(Theme.cash.opacity(0.8))
                        Text(Shot.summary(dose: recipe.dose, yield: recipe.yield, seconds: recipe.seconds, grind: recipe.grind))
                            .font(.subheadline.monospacedDigit()).lineLimit(1)
                    }
                    Spacer()
                    Button("Use") {
                        draft.dose = recipe.dose
                        draft.yield = recipe.yield
                        draft.grind = recipe.grind
                        draft.tempC = recipe.tempC
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.cash)
                }
                .padding(12)
                .background(Theme.cash.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cash.opacity(0.2), lineWidth: 1))
            }
            HStack(spacing: 12) {
                FieldBlock(label: "Grind setting") { TextField("2.4", text: $draft.grind).inputBox() }
                FieldBlock(label: "Water temp (°C)") { NumberInput(placeholder: "93", value: $draft.tempC) }
            }
            HStack(spacing: 12) {
                FieldBlock(label: "Pre-infusion (s)") { NumberInput(placeholder: "5", value: $draft.preinfusion) }
                FieldBlock(label: "Pressure / note") { TextField("9 bar", text: $draft.pressureNote).inputBox() }
            }
            FieldBlock(label: "TDS %", hint: Shot.extractionYield(tds: draft.tds, dose: draft.dose, yield: draft.yield)
                        .map { "Extraction yield ≈ \(String(format: "%.1f", $0))%" } ?? "For refractometer users") {
                NumberInput(placeholder: "9.0", value: $draft.tds)
            }
            if let tip = Shot.tip(method: draft.method, dose: draft.dose, yield: draft.yield, seconds: draft.seconds,
                                  rating: draft.rating, outcome: draft.outcome) {
                let tint = tip.tone == .good ? Theme.cash : Theme.crema
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "bolt.fill").font(.caption).foregroundStyle(tint).padding(.top, 2)
                    Text(tip.text).font(.subheadline)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.25), lineWidth: 1))
            }
        }
        .card()
    }

    private var beanCostHint: String {
        guard let b = draft.bean, let cpg = b.centsPerGram, let dose = draft.dose ?? b.dose else { return "Optional" }
        return "\(Fmt.money(Int((cpg * dose).rounded()), household.symbol))/cup · counts down the bag"
    }

    private var qualityCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            Eyebrow("Quality")
            FieldBlock(label: "Rating") { Stars(rating: $draft.rating) }
            FieldBlock(label: "Taste") {
                VStack(spacing: 12) {
                    ForEach(Shot.tastingKeys, id: \.key) { t in
                        TasteSlider(label: t.label, value: Binding(
                            get: { draft.tasting[t.key] ?? 0 },
                            set: { draft.tasting[t.key] = $0 }
                        ))
                    }
                }
            }
            FieldBlock(label: "Flavor notes") {
                FlowLayout {
                    ForEach(Shot.flavors, id: \.self) { f in
                        Chip(title: f, selected: draft.flavors.contains(f)) {
                            if let i = draft.flavors.firstIndex(of: f) { draft.flavors.remove(at: i) } else { draft.flavors.append(f) }
                        }
                    }
                }
            }
            FieldBlock(label: "Outcome") {
                FlowLayout {
                    ForEach(Shot.Outcome.allCases) { o in
                        Chip(title: o.label, selected: draft.outcome == o.rawValue) {
                            draft.outcome = draft.outcome == o.rawValue ? "" : o.rawValue
                        }
                    }
                }
            }
            FieldBlock(label: "Shot photo", hint: "Latte art, the puck, whatever.") {
                PhotoRow(item: $photoItem, thumbnail: shownThumbnail, onRemove: shownThumbnail == nil ? nil : removePhoto)
            }
        }
        .card()
    }

    private var shownThumbnail: Data? {
        draft.photo?.thumbnail ?? (draft.removePhoto ? nil : existingThumbnail)
    }

    private func removePhoto() {
        draft.photo = nil
        draft.removePhoto = true
        photoItem = nil
    }

    private var extrasCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            FieldBlock(label: "Milk", hint: "Optional") {
                FlowLayout {
                    ForEach(Shot.milks, id: \.self) { m in
                        Chip(title: m, selected: (draft.milk.isEmpty ? "None" : draft.milk) == m) {
                            draft.milk = m == "None" ? "" : m
                        }
                    }
                }
                if !draft.milk.isEmpty {
                    NumberInput(placeholder: "Milk (ml)", value: $draft.milkMl).padding(.top, 4)
                }
            }
            let brewers = household.activeBrewers
            if !brewers.isEmpty {
                FieldBlock(label: "Who made it?", hint: "Optional") {
                    BrewerChips(brewers: brewers, selection: $draft.brewer)
                }
            }
            FieldBlock(label: "Note", hint: "Optional") {
                TextField("Dialed in, tweak grind finer…", text: $draft.note).inputBox()
            }
            WhenField(show: $showWhen, date: $draft.date)
        }
        .card()
    }
}

struct TasteSlider: View {
    let label: String
    @Binding var value: Int

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(.subheadline).frame(width: 92, alignment: .leading)
            Slider(value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }), in: 0...5, step: 1)
                .tint(Theme.crema)
            Text(value > 0 ? "\(value)" : "–").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.muted)
                .frame(width: 16, alignment: .trailing)
        }
    }
}

/// Big tap-to-time tile: tap to start, tap to stop, tap again to resume.
struct ShotTimer: View {
    @Binding var seconds: Double?
    @State private var started: Date?
    @State private var base: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Shot time").font(.subheadline.weight(.medium))
            Button(action: toggle) {
                TimelineView(.periodic(from: .now, by: started == nil ? 3600 : 0.1)) { ctx in
                    let value = started.map { base + ctx.date.timeIntervalSince($0) } ?? (seconds ?? 0)
                    VStack(spacing: 4) {
                        Text(String(format: "%.1fs", value))
                            .font(.system(size: 36, weight: .bold).monospacedDigit())
                        Text(started != nil ? "Tap to stop" : (value > 0 ? "Tap to resume" : "Tap to start"))
                            .font(.caption.weight(.medium))
                            .opacity(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(started != nil ? Theme.crema : Theme.line.opacity(0.4),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(started != nil ? Color.white : Theme.ink)
                }
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("shotTimer")
            if started == nil, (seconds ?? 0) > 0 {
                Button("Reset timer") { seconds = nil }
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func toggle() {
        if let s = started {
            seconds = ((base + Date().timeIntervalSince(s)) * 10).rounded() / 10
            started = nil
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } else {
            base = seconds ?? 0
            started = Date()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

/// Thumbnail tile with "Add a photo" / "Change photo" / "Remove photo".
struct PhotoRow: View {
    @Binding var item: PhotosPickerItem?
    let thumbnail: Data?
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let t = thumbnail, let img = UIImage(data: t) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Image(systemName: "camera").font(.title3).foregroundStyle(Theme.muted.opacity(0.6))
                }
            }
            .frame(width: 64, height: 64)
            .background(Theme.line.opacity(0.4))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                PhotosPicker(selection: $item, matching: .images) {
                    Text(thumbnail == nil ? "Add a photo" : "Change photo")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.cash)
                }
                if thumbnail != nil, let onRemove {
                    Button("Remove photo", action: onRemove)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

/// Rating, shot count and recipe memory for a bag, from its logged cups.
enum BeanStats {
    static func recipe(for bean: Bean) -> Shot.Recipe? {
        Shot.bestRecipe((bean.brews ?? []).map {
            Shot.RecipeShot(dose: $0.dose, yield: $0.yield, seconds: $0.time, grind: $0.grind ?? "",
                            tempC: $0.tempC?.doubleValue, rating: Int($0.rating), outcome: $0.outcome ?? "", date: $0.date)
        })
    }

    static func rating(for bean: Bean) -> (average: Double, shots: Int)? {
        let rated = (bean.brews ?? []).filter { $0.rating > 0 }
        guard !rated.isEmpty else { return nil }
        return (Double(rated.reduce(0) { $0 + Int($1.rating) }) / Double(rated.count), (bean.brews ?? []).count)
    }
}
