import AppKit
import SwiftUI

extension DayStatus {
    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }

    var color: Color {
        switch self {
        case .complete: Self.adaptive(light: 0x165A9E, dark: 0x5EB7F2)
        case .missed: Self.adaptive(light: 0xB84A52, dark: 0xDF7A82)
        case .excellent: Self.adaptive(light: 0x1D7A6C, dark: 0x4CC3AE)
        case .leave: Self.adaptive(light: 0x8F6A3E, dark: 0xC9A270)
        case .rest: Self.adaptive(light: 0x5B6799, dark: 0x8E9CD4)
        case .neutral: .secondary
        }
    }
    var fillOpacity: Double {
        switch self {
        case .excellent: 0.22
        case .complete: 0.15
        case .missed: 0.13
        case .leave: 0.10
        case .rest: 0.14
        case .neutral: 0.04
        }
    }
}
