import SwiftUI

/// The web app's palette: espresso ink on warm paper, green for savings,
/// crema for the brand accent. Every token has a dark-mode twin.
enum Theme {
    static let ink = Color(light: 0x1A1614, dark: 0xEFE7DC)
    static let paper = Color(light: 0xFBF7F0, dark: 0x14100D)
    static let card = Color(light: 0xFFFFFF, dark: 0x201A15)
    static let line = Color(light: 0xE7DFD2, dark: 0x383029)
    static let muted = Color(light: 0x7C7268, dark: 0xA4988C)
    static let cash = Color(light: 0x2F7D5B, dark: 0x58B285)
    static let crema = Color(light: 0xC77D32, dark: 0xDE964A)
    static let red = Color(light: 0xDC2626, dark: 0xF87171)
    static let navy = Color(hex: 0x052B4F)
    static let green = cash
    static let amber = crema

    static let brewerColors = ["#2F7D5B", "#C77D32", "#2563EB", "#DB2777", "#7C3AED", "#0891B2", "#65A30D", "#DC2626"]

    static func color(for stage: Freshness.Stage) -> Color {
        switch stage {
        case .future: return muted
        case .resting, .fading: return crema
        case .peak: return cash
        case .stale: return red
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    init(hexString: String?, fallback: Color = Theme.crema) {
        let s = (hexString ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if s.count == 6, let v = UInt32(s, radix: 16) {
            self.init(hex: v)
        } else {
            self = fallback
        }
    }
}

// MARK: Building blocks

struct CardBackground: ViewModifier {
    var padding: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.card)
                    .shadow(color: Color.black.opacity(0.06), radius: 10, y: 4)
            )
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

extension View {
    func card(padding: CGFloat = 20) -> some View { modifier(CardBackground(padding: padding)) }

    /// Rounded bordered input look used for every text field.
    func inputBox() -> some View {
        self
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(Theme.paper.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line, lineWidth: 1))
            .foregroundStyle(Theme.ink)
    }
}

/// Small uppercase label above a card or section.
struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(1.5)
            .foregroundStyle(Theme.muted)
    }
}

/// Label, control, and an optional hint underneath.
struct FieldBlock<Content: View>: View {
    let label: String
    var hint: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !label.isEmpty {
                Text(label).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
            }
            content
            if let hint, !hint.isEmpty {
                Text(hint).font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    var dot: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(title).lineLimit(1)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .background(selected ? Theme.ink : Theme.card, in: Capsule())
            .overlay(Capsule().stroke(selected ? Theme.ink : Theme.line, lineWidth: 1))
            .foregroundStyle(selected ? Theme.paper : Theme.ink)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Scales down a touch on press, like the web app's active:scale.
struct PressStyle: ButtonStyle {
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CashButtonStyle: ButtonStyle {
    var enabled = true

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(.white)
        if #available(iOS 26.0, *) {
            label
                .glassEffect(.regular.tint(Theme.cash.opacity(enabled ? 1 : 0.5)).interactive(), in: .capsule)
        } else {
            label
                .background(Theme.cash.opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.5), in: Capsule())
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
        }
    }
}

struct OutlineButtonStyle: ButtonStyle {
    var tint: Color = Theme.ink

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(.body.weight(.medium))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48)
            .foregroundStyle(tint)
        if #available(iOS 26.0, *) {
            label.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            label
                .background(configuration.isPressed ? Theme.line.opacity(0.4) : Theme.card, in: Capsule())
                .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
        }
    }
}

/// Wraps chips onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// − [count] + with a big tappable number.
struct CupStepper: View {
    @Binding var value: Int
    var range: ClosedRange<Int> = 1...Limits.maxCups
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button { value = max(range.lowerBound, value - 1) } label: {
                Text("−").font(.title).frame(width: 44, height: 44)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line, lineWidth: 1))
                    .foregroundStyle(Theme.ink)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("One fewer")
            TextField("1", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.system(size: 30, weight: .bold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .frame(width: 90)
                .focused($focused)
                .accessibilityLabel("How many cups")
            Button { value = min(range.upperBound, value + 1) } label: {
                Text("+").font(.title).frame(width: 44, height: 44)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(Theme.paper)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("One more")
        }
        .onAppear { text = "\(value)" }
        .onChange(of: value) { _, v in if !focused || Int(text) != v { text = "\(v)" } }
        .onChange(of: text) { _, t in
            if let n = Int(t.filter(\.isNumber)) { value = min(range.upperBound, max(range.lowerBound, n)) }
        }
        .onChange(of: focused) { _, f in if !f { text = "\(value)" } }
    }
}

struct Stars: View {
    @Binding var rating: Int
    var size: CGFloat = 30

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...5, id: \.self) { i in
                Button {
                    rating = rating == i ? 0 : i
                } label: {
                    Image(systemName: i <= rating ? "star.fill" : "star")
                        .font(.system(size: size * 0.8))
                        .foregroundStyle(i <= rating ? Theme.crema : Theme.line)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(i) star\(i == 1 ? "" : "s")")
            }
        }
    }
}

struct StarsReadOnly: View {
    let rating: Int

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: i <= rating ? "star.fill" : "star")
                    .font(.system(size: 10))
                    .foregroundStyle(i <= rating ? Theme.crema : Theme.line)
            }
        }
        .accessibilityLabel("\(rating) of 5 stars")
    }
}

struct Pill: View {
    let text: String
    var tint: Color = Theme.muted
    var fill: Color? = nil

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(fill ?? Theme.line.opacity(0.5), in: Capsule())
            .foregroundStyle(tint)
    }
}

struct PayoffMeter: View {
    let progress: Double
    let paidOff: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                Capsule().fill(paidOff ? Theme.cash : Theme.crema)
                    .frame(width: geo.size.width * min(1, max(0, progress)))
            }
        }
        .frame(height: 10)
    }
}

/// A circle with someone's initial.
struct BrewerBadge: View {
    let name: String
    let colorHex: String?
    var size: CGFloat = 36

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hexString: colorHex), in: Circle())
            .accessibilityHidden(true)
    }
}

/// A coffee bean, for the Beans tab and empty bags.
struct BeanShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: r.insetBy(dx: r.width * 0.12, dy: r.height * 0.02))
        return p.applying(CGAffineTransform(translationX: -r.midX, y: -r.midY)
            .concatenating(CGAffineTransform(rotationAngle: .pi / 4))
            .concatenating(CGAffineTransform(translationX: r.midX, y: r.midY)))
    }
}

struct BeanIcon: View {
    var size: CGFloat = 22
    var lineWidth: CGFloat = 1.6

    var body: some View {
        ZStack {
            BeanShape().stroke(style: StrokeStyle(lineWidth: lineWidth))
            Path { p in
                p.move(to: CGPoint(x: size * 0.3, y: size * 0.72))
                p.addCurve(to: CGPoint(x: size * 0.7, y: size * 0.28),
                           control1: CGPoint(x: size * 0.62, y: size * 0.66),
                           control2: CGPoint(x: size * 0.38, y: size * 0.34))
            }
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

/// Text field bound to an optional number ("" = nil), in the input-box style.
struct NumberInput: View {
    var placeholder: String
    @Binding var value: Double?
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .font(.body.monospacedDigit())
            .focused($focused)
            .inputBox()
            .onAppear { text = Fmt.number(value) }
            .onChange(of: text) { _, t in value = Fmt.parseNumber(t) }
            .onChange(of: value) { _, v in if !focused { text = Fmt.number(v) } }
    }
}

/// Money text field bound to optional cents, with the currency symbol inside.
struct MoneyInput: View {
    @Binding var cents: Int?
    var symbol: String = "$"
    var placeholder = "0.00"
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(symbol).foregroundStyle(Theme.muted)
            TextField(placeholder, text: $text)
                .keyboardType(.decimalPad)
                .font(.body.monospacedDigit())
                .focused($focused)
        }
        .inputBox()
        .onAppear { text = Fmt.centsText(cents) }
        .onChange(of: text) { _, t in cents = Fmt.cents(from: t) }
        .onChange(of: cents) { _, c in if !focused { text = Fmt.centsText(c) } }
    }
}

/// Scrollable screen body with the web app's spacing.
struct Screen<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper)
        .keyboardDoneButton()
    }
}

/// Icon tile + title + message + action, for empty states.
struct EmptyCard: View {
    let systemImage: String
    let title: String
    let message: String
    var tint: Color = Theme.muted
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 26))
                .foregroundStyle(tint)
                .frame(width: 56, height: 56)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                .padding(.bottom, 4)
            Text(title).font(.headline).foregroundStyle(Theme.ink)
            Text(message).font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(CashButtonStyle())
                    .padding(.top, 8)
                    .frame(maxWidth: 220)
            }
        }
        .frame(maxWidth: .infinity)
        .card(padding: 24)
    }
}

extension View {
    /// Number pads have no return key, so give every keyboard a Done button.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .fontWeight(.semibold)
            }
        }
    }
}

/// Form-sheet styling shared by the editors.
extension View {
    func paperForm() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Theme.paper)
            .tint(Theme.cash)
    }
}
