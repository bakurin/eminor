import Foundation
import Testing

@testable import EMinorCore

struct StoreErrorTests {
    private static func errorsWithCodes() throws -> [(StoreError, String)] {
        let path = try NotePath("work/acme.md")
        return [
            (.invalidPath("../acme.md"), "invalid_argument"),
            (.notFound(path), "not_found"),
            (.nameTaken(path), "name_taken"),
            (.conflict(path), "conflict"),
            (.invalidEncoding(path), "io_error"),
            (.io(URL(filePath: "/notes/work/acme.md"), reason: "replace file"), "io_error"),
            (.unknownRef("4a77"), "not_found"),
            (.ambiguousRef("4a77", candidates: [path]), "ambiguous"),
            (.frontmatterInvalid(path), "frontmatter_invalid"),
            (.tooLarge(path), "invalid_argument"),
        ]
    }

    @Test(arguments: try errorsWithCodes())
    func everyCaseMapsToItsSpecCode(error: StoreError, code: String) {
        #expect(error.code == code)
    }
}
