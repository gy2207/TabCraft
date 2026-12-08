import Foundation

enum UpdateChecker {
    struct Release: Equatable {
        let version: String
        let pageURL: URL
    }

    enum CheckError: LocalizedError {
        case notPublished
        case invalidResponse

        var errorDescription: String? {
            switch self {
            case .notPublished: return "暂无公开更新源（仓库未公开）"
            case .invalidResponse: return "更新信息格式不正确"
            }
        }
    }

    private static let repository = "gy2207/TabCraft"
    private static let latestReleaseURL = "https://api.github.com/repos/\(repository)/releases/latest"

    static var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    static func fetchLatestRelease() async throws -> Release {
        guard let url = URL(string: latestReleaseURL) else {
            throw CheckError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CheckError.invalidResponse }
        if http.statusCode == 404 { throw CheckError.notPublished }
        guard http.statusCode == 200 else { throw CheckError.invalidResponse }

        struct Payload: Decodable {
            let tagName: String
            let htmlURL: String

            enum CodingKeys: String, CodingKey {
                case tagName = "tag_name"
                case htmlURL = "html_url"
            }
        }

        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let version = payload.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard let pageURL = URL(string: payload.htmlURL) else { throw CheckError.invalidResponse }
        return Release(version: version, pageURL: pageURL)
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let newParts = components(candidate)
        let oldParts = components(current)
        for index in 0..<max(newParts.count, oldParts.count) {
            let lhs = index < newParts.count ? newParts[index] : 0
            let rhs = index < oldParts.count ? oldParts[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    private static func components(_ version: String) -> [Int] {
        version.split(separator: ".").map { part in
            Int(part.prefix { $0.isNumber }) ?? 0
        }
    }
}
