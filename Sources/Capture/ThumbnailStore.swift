import AppKit
import Foundation

/// 预览图的运行期缓存：内存 LRU + 临时磁盘文件。
/// 磁盘只用于运行期间的兜底（窗口重开、被换出内存），TabCraft 彻底退出时会整目录删除，
/// 不在磁盘上常驻任何屏幕内容。
@MainActor
final class ThumbnailStore {
    static let shared = ThumbnailStore()

    private let diskLimit = 128 * 1024 * 1024
    private let directory: URL
    private let fileManager = FileManager.default

    private let memoryCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

    private var diskBytesByFile: [String: Int] = [:]
    private var diskTotalBytes = 0
    private var writesSincePrune = 0

    private init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        directory = base.appendingPathComponent("TabCraft/Thumbnails", isDirectory: true)
        // 上次可能是异常退出，启动时先清空，保证磁盘上不残留旧画面。
        clearDisk()
    }

    /// 稳定的窗口标识：同一应用的同一标题窗口重开后仍能命中上一次的画面。
    nonisolated static func stableKey(bundleID: String?, appName: String, title: String) -> String {
        let owner = bundleID?.isEmpty == false ? bundleID! : appName
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(owner)|\(cleaned.prefix(80))"
    }

    /// 只查内存缓存：毫秒级，可以在呼出面板的首帧直接调用。
    func memoryImage(windowID: CGWindowID) -> NSImage? {
        memoryCache.object(forKey: "w\(windowID)" as NSString)
    }

    /// 先按窗口号找，找不到再按稳定标识找（最小化过、关掉又重开的窗口）。
    /// 文件读取与 JPEG 解码都放到后台线程，避免呼出面板时在主线程解析一堆图片造成卡顿。
    func diskImage(windowID: CGWindowID, stableKey: String) async -> NSImage? {
        let directory = self.directory
        let image = await Task.detached(priority: .userInitiated) {
            ThumbnailStore.decodeFromDisk(directory: directory, tokens: ["w\(windowID)", "k\(stableKey)"])
        }.value
        guard let image else { return nil }
        memoryCache.setObject(image, forKey: "w\(windowID)" as NSString, cost: Self.bytes(of: image))
        return image
    }

    func save(_ image: NSImage, windowID: CGWindowID, stableKey: String) {
        memoryCache.setObject(image, forKey: "w\(windowID)" as NSString, cost: Self.bytes(of: image))
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        // 同一张图只编码一次，两份索引写同样的字节；编码与落盘都放后台，
        // 主线程只负责内存缓存，避免逐张写入卡住 60fps 的面板刷新。
        let directory = self.directory
        let tokens = ["w\(windowID)", "k\(stableKey)"]
        Task { [weak self] in
            let data = await Task.detached(priority: .utility) {
                ThumbnailStore.jpegData(cgImage: cgImage)
            }.value
            guard let data else { return }
            let written = await Task.detached(priority: .utility) {
                ThumbnailStore.writeFiles(data, tokens: tokens, directory: directory)
            }.value
            guard let self, !written.isEmpty else { return }
            self.noteWrites(written, bytes: data.count)
        }
    }

    /// 彻底退出时调用：删除全部落盘的预览图。
    func clearDisk() {
        try? fileManager.removeItem(at: directory)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        diskBytesByFile = [:]
        diskTotalBytes = 0
        writesSincePrune = 0
        memoryCache.removeAllObjects()
    }

    // MARK: - 磁盘

    /// 后台线程的磁盘读取：先按 token 依次找文件，再用位图 rep 完成像素解码，
    /// 交回主线程时只剩贴图，不再触发懒加载解析。
    private nonisolated static func decodeFromDisk(directory: URL, tokens: [String]) -> NSImage? {
        for token in tokens {
            let url = directory.appendingPathComponent("\(hash(token)).jpg")
            guard let data = try? Data(contentsOf: url),
                  let rep = NSBitmapImageRep(data: data) else { continue }
            let image = NSImage(size: rep.size)
            image.addRepresentation(rep)
            // 命中后刷新修改时间，按 LRU 淘汰时更晚被删。
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
            return image
        }
        return nil
    }

    private nonisolated static func jpegData(cgImage: CGImage) -> Data? {
        let representation = NSBitmapImageRep(cgImage: cgImage)
        return representation.representation(using: .jpeg, properties: [.compressionFactor: 0.7])
    }

    /// 后台线程的落盘：两份索引写同一份字节，返回实际写入的文件名。
    private nonisolated static func writeFiles(_ data: Data, tokens: [String], directory: URL) -> [String] {
        var written: [String] = []
        for token in tokens {
            let url = directory.appendingPathComponent("\(hash(token)).jpg")
            guard (try? data.write(to: url, options: .atomic)) != nil else { continue }
            written.append(url.lastPathComponent)
        }
        return written
    }

    /// 写入成功后只在主线程更新占用统计，落盘本身已在后台完成。
    private func noteWrites(_ names: [String], bytes: Int) {
        for name in names {
            diskTotalBytes += bytes - (diskBytesByFile[name] ?? 0)
            diskBytesByFile[name] = bytes
        }
        writesSincePrune += 1
        if writesSincePrune >= 8 {
            pruneDisk()
        }
    }

    private func pruneDisk() {
        writesSincePrune = 0
        guard diskTotalBytes > diskLimit else { return }
        let directory = self.directory
        let limit = diskLimit
        let snapshot = diskTotalBytes
        Task { [weak self] in
            let removed = await Task.detached(priority: .utility) {
                Self.pruneFiles(directory: directory, totalBytes: snapshot, limit: limit)
            }.value
            guard let self else { return }
            for (name, size) in removed {
                self.diskBytesByFile[name] = nil
                self.diskTotalBytes -= size
            }
        }
    }

    /// 后台线程按修改时间淘汰旧文件，返回被删除的文件名与大小。
    private nonisolated static func pruneFiles(directory: URL, totalBytes: Int, limit: Int) -> [(String, Int)] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        )) ?? []
        let sorted = urls.compactMap { url -> (URL, Date, Int)? in
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else {
                return nil
            }
            return (url, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
        }
        .sorted { $0.1 < $1.1 }

        var remaining = totalBytes
        var removed: [(String, Int)] = []
        for (url, _, size) in sorted {
            if remaining <= limit { break }
            try? FileManager.default.removeItem(at: url)
            remaining -= size
            removed.append((url.lastPathComponent, size))
        }
        return removed
    }

    /// FNV-1a：把 token 变成稳定的文件名，避免标题里的特殊字符直接进路径。
    private nonisolated static func hash(_ token: String) -> String {
        var value: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in token.utf8 {
            value ^= UInt64(byte)
            value = value &* 0x100_0000_01b3
        }
        return String(value, radix: 16)
    }

    private static func bytes(of image: NSImage) -> Int {
        let pixels = image.representations.map { $0.pixelsWide * $0.pixelsHigh }.max() ?? 0
        if pixels > 0 {
            return pixels * 4
        }
        return max(1, Int(image.size.width * image.size.height * 4))
    }
}
