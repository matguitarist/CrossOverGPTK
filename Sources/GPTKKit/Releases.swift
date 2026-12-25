import Foundation

/// Which GPTK is the newest, from a site that follows it: Apple has no feed for it, and its download list
/// needs a sign-in. Only a version number is taken from there. Files always come from Apple, by the person.
public struct GPTKReleases: Sendable {
    public var page: @Sendable () async throws -> Data

    public init(page: @escaping @Sendable () async throws -> Data) { self.page = page }

    /// The site's name, for people.
    public static let site = "mac-emu.net"

    public static let macEmu = GPTKReleases {
        var request = URLRequest(url: URL(string: "https://mac-emu.net/en/utilities/game-porting-toolkit")!, timeoutInterval: 20)
        request.setValue("GPTK-version-check/1.0", forHTTPHeaderField: "User-Agent")
        // No cookies and nothing kept on disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 5_000_000 else { throw URLError(.badServerResponse) }
        return data
    }

    /// The version in the page's schema.org data (softwareVersion), or nil when it isn't there or isn't one.
    static func version(in page: Data) -> GPTKVersion? {
        let text = String(decoding: page, as: UTF8.self)
        let blocks = text.matches(of: /(?s)<script[^>]*application\/ld\+json[^>]*>(.*?)<\/script>/)
        for block in blocks {
            let json = try? JSONSerialization.jsonObject(with: Data(block.1.utf8))
            let items = json as? [[String: Any]] ?? (json as? [String: Any]).map { [$0] } ?? []
            for item in items where item["name"] as? String == "Game Porting Toolkit" {
                if let title = item["softwareVersion"] as? String, let version = GPTKVersion(title: title) { return version }
            }
        }
        return nil
    }
}
