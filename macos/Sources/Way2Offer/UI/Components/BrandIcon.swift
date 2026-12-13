import AppKit
import SwiftUI

/// Renders the Way2Offer application icon in the sidebar, falling back to a crisp
/// monogram badge when launched outside a bundled `.app` (e.g. SwiftPM).
struct BrandIcon: View {
    private static let bundledIcon: NSImage? = {
        if let url = Bundle.main.url(forResource: "Way2Offer", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApp?.applicationIconImage
    }()

    var body: some View {
        Group {
            if let appIcon = Self.bundledIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(red: 0.05, green: 0.14, blue: 0.30))
                    Text("W2O")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
