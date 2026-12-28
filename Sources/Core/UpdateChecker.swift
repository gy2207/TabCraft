import Foundation

enum UpdateChecker {
    struct Release: Equatable {
        let version: String
        let pageURL: URL
        let downloadURL: URL?
        let assetName: String?
    }

    struct ReleaseAsset: Equatable {
        let name: String
        let url: URL
    }

    enum CheckError: LocalizedError {
        case notPublished
        case invalidResponse
        case rateLimited
        case noAsset
        case downloadFailed
        case installFailed
        case notWritable

        var errorDescription: String? {
            switch self {
            case .notPublished: return "暂无公开更新源（仓库未公开）"
            case .invalidResponse: return "更新信息格式不正确"
            case .rateLimited: return "GitHub 接口访问受限，请稍后再试"
            case .noAsset: return "该发行版没有可用的安装包"
            case .downloadFailed: return "下载安装包失败"
            case .installFailed: return "解压或替换应用失败"
            case .notWritable: return "应用所在目录不可写，请手动下载安装"
            }
        }
    }

    private static let repository = "gy2207/TabCraft"
    private static let latestReleaseURL = "https://api.github.com/repos/\(repository)/releases/latest"

    static var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    static var currentArchitecture: String {
#if arch(arm64)
        return "arm64"
#elseif arch(x86_64)
        return "x86_64"
#else
        return "unknown"
#endif
    }

    /// 双包发版时优先选与当前芯片匹配的 zip，其次选通用包，避免下错架构。
    static func preferredAsset(
        from assets: [ReleaseAsset],
        architecture: String = currentArchitecture
    ) -> ReleaseAsset? {
        let zips = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        let token = architecture.lowercased()
        if let exact = zips.first(where: { $0.name.lowercased().contains(token) }) {
            return exact
        }
        if let universal = zips.first(where: { $0.name.lowercased().contains("universal") }) {
            return universal
        }
        return zips.first { asset in
            let name = asset.name.lowercased()
            return !name.contains("arm64") && !name.contains("x86_64") && !name.contains("universal") && !name.contains("intel")
        }
    }

    static func fetchLatestRelease() async throws -> Release {
        do {
            return try await fetchFromAPI()
        } catch CheckError.rateLimited {
            // 未登录请求 GitHub API 每小时只有 60 次，超限时改用发行版网页。
            do {
                return try await fetchFromHTML()
            } catch {
                throw CheckError.rateLimited
            }
        }
    }

    private static func fetchFromAPI() async throws -> Release {
        guard let url = URL(string: latestReleaseURL) else {
            throw CheckError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CheckError.invalidResponse }
        if http.statusCode == 404 { throw CheckError.notPublished }
        if http.statusCode == 403 || http.statusCode == 429 { throw CheckError.rateLimited }
        guard http.statusCode == 200 else { throw CheckError.invalidResponse }

        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browserDownloadURL: URL

                enum CodingKeys: String, CodingKey {
                    case name
                    case browserDownloadURL = "browser_download_url"
                }
            }

            let tagName: String
            let htmlURL: String
            let assets: [Asset]

            enum CodingKeys: String, CodingKey {
                case tagName = "tag_name"
                case htmlURL = "html_url"
                case assets
            }
        }

        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let version = payload.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard let pageURL = URL(string: payload.htmlURL) else { throw CheckError.invalidResponse }

        let candidates = payload.assets.map { ReleaseAsset(name: $0.name, url: $0.browserDownloadURL) }
        let asset = preferredAsset(from: candidates)

        return Release(
            version: version,
            pageURL: pageURL,
            downloadURL: asset?.url,
            assetName: asset?.name
        )
    }

    private static func fetchFromHTML() async throws -> Release {
        guard let latestURL = URL(string: "https://github.com/\(repository)/releases/latest") else {
            throw CheckError.invalidResponse
        }

        var latestRequest = URLRequest(url: latestURL)
        latestRequest.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: latestRequest)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let tagURL = http.url,
              tagURL.path.contains("/releases/tag/") else {
            throw CheckError.invalidResponse
        }

        let tag = tagURL.lastPathComponent
        guard !tag.isEmpty else { throw CheckError.invalidResponse }
        let encodedTag = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
        // 发行版页面的附件列表由独立端点异步加载。
        guard let assetsURL = URL(string: "https://github.com/\(repository)/releases/expanded_assets/\(encodedTag)") else {
            throw CheckError.invalidResponse
        }

        var assetsRequest = URLRequest(url: assetsURL)
        assetsRequest.timeoutInterval = 15
        let (assetsData, assetsResponse) = try await URLSession.shared.data(for: assetsRequest)
        guard let assetsHTTP = assetsResponse as? HTTPURLResponse, assetsHTTP.statusCode == 200 else {
            throw CheckError.invalidResponse
        }

        return try parseReleasePage(html: String(decoding: assetsData, as: UTF8.self), finalURL: tagURL)
    }

    /// 从发行版网页解析版本与 zip 下载地址，用于 API 限流时的后备通道。
    static func parseReleasePage(
        html: String,
        finalURL: URL,
        architecture: String = currentArchitecture
    ) throws -> Release {
        guard finalURL.path.contains("/releases/tag/") else { throw CheckError.invalidResponse }
        let tag = finalURL.lastPathComponent
        guard !tag.isEmpty else { throw CheckError.invalidResponse }
        let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))

        let pattern = #"/gy2207/TabCraft/releases/download/[^"']+?\.zip"#
        let text = html as NSString
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            throw CheckError.invalidResponse
        }

        let assets: [ReleaseAsset] = regex
            .matches(in: html, range: NSRange(location: 0, length: text.length))
            .compactMap { match in
                let path = text.substring(with: match.range)
                guard let url = URL(string: "https://github.com" + path) else { return nil }
                let name = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
                return ReleaseAsset(name: name, url: url)
            }

        let asset = preferredAsset(from: assets, architecture: architecture)
        return Release(version: version, pageURL: finalURL, downloadURL: asset?.url, assetName: asset?.name)
    }

    static func download(_ release: Release) async throws -> URL {
        guard let url = release.downloadURL else { throw CheckError.noAsset }

        var request = URLRequest(url: url)
        request.timeoutInterval = 120

        let (tempURL, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw CheckError.downloadFailed
        }

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(release.assetName ?? "TabCraft-update.zip")
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }

    /// 解压下载包，并启动一个等待当前进程退出后替换应用、再重新打开的辅助脚本。
    static func installDownloadedUpdate(zipURL: URL) async throws {
        let target = Bundle.main.bundleURL
        guard target.pathExtension == "app" else { throw CheckError.installFailed }

        let parent = target.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw CheckError.notWritable
        }

        let extractDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TabCraftUpdate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        // 解压整个 .app 可能持续数秒，放到后台线程，避免主线程卡住导致界面无响应。
        try await Task.detached(priority: .userInitiated) {
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zipURL.path, extractDir.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else { throw CheckError.installFailed }
        }.value

        let newApp = extractDir.appendingPathComponent(target.lastPathComponent)
        guard FileManager.default.fileExists(atPath: newApp.path) else { throw CheckError.installFailed }

        let script = """
        #!/bin/sh
        PID="$1"
        TARGET="$2"
        NEW="$3"
        while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
        OLD="${TARGET}.old"
        rm -rf "$OLD"
        if ! mv "$TARGET" "$OLD"; then
          exit 1
        fi
        if ditto "$NEW" "$TARGET"; then
          rm -rf "$OLD"
          xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
          rm -rf "$(dirname "$NEW")"
          open -n "$TARGET"
        else
          rm -rf "$TARGET"
          mv "$OLD" "$TARGET"
        fi
        """

        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TabCraftInstall-\(UUID().uuidString).sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)

        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = [scriptURL.path, String(getpid()), target.path, newApp.path]
        try helper.run()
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
