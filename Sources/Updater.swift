import Foundation
import AppKit
import CryptoKit
import Combine

private struct GitHubRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }
    let tag_name: String
    let name: String?
    let body: String?
    let html_url: String
    let assets: [Asset]
}

private struct UpdateFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// In-app updater for the direct-download macOS build: reads the latest GitHub Release, downloads the
/// universal zip, verifies it against SHA256SUMS.txt, then a tiny helper swaps the .app after this
/// process exits and relaunches it. Auto-checks shortly after launch (setting), and can be triggered
/// manually from the settings page / menu bar.
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()
    static let repoOwner = "0xAmoxicillin"
    static let repoName = "PromptEN"
    static let releasesPage = URL(string: "https://github.com/0xAmoxicillin/PromptEN/releases/latest")!

    enum State: Equatable {
        case idle
        case checking
        case upToDate(String)
        case downloading(Double)
        case ready(String)
        case installing
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    private var didAutoCheck = false
    private var promptedVersion: String?
    private var pendingNewApp: URL?

    private init() {}

    var canInstall: Bool {
        if case .ready = state { return true }
        return false
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    var statusIsError: Bool {
        if case .failed = state { return true }
        return false
    }

    var buttonTitle: String {
        switch state {
        case .ready: return "重启并更新"
        case .checking: return "检查中…"
        case .downloading: return "下载中…"
        case .installing: return "正在更新…"
        default: return "检查更新"
        }
    }

    var statusText: String? {
        switch state {
        case .idle: return nil
        case .checking: return "正在检查更新…"
        case .upToDate(let v): return "已是最新版本 v\(v)"
        case .downloading(let p): return "正在下载新版本… \(Int((p * 100).rounded()))%"
        case .ready(let v): return "已下载 v\(v) 并通过 SHA-256 校验，重启即可完成更新"
        case .installing: return "正在重启并更新…"
        case .failed(let m): return "检查更新失败：\(m)"
        }
    }

    private func setState(_ new: State) {
        if Thread.isMainThread {
            state = new
        } else {
            DispatchQueue.main.async { self.state = new }
        }
    }

    /// Runs once per launch, a few seconds after startup, when the setting is enabled.
    func autoCheckIfNeeded(settings: AppSettings) {
        guard settings.autoCheckUpdates, !didAutoCheck else { return }
        didAutoCheck = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.check(manual: false)
        }
    }

    func check(manual: Bool) {
        guard !isBusy else { return }
        setState(.checking)
        Task { [weak self] in
            await self?.performCheck(manual: manual)
        }
    }

    func openReleasesPage() {
        NSWorkspace.shared.open(Self.releasesPage)
    }

    // MARK: - Check / download / verify

    private func performCheck(manual: Bool) async {
        do {
            let release = try await fetchLatestRelease()
            let latest = Self.normalize(release.tag_name)
            guard Self.compareVersions(latest, PromptENVersion.current) > 0 else {
                setState(.upToDate(PromptENVersion.current))
                return
            }
            guard let asset = release.assets.first(where: {
                let n = $0.name.lowercased()
                return n.contains("macos") && n.hasSuffix(".zip")
            }) else {
                throw UpdateFailure("发布里没有找到 macOS 安装包")
            }
            let sumsURL = release.assets.first(where: { $0.name == "SHA256SUMS.txt" }).flatMap { URL(string: $0.browser_download_url) }
            setState(.downloading(0.05))
            let newApp = try await downloadAndPrepare(asset: asset, sumsURL: sumsURL, version: latest)
            pendingNewApp = newApp
            setState(.ready(latest))
            if !manual && promptedVersion != latest {
                promptedVersion = latest
                presentReadyAlert(version: latest, notes: release.body ?? "")
            }
        } catch is CancellationError {
            setState(.idle)
        } catch {
            if manual {
                setState(.failed(error.localizedDescription))
            } else {
                setState(.idle) // auto-check stays silent when offline / rate limited
            }
        }
    }

    private func fetchLatestRelease() async throws -> GitHubRelease {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repoOwner)/\(Self.repoName)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("PromptEN-Updater/\(PromptENVersion.current)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw UpdateFailure("网络无响应") }
        guard http.statusCode == 200 else { throw UpdateFailure("GitHub API \(http.statusCode)") }
        return try JSONDecoder().decode(GitHubRelease.self, from: data)
    }

    /// Downloads the zip into a temp dir, verifies its SHA-256 against SHA256SUMS.txt, unzips it and
    /// returns the extracted PromptEN.app URL (also validated by its Info.plist version).
    private func downloadAndPrepare(asset: GitHubRelease.Asset, sumsURL: URL?, version: String) async throws -> URL {
        guard let zipURL = URL(string: asset.browser_download_url) else { throw UpdateFailure("下载地址无效") }
        guard let sumsURL else { throw UpdateFailure("发布缺少 SHA256SUMS.txt，已取消更新") }

        var req = URLRequest(url: zipURL)
        req.setValue("PromptEN-Updater/\(PromptENVersion.current)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 60
        setState(.downloading(0.15))
        let (tmp, resp) = try await URLSession.shared.download(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw UpdateFailure("下载安装包失败")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PromptEN-Update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let zipDest = dir.appendingPathComponent("update.zip")
        try? FileManager.default.removeItem(at: zipDest)
        try FileManager.default.moveItem(at: tmp, to: zipDest)
        setState(.downloading(0.5))

        var sreq = URLRequest(url: sumsURL)
        sreq.setValue("PromptEN-Updater/\(PromptENVersion.current)", forHTTPHeaderField: "User-Agent")
        sreq.timeoutInterval = 15
        let (sumsData, sresp) = try await URLSession.shared.data(for: sreq)
        guard let shttp = sresp as? HTTPURLResponse, (200..<300).contains(shttp.statusCode),
              let sumsText = String(data: sumsData, encoding: .utf8) else {
            throw UpdateFailure("读取 SHA256SUMS.txt 失败")
        }
        guard let expected = Self.checksum(for: asset.name, in: sumsText) else {
            throw UpdateFailure("SHA256SUMS.txt 中没有 \(asset.name)")
        }
        let actual = try Self.sha256Hex(of: zipDest)
        guard actual.lowercased() == expected.lowercased() else {
            throw UpdateFailure("SHA-256 校验失败，已取消更新")
        }
        setState(.downloading(0.8))

        let extractDir = dir.appendingPathComponent("extract", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zipDest.path, extractDir.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw UpdateFailure("解压更新包失败") }

        let appURL = extractDir.appendingPathComponent("PromptEN.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: appURL.path) else { throw UpdateFailure("更新包里没有 PromptEN.app") }
        let plist = NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist"))
        let newVersion = (plist?["CFBundleShortVersionString"] as? String) ?? ""
        guard Self.compareVersions(Self.normalize(newVersion), version) == 0 else {
            throw UpdateFailure("更新包版本号不一致")
        }
        return appURL
    }

    // MARK: - Install & relaunch

    func installAndRestart() {
        guard case .ready = state, let newApp = pendingNewApp else { return }
        let currentApp = Bundle.main.bundleURL
        let parent = currentApp.deletingLastPathComponent()
        guard currentApp.pathExtension.lowercased() == "app" else {
            setState(.failed("当前不是从 PromptEN.app 运行，无法自动替换；请到 Releases 页面手动下载"))
            return
        }
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            setState(.failed("没有写入 \(parent.path) 的权限，请到 Releases 页面手动下载新版本"))
            return
        }
        setState(.installing)
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PromptEN-Apply-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let scriptURL = dir.appendingPathComponent("apply-update.sh")
            let script = """
            #!/bin/sh
            PID="$1"; APP="$2"; NEW="$3"
            i=0
            while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i+1)); done
            OLD="${APP}.old-$$"
            if mv "$APP" "$OLD" 2>/dev/null; then
              if mv "$NEW" "$APP" 2>/dev/null; then
                xattr -dr com.apple.quarantine "$APP" >/dev/null 2>&1
                open "$APP"
                rm -rf "$OLD" "$(dirname "$NEW")" >/dev/null 2>&1 &
              else
                mv "$OLD" "$APP" 2>/dev/null
                open "$APP"
              fi
            else
              open "$APP"
            fi
            """
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [scriptURL.path, String(ProcessInfo.processInfo.processIdentifier), currentApp.path, newApp.path]
            try p.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { NSApp.terminate(nil) }
        } catch {
            setState(.failed("启动更新脚本失败：\(error.localizedDescription)"))
        }
    }

    private func presentReadyAlert(version: String, notes: String) {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "PromptEN v\(version) 已下载完成"
            let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            alert.informativeText = "新版本已下载并通过 SHA-256 校验。是否立即重启并完成更新？" + (trimmed.isEmpty ? "" : "\n\n" + String(trimmed.prefix(360)))
            alert.addButton(withTitle: "立即重启并更新")
            alert.addButton(withTitle: "稍后")
            if alert.runModal() == .alertFirstButtonReturn { self.installAndRestart() }
        }
    }

    // MARK: - Helpers

    static func normalize(_ version: String) -> String {
        var s = version.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        return s
    }

    static func compareVersions(_ a: String, _ b: String) -> Int {
        let pa = a.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let pb = b.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }

    static func checksum(for fileName: String, in sumsText: String) -> String? {
        for line in sumsText.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 2 else { continue }
            let hex = parts[0]
            var name = parts[1]
            if name.hasPrefix("*") { name.removeFirst() }
            if name == fileName { return hex }
        }
        return nil
    }

    static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1 << 20) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
