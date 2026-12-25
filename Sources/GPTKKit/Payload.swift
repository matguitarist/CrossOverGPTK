import Foundation
import Security

/// Checks who signed a file or framework, and that nothing in it changed.
public struct SignatureCheck: Sendable {
    public var isValid: @Sendable (URL) -> Bool

    public init(isValid: @escaping @Sendable (URL) -> Bool) { self.isValid = isValid }

    /// Signed by Apple itself, not only by a developer Apple knows. New versions are picked up from
    /// Downloads on their own, so nothing else may get through.
    public static let apple = SignatureCheck { url in
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement) == errSecSuccess else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    /// Accepts anything: tests and pretend Macs only.
    public static let none = SignatureCheck { _ in true }
}

/// The two things the swap is about: D3DMetal.framework and libd3dshared.dylib, side by side in one folder.
enum Payload {
    static let framework = "D3DMetal.framework"
    static let library = "libd3dshared.dylib"

    /// The version written in the framework, or nil when there is none.
    static func version(in folder: URL) -> GPTKVersion? {
        let plist = folder.appending(path: "\(framework)/Resources/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let text = info["CFBundleShortVersionString"] as? String else { return nil }
        return GPTKVersion(text)
    }

    /// The version when every main file is there. Quick: signatures aren't read.
    static func quickCheck(_ folder: URL) -> GPTKVersion? {
        for name in ["\(framework)/D3DMetal", library] {
            // stat follows the framework's links: a link to a file that was never copied doesn't count.
            var info = stat()
            guard stat(folder.appending(path: name).path, &info) == 0, info.st_size > 0 else { return nil }
        }
        return version(in: folder)
    }

    /// The version, once the files are complete and signed as they should be.
    static func validate(_ folder: URL, name: String, signature: SignatureCheck) throws -> GPTKVersion {
        guard let version = quickCheck(folder) else { throw GPTKError.incomplete(name) }
        guard signature.isValid(folder.appending(path: framework)), signature.isValid(folder.appending(path: library)) else {
            throw GPTKError.notFromApple(name)
        }
        return version
    }

    /// Copies only the two parts of the swap, without the quarantine mark of a download.
    static func copy(from source: URL, to target: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: target, withIntermediateDirectories: true)
        for name in [framework, library] {
            try files.copyItem(at: source.appending(path: name), to: target.appending(path: name))
        }
        removeQuarantine(target)
    }

    private static func removeQuarantine(_ folder: URL) {
        let attribute = "com.apple.quarantine"
        removexattr(folder.path, attribute, XATTR_NOFOLLOW)
        guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return }
        for case let item as URL in items { removexattr(item.path, attribute, XATTR_NOFOLLOW) }
    }
}
