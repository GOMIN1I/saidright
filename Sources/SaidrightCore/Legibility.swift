import Foundation

/// WCAG contrast between plain sRGB colours, and a darker shade of a colour where it would be too pale.
public enum Legibility {
    public static func luminance(_ hex: UInt32) -> Double {
        func linear(_ shift: UInt32) -> Double {
            let c = Double((hex >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }

    public static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// The same hue, only as dark as it takes to reach `ratio` on a light background.
    public static func darkened(_ hex: UInt32, on background: UInt32, ratio: Double) -> UInt32 {
        var factor = 1.0, result = hex
        while contrast(result, background) < ratio, factor > 0.05 {
            factor -= 0.02
            func scale(_ shift: UInt32) -> UInt32 { UInt32((Double((hex >> shift) & 0xFF) * factor).rounded()) << shift }
            result = scale(16) | scale(8) | scale(0)
        }
        return result
    }
}
