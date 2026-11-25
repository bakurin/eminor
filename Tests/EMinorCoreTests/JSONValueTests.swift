import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct JSONValueTests {
    @Test(arguments: [
        ("null", JSONValue.null),
        ("true", .bool(true)),
        ("false", .bool(false)),
        ("14", .integer(14)),
        ("-3", .integer(-3)),
        ("0", .integer(0)),
        ("14.0", .integer(14)),
        ("1e2", .integer(100)),
        ("14.5", .double(14.5)),
        ("-0.25", .double(-0.25)),
        ("\"x\"", .string("x")),
        ("\"\"", .string("")),
        ("[]", .array([])),
        ("[1, \"a\", null]", .array([.integer(1), .string("a"), .null])),
        ("{}", .object([:])),
        (
            "{\"a\": {\"b\": [true, {\"c\": 1.5}]}}",
            .object(["a": .object(["b": .array([.bool(true), .object(["c": .double(1.5)])])])])
        ),
    ])
    func decodesEachCaseFromItsLiteral(literal: String, expected: JSONValue) throws {
        #expect(try decode(literal) == expected)
    }

    @Test func integerBeyondInt64DecodesAsDouble() throws {
        #expect(try decode("9223372036854775808") == .double(9_223_372_036_854_775_808))
        #expect(try decode("9223372036854775807") == .integer(Int64.max))
    }

    @Test(arguments: ["1e400", "[1e400]", "{\"a\": -1e400}"])
    func numberOutsideDoubleRangeFailsToDecode(literal: String) {
        #expect(throws: DecodingError.self) {
            try decode(literal)
        }
    }

    @Test(arguments: [
        JSONValue.null,
        .bool(true),
        .bool(false),
        .integer(0),
        .integer(Int64.min),
        .integer(Int64.max),
        .double(14.5),
        .double(-0.001),
        .string(""),
        .string("caf\u{E9} / ~ \"quoted\""),
        .array([]),
        .array([.null, .integer(1), .array([.string("x")]), .object([:])]),
        .object([:]),
        .object(["a": .object(["b": .array([.bool(false), .double(2.5)])]), "c": .null]),
    ])
    func encodingRoundTrips(value: JSONValue) throws {
        let data = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(JSONValue.self, from: data) == value)
    }

    @Test func integralDoubleEncodesAsIntegerAndReadsBackAsInteger() throws {
        let data = try JSONEncoder().encode(JSONValue.double(14.0))
        expectSameBytes(try #require(String(validating: data, as: UTF8.self)), "14")
        #expect(try JSONDecoder().decode(JSONValue.self, from: data) == .integer(14))
    }

    @Test(arguments: [("99999999999999999999", "1e+20"), ("1e20", "1e+20"), ("9.3e18", "9.3e+18")])
    func numberBeyondInt64IsWrittenInExponentForm(literal: String, written: String) throws {
        let value = try decode(literal)
        let data = try JSONEncoder().encode(value)
        expectSameBytes(try #require(String(validating: data, as: UTF8.self)), written)
        #expect(try JSONDecoder().decode(JSONValue.self, from: data) == value)
    }

    private func decode(_ literal: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(literal.utf8))
    }
}
