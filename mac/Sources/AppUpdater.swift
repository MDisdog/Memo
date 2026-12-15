import AppKit
import CryptoKit
import Foundation
import SwiftUI

// MARK: - Version & Manifest Models

struct AppVersion: Equatable, Sendable {
    let shortVersion: String
    let buildNumber: Int
    let commitSHA: String?

    var displayString: String {
        if buildNumber > 0 {
            return "v\(shortVersion) (build \(buildNumber))"
        }
        return "v\(shortVersion)"
    }

    static func current(bundle: Bundle = .main) -> AppVersion {
        let short = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0"
        let buildRaw = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "0"
        let build = Int(buildRaw.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let sha = (bundle.object(forInfoDictionaryKey: "MemoCommitSHA") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return AppVersion(
            shortVersion: short.trimmingCharacters(in: .whitespacesAndNewlines),
            buildNumber: build,
            commitSHA: (sha?.isEmpty == false) ? sha : nil
        )
    }

    func isOlder(than other: AppVersion) -> Bool {
        if buildNumber > 0 && other.buildNumber > 0 && buildNumber != other.buildNumber {
            return buildNumber < other.buildNumber
        }
        return Self.compareShortVersions(shortVersion, other.shortVersion) == .orderedAscending
    }

    static func parseTag(_ tag: String) -> AppVersion {
        var cleaned = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let range = cleaned.range(of: "-b", options: .backwards) {
            let versionPart = String(cleaned[..<range.lowerBound])
            let buildPart = String(cleaned[range.upperBound...])
            if !versionPart.isEmpty, let build = Int(buildPart) {
                return AppVersion(shortVersion: versionPart, buildNumber: build, commitSHA: nil)
            }
        }
        return AppVersion(shortVersion: cleaned.isEmpty ? "0" : cleaned, buildNumber: 0, commitSHA: nil)
    }

    private static func compareShortVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let leftParts = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let rightParts = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(leftParts.count, rightParts.count)
        for idx in 0..<count {
            let l = idx < leftParts.count ? leftParts[idx] : 0
            let r = idx < rightParts.count ? rightParts[idx] : 0
            if l < r { return .orderedAscending }
            if l > r { return .orderedDescending }
        }
        return .orderedSame
    }
}

struct UpdateManifest: Codable, Equatable, Sendable {
    let shortVersion: String
    let buildNumber: Int
    let commitSHA: String?
    let assetName: String
    let sha256: String
    let publishedAt: String?
    let notes: String?
}

struct GitHubRelease: Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let browserDownloadURL: URL
        let size: Int?

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
        }
    }

    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: URL
    let publishedAt: String?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case publishedAt = "published_at"
        case assets
    }
}

struct AvailableUpdate: Equatable, Sendable {
    let version: AppVersion
    let downloadURL: URL
    let releasePageURL: URL
    let sha256: String?
    let notes: String
    let publishedAt: String?
}

enum UpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case available(AvailableUpdate)
    case downloading(AvailableUpdate, progress: Double?)
    case installing(AvailableUpdate)
    case failed(String)
}

// MARK: - Pure Updater Logic

enum AppUpdaterLogic {
    static func selectAssets(
        from release: GitHubRelease,
        arch: String = "arm64"
    ) -> (zipAsset: GitHubRelease.Asset?, manifestAsset: GitHubRelease.Asset?) {
        let preferredName = "Memo-macos-\(arch).zip"
        let zipAsset = release.assets.first(where: { $0.name == preferredName })
            ?? release.assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })
        let manifestAsset = release.assets.first(where: { $0.name == "update-manifest.json" })
        return (zipAsset, manifestAsset)
    }

    static func resolveAvailableUpdate(
        release: GitHubRelease,
        manifest: UpdateManifest?,
        current: AppVersion,
        arch: String = "arm64"
    ) -> AvailableUpdate? {
        let (fallbackZip, _) = selectAssets(from: release, arch: arch)
        let selectedZip: GitHubRelease.Asset?
        if let manifest,
           let matched = release.assets.first(where: { $0.name == manifest.assetName }) {
            selectedZip = matched
        } else {
            selectedZip = fallbackZip
        }
        guard let zipAsset = selectedZip else { return nil }

        let candidateVersion: AppVersion
        if let manifest {
            candidateVersion = AppVersion(
                shortVersion: manifest.shortVersion,
                buildNumber: manifest.buildNumber,
                commitSHA: manifest.commitSHA
            )
        } else {
            candidateVersion = AppVersion.parseTag(release.tagName)
        }

        guard current.isOlder(than: candidateVersion) else {
            return nil
        }

        let notesText = [manifest?.notes, release.body]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""

        return AvailableUpdate(
            version: candidateVersion,
            downloadURL: zipAsset.browserDownloadURL,
            releasePageURL: release.htmlURL,
            sha256: manifest?.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            notes: notesText,
            publishedAt: manifest?.publishedAt ?? release.publishedAt
        )
    }

    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func verifySHA256(fileURL: URL, expectedHex: String) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 256) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return actual.lowercased() == expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func posixQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func buildInstallScript(
        oldPID: Int32,
        stagedAppPath: String,
        targetAppPath: String,
        tempRootPath: String
    ) -> String {
        let backupPath = targetAppPath + ".backup-\(UUID().uuidString)"
        let qStaged = posixQuoted(stagedAppPath)
        let qTarget = posixQuoted(targetAppPath)
        let qBackup = posixQuoted(backupPath)
        let qTempRoot = posixQuoted(tempRootPath)

        return """
        #!/bin/sh
        set -eu

        OLD_PID=\(oldPID)
        STAGED=\(qStaged)
        TARGET=\(qTarget)
        BACKUP=\(qBackup)
        TEMP_ROOT=\(qTempRoot)

        # Wait up to 15 seconds for the running Memo process to exit cleanly.
        WAIT_COUNT=0
        while kill -0 "$OLD_PID" 2>/dev/null; do
          WAIT_COUNT=$((WAIT_COUNT + 1))
          if [ "$WAIT_COUNT" -ge 150 ]; then
            break
          fi
          sleep 0.1
        done

        if [ -e "$TARGET" ]; then
          mv "$TARGET" "$BACKUP"
        fi

        if ! mv "$STAGED" "$TARGET"; then
          if [ -e "$BACKUP" ] && [ ! -e "$TARGET" ]; then
            mv "$BACKUP" "$TARGET" || true
          fi
          exit 1
        fi

        xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
        rm -rf "$BACKUP" "$TEMP_ROOT" "$0" 2>/dev/null || true
        open "$TARGET"
        """
    }
}

// MARK: - App Updater Coordinator

@MainActor
final class AppUpdater: ObservableObject {
    static let autoCheckDefaultsKey = "MemoAutoCheckUpdates"
    private static let checkInterval: TimeInterval = 30 * 60
    private static let activeThrottleInterval: TimeInterval = 15 * 60

    let repo: String
    let currentVersion: AppVersion

    @Published var status: UpdateStatus = .idle
    @Published var isShowingSheet = false
    @Published var isBannerDismissed = false
    @Published var autoCheckEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckEnabled, forKey: Self.autoCheckDefaultsKey)
            if autoCheckEnabled {
                schedulePeriodicChecks()
            } else {
                stopPeriodicTimers()
            }
        }
    }

    private var initialCheckTask: Task<Void, Never>?
    private var periodicTimer: Timer?
    private var activeObserver: NSObjectProtocol?
    private var activeTask: Task<Void, Never>?
    private var lastCheckDate: Date?
    private var dismissedVersion: AppVersion?

    init(bundle: Bundle = .main) {
        let configuredRepo = (bundle.object(forInfoDictionaryKey: "MemoGitHubRepo") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.repo = (configuredRepo?.isEmpty == false) ? configuredRepo! : "MDisdog/Memo"
        self.currentVersion = AppVersion.current(bundle: bundle)

        if UserDefaults.standard.object(forKey: Self.autoCheckDefaultsKey) == nil {
            self.autoCheckEnabled = true
        } else {
            self.autoCheckEnabled = UserDefaults.standard.bool(forKey: Self.autoCheckDefaultsKey)
        }
    }

    var availableUpdate: AvailableUpdate? {
        switch status {
        case .available(let update), .downloading(let update, _), .installing(let update):
            return update
        default:
            return nil
        }
    }

    var isBusy: Bool {
        switch status {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    var releasesPageURL: URL {
        URL(string: "https://github.com/\(repo)/releases")!
    }

    func startBackgroundChecks() {
        stopBackgroundChecks()
        guard autoCheckEnabled else { return }

        initialCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.checkForUpdates(userInitiated: false)
        }
        schedulePeriodicChecks()

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.autoCheckEnabled else { return }
                let now = Date()
                if let last = self.lastCheckDate, now.timeIntervalSince(last) < Self.activeThrottleInterval {
                    return
                }
                self.checkForUpdates(userInitiated: false)
            }
        }
    }

    func stopBackgroundChecks() {
        initialCheckTask?.cancel()
        initialCheckTask = nil
        stopPeriodicTimers()
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
            self.activeObserver = nil
        }
    }

    private func schedulePeriodicChecks() {
        stopPeriodicTimers()
        guard autoCheckEnabled else { return }
        periodicTimer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.autoCheckEnabled else { return }
                self.checkForUpdates(userInitiated: false)
            }
        }
    }

    private func stopPeriodicTimers() {
        periodicTimer?.invalidate()
        periodicTimer = nil
    }

    func dismissBanner() {
        if let update = availableUpdate {
            dismissedVersion = update.version
        }
        isBannerDismissed = true
    }

    func checkForUpdates(userInitiated: Bool) {
        if userInitiated {
            isShowingSheet = true
            isBannerDismissed = false
        }
        guard !isBusy else { return }

        activeTask?.cancel()
        status = .checking
        lastCheckDate = Date()

        let repoSlug = repo
        let current = currentVersion
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let (release, manifest) = try await self.fetchLatestRelease(repo: repoSlug, current: current)
                guard !Task.isCancelled else { return }

                if let update = AppUpdaterLogic.resolveAvailableUpdate(
                    release: release,
                    manifest: manifest,
                    current: current,
                    arch: Self.currentArch
                ) {
                    if self.dismissedVersion != update.version || userInitiated {
                        self.isBannerDismissed = false
                    }
                    self.status = .available(update)
                } else {
                    self.status = .upToDate(checkedAt: Date())
                }
            } catch UpdaterError.noReleasesPublished {
                if userInitiated {
                    self.status = .failed("No releases published on GitHub yet.")
                } else {
                    self.status = .idle
                }
            } catch {
                guard !Task.isCancelled else { return }
                if userInitiated {
                    self.status = .failed(error.localizedDescription)
                } else {
                    // Keep silent background errors non-disruptive.
                    self.status = .idle
                }
            }
        }
    }

    func installUpdate(_ update: AvailableUpdate) {
        guard !isBusy || matchesAvailable(update) else { return }
        switch status {
        case .downloading, .installing, .checking:
            return
        default:
            break
        }

        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else {
            status = .failed("Self-update is only supported when running from Memo.app.")
            isShowingSheet = true
            return
        }

        let parentDir = bundleURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            status = .failed("Memo does not have write permission to \(parentDir.path). Download the latest release from GitHub instead.")
            isShowingSheet = true
            return
        }

        activeTask?.cancel()
        status = .downloading(update, progress: nil)

        activeTask = Task { [weak self] in
            guard let self else { return }
            let tempRoot = FileManager.default.temporaryDirectory
                .appendingPathComponent("memo-update-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

                let (downloadedTempURL, response) = try await URLSession.shared.download(from: update.downloadURL)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw UpdaterError.httpStatus(http.statusCode)
                }

                let zipURL = tempRoot.appendingPathComponent("Memo-update.zip")
                if FileManager.default.fileExists(atPath: zipURL.path) {
                    try FileManager.default.removeItem(at: zipURL)
                }
                try FileManager.default.moveItem(at: downloadedTempURL, to: zipURL)

                if let expectedSHA = update.sha256, !expectedSHA.isEmpty {
                    let valid = try AppUpdaterLogic.verifySHA256(fileURL: zipURL, expectedHex: expectedSHA)
                    guard valid else {
                        throw UpdaterError.checksumMismatch
                    }
                }

                self.status = .installing(update)

                let extractDir = tempRoot.appendingPathComponent("extracted", isDirectory: true)
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

                try await Self.runProcess(
                    executable: "/usr/bin/ditto",
                    arguments: ["-xk", zipURL.path, extractDir.path]
                )

                let stagedAppURL = try Self.locateAppBundle(in: extractDir)
                let executableURL = stagedAppURL.appendingPathComponent("Contents/MacOS/Memo")
                guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
                    throw UpdaterError.invalidBundle("Downloaded app bundle is missing the Memo executable.")
                }

                try await Self.runProcess(
                    executable: "/usr/bin/codesign",
                    arguments: ["--verify", "--strict", stagedAppURL.path]
                )

                let scriptContent = AppUpdaterLogic.buildInstallScript(
                    oldPID: ProcessInfo.processInfo.processIdentifier,
                    stagedAppPath: stagedAppURL.path,
                    targetAppPath: bundleURL.path,
                    tempRootPath: tempRoot.path
                )

                let scriptURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("memo-self-update-\(UUID().uuidString).sh")
                try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

                let launcher = Process()
                launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
                launcher.arguments = [scriptURL.path]
                launcher.standardInput = FileHandle.nullDevice
                launcher.standardOutput = FileHandle.nullDevice
                launcher.standardError = FileHandle.nullDevice
                try launcher.run()

                NSApp.terminate(nil)
            } catch {
                try? FileManager.default.removeItem(at: tempRoot)
                self.status = .failed(error.localizedDescription)
                self.isShowingSheet = true
            }
        }
    }

    private func matchesAvailable(_ update: AvailableUpdate) -> Bool {
        availableUpdate == update
    }

    private nonisolated func fetchLatestRelease(
        repo: String,
        current: AppVersion
    ) async throws -> (GitHubRelease, UpdateManifest?) {
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Memo-macOS/\(current.shortVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdaterError.invalidResponse
        }
        if http.statusCode == 404 {
            throw UpdaterError.noReleasesPublished
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UpdaterError.httpStatus(http.statusCode)
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        let (_, manifestAsset) = AppUpdaterLogic.selectAssets(from: release, arch: Self.currentArch)

        var manifest: UpdateManifest?
        if let manifestAsset {
            var manifestRequest = URLRequest(url: manifestAsset.browserDownloadURL)
            manifestRequest.cachePolicy = .reloadIgnoringLocalCacheData
            manifestRequest.timeoutInterval = 15
            manifestRequest.setValue("Memo-macOS/\(current.shortVersion)", forHTTPHeaderField: "User-Agent")
            if let (manifestData, manifestResponse) = try? await URLSession.shared.data(for: manifestRequest),
               let manifestHTTP = manifestResponse as? HTTPURLResponse,
               (200..<300).contains(manifestHTTP.statusCode) {
                manifest = try? JSONDecoder().decode(UpdateManifest.self, from: manifestData)
            }
        }

        return (release, manifest)
    }

    private nonisolated static var currentArch: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "arm64"
        #endif
    }

    private nonisolated static func locateAppBundle(in extractDir: URL) throws -> URL {
        let direct = extractDir.appendingPathComponent("Memo.app")
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }
        let items = try FileManager.default.contentsOfDirectory(
            at: extractDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        if let firstApp = items.first(where: { $0.pathExtension == "app" }) {
            return firstApp
        }
        throw UpdaterError.invalidBundle("Archive did not contain Memo.app.")
    }

    private nonisolated static func runProcess(executable: String, arguments: [String]) async throws {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let stderrPipe = Pipe()
            process.standardError = stderrPipe
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let errText = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Exit code \(process.terminationStatus)"
                throw UpdaterError.commandFailed(errText)
            }
        }.value
    }

    enum UpdaterError: LocalizedError {
        case noReleasesPublished
        case invalidResponse
        case httpStatus(Int)
        case checksumMismatch
        case invalidBundle(String)
        case commandFailed(String)

        var errorDescription: String? {
            switch self {
            case .noReleasesPublished:
                return "No releases published on GitHub yet."
            case .invalidResponse:
                return "Received an invalid response from GitHub."
            case .httpStatus(let code):
                return "GitHub returned HTTP \(code)."
            case .checksumMismatch:
                return "Downloaded archive failed SHA-256 verification."
            case .invalidBundle(let detail):
                return detail
            case .commandFailed(let detail):
                return "Update preparation failed: \(detail)"
            }
        }
    }
}

// MARK: - Update Sheet View

struct AppUpdateSheet: View {
    @ObservedObject var updater: AppUpdater
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            Divider()
            statusSection
            Toggle("Automatically check for updates", isOn: $updater.autoCheckEnabled)
                .toggleStyle(.checkbox)
            Divider()
            footer
        }
        .padding(22)
        .frame(width: 460)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 34))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Memo Software Update")
                    .font(.title3.weight(.semibold))
                HStack(spacing: 6) {
                    Text("Installed: \(updater.currentVersion.displayString)")
                    if let sha = updater.currentVersion.commitSHA {
                        Text("· \(sha)")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        switch updater.status {
        case .idle:
            Label("Ready to check \(updater.repo) for updates.", systemImage: "icloud")
                .foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking GitHub Releases for \(updater.repo)…")
                    .foregroundStyle(.secondary)
            }
        case .upToDate(let checkedAt):
            VStack(alignment: .leading, spacing: 4) {
                Label("Memo is up to date.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Last checked \(checkedAt.formatted(date: .omitted, time: .shortened)).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .available(let update):
            updateCard(update: update, busyMessage: nil)
        case .downloading(let update, _):
            updateCard(update: update, busyMessage: "Downloading update from GitHub…")
        case .installing(let update):
            updateCard(update: update, busyMessage: "Verifying & preparing relaunch…")
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label("Update check could not finish", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private func updateCard(update: AvailableUpdate, busyMessage: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Memo \(update.version.displayString) is available", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                if let sha = update.version.commitSHA {
                    Text(sha)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            if !update.notes.isEmpty {
                ScrollView {
                    Text(update.notes)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 130)
                .padding(10)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            }

            if let busyMessage {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(busyMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Releases Page") {
                openURL(updater.availableUpdate?.releasePageURL ?? updater.releasesPageURL)
            }
            Spacer()
            Button("Check Now") {
                updater.checkForUpdates(userInitiated: true)
            }
            .disabled(updater.isBusy)

            if let update = updater.availableUpdate {
                Button("Update & Relaunch") {
                    updater.installUpdate(update)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(updater.isBusy)
            } else {
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}
