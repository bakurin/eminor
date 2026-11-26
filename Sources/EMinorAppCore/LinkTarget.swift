#if os(macOS)
    import EMinorCore
    import Foundation

    /// What a `⌘`-click on a link destination does.
    enum LinkTarget: Equatable {
        case external(URL)
        case note(NotePath)
        case ignored

        private static let externalSchemes: Set<String> = ["http", "https", "mailto"]
        private static let separator = UInt8(ascii: "/")

        /// Classifies a link destination written in a note.
        ///
        /// A destination with a URL scheme (two or more characters) is external when the scheme is `http`, `https` or
        /// `mailto`; every other scheme is ignored, because a hidden destination could launch another app or mount a
        /// share. Anything else is a path to another note, relative to the folder of `notePath` (the root when `nil`);
        /// a leading `/` is relative to the root. Destinations that are not notes inside the notes folder are
        /// ignored.
        static func resolve(destination: String, from notePath: NotePath?) -> LinkTarget {
            let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else {
                return .ignored
            }
            if let scheme = scheme(of: trimmed) {
                return external(trimmed, scheme: scheme)
            }
            return note(trimmed, from: notePath)
        }

        private static func external(_ destination: String, scheme: String) -> LinkTarget {
            guard Self.externalSchemes.contains(scheme), let url = URL(string: destination),
                url.scheme?.lowercased() == scheme
            else {
                return .ignored
            }
            return .external(url)
        }

        // A one-letter prefix is a drive letter, not a scheme
        private static func scheme(of destination: String) -> String? {
            guard let colon = destination.utf8.firstIndex(of: UInt8(ascii: ":")) else {
                return nil
            }
            let prefix = destination.utf8[..<colon]
            guard prefix.count >= 2, let first = prefix.first, isLetter(first),
                prefix.allSatisfy({
                    isLetter($0) || isDigit($0) || $0 == UInt8(ascii: "+") || $0 == UInt8(ascii: "-")
                        || $0 == UInt8(ascii: ".")
                })
            else {
                return nil
            }
            return String(Substring(prefix)).lowercased()
        }

        private static func note(_ destination: String, from notePath: NotePath?) -> LinkTarget {
            let pathPart = destination.utf8.prefix { $0 != UInt8(ascii: "?") && $0 != UInt8(ascii: "#") }
            let path = String(Substring(pathPart))
            let isRootRelative = path.utf8.first == Self.separator

            var stack = isRootRelative ? [] : folderComponents(of: notePath)
            for component in components(of: path) {
                let decoded = component.removingPercentEncoding ?? component
                if decoded.utf8.contains(Self.separator) {
                    return .ignored
                }
                switch decoded {
                case "", ".":
                    continue
                case "..":
                    guard stack.popLast() != nil else {
                        return .ignored
                    }
                default:
                    stack.append(decoded)
                }
            }
            guard !stack.isEmpty, let resolved = try? NotePath(stack.joined(separator: "/")) else {
                // an invalid path (wrong extension, dot component) is not a note link
                return .ignored
            }
            return .note(resolved)
        }

        // Splitting works on bytes because `/` followed by a combining mark forms a single `Character`
        private static func components(of path: String) -> [String] {
            path.utf8.split(separator: Self.separator, omittingEmptySubsequences: false).map { String(Substring($0)) }
        }

        private static func folderComponents(of notePath: NotePath?) -> [String] {
            guard let folder = notePath?.folder, !folder.isEmpty else {
                return []
            }
            return components(of: folder)
        }

        private static func isLetter(_ byte: UInt8) -> Bool {
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
        }

        private static func isDigit(_ byte: UInt8) -> Bool {
            (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
        }
    }
#endif
