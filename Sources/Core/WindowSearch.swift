import Foundation

/// 面板内「输入即过滤」：按窗口标题与应用名做大小写不敏感的逐词匹配，
/// 同时支持拼音：输入 wx / weixin 都能搜到「微信」。
enum WindowSearch {
    static func tokens(of query: String) -> [String] {
        query
            .split(whereSeparator: { $0.isWhitespace })
            .map { $0.lowercased() }
    }

    static func filter(_ items: [WindowItem], query: String) -> [WindowItem] {
        let tokens = tokens(of: query)
        guard !tokens.isEmpty else { return items }
        return items.filter { item in
            let haystack = haystack(for: item)
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    /// 匹配用的文本：标题 + 应用名的原文、拼音首字母与全拼。
    private static func haystack(for item: WindowItem) -> String {
        let base = item.displayTitle + " " + item.appName
        let letters = Pinyin.initials(base) + " " + Pinyin.full(base)
        return (base + " " + letters).lowercased()
    }
}
