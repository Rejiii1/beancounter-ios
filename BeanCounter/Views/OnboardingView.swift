import CoreData
import SwiftUI

struct OnboardingView: View {
    static let doneKey = "onboarding.done"

    @Environment(\.persistence) private var persistence
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var identity: Identity
    @State private var page = 0
    @State private var name = ""
    @State private var machineName = ""
    @State private var machinePrice: Int?

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                welcome.tag(0)
                you.tag(1)
                machine.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(i == page ? Theme.ink : Theme.line).frame(width: i == page ? 18 : 6, height: 6)
                }
            }
            .animation(.easeOut, value: page)
            .padding(.bottom, 16)

            Button(page < 2 ? "Next" : "Start logging") {
                if page < 2 { withAnimation { page += 1 } } else { finish() }
            }
            .buttonStyle(CashButtonStyle())
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Theme.paper.ignoresSafeArea())
        .interactiveDismissDisabled()
        .keyboardDoneButton()
    }

    private var welcome: some View {
        VStack(spacing: 12) {
            Spacer()
            Image("Logo")
                .resizable()
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
            Text("BeanCounter").font(.largeTitle.bold()).foregroundStyle(Theme.ink).padding(.top, 8)
            Text("The home coffee ledger.").foregroundStyle(Theme.muted)
            Text("Log every cup you make at home, see what it would have cost at a café, and watch your machine pay for itself.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.muted)
                .padding(.top, 12)
            Spacer()
            Label("No accounts. Your data stays on your phone and in your iCloud.", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
        .padding(32)
    }

    private var you: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("What should we call you?").font(.title2.bold()).foregroundStyle(Theme.ink)
            Text("Shown next to the cups you make, so a shared household knows who's pulling shots.")
                .font(.subheadline).foregroundStyle(Theme.muted)
            TextField("Your name", text: $name)
                .textContentType(.givenName)
                .inputBox()
            Spacer()
            Spacer()
        }
        .padding(32)
    }

    private var machine: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("Your machine").font(.title2.bold()).foregroundStyle(Theme.ink)
            Text("What it cost is what it has to pay back. You can add accessories and more machines later in Setup.")
                .font(.subheadline).foregroundStyle(Theme.muted)
            FieldBlock(label: "Name") { TextField("Breville Bambino", text: $machineName).inputBox() }
            FieldBlock(label: "Price") { MoneyInput(cents: $machinePrice) }
            Spacer()
            Spacer()
        }
        .padding(32)
    }

    private func finish() {
        let trimmed = Clean.text(name, max: Limits.nameChars)
        if !trimmed.isEmpty { identity.displayName = trimmed }
        let h = HouseStore.active(identity.activeHouseholdID, in: persistence) ?? HouseStore.createHousehold(in: persistence)
        identity.activeHouseholdID = h.uuid?.uuidString ?? ""
        if let me = HouseStore.ensureMe(in: h, memberID: identity.userID, name: identity.name, persistence: persistence),
           !trimmed.isEmpty {
            HouseStore.rename(me, to: trimmed, in: persistence.context)
        }
        let mName = Clean.text(machineName, max: Limits.nameChars)
        if !mName.isEmpty || (machinePrice ?? 0) > 0 {
            let m = HouseStore.addMachine(to: h, in: persistence)
            m.name = mName.isEmpty ? "My machine" : mName
            m.purchasePriceCents = Int64(Clean.cents(machinePrice) ?? 0)
            HouseStore.save(persistence.context)
        }
        UserDefaults.standard.set(true, forKey: OnboardingView.doneKey)
        dismiss()
    }
}
