import Testing
@testable import GSPOT

@MainActor
struct DesignSystemTests {
    @Test func tierLabelsMatchSpec() {
        #expect(Tier.perfect.label == "Perfect split")
        #expect(Tier.excellent.label == "So close")
        #expect(Tier.good.label == "Solid")
        #expect(Tier.decent.label == "Not bad")
        #expect(Tier.miss.label == "Missed the G")
    }

    @Test func avatarPaletteHasEightPresets() {
        #expect(AvatarColor.allCases.count == 8)
    }

    @Test func avatarInitials() {
        #expect(Avatar.initials(from: "Wouter Altepost") == "WA")
        #expect(Avatar.initials(from: "sam") == "S")
        #expect(Avatar.initials(from: "  ") == "?")
    }

    @Test(arguments: [
        (760, "12:40"),
        (3_909, "1:05:09"),
        (3 * 86_400 + 5 * 3_600, "3d 5h"),
    ])
    func countdownFormat(seconds: Int, expected: String) {
        #expect(CountdownText.format(seconds: seconds) == expected)
    }
}
