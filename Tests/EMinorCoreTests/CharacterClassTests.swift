import Testing

@testable import EMinorCore

struct CharacterClassTests {
    private static let lettersAndNumbers: [Character] = [
        "a",
        "Z",
        "7",
        "\u{E9}",
        "e\u{301}",
        "\u{939}\u{93F}",
        "\u{926}\u{940}",
        "\u{939}\u{93F}\u{902}",
        "\u{BD}",
        "\u{663}",
        "\u{416}",
        "\u{6F22}",
    ]

    private static let others: [Character] = [
        " ",
        "\t",
        ".",
        ",",
        "!",
        "#",
        "_",
        "-",
        "/",
        "\u{1F44D}",
        "1\u{FE0F}\u{20E3}",
        "1\u{20E3}",
        "a\u{200D}",
        "\u{263A}\u{FE0F}",
        "\u{1F468}\u{200D}\u{1F469}",
    ]

    @Test(arguments: lettersAndNumbers)
    func lettersAndNumbersAreClassified(character: Character) {
        #expect(CharacterClass.isLetterOrNumber(character))
    }

    @Test(arguments: others)
    func othersAreNotLettersOrNumbers(character: Character) {
        #expect(!CharacterClass.isLetterOrNumber(character))
    }

    @Test(arguments: Array("0123456789".unicodeScalars))
    func asciiDigitsAreDigits(scalar: Unicode.Scalar) {
        #expect(CharacterClass.isASCIIDigit(scalar))
    }

    @Test(arguments: ["/", ":", "a", "O", " ", "\u{663}", "\u{FF11}", "\u{2075}", "\u{BD}"] as [Unicode.Scalar])
    func otherScalarsAreNotASCIIDigits(scalar: Unicode.Scalar) {
        #expect(!CharacterClass.isASCIIDigit(scalar))
    }
}
