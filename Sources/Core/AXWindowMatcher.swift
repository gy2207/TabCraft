import CoreGraphics
import Foundation

/// 把 CGWindowList 里的窗口对应回辅助功能记录。
/// 顺序：窗口号 → 帧指纹（窗口号缺失时）→ 唯一标题兜底。
/// 已经有窗口号的记录只能按窗口号匹配，否则同名但离屏的残留浮层会冒领真实窗口的记录，
/// 列表里就会出现两条同名窗口。
enum AXWindowMatcher {
    struct Record {
        let windowID: CGWindowID?
        let title: String
        let frame: CGRect?
    }

    static func matchIndex(
        windowID: CGWindowID,
        title: String,
        frame: CGRect,
        records: [Record],
        claimed: Set<Int> = []
    ) -> Int? {
        if let index = records.firstIndex(where: { $0.windowID == windowID }) {
            return index
        }

        // 窗口号缺失时按帧指纹匹配：最小化窗口常拿不到窗口号。
        if let index = records.indices.first(where: { index in
            let record = records[index]
            guard record.windowID == nil, !claimed.contains(index), let recordFrame = record.frame else {
                return false
            }
            return fingerprint(title: record.title, frame: recordFrame) == fingerprint(title: title, frame: frame)
        }) {
            return index
        }

        // 仍匹配不上时用唯一标题兜底，同样只考虑没有窗口号、且未被占用的记录。
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else { return nil }
        let sameTitle = records.indices.filter { index in
            records[index].title == normalizedTitle
                && records[index].windowID == nil
                && !claimed.contains(index)
        }
        return sameTitle.count == 1 ? sameTitle[0] : nil
    }

    private static func fingerprint(title: String, frame: CGRect) -> String {
        "\(title)|\(Int(frame.origin.x.rounded()))|\(Int(frame.origin.y.rounded()))|\(Int(frame.width.rounded()))|\(Int(frame.height.rounded()))"
    }
}
