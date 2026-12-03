import Foundation
import Testing

struct ThirdPartyLicenseTests {
    private struct ResolvedPackages: Decodable {
        struct Pin: Decodable {
            let identity: String
        }

        let pins: [Pin]
    }

    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let licensesDirectory = repositoryRoot.appendingPathComponent("Licenses", isDirectory: true)

    private static let licenseFileNames: Set<String> = ["LICENSE", "LICENSE.txt", "LICENSE.md", "COPYING"]

    private func pinnedPackages() throws -> Set<String> {
        let data = try Data(contentsOf: Self.repositoryRoot.appendingPathComponent("Package.resolved"))
        return Set(try JSONDecoder().decode(ResolvedPackages.self, from: data).pins.map(\.identity))
    }

    private func contents(of directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
            .filter { !$0.hasPrefix(".") }
    }

    @Test func everyPinnedPackageHasALicenseFolderAndNoOtherFolderExists() throws {
        let folders = Set(try contents(of: Self.licensesDirectory))

        #expect(try pinnedPackages() == folders)
    }

    @Test func everyLicenseFolderHoldsANonEmptyLicense() throws {
        for package in try pinnedPackages() {
            let folder = Self.licensesDirectory.appendingPathComponent(package, isDirectory: true)
            let names = Set(try contents(of: folder))
            let licenses = names.intersection(Self.licenseFileNames)
            #expect(licenses.count == 1, "\(package) needs exactly one license file, has \(names.sorted())")
            for name in licenses {
                let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
                #expect(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(package)/\(name) is empty")
            }
        }
    }
}
