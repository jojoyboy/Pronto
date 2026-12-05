import AppKit
import CryptoKit
import Foundation

struct ProntoReleaseInfo: Sendable {
    let version: String
    let releaseNotes: String
    let htmlURL: String
    let zipDownloadURL: String?
    let zipSHA256: String?
    let pkgDownloadURL: String?
    let isNewerVersion: Bool
}

@MainActor
final class UpdateManager {
    static let shared = UpdateManager()

    private let releasesAPIURL = URL(string: "https://api.github.com/repos/jojoyboy/Pronto/releases/latest")!
    private var periodicTimer: Timer?
    private var isChecking = false
    private var isDownloading = false

    private var progressWindow: NSWindow?
    private var progressLabel: NSTextField?
    private var progressBar: NSProgressIndicator?

    private init() {}

    static var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    static func isVersion(_ v1: String, newerThan v2: String) -> Bool {
        let p1 = v1.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").map { Int($0) ?? 0 }
        let p2 = v2.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").map { Int($0) ?? 0 }
        let count = max(p1.count, p2.count)
        for i in 0..<count {
            let a = i < p1.count ? p1[i] : 0
            let b = i < p2.count ? p2[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    func configureAutoCheck(enabled: Bool) {
        periodicTimer?.invalidate()
        periodicTimer = nil
        guard enabled else { return }

        // Check 6s after startup without blocking launch
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard let self, AppSettings.shared.autoCheckForUpdates else { return }
            await self.checkForUpdates(userInitiated: false)
        }

        // And once every 24h while running
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 86_400, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, AppSettings.shared.autoCheckForUpdates else { return }
                await self.checkForUpdates(userInitiated: false)
            }
        }
    }

    func checkForUpdates(userInitiated: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        var req = URLRequest(url: releasesAPIURL)
        req.setValue("Pronto-AutoUpdater/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession(configuration: .ephemeral).data(for: req)
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                if userInitiated {
                    showInfoAlert(
                        title: "You're Up to Date!",
                        message: "Pronto \(Self.currentAppVersion) is running. No published GitHub releases were found yet."
                    )
                }
                return
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = json["tag_name"] as? String else {
                if userInitiated {
                    showInfoAlert(title: "Unable to Check for Updates", message: "Unexpected response from GitHub Releases.")
                }
                return
            }

            let versionStr = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let notes = (json["body"] as? String) ?? ""
            let htmlURL = (json["html_url"] as? String) ?? "https://github.com/jojoyboy/Pronto/releases"

            var zipURL: String?
            var zipSHA: String?
            var pkgURL: String?
            if let assets = json["assets"] as? [[String: Any]] {
                for asset in assets {
                    let name = (asset["name"] as? String) ?? ""
                    let url = asset["browser_download_url"] as? String
                    if name.hasSuffix(".zip") || name.contains("Pronto-macOS") {
                        zipURL = url
                        if let digest = asset["digest"] as? String, digest.hasPrefix("sha256:") {
                            zipSHA = String(digest.dropFirst(7)).lowercased()
                        }
                    } else if name.hasSuffix(".pkg") {
                        pkgURL = url
                    }
                }
            }

            let info = ProntoReleaseInfo(
                version: versionStr,
                releaseNotes: notes,
                htmlURL: htmlURL,
                zipDownloadURL: zipURL,
                zipSHA256: zipSHA,
                pkgDownloadURL: pkgURL,
                isNewerVersion: Self.isVersion(versionStr, newerThan: Self.currentAppVersion)
            )

            if info.isNewerVersion {
                promptForUpdate(info)
            } else if userInitiated {
                showInfoAlert(
                    title: "You're Up to Date!",
                    message: "Pronto \(Self.currentAppVersion) is currently the latest available version."
                )
            }
        } catch {
            if userInitiated {
                showInfoAlert(title: "Unable to Check for Updates", message: error.localizedDescription)
            }
        }
    }

    private func promptForUpdate(_ info: ProntoReleaseInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Pronto \(info.version) is Available!"
        let notesSection = info.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ""
            : "\n\nRelease Notes:\n\(info.releaseNotes)"
        alert.informativeText = "A new version of Pronto is available (current: \(Self.currentAppVersion)). Would you like to update now?\(notesSection)"
        alert.addButton(withTitle: "Update & Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "View on GitHub")

        let resp = alert.runModal()
        if resp == .alertFirstButtonReturn {
            Task { await downloadAndInstall(info) }
        } else if resp == .alertThirdButtonReturn, let url = URL(string: info.htmlURL) {
            NSWorkspace.shared.open(url)
        }
    }

    private func showProgress(_ message: String) {
        if progressWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 108),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            win.title = "Pronto Auto-Update"
            win.center()
            win.level = .floating

            let lbl = NSTextField(labelWithString: message)
            lbl.frame = NSRect(x: 20, y: 58, width: 320, height: 22)
            lbl.alignment = .center
            lbl.font = .systemFont(ofSize: 13, weight: .medium)

            let bar = NSProgressIndicator(frame: NSRect(x: 30, y: 24, width: 300, height: 18))
            bar.style = .bar
            bar.isIndeterminate = true

            win.contentView?.addSubview(lbl)
            win.contentView?.addSubview(bar)
            progressLabel = lbl
            progressBar = bar
            progressWindow = win
        }
        progressLabel?.stringValue = message
        progressBar?.startAnimation(nil)
        progressWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func hideProgress() {
        progressBar?.stopAnimation(nil)
        progressWindow?.orderOut(nil)
        progressWindow = nil
    }

    private func downloadAndInstall(_ info: ProntoReleaseInfo) async {
        guard !isDownloading else { return }
        guard let targetStr = info.zipDownloadURL ?? info.pkgDownloadURL,
              let url = URL(string: targetStr) else {
            if let fallback = URL(string: info.htmlURL) {
                NSWorkspace.shared.open(fallback)
            }
            return
        }

        isDownloading = true
        showProgress("Downloading Pronto v\(info.version)…")
        defer { isDownloading = false }

        do {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
            req.setValue("Pronto-AutoUpdater/1.0", forHTTPHeaderField: "User-Agent")
            let (tmpLocation, response) = try await URLSession.shared.download(for: req)

            let fm = FileManager.default
            let stagedURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Pronto-Update-Asset.tmp")
            try? fm.removeItem(at: stagedURL)
            try fm.moveItem(at: tmpLocation, to: stagedURL)

            let isZip = targetStr.hasSuffix(".zip") || (response.suggestedFilename?.hasSuffix(".zip") ?? false)
            if isZip {
                showProgress("Installing update & relaunching…")
                try applyZipUpdate(stagedURL, expectedSHA256: info.zipSHA256)
            } else {
                hideProgress()
                let pkgURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Pronto-Installer.pkg")
                try? fm.removeItem(at: pkgURL)
                try fm.moveItem(at: stagedURL, to: pkgURL)
                NSWorkspace.shared.open(pkgURL)
            }
        } catch {
            hideProgress()
            let alert = NSAlert()
            alert.messageText = "Update Failed"
            alert.informativeText = "\(error.localizedDescription)\n\nWould you like to open the GitHub Releases page?"
            alert.addButton(withTitle: "Open GitHub Releases")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn, let page = URL(string: info.htmlURL) {
                NSWorkspace.shared.open(page)
            }
        }
    }

    private func applyZipUpdate(_ zipSourceURL: URL, expectedSHA256: String?) throws {
        let fm = FileManager.default
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
        let zipPath = tempRoot.appendingPathComponent("Pronto-Update.zip")
        let extractDir = tempRoot.appendingPathComponent("Pronto-Update-Extracted")

        try? fm.removeItem(at: zipPath)
        try? fm.removeItem(at: extractDir)
        try fm.moveItem(at: zipSourceURL, to: zipPath)

        // Verify SHA-256 if published by GitHub Release API
        if let expected = expectedSHA256, expected.count == 64 {
            let data = try Data(contentsOf: zipPath, options: .mappedIfSafe)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == expected.lowercased() else {
                throw NSError(domain: "ProntoUpdater", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Downloaded archive SHA-256 checksum does not match the official release."
                ])
            }
        }

        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        guard runTool("/usr/bin/ditto", ["-x", "-k", zipPath.path, extractDir.path]) == 0 else {
            throw NSError(domain: "ProntoUpdater", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Failed to extract update archive."
            ])
        }

        var candidateApp = extractDir.appendingPathComponent("Pronto.app")
        if !fm.fileExists(atPath: candidateApp.path),
           let subpaths = try? fm.subpathsOfDirectory(atPath: extractDir.path),
           let match = subpaths.first(where: { $0.hasSuffix("Pronto.app") }) {
            candidateApp = extractDir.appendingPathComponent(match)
        }
        guard fm.fileExists(atPath: candidateApp.path) else {
            throw NSError(domain: "ProntoUpdater", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "The update archive did not contain Pronto.app."
            ])
        }

        // Strict code signature + bundle ID verification
        guard runTool("/usr/bin/codesign", ["--verify", "--deep", "--strict", candidateApp.path]) == 0 else {
            throw NSError(domain: "ProntoUpdater", code: 4, userInfo: [
                NSLocalizedDescriptionKey: "The downloaded application failed strict code signature verification."
            ])
        }
        let expectedBundleID = Bundle.main.bundleIdentifier ?? "com.jojoyboy.Pronto"
        let newBundleID = Bundle(path: candidateApp.path)?.bundleIdentifier
        guard newBundleID == expectedBundleID else {
            throw NSError(domain: "ProntoUpdater", code: 5, userInfo: [
                NSLocalizedDescriptionKey: "Bundle identifier mismatch (\(newBundleID ?? "unknown") != \(expectedBundleID))."
            ])
        }

        let currentPath = Bundle.main.bundlePath
        let targetPath = currentPath.hasPrefix("/Applications") ? currentPath : "/Applications/Pronto.app"
        let backupPath = targetPath + ".backup"

        try? fm.removeItem(atPath: backupPath)
        let hadExisting = fm.fileExists(atPath: targetPath)
        var replaced = false

        do {
            if hadExisting {
                try fm.moveItem(atPath: targetPath, toPath: backupPath)
            }
            if runTool("/usr/bin/ditto", [candidateApp.path, targetPath]) == 0,
               fm.isExecutableFile(atPath: targetPath + "/Contents/MacOS/Pronto") {
                replaced = true
                try? fm.removeItem(atPath: backupPath)
            } else {
                try? fm.removeItem(atPath: targetPath)
                if hadExisting && fm.fileExists(atPath: backupPath) {
                    try? fm.moveItem(atPath: backupPath, toPath: targetPath)
                }
            }
        } catch {
            // Fall back to AppleScript admin elevation if /Applications requires privileges
            let esc: (String) -> String = { $0.replacingOccurrences(of: "'", with: "'\\''") }
            let shell = "rm -rf '\(esc(backupPath))' && mv '\(esc(targetPath))' '\(esc(backupPath))' && ( /usr/bin/ditto '\(esc(candidateApp.path))' '\(esc(targetPath))' && rm -rf '\(esc(backupPath))' || ( rm -rf '\(esc(targetPath))'; mv '\(esc(backupPath))' '\(esc(targetPath))'; exit 1 ) )"
            let asEsc = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            if runTool("/usr/bin/osascript", ["-e", "do shell script \"\(asEsc)\" with administrator privileges"]) == 0,
               fm.isExecutableFile(atPath: targetPath + "/Contents/MacOS/Pronto") {
                replaced = true
            }
        }

        guard replaced else {
            throw NSError(domain: "ProntoUpdater", code: 6, userInfo: [
                NSLocalizedDescriptionKey: "Could not replace \(targetPath). Your existing version was preserved."
            ])
        }

        _ = runTool("/usr/bin/xattr", ["-dr", "com.apple.quarantine", targetPath])
        try? fm.removeItem(at: zipPath)
        try? fm.removeItem(at: extractDir)

        hideProgress()
        // Launch new instance then terminate current
        _ = runTool("/usr/bin/open", ["-n", targetPath])
        NSApp.terminate(nil)
    }

    @discardableResult
    private func runTool(_ path: String, _ args: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }

    private func showInfoAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
