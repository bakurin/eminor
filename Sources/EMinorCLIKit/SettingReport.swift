import EMinorCore
import Foundation

// One setting as the config commands show it: its value in the form `config set` accepts, and where it comes from
struct SettingReport: Equatable {
    enum Source: String {
        case defaultValue = "default"
        case file
        case environment = "env"
        case flag
    }

    let key: SettingKey
    let value: JSONValue
    let source: Source

    // An unset `notesDir` and a disabled `hotkey` are empty
    var text: String {
        switch value {
        case .null:
            ""
        case .string(let string):
            string
        case .bool, .integer, .double, .array, .object:
            String(Output.encoded(value).dropLast())
        }
    }

    // Without the key, for an entry of an object keyed by setting
    var entryObject: [String: JSONValue] {
        ["value": value, "source": .string(source.rawValue)]
    }

    var jsonObject: [String: JSONValue] {
        var object = entryObject
        object["key"] = .string(key.rawValue)
        return object
    }

    init(key: SettingKey, value: JSONValue, source: Source) {
        self.key = key
        self.value = value
        self.source = source
    }

    // The value in effect: the file's valid value or the default
    init(effective key: SettingKey, in settings: UserSettings) {
        let value: JSONValue
        switch key {
        case .notesDirectory:
            value = settings.notesDirectory.map { .string(Self.path(of: $0)) } ?? .null
        case .hotkey:
            value = .string(settings.hotkey?.description ?? "")
        case .appearance:
            value = .string(settings.appearance.rawValue)
        case .fontSize:
            value = .integer(Int64(settings.fontSize))
        case .hideOnDeactivate:
            value = .bool(settings.hidesOnDeactivate)
        case .textFont:
            value = .string(settings.textFont.rawValue)
        case .codeFont:
            value = .string(settings.codeFont.rawValue)
        case .alwaysOnTop:
            value = .bool(settings.isAlwaysOnTop)
        case .inactiveOpacity:
            value = .integer(Int64(settings.inactiveOpacity))
        case .hideScrollBars:
            value = .bool(settings.hidesScrollBars)
        case .openNotesIn:
            value = .string(settings.openNotesIn.rawValue)
        case .formatBar:
            value = .bool(settings.showsFormatBar)
        }
        let source: Source =
            switch settings.source(of: key) {
            case .default: .defaultValue
            case .file: .file
            }
        self.init(key: key, value: value, source: source)
    }

    init(notesRoot: NotesRoot) {
        let source: Source =
            switch notesRoot.source {
            case .flag: .flag
            case .environment: .environment
            case .file: .file
            }
        self.init(key: .notesDirectory, value: .string(Self.path(of: notesRoot.url)), source: source)
    }

    // What the file holds for the key: a valid value as written, so `notesDir` keeps its `~`, otherwise the default
    init(stored key: SettingKey, in file: ConfigFile, homeDirectory: URL) {
        let settings = UserSettings(file: file, homeDirectory: homeDirectory)
        // A retired spelling of openNotesIn shows as its canonical name, so only the effective value is reported
        if key != .openNotesIn, settings.source(of: key) == .file, let value = file.values[key.rawValue] {
            self.init(key: key, value: value, source: .file)
        } else {
            self.init(effective: key, in: settings)
        }
    }

    // `config set notesDir` takes the path back without a trailing `/`
    private static func path(of directory: URL) -> String {
        var path = directory.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }
}
