#if os(macOS)
    import Foundation

    /// The license texts the About panel shows, read from the app's resources directory.
    public struct AboutCredits: Equatable, Sendable {
        public struct PackageLicense: Equatable, Sendable {
            /// The package's folder name under `Licenses/`
            public let name: String
            /// The folder's files in name order, each ending in a newline, separated by a blank line
            public let text: String
        }

        /// The text of `LICENSE`; `nil` when the file is missing or unreadable
        public let appLicense: String?
        /// One entry per non-hidden package folder under `Licenses/`, ordered by name; folders without a readable file
        /// are left out
        public let packages: [PackageLicense]
        /// Paths relative to the resources directory of files that exist but cannot be read or decoded as UTF-8, and of
        /// directories that exist but cannot be listed. Labels for logging, never used for file access
        public let unreadablePaths: [String]

        /// Reads the credits; never throws. A missing `LICENSE` or `Licenses/` yields nothing and is not reported.
        /// Symlinks are ignored everywhere; files that are empty contribute nothing.
        public static func load(resourcesDirectory: URL) -> AboutCredits {
            var unreadable: [String] = []
            let licenseFile = resourcesDirectory.appending(path: "LICENSE", directoryHint: .notDirectory)
            let appLicense =
                isRegularFile(licenseFile, label: "LICENSE", unreadable: &unreadable)
                ? readText(licenseFile, label: "LICENSE", unreadable: &unreadable) : nil
            let packages = loadPackages(in: resourcesDirectory, unreadable: &unreadable)
            return AboutCredits(appLicense: appLicense, packages: packages, unreadablePaths: unreadable)
        }

        private static func loadPackages(in resourcesDirectory: URL, unreadable: inout [String]) -> [PackageLicense] {
            let licenses = resourcesDirectory.appending(path: "Licenses", directoryHint: .isDirectory)
            var packages: [PackageLicense] = []
            for folder in entries(of: licenses, label: "Licenses", kind: \.isDirectory, unreadable: &unreadable) {
                let label = "Licenses/\(folder.lastPathComponent)"
                var texts: [String] = []
                for file in entries(of: folder, label: label, kind: \.isRegularFile, unreadable: &unreadable) {
                    let fileLabel = "\(label)/\(file.lastPathComponent)"
                    guard let text = readText(file, label: fileLabel, unreadable: &unreadable), !text.isEmpty else {
                        continue
                    }
                    texts.append(text.hasSuffix("\n") ? text : text + "\n")
                }
                if !texts.isEmpty {
                    packages.append(PackageLicense(name: folder.lastPathComponent, text: texts.joined(separator: "\n")))
                }
            }
            return packages
        }

        // The non-hidden children of a directory that have the given kind, in name order. A missing directory is
        // not reported, an unlistable one is
        private static func entries(
            of directory: URL,
            label: String,
            kind: KeyPath<URLResourceValues, Bool?>,
            unreadable: inout [String]
        ) -> [URL] {
            let children: [URL]
            do {
                children = try FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
                    options: .skipsHiddenFiles
                )
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                return []
            } catch {
                unreadable.append(label)
                return []
            }
            var matching: [URL] = []
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                do {
                    if try child.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])[keyPath: kind] == true {
                        matching.append(child)
                    }
                } catch {
                    unreadable.append("\(label)/\(child.lastPathComponent)")
                }
            }
            return matching
        }

        // A missing file is not reported, one that cannot be examined is
        private static func isRegularFile(_ file: URL, label: String, unreadable: inout [String]) -> Bool {
            do {
                return try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                return false
            } catch {
                unreadable.append(label)
                return false
            }
        }

        private static func readText(_ file: URL, label: String, unreadable: inout [String]) -> String? {
            let data: Data
            do {
                data = try Data(contentsOf: file)
            } catch {
                unreadable.append(label)
                return nil
            }
            guard let text = String(validating: data, as: UTF8.self) else {
                unreadable.append(label)
                return nil
            }
            return text
        }
    }
#endif
