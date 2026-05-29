import Testing
import ApplicationServices
@testable import NatifyCore

@Suite("AXErrorName")
struct AXErrorNameTests {
    @Test(arguments: [
        (AXError.success, "success"),
        (AXError.attributeUnsupported, "attributeUnsupported"),
        (AXError.cannotComplete, "cannotComplete"),
        (AXError.noValue, "noValue"),
        (AXError.apiDisabled, "apiDisabled"),
        (AXError.invalidUIElement, "invalidUIElement"),
    ] as [(AXError, String)])
    func mapsKnownCodes(error: AXError, expected: String) {
        #expect(AXErrorName.string(for: error) == expected)
    }
}
