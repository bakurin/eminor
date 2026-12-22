import Foundation

/// The settings in effect for a config file: each valid value from the file, the default for every other setting.
///
/// A missing or `null` value takes its default without a warning; an invalid value takes its default and adds
/// a warning naming the key. Reading settings never changes the file.
public struct UserSettings: Equatable, Sendable {
    /// What a value in the file means for one setting.
    enum Resolution<Value> {
        /// Missing or `null`: the default applies, without a warning.
        case unset
        case valid(Value)
        case invalid

        var isValid: Bool {
            if case .valid = self {
                return true
            }
            return false
        }

        func map<NewValue>(_ transform: (Value) -> NewValue) -> Resolution<NewValue> {
            switch self {
            case .unset:
                .unset
            case .valid(let value):
                .valid(transform(value))
            case .invalid:
                .invalid
            }
        }
    }

    /// The font sizes a settings file may hold.
    public static let fontSizeRange = 10...32

    /// The inactive opacities, in percent, a settings file may hold.
    public static let inactiveOpacityRange = 20...100

    /// The notes folder, or `nil` when none is configured.
    public let notesDirectory: URL?
    /// The global shortcut that toggles the panel, or `nil` when it is disabled.
    public let hotkey: Shortcut?
    public let appearance: Appearance
    /// The editor font size in points, within 10–32.
    public let fontSize: Int
    /// Whether the panel hides when another app becomes active.
    public let hidesOnDeactivate: Bool
    /// The font of all text except code.
    public let textFont: TextFont
    /// The font of code blocks and inline code.
    public let codeFont: CodeFont
    /// Whether the panel floats above other windows.
    public let isAlwaysOnTop: Bool
    /// The panel's opacity in percent while it is not the key window, within ``inactiveOpacityRange``.
    public let inactiveOpacity: Int
    /// Whether the editor and the switcher never show scroll bars; when `false` the system decides.
    public let hidesScrollBars: Bool
    /// The mode an existing note with text opens in.
    public let openNotesIn: NoteOpenMode
    /// Whether the editor shows the format bar below the text.
    public let showsFormatBar: Bool
    /// Problems found in the file: a version warning first, then invalid values in `SettingKey.allCases` order.
    public let warnings: [SettingsWarning]

    private let keysFromFile: Set<SettingKey>

    /// Whether the file has a newer format version than this build understands. Frontends must not edit it.
    public var isReadOnly: Bool {
        warnings.contains(.newerVersion)
    }

    /// Derives the settings from a config document.
    ///
    /// - Parameter homeDirectory: The directory `~` in `notesDir` expands to.
    public init(file: ConfigFile, homeDirectory: URL) {
        var keysFromFile: Set<SettingKey> = []
        var invalidKeys: Set<SettingKey> = []
        func resolve<Value>(_ key: SettingKey, default defaultValue: Value, _ resolution: Resolution<Value>) -> Value {
            switch resolution {
            case .unset:
                return defaultValue
            case .valid(let value):
                keysFromFile.insert(key)
                return value
            case .invalid:
                invalidKeys.insert(key)
                return defaultValue
            }
        }

        notesDirectory = resolve(
            .notesDirectory,
            default: nil,
            Self.notesDirectoryPath(from: file[.notesDirectory]).map { path -> URL? in
                path.directory(homeDirectory: homeDirectory)
            }
        )
        hotkey = resolve(.hotkey, default: Self.defaultHotkey, Self.hotkey(from: file[.hotkey]))
        appearance = resolve(.appearance, default: .system, Self.appearance(from: file[.appearance]))
        fontSize = resolve(.fontSize, default: Self.defaultFontSize, Self.fontSize(from: file[.fontSize]))
        hidesOnDeactivate = resolve(
            .hideOnDeactivate,
            default: false,
            Self.hidesOnDeactivate(from: file[.hideOnDeactivate])
        )
        textFont = resolve(.textFont, default: Self.defaultTextFont, Self.textFont(from: file[.textFont]))
        codeFont = resolve(.codeFont, default: Self.defaultCodeFont, Self.codeFont(from: file[.codeFont]))
        isAlwaysOnTop = resolve(.alwaysOnTop, default: true, Self.alwaysOnTop(from: file[.alwaysOnTop]))
        inactiveOpacity = resolve(
            .inactiveOpacity,
            default: Self.defaultInactiveOpacity,
            Self.inactiveOpacity(from: file[.inactiveOpacity])
        )
        hidesScrollBars = resolve(
            .hideScrollBars,
            default: Self.defaultHidesScrollBars,
            Self.hidesScrollBars(from: file[.hideScrollBars])
        )
        openNotesIn = resolve(.openNotesIn, default: .visual, Self.openNotesIn(from: file[.openNotesIn]))
        showsFormatBar = resolve(
            .formatBar,
            default: Self.defaultShowsFormatBar,
            Self.showsFormatBar(from: file[.formatBar])
        )

        var warnings: [SettingsWarning] = []
        switch file.version {
        case .supported:
            break
        case .invalid:
            warnings.append(.invalidVersion)
        case .newer:
            warnings.append(.newerVersion)
        }
        warnings += SettingKey.allCases.filter(invalidKeys.contains).map(SettingsWarning.invalidValue)
        self.warnings = warnings
        self.keysFromFile = keysFromFile
    }

    /// Where the value of a setting comes from.
    public func source(of key: SettingKey) -> SettingSource {
        keysFromFile.contains(key) ? .file : .default
    }

    private static let defaultHotkey: Shortcut = {
        guard let shortcut = Shortcut(parsing: "ctrl+opt+n") else {
            preconditionFailure("The default hotkey must be a valid shortcut")
        }
        return shortcut
    }()

    /// The editor font size in points when the config sets none.
    public static let defaultFontSize = 14
    /// The text font when the file does not set a valid one.
    public static let defaultTextFont = TextFont.proportional
    /// The code font when the file does not set a valid one.
    public static let defaultCodeFont = CodeFont.monospaced
    /// The inactive opacity in percent when the config sets none.
    public static let defaultInactiveOpacity = 100
    /// Whether scroll bars are hidden when the config sets no value.
    public static let defaultHidesScrollBars = true
    /// Whether the format bar is shown when the config sets no value.
    public static let defaultShowsFormatBar = false
}

// The per-key rules, shared with editing a document so reading and writing cannot disagree
extension UserSettings {
    /// A valid `notesDir` path, classified by what it is relative to.
    enum NotesDirectoryPath: Equatable {
        /// `~`, or `~/` with nothing after it.
        case home
        /// What follows `~/`.
        case homeRelative(String)
        case absolute(String)

        /// Classifies `path`, or returns `nil` when it is not `~`, a path starting with `~/` or an absolute path.
        init?(_ path: String) {
            // Compared by scalars: a combining mark after `/` must not change which rule applies
            let homePrefix = "~/".unicodeScalars
            if path == "~" {
                self = .home
            } else if path.unicodeScalars.starts(with: homePrefix) {
                let relativePath = String(path.unicodeScalars.dropFirst(homePrefix.count))
                self = relativePath.isEmpty ? .home : .homeRelative(relativePath)
            } else if path.unicodeScalars.first == "/" {
                self = .absolute(path)
            } else {
                return nil
            }
        }

        /// The directory the path names, with a leading `~` expanded to `homeDirectory`.
        func directory(homeDirectory: URL) -> URL {
            switch self {
            case .home:
                homeDirectory
            case .homeRelative(let relativePath):
                homeDirectory.appending(path: relativePath, directoryHint: .isDirectory)
            case .absolute(let path):
                URL(filePath: path, directoryHint: .isDirectory)
            }
        }
    }

    /// Whether `value` is a valid value for `key`, as opposed to missing, `null` or invalid.
    static func isValid(_ value: JSONValue, for key: SettingKey) -> Bool {
        switch key {
        case .notesDirectory:
            notesDirectoryPath(from: value).isValid
        case .hotkey:
            hotkey(from: value).isValid
        case .appearance:
            appearance(from: value).isValid
        case .fontSize:
            fontSize(from: value).isValid
        case .hideOnDeactivate:
            hidesOnDeactivate(from: value).isValid
        case .textFont:
            textFont(from: value).isValid
        case .codeFont:
            codeFont(from: value).isValid
        case .alwaysOnTop:
            alwaysOnTop(from: value).isValid
        case .inactiveOpacity:
            inactiveOpacity(from: value).isValid
        case .hideScrollBars:
            hidesScrollBars(from: value).isValid
        case .openNotesIn:
            openNotesIn(from: value).isValid
        case .formatBar:
            showsFormatBar(from: value).isValid
        }
    }

    static func notesDirectoryPath(from value: JSONValue?) -> Resolution<NotesDirectoryPath> {
        switch value {
        case nil, .null:
            return .unset
        case .string(let path):
            return NotesDirectoryPath(path).map { .valid($0) } ?? .invalid
        case .bool, .integer, .double, .array, .object:
            return .invalid
        }
    }

    /// `""` (disabled) or a valid shortcut.
    static func hotkey(from value: JSONValue?) -> Resolution<Shortcut?> {
        switch value {
        case nil, .null:
            return .unset
        case .string(let text):
            if text.isEmpty {
                return .valid(nil)
            }
            return Shortcut(parsing: text).map { .valid($0) } ?? .invalid
        case .bool, .integer, .double, .array, .object:
            return .invalid
        }
    }

    static func appearance(from value: JSONValue?) -> Resolution<Appearance> {
        enumeration(from: value)
    }

    static func openNotesIn(from value: JSONValue?) -> Resolution<NoteOpenMode> {
        switch value {
        case nil, .null:
            return .unset
        case .string(let spelling):
            return NoteOpenMode(spelling: spelling).map { .valid($0) } ?? .invalid
        case .bool, .integer, .double, .array, .object:
            return .invalid
        }
    }

    /// A number with an integral value within ``fontSizeRange``.
    static func fontSize(from value: JSONValue?) -> Resolution<Int> {
        integer(from: value, in: fontSizeRange)
    }

    static func hidesOnDeactivate(from value: JSONValue?) -> Resolution<Bool> {
        boolean(from: value)
    }

    static func alwaysOnTop(from value: JSONValue?) -> Resolution<Bool> {
        boolean(from: value)
    }

    static func hidesScrollBars(from value: JSONValue?) -> Resolution<Bool> {
        boolean(from: value)
    }

    static func showsFormatBar(from value: JSONValue?) -> Resolution<Bool> {
        boolean(from: value)
    }

    /// A number with an integral value within ``inactiveOpacityRange``.
    static func inactiveOpacity(from value: JSONValue?) -> Resolution<Int> {
        integer(from: value, in: inactiveOpacityRange)
    }

    static func boolean(from value: JSONValue?) -> Resolution<Bool> {
        switch value {
        case nil, .null:
            return .unset
        case .bool(let flag):
            return .valid(flag)
        case .integer, .double, .string, .array, .object:
            return .invalid
        }
    }

    static func integer(from value: JSONValue?, in range: ClosedRange<Int>) -> Resolution<Int> {
        let number: Int?
        switch value {
        case nil, .null:
            return .unset
        case .integer(let integral):
            number = Int(exactly: integral)
        case .double(let fractional):
            number = Int(exactly: fractional)
        case .bool, .string, .array, .object:
            return .invalid
        }
        guard let number, range.contains(number) else {
            return .invalid
        }
        return .valid(number)
    }

    static func textFont(from value: JSONValue?) -> Resolution<TextFont> {
        enumeration(from: value)
    }

    static func codeFont(from value: JSONValue?) -> Resolution<CodeFont> {
        enumeration(from: value)
    }

    private static func enumeration<Value: RawRepresentable<String>>(from value: JSONValue?) -> Resolution<Value> {
        switch value {
        case nil, .null:
            return .unset
        case .string(let text):
            return Value(rawValue: text).map { .valid($0) } ?? .invalid
        case .bool, .integer, .double, .array, .object:
            return .invalid
        }
    }
}
