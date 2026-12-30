import Testing
@testable import SaidrightCore

@Suite("Legibility")
struct LegibilityTests {
    @Test func knownContrast() {
        #expect(abs(Legibility.contrast(0x000000, 0xFFFFFF) - 21) < 0.01)
        #expect(abs(Legibility.contrast(0x777777, 0xFFFFFF) - 4.48) < 0.01)
    }

    @Test func everyPaletteReadsOnLightGlass() {
        for palette in CapsulePalette.allCases {
            guard let c = palette.colors else { continue }
            for hex in [c.recording, c.processing, c.done] {
                #expect(Legibility.contrast(Legibility.darkened(hex, on: 0xE4E9EA, ratio: 4), 0xE4E9EA) >= 4)
            }
        }
    }

    @Test func aDarkColourStaysAsItIs() {
        #expect(Legibility.darkened(0x12495A, on: 0xE4E9EA, ratio: 4) == 0x12495A)
    }
}
