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
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < 2 { withAnimation { page += 1 } } else { finish() }
            } label: {
                Text(page < 2 ? "Next" : "Start logging").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(24)
        }
        .interactiveDismissDisabled()
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 64))
                .foregroundStyle(Theme.crema.gradient)
            Text("BeanCounter").font(.largeTitle.bold())
            Text("Log the coffee you make at home, see what it would have cost at a café, and watch your machine pay for itself.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            Label("Your data stays on your phone and in your iCloud.", systemImage: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(32)
    }

    private var you: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("What should we call you?").font(.title2.bold())
            Text("Shown next to the cups you make, so a shared household knows who's pulling shots.")
                .foregroundStyle(.secondary)
            TextField("Your name", text: $name)
                .textFieldStyle(.roundedBorder)
                .textContentType(.givenName)
                .submitLabel(.next)
            Spacer()
        }
        .padding(32)
    }

    private var machine: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("Your machine").font(.title2.bold())
            Text("What it cost is what it has to pay back. You can add more machines, grinders and accessories later.")
                .foregroundStyle(.secondary)
            TextField("Machine name", text: $machineName)
                .textFieldStyle(.roundedBorder)
            MoneyField(title: "Price", cents: $machinePrice)
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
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
