import SwiftUI
import UIKit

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
