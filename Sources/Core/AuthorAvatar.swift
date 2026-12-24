import AppKit

/// 作者头像：内置一张默认图，联网时再向 GitHub 拉取最新版本。
enum AuthorAvatarStore {
    private static let remoteURL = URL(string: "https://github.com/gy2207.png?size=128")!

    /// 网络拉取过的头像落盘，下次打开直接用，不再等网络。
    private static var cacheURL: URL? {
        guard let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = root.appendingPathComponent("TabCraft", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // 不写扩展名：GitHub 返回的实际编码未必和 URL 后缀一致，NSImage 会按内容识别。
        return dir.appendingPathComponent("author-avatar")
    }

    /// 立刻能显示的版本：磁盘缓存优先，其次是内置默认图。
    static func immediate() -> NSImage? {
        if let url = cacheURL, let image = NSImage(contentsOf: url) {
            return image
        }
        return bundled()
    }

    private static func bundled() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "author-avatar", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

    /// 联网拉取最新头像：成功则返回并落盘，失败返回 nil（继续用缓存/内置图）。
    static func refresh() async -> NSImage? {
        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        guard let image = NSImage(data: data) else { return nil }
        if let url = cacheURL {
            try? data.write(to: url)
        }
        return image
    }
}
