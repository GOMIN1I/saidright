import Foundation
import Testing
@testable import SaidrightCore

@Suite("Interface locale")
struct LocaleTests {
    @Test func anotherInterfaceLanguageBringsItsOwnFormats() {
        #expect(Localizer.locale(for: .ru, system: Locale(identifier: "en_US")).identifier == "ru")
    }

    @Test func theSystemRegionStaysWhenTheLanguageMatches() {
        #expect(Localizer.locale(for: .en, system: Locale(identifier: "en_GB")).identifier == "en_GB")
        #expect(Localizer.locale(for: .de, system: Locale(identifier: "de_CH")).identifier == "de_CH")
    }
}
