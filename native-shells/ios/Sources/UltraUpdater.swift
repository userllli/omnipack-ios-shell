import Foundation
import CryptoKit
import ZIPFoundation

struct UltraChunk: Codable {
    let id: String
    let file: String
    let sha256: String
    let size: Int64?
}

struct UltraManifest: Codable {
    let version: Int
    let platform: String?
    let chunks: [UltraChunk]
}

final class UltraUpdater {
    private let baseURL: String
    private let manifestFile: String
    private let ultraDir: URL
    private let wwwDir: URL

    init(baseURL: String, manifestFile: String, ultraDir: URL, wwwDir: URL) {
        self.baseURL = baseURL.hasSuffix("/") ? baseURL : baseURL + "/"
        self.manifestFile = manifestFile.isEmpty ? "ios-manifest.json" : manifestFile
        self.ultraDir = ultraDir
        self.wwwDir = wwwDir
    }

    func sync(onProgress: @escaping (String) -> Void, completion: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            defer { DispatchQueue.main.async { completion() } }
            do {
                try FileManager.default.createDirectory(at: self.wwwDir, withIntermediateDirectories: true)
                onProgress("正在检查资源清单...")
                guard let mURL = URL(string: self.baseURL + self.manifestFile) else { return }
                let mData = try self.fetchSync(url: mURL)
                let manifest = try JSONDecoder().decode(UltraManifest.self, from: mData)

                let localManifestURL = self.ultraDir.appendingPathComponent("manifest.json")
                var cached: [String: String] = [:]
                if let prevData = try? Data(contentsOf: localManifestURL),
                   let prev = try? JSONDecoder().decode(UltraManifest.self, from: prevData) {
                    for c in prev.chunks { cached[c.id] = c.sha256 }
                }

                let indexExists = FileManager.default.fileExists(atPath: self.wwwDir.appendingPathComponent("index.html").path)
                for (idx, chunk) in manifest.chunks.enumerated() {
                    if cached[chunk.id]?.lowercased() == chunk.sha256.lowercased() && indexExists {
                        continue
                    }
                    onProgress("正在更新资源分包 (\(idx + 1)/\(manifest.chunks.count))...")
                    guard let cURL = URL(string: self.baseURL + chunk.file) else { continue }
                    let zipData = try self.fetchSync(url: cURL)
                    let digest = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
                    if !chunk.sha256.isEmpty && digest.lowercased() != chunk.sha256.lowercased() {
                        throw NSError(domain: "UltraUpdater", code: 500, userInfo: [NSLocalizedDescriptionKey: "Hash mismatch"])
                    }
                    let tmpZip = self.ultraDir.appendingPathComponent("tmp-\(chunk.id).zip")
                    try zipData.write(to: tmpZip)
                    defer { try? FileManager.default.removeItem(at: tmpZip) }
                    try self.extractZipSafely(zipURL: tmpZip, to: self.wwwDir)
                }
                try mData.write(to: localManifestURL)
            } catch {
                onProgress("更新失败，尝试加载本地缓存...")
            }
        }
    }

    private func extractZipSafely(zipURL: URL, to destDir: URL) throws {
        let fm = FileManager.default
        let archive = try Archive(url: zipURL, accessMode: .read)
        let basePath = destDir.standardizedFileURL.path
        for entry in archive {
            let target = destDir.appendingPathComponent(entry.path).standardizedFileURL
            guard target.path.hasPrefix(basePath) else { continue }
            if entry.type == .directory {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
            } else {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: target.path) {
                    try fm.removeItem(at: target)
                }
                _ = try archive.extract(entry, to: target)
            }
        }
    }

    private func fetchSync(url: URL) throws -> Data {
        let sem = DispatchSemaphore(value: 0)
        var outData: Data?
        var outErr: Error?
        URLSession.shared.dataTask(with: url) { data, resp, err in
            defer { sem.signal() }
            if let err = err { outErr = err; return }
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                outErr = NSError(domain: "UltraUpdater", code: http.statusCode)
                return
            }
            outData = data
        }.resume()
        sem.wait()
        if let err = outErr { throw err }
        return outData ?? Data()
    }
}
