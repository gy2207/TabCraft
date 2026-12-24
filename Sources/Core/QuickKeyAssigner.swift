import AppKit
import Foundation

/// 为每个条目分配角标字母：直接取应用名的首字母，中文按拼音首字母。
/// 因为按下字母后还有「候选窗口」这一级，不同应用出现相同字母是允许的：
/// 同一字母会列出所有命中的应用与窗口，再用方向键挑。
enum QuickKeyAssigner {
    static func assign(to items: [WindowItem]) -> [String: String] {
        var result: [String: String] = [:]
        for item in items {
            guard let letter = initialLetter(of: item.appName) else { continue }
            result[item.id] = String(letter)
        }
        return result
    }

    /// 二级候选按键：同一字母下的候选窗口按顺序分配 1…9，最多 9 个。
    static func assignSubKeys(to items: [WindowItem]) -> [String: String] {
        var result: [String: String] = [:]
        for (index, item) in items.prefix(9).enumerated() {
            result[item.id] = String(index + 1)
        }
        return result
    }

    /// 应用名的首个可映射字母：英文取首字母；汉字转拼音后取首字母。
    static func initialLetter(of appName: String) -> Character? {
        for character in appName {
            if character.isASCII, character.isLetter {
                return Character(character.lowercased())
            }
            guard character.isLetter else { continue }
            let latin = String(character)
                .applyingTransform(.toLatin, reverse: false)?
                .applyingTransform(.stripDiacritics, reverse: false)
            if let first = latin?.first, first.isASCII, first.isLetter {
                return Character(first.lowercased())
            }
        }
        return nil
    }
}
