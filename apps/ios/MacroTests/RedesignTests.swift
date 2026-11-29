import Testing
import UIKit
@testable import Macro

@MainActor struct RedesignTests {
    @Test func periodsHaveCompleteCalendarDaysAndClampForwardNavigation() {
        let week = NutritionPeriod(days: 7, endingOn: "2026-03-10")
        #expect(week.keys == ["2026-03-04", "2026-03-05", "2026-03-06", "2026-03-07", "2026-03-08", "2026-03-09", "2026-03-10"])
        #expect(week.shifted(-1, today: "2026-03-10").endingOn == "2026-03-03")
        #expect(week.shifted(-1, today: "2026-03-10").shifted(1, today: "2026-03-10").keys == week.keys)
        #expect(week.shifted(1, today: "2026-03-10").endingOn == "2026-03-10")
        let month = NutritionPeriod(days: 30, endingOn: "2024-03-01")
        #expect(month.keys.count == 30)
        #expect(month.keys.first == "2024-02-01")
        #expect(month.keys.contains("2024-02-29"))
    }

    @Test func customFontsAreBundledAndResolveWithoutFallback() {
        for name in ["HankenGrotesk-Regular", "HankenGrotesk-Medium", "HankenGrotesk-SemiBold",
                     "JetBrainsMono-Regular", "JetBrainsMono-Medium", "JetBrainsMono-Bold"] {
            let font = UIFont(name: name, size: 16)
            #expect(font != nil, "Missing bundled font: \(name)")
            #expect(font?.fontName == name)
        }
    }
}
