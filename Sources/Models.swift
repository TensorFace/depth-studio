import CryptoKit
import Foundation

enum Variant: String, CaseIterable, Sendable, Identifiable {
    case s, b, l, h
    var id: String { rawValue }
    var title: String { self == .h ? "H+" : rawValue.uppercased() }
    var package: String { "depthpro2-\(rawValue)_w4.mlpackage" }
    var subtitle: String {
        switch self {
        case .s: tr("Light · live preview")
        case .b: tr("Balanced · comparison")
        case .l: tr("Detailed · slower")
        case .h: tr("Highest detail · high memory")
        }
    }
    static var root: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Depth Studio/Models", isDirectory: true)
    }
    var folder: URL {
        Self.root.appendingPathComponent(self == .s ? "Base" : package)
    }
    var location: URL { self == .s ? folder.appendingPathComponent(package) : folder }
    var available: Bool {
        files.allSatisfy { file in
            let values = try? folder.appendingPathComponent(file.name).resourceValues(forKeys: [
                .fileSizeKey, .isRegularFileKey,
            ])
            return values?.isRegularFile == true && values?.fileSize == file.bytes
        }
    }
    var bytes: Int { files.map(\.bytes).reduce(0, +) }
    var disk: String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
    struct Part: Sendable {
        let name: String
        let bytes: Int
        let digest: String
        init(_ name: String, _ bytes: Int, _ digest: String) {
            self.name = name
            self.bytes = bytes
            self.digest = digest
        }
    }
    var files: [Part] {
        switch self {
        case .s:
            [
                Part(
                    package + "/Manifest.json", 617,
                    "13f6b10d8e6888a82c235fbe74e02f4c514c63d91c509da0777e2fc310aa69c1"),
                Part(
                    package + "/Data/com.apple.CoreML/model.mlmodel", 1_515_717,
                    "ebd01de2bc689c93fd51c6d7f3495eb65f1d31e2de8a6c0435eedc5ceee1ea8f"),
                Part(
                    package + "/Data/com.apple.CoreML/weights/weight.bin", 51_437_056,
                    "24b741e5608cbdd99bc2b26d4925c410b2d415637c36b1c0b51050af9c9be1db"),
                Part(
                    "depthpro2-fov_512x896.mlpackage/Manifest.json", 617,
                    "0dbfff9799417e6849fc71104ca9d5793ec37b22c0f55e3ad3e9cf598b928cc5"),
                Part(
                    "depthpro2-fov_512x896.mlpackage/Data/com.apple.CoreML/model.mlmodel", 195323,
                    "24599846e18fb7593dc5034fae811e56f79bb6310eb57ed63a96bae768b9e862"),
                Part(
                    "depthpro2-fov_512x896.mlpackage/Data/com.apple.CoreML/weights/weight.bin", 95_201_984,
                    "1d95a062127b46b7d81d393aac28d58b9dec03f5535409267ee32a14ccf984f5"),
            ]
        case .b:
            [
                Part("Manifest.json", 617, "f7a13538bebe8b592ae19fbf6c3aac303c8bfba44384109c00f69275be34be39"),
                Part(
                    "Data/com.apple.CoreML/model.mlmodel", 1_516_748,
                    "b322cf6d7773bc3e7b79c56072d09a4ac8ad0ffc38262f34a27b1dace4e064a6"),
                Part(
                    "Data/com.apple.CoreML/weights/weight.bin", 195_845_120,
                    "6f47f78fcc7054239bd1f9653b82179e622b0adff0c30877b495f62bf56c37bc"),
            ]
        case .l:
            [
                Part("Manifest.json", 617, "dd1af665afbff160574140f2c7aae480e6a34f1492e0ad2565b5918d7333844a"),
                Part(
                    "Data/com.apple.CoreML/model.mlmodel", 2_660_607,
                    "cb084089632aac4f2bada9f11a7360983b1c44f8ff6d29308a16ac276d44e2d6"),
                Part(
                    "Data/com.apple.CoreML/weights/weight.bin", 929_862_208,
                    "04d9c145465a3a712cdfa5a4b2b92a15b1380eb63f3cc2c7e2fecdc5272a8fc6"),
            ]
        case .h:
            [
                Part("Manifest.json", 617, "bf94a1e689384b48d67a1c64fcf295d7a606213dbccaa901d8a917f113c99006"),
                Part(
                    "Data/com.apple.CoreML/model.mlmodel", 3_578_548,
                    "5c841cde5136756603844f1dff3499bc0cd0735c358eecad87d8986de0e8893d"),
                Part(
                    "Data/com.apple.CoreML/weights/weight.bin", 1_747_059_840,
                    "7041d5a065be71dda759f7867f9b6e9df9237c85a5528ea9c5ca0da314271761"),
            ]
        }
    }
    static let revision = "4e607a682f993bbf95035054fc78ba9ffc81faf2"
    func fetch(progress: @escaping @Sendable (Double) -> Void) async throws {
        guard !available else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: Self.root, withIntermediateDirectories: true)
        let stage = Self.root.appendingPathComponent(".incoming-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        let network = URLSession(configuration: config)
        defer { network.invalidateAndCancel() }
        var done = 0
        for part in files {
            try Task.checkCancellation()
            let path = self == .s ? part.name : package + "/" + part.name
            let address = "https://huggingface.co/apple/DepthPro2-coreml/resolve/\(Self.revision)/\(path)"
            let reporting = Transfer(before: done, total: bytes, progress: progress)
            let (tmp, response) = try await network.download(from: URL(string: address)!, delegate: reporting)
            defer { try? fm.removeItem(at: tmp) }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw DemoError(tr("Download failed. Check your connection."))
            }
            let destination = stage.appendingPathComponent(part.name)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: tmp, to: destination)
            let handle = try FileHandle(forReadingFrom: destination)
            defer { try? handle.close() }
            var hasher = SHA256()
            var size = 0
            while let data = try handle.read(upToCount: 2 * 1024 * 1024), !data.isEmpty {
                try Task.checkCancellation()
                size += data.count
                hasher.update(data: data)
            }
            guard size == part.bytes, hasher.finalize().map({ String(format: "%02x", $0) }).joined() == part.digest
            else {
                throw DemoError(tr("Model verification failed. Download again."))
            }
            done += size
            progress(Double(done) / Double(bytes))
        }
        try Task.checkCancellation()
        if fm.fileExists(atPath: folder.path) {
            _ = try fm.replaceItemAt(folder, withItemAt: stage)
        } else {
            try fm.moveItem(at: stage, to: folder)
        }
    }
    func uninstall() throws {
        guard self != .s else { throw DemoError(tr("The base models are required.")) }
        try FileManager.default.removeItem(at: location)
    }
}

private final class Transfer: NSObject, URLSessionDownloadDelegate, Sendable {
    let before: Int, total: Int
    let progress: @Sendable (Double) -> Void
    init(before: Int, total: Int, progress: @escaping @Sendable (Double) -> Void) {
        self.before = before
        self.total = total
        self.progress = progress
    }
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {}
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        progress(min(0.999, Double(Int64(before) + totalBytesWritten) / Double(total)))
    }
}
