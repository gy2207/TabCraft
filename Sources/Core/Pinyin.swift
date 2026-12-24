import Foundation

/// 中文拉丁化：既用于拼音搜索，也用于把汉字应用名映射成首字母。
enum Pinyin {
    private static let cache = NSCache<NSString, NSString>()

    /// 拉丁化后的全拼：小写、去声调，音节之间保留空格（「微信」→ "wei xin"）。
    static func latin(_ text: String) -> String {
        let key = text as NSString
        if let hit = cache.object(forKey: key) {
            return hit as String
        }
        let value = text
            .applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false)?
            .lowercased() ?? text.lowercased()
        cache.setObject(value as NSString, forKey: key)
        return value
    }

    /// 全拼：去掉音节间空格，例如「微信」→ weixin。
    static func full(_ text: String) -> String {
        latin(text).filter { !$0.isWhitespace }
    }

    /// 拼音首字母：每个音节取首字母，例如「系统设置」→ xtsz。
    static func initials(_ text: String) -> String {
        latin(text)
            .split(whereSeparator: { $0.isWhitespace })
            .compactMap { $0.first }
            .map(String.init)
            .joined()
    }
}
