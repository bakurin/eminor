import Foundation

/// The config file as a JSON object, kept as written so unknown keys and invalid values survive a rewrite.
///
/// Typed settings are derived from it by ``UserSettings``; the document itself is never validated as a whole.
public struct ConfigFile: Equatable, Sendable {
    /// How the document's `version` relates to the format this build understands.
    enum Version: Equatable, Sendable {
        /// Missing, `null` or the supported version.
        case supported
        /// Not a number, or a number below the supported version; treated as the supported version and kept as
        /// written.
        case invalid
        /// A number above the supported version; the document must not be written.
        case newer
    }

    /// The settings format version this build reads and writes.
    public static let supportedVersion = 1

    /// The top-level members of the document.
    public private(set) var values: [String: JSONValue]

    /// An empty document, as for a missing file.
    public init() {
        values = [:]
    }

    /// Parses the contents of a config file.
    ///
    /// Empty or whitespace-only UTF-8 data is an empty document. A UTF-8 byte order mark is accepted.
    ///
    /// - Throws: ``ConfigError/invalidJSON`` when the data is not JSON, including a number outside the `Double`
    ///   range anywhere in it; ``ConfigError/notAnObject`` when the top-level value is not an object.
    public init(parsing data: Data) throws(ConfigError) {
        if Self.isBlank(data) {
            values = [:]
            return
        }
        let document: JSONValue
        do {
            document = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw .invalidJSON
        }
        guard case .object(let members) = document else {
            throw .notAnObject
        }
        values = members
    }

    /// The value of a setting as written, or `nil` when the document does not have it.
    private(set) subscript(key: SettingKey) -> JSONValue? {
        get {
            values[key.rawValue]
        }
        set {
            values[key.rawValue] = newValue
        }
    }

    var version: Version {
        switch values[Self.versionKey] {
        case nil, .null:
            return .supported
        case .integer(let number):
            return Self.classify(Double(number))
        case .double(let number):
            return Self.classify(number)
        case .bool, .string, .array, .object:
            return .invalid
        }
    }

    /// Whether the document has a newer format version and must not be written.
    var isReadOnly: Bool {
        version == .newer
    }

    /// Stores a setting from text, as typed on the command line or in the Settings window.
    ///
    /// The text is validated with the same rules ``UserSettings`` applies when reading. Only the key's value
    /// changes: other keys, including unknown keys and invalid values, stay as they are. A shortcut is stored in
    /// its canonical form, `fontSize` and `inactiveOpacity` as integers,
    /// `hideOnDeactivate`, `alwaysOnTop`, `hideScrollBars` and `formatBar` as booleans and `notesDir` as typed.
    ///
    /// - Throws: ``SettingValueError/invalidValue(_:)`` when the text is not a valid value for the key; the
    ///   document is then unchanged.
    public mutating func set(_ key: SettingKey, to text: String) throws(SettingValueError) {
        guard let value = Self.value(for: key, from: text), UserSettings.isValid(value, for: key) else {
            throw .invalidValue(key)
        }
        self[key] = value
    }

    /// Removes a setting so its default applies. Removing a setting that is not in the document does nothing.
    public mutating func unset(_ key: SettingKey) {
        self[key] = nil
    }

    /// The document as canonical UTF-8 JSON: pretty-printed, keys sorted, `/` not escaped, a trailing newline.
    ///
    /// A missing or `null` `version` is written as ``supportedVersion``; any other `version` is kept as it is.
    public func serialized() -> Data {
        var members = values
        switch members[Self.versionKey] {
        case nil, .null:
            members[Self.versionKey] = .integer(Int64(Self.supportedVersion))
        default:
            break
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            var data = try encoder.encode(JSONValue.object(members))
            data.append(UInt8(ascii: "\n"))
            return data
        } catch {
            preconditionFailure("A config document holds only values read from JSON or set from text: \(error)")
        }
    }

    private static let versionKey = "version"

    /// The JSON value text stands for, before the key's rules are applied, or `nil` when it stands for none.
    private static func value(for key: SettingKey, from text: String) -> JSONValue? {
        switch key {
        case .notesDirectory, .appearance, .textFont, .codeFont:
            return .string(text)
        case .openNotesIn:
            return NoteOpenMode(spelling: text).map { .string($0.rawValue) }
        case .hotkey:
            if text.isEmpty {
                return .string(text)
            }
            return Shortcut(parsing: text).map { .string($0.description) }
        case .fontSize, .inactiveOpacity:
            // `Int64(_:)` alone would also accept a sign
            let isDigitsOnly = !text.isEmpty && text.unicodeScalars.allSatisfy(CharacterClass.isASCIIDigit)
            guard isDigitsOnly else {
                return nil
            }
            return Int64(text).map { .integer($0) }
        case .hideOnDeactivate, .alwaysOnTop, .hideScrollBars, .formatBar:
            switch text {
            case "true":
                return .bool(true)
            case "false":
                return .bool(false)
            default:
                return nil
            }
        }
    }

    private static func classify(_ number: Double) -> Version {
        let supported = Double(supportedVersion)
        if number == supported {
            return .supported
        }
        return number > supported ? .newer : .invalid
    }

    private static func isBlank(_ data: Data) -> Bool {
        let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
        let content = data.starts(with: byteOrderMark) ? data.dropFirst(byteOrderMark.count) : data[...]
        return content.allSatisfy { byte in
            byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\n")
                || byte == UInt8(ascii: "\r")
        }
    }
}
