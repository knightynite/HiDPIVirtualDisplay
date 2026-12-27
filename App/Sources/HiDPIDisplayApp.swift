// G9 Helper
// HiDPI scaling utility for Samsung Odyssey G9 and large monitors
// Created by AL in Dallas

import SwiftUI
import AppKit
import CoreGraphics
import Security

func debugLog(_ message: String) {
    let message = shortSerials(message)
    NSLog("HiDPI: %@", message)
    // Also write to a file for easier debugging
    let logFile = "/tmp/g9helper.log"
    let timestamp = ISO8601DateFormatter().string(from: Date())
    let line = "[\(timestamp)] \(message)\n"
    if let data = line.data(using: .utf8) {
        if FileManager.default.fileExists(atPath: logFile) {
            if let handle = FileHandle(forWritingAtPath: logFile) {
                // The older calls raise an exception when the write fails
                // (a full disk), and that stops the app.
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            }
        } else {
            FileManager.default.createFile(atPath: logFile, contents: data)
        }
    }
}

/// Users post the log in public, and a serial number belongs to one monitor. In
/// each display name in `text` (vendor_model_serial) this keeps only the last
/// three digits of the serial number: 19501_29814_…123. A display without a
/// serial number stays 19501_29814_0. debugLog() sends every line through this,
/// so write a display there as displayFingerprint() does. The saved settings
/// keep the full number.
func shortSerials(_ text: String) -> String {
    text.replacingOccurrences(of: "([0-9]+_[0-9]+_)[0-9]+([0-9]{3})", with: "$1…$2", options: .regularExpression)
}

// MARK: - Launch Agent Manager

class LaunchAgentManager {
    static let shared = LaunchAgentManager()

    private let plistName = "com.hidpi.g9helper.plist"

    private var plistPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/Library/LaunchAgents/\(plistName)"
    }

    var isInstalled: Bool {
        FileManager.default.fileExists(atPath: plistPath)
    }

    /// Install the launch agent plist. The plist is written with RunAtLoad
    /// for next-login startup, but we skip `launchctl load` while the app
    /// is already running to avoid spawning a duplicate instance.
    func install() -> Bool {
        // Create LaunchAgents directory if needed
        let dir = (plistPath as NSString).deletingLastPathComponent
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        } catch {
            debugLog("Failed to create LaunchAgents directory: \(error)")
            return false
        }

        // Use the installed app's executable path (not the running one, in case we're in a build dir)
        let execPath = "/Applications/G9 Helper.app/Contents/MacOS/HiDPIDisplay"
        guard FileManager.default.fileExists(atPath: execPath) else {
            // Writing a plist pointing at a missing binary would silently do
            // nothing at login; fail so the caller shows the install alert.
            debugLog("Launch agent install failed: app not found at /Applications/G9 Helper.app")
            return false
        }

        let plistContent = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key>
                <string>com.hidpi.g9helper</string>
                <key>ProgramArguments</key>
                <array>
                    <string>\(execPath)</string>
                </array>
                <key>RunAtLoad</key>
                <true/>
                <key>KeepAlive</key>
                <dict>
                    <key>SuccessfulExit</key>
                    <false/>
                    <key>Crashed</key>
                    <true/>
                </dict>
                <key>ThrottleInterval</key>
                <integer>2</integer>
                <key>StandardOutPath</key>
                <string>/tmp/g9helper.log</string>
                <key>StandardErrorPath</key>
                <string>/tmp/g9helper.log</string>
                <key>ProcessType</key>
                <string>Interactive</string>
                <key>AbandonProcessGroup</key>
                <true/>
            </dict>
            </plist>
            """

        do {
            try plistContent.write(toFile: plistPath, atomically: true, encoding: .utf8)
        } catch {
            debugLog("Failed to write launch agent plist: \(error)")
            return false
        }

        // Don't call `launchctl load` here — RunAtLoad would immediately
        // spawn a second instance while we're already running. The plist
        // is in place and launchd will pick it up on next login. The
        // KeepAlive/Crashed setting will also work after the next reboot.
        debugLog("Launch agent plist installed (will activate on next login)")
        return true
    }

    /// Remove the launch agent plist. There is no `launchctl unload` here: when
    /// launchd started this app, this process is the job, and an unload ends it
    /// before the file is gone. The setting then stayed on. Without the file,
    /// launchd forgets the job at the next login. Until then the job stays
    /// loaded, and launchd still starts the app again after the exit in
    /// relaunchApp(). A quit ends the app for good, as before.
    func uninstall() -> Bool {
        do {
            try FileManager.default.removeItem(atPath: plistPath)
            debugLog("Launch agent uninstalled")
            return true
        } catch {
            debugLog("Failed to remove launch agent plist: \(error)")
            return false
        }
    }
}

// MARK: - Custom Scale Window

class CustomScaleWindowController {
    private var window: NSWindow?
    private var slider: NSSlider?
    private var scaleValueLabel: NSTextField?
    private var resolutionLabel: NSTextField?
    private var nativeWidth: UInt32 = 0
    private var nativeHeight: UInt32 = 0
    private var ppi: UInt32 = 140
    private var applyCallback: ((PresetConfig) -> Void)?

    static let shared = CustomScaleWindowController()

    func show(nativeWidth: UInt32, nativeHeight: UInt32, ppi: UInt32, onApply: @escaping (PresetConfig) -> Void) {
        self.nativeWidth = nativeWidth
        self.nativeHeight = nativeHeight
        self.ppi = ppi
        self.applyCallback = onApply

        DispatchQueue.main.async { [weak self] in
            self?.createAndShowWindow()
        }
    }

    private func createAndShowWindow() {
        // Close any existing window
        window?.close()

        let windowRect = NSRect(x: 0, y: 0, width: 420, height: 180)
        let window = NSWindow(
            contentRect: windowRect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Custom Scale"
        window.level = .floating
        window.center()

        let contentView = NSView(frame: windowRect)

        // Native resolution label
        let titleLabel = NSTextField(labelWithString: "Native: \(nativeWidth)×\(nativeHeight)")
        titleLabel.frame = NSRect(x: 20, y: 145, width: 380, height: 20)
        titleLabel.font = NSFont.boldSystemFont(ofSize: 13)
        contentView.addSubview(titleLabel)

        // Scale factor row
        let scaleLabel = NSTextField(labelWithString: "Scale:")
        scaleLabel.frame = NSRect(x: 20, y: 108, width: 50, height: 20)
        scaleLabel.font = NSFont.systemFont(ofSize: 12)
        contentView.addSubview(scaleLabel)

        let slider = NSSlider(value: 1.4, minValue: 1.1, maxValue: 2.0, target: self, action: #selector(sliderChanged(_:)))
        slider.frame = NSRect(x: 75, y: 108, width: 260, height: 20)
        slider.isContinuous = true
        contentView.addSubview(slider)
        self.slider = slider

        let scaleValueLabel = NSTextField(labelWithString: "1.40x")
        scaleValueLabel.frame = NSRect(x: 345, y: 108, width: 55, height: 20)
        scaleValueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        contentView.addSubview(scaleValueLabel)
        self.scaleValueLabel = scaleValueLabel

        // Resolution preview
        let logicalW = UInt32(Double(nativeWidth) / 1.4)
        let logicalH = UInt32(Double(nativeHeight) / 1.4)
        let resLabel = NSTextField(labelWithString: "Resolution: \(logicalW)×\(logicalH) HiDPI")
        resLabel.frame = NSRect(x: 20, y: 75, width: 380, height: 20)
        resLabel.font = NSFont.systemFont(ofSize: 13)
        resLabel.textColor = NSColor.secondaryLabelColor
        contentView.addSubview(resLabel)
        self.resolutionLabel = resLabel

        // Apply button
        let applyButton = NSButton(title: "Apply", target: self, action: #selector(applyClicked(_:)))
        applyButton.frame = NSRect(x: 300, y: 20, width: 100, height: 32)
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"
        contentView.addSubview(applyButton)

        // Cancel button
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked(_:)))
        cancelButton.frame = NSRect(x: 190, y: 20, width: 100, height: 32)
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        contentView.addSubview(cancelButton)

        window.contentView = contentView
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    @objc func sliderChanged(_ sender: NSSlider) {
        let scale = (sender.doubleValue * 100).rounded() / 100
        let logicalW = UInt32(Double(nativeWidth) / scale)
        let logicalH = UInt32(Double(nativeHeight) / scale)

        scaleValueLabel?.stringValue = String(format: "%.2fx", scale)
        resolutionLabel?.stringValue = "Resolution: \(logicalW)×\(logicalH) HiDPI"
    }

    @objc func applyClicked(_ sender: NSButton) {
        guard let slider = slider else { return }
        let scale = (slider.doubleValue * 100).rounded() / 100

        let logicalW = UInt32(Double(nativeWidth) / scale)
        let logicalH = UInt32(Double(nativeHeight) / scale)

        let config = PresetConfig(
            name: "Custom-\(logicalW)x\(logicalH)",
            width: logicalW * 2,
            height: logicalH * 2,
            logicalWidth: logicalW,
            logicalHeight: logicalH,
            ppi: ppi,
            hiDPI: true
        )

        window?.close()
        window = nil
        applyCallback?(config)
    }

    @objc func cancelClicked(_ sender: NSButton) {
        window?.close()
        window = nil
    }
}

// MARK: - Status Window

class StatusWindowController {
    private var window: NSWindow?
    private var progressIndicator: NSProgressIndicator?
    private var statusLabel: NSTextField?

    static let shared = StatusWindowController()

    private init() {}

    private var windowsShown = 0

    func show(message: String) {
        windowsShown += 1
        DispatchQueue.main.async { [weak self] in
            self?.createAndShowWindow(message: message)
        }
    }

    func updateStatus(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.statusLabel?.stringValue = message
        }
    }

    func hide() {
        DispatchQueue.main.async { [weak self] in
            self?.window?.close()
            self?.window = nil
        }
    }

    /// Not the window of a later setup: that one closes its own.
    func hide(after seconds: Double) {
        let shown = windowsShown
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            if self?.windowsShown == shown { self?.hide() }
        }
    }

    private func createAndShowWindow(message: String) {
        // Close any window from a previous show() — otherwise it stays
        // floating on screen with no reference left to hide it
        window?.close()

        // Create window
        let windowRect = NSRect(x: 0, y: 0, width: 300, height: 120)
        let window = NSWindow(
            contentRect: windowRect,
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor.windowBackgroundColor
        window.level = .floating
        window.center()

        // Create content view
        let contentView = NSView(frame: windowRect)

        // App icon or display icon
        let iconView = NSImageView(frame: NSRect(x: 30, y: 45, width: 40, height: 40))
        if let icon = NSImage(systemSymbolName: "display", accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 32, weight: .medium)
            iconView.image = icon.withSymbolConfiguration(config)
            iconView.contentTintColor = NSColor.controlAccentColor
        }
        contentView.addSubview(iconView)

        // Progress indicator
        let progress = NSProgressIndicator(frame: NSRect(x: 85, y: 65, width: 20, height: 20))
        progress.style = .spinning
        progress.controlSize = .small
        progress.startAnimation(nil)
        contentView.addSubview(progress)
        self.progressIndicator = progress

        // Title label
        let titleLabel = NSTextField(labelWithString: "G9 Helper")
        titleLabel.frame = NSRect(x: 110, y: 60, width: 160, height: 24)
        titleLabel.font = NSFont.boldSystemFont(ofSize: 14)
        titleLabel.textColor = NSColor.labelColor
        contentView.addSubview(titleLabel)

        // Status label, with space for two lines
        let statusLabel = NSTextField(wrappingLabelWithString: message)
        statusLabel.isSelectable = false
        statusLabel.maximumNumberOfLines = 2
        statusLabel.frame = NSRect(x: 12, y: 8, width: 276, height: 34)
        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = NSColor.secondaryLabelColor
        statusLabel.alignment = .center
        contentView.addSubview(statusLabel)
        self.statusLabel = statusLabel

        window.contentView = contentView
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = window
    }
}

// MARK: - Auto Update Checker

class UpdateChecker {
    static let shared = UpdateChecker()

    private let repoOwner = "knightynite"
    private let repoName = "HiDPIVirtualDisplay"
    private let currentVersion: String
    private let kLastUpdateCheckKey = "lastUpdateCheck"
    private let kSkippedVersionKey = "skippedVersion"
    private let kAutoCheckUpdatesKey = "autoCheckUpdates"

    private init() {
        // Get current version from bundle
        currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        debugLog("UpdateChecker initialized, current version: \(currentVersion)")
    }

    // Check if auto-update is enabled (default: true)
    var autoCheckEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: kAutoCheckUpdatesKey) == nil {
                return true  // Default to enabled
            }
            return UserDefaults.standard.bool(forKey: kAutoCheckUpdatesKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: kAutoCheckUpdatesKey)
        }
    }

    // Check for updates (called on app launch)
    func checkForUpdatesInBackground() {
        guard autoCheckEnabled else {
            debugLog("Auto-update check disabled")
            return
        }

        // Don't check more than once per hour
        let lastCheck = UserDefaults.standard.double(forKey: kLastUpdateCheckKey)
        let hourAgo = Date().timeIntervalSince1970 - 3600
        if lastCheck > hourAgo {
            debugLog("Skipping update check - checked recently")
            return
        }

        DispatchQueue.global(qos: .background).async { [weak self] in
            self?.fetchLatestRelease { result in
                switch result {
                case .success(let release):
                    self?.handleReleaseInfo(release)
                case .failure(let error):
                    debugLog("Update check failed: \(error.localizedDescription)")
                }
            }
        }
    }

    // Manual check (from menu)
    func checkForUpdatesManually() {
        debugLog("Manual update check initiated")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.fetchLatestRelease { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let release):
                        self?.handleReleaseInfo(release, manual: true)
                    case .failure(let error):
                        self?.showError("Could not check for updates: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func fetchLatestRelease(completion: @escaping (Result<GitHubRelease, Error>) -> Void) {
        let urlString = "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest"
        guard let url = URL(string: urlString) else {
            completion(.failure(NSError(domain: "UpdateChecker", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])))
            return
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            if let problem = UpdateChecker.httpProblem(response) {
                completion(.failure(NSError(domain: "UpdateChecker", code: -3, userInfo: [NSLocalizedDescriptionKey: problem])))
                return
            }

            guard let data = data else {
                completion(.failure(NSError(domain: "UpdateChecker", code: -2, userInfo: [NSLocalizedDescriptionKey: "No data received"])))
                return
            }

            do {
                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                completion(.success(release))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    /// Returns nil for an answer with HTTP status 200. Otherwise returns a short
    /// reason for the user and the log. URLSession gives no error for another
    /// status, and an error page has a body too.
    static func httpProblem(_ response: URLResponse?) -> String? {
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            return "GitHub gave no HTTP answer. Try again later."
        }
        switch status {
        case 200:
            return nil
        case 403, 429:
            return "GitHub answered with HTTP status \(status). This can be its limit for requests from one network. Try again in an hour."
        default:
            return "GitHub answered with HTTP status \(status). Try again later."
        }
    }

    private func handleReleaseInfo(_ release: GitHubRelease, manual: Bool = false) {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: kLastUpdateCheckKey)

        let latestVersion = release.tagName.replacingOccurrences(of: "v", with: "")
        debugLog("Latest version: \(latestVersion), current: \(currentVersion)")

        if isNewerVersion(latestVersion, than: currentVersion) {
            // Check if user skipped this version
            let skippedVersion = UserDefaults.standard.string(forKey: kSkippedVersionKey)
            if !manual && skippedVersion == latestVersion {
                debugLog("User previously skipped version \(latestVersion)")
                return
            }

            DispatchQueue.main.async { [weak self] in
                self?.showUpdateAlert(release: release, latestVersion: latestVersion)
            }
        } else if manual {
            DispatchQueue.main.async { [weak self] in
                self?.showUpToDateAlert()
            }
        }
    }

    private func isNewerVersion(_ new: String, than current: String) -> Bool {
        let newParts = new.split(separator: ".").compactMap { Int($0) }
        let currentParts = current.split(separator: ".").compactMap { Int($0) }

        for i in 0..<max(newParts.count, currentParts.count) {
            let newPart = i < newParts.count ? newParts[i] : 0
            let currentPart = i < currentParts.count ? currentParts[i] : 0

            if newPart > currentPart { return true }
            if newPart < currentPart { return false }
        }
        return false
    }

    private func showUpdateAlert(release: GitHubRelease, latestVersion: String) {
        let alert = NSAlert()
        alert.messageText = "Update Available"
        alert.informativeText = "G9 Helper \(latestVersion) is available (you have \(currentVersion)).\n\n\(release.name ?? "")\n\nWould you like to download it? To install it, you quit G9 Helper and then choose your preset again."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")

        present(alert) { [self] response in
            switch response {
            case .alertFirstButtonReturn:
                downloadUpdate(release: release)
            case .alertThirdButtonReturn:
                UserDefaults.standard.set(latestVersion, forKey: kSkippedVersionKey)
                debugLog("User skipped version \(latestVersion)")
            default:
                break
            }
        }
    }

    /// Show an alert from a block of the run loop, not from a block of the main
    /// dispatch queue. That queue starts no other block while one runs, so an
    /// alert in such a block stopped it until the user answered. The saved
    /// preset comes back through the main queue and had to wait too.
    private func present(_ alert: NSAlert, then: @escaping (NSApplication.ModalResponse) -> Void = { _ in }) {
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) {
            then(alert.runModal())
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    private func showUpToDateAlert() {
        let alert = NSAlert()
        alert.messageText = "You're Up to Date"
        alert.informativeText = "G9 Helper \(currentVersion) is the latest version."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        present(alert)
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Update Check Failed"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        present(alert)
    }

    private func downloadUpdate(release: GitHubRelease) {
        // Find the DMG asset. The name can end in .dmg or in .DMG.
        guard let dmgAsset = release.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") }) else {
            debugLog("No DMG found in release")
            // Fallback to opening release page
            if let url = URL(string: release.htmlUrl) {
                NSWorkspace.shared.open(url)
            }
            return
        }

        debugLog("Downloading: \(dmgAsset.browserDownloadUrl)")

        // Show download progress
        StatusWindowController.shared.show(message: "Downloading update...")

        // Only fetch from GitHub over HTTPS. The release JSON is data from the
        // network, so the asset URL it carries is not trusted on its own.
        guard let url = URL(string: dmgAsset.browserDownloadUrl),
              url.scheme == "https",
              let host = url.host,
              host == "github.com" || host == "objects.githubusercontent.com" else {
            StatusWindowController.shared.hide()
            debugLog("Update rejected: asset URL is not a GitHub HTTPS URL: \(dmgAsset.browserDownloadUrl)")
            showError("The update's download link does not point at GitHub, so it was not downloaded.")
            return
        }

        let releasesPage = "github.com/\(repoOwner)/\(repoName)/releases"
        let downloadTask = URLSession.shared.downloadTask(with: url) { [weak self] tempURL, response, error in
            // The file work is done here and not in a block of the main queue:
            // URLSession can delete its file as soon as this handler returns.
            // On macOS 27.2 the file was gone in less than 2 ms, except while a
            // connection was open that the same download had opened. With such a
            // block, a first download was often saved and the next one was lost.
            func fail(_ message: String) {
                DispatchQueue.main.async { self?.showError(message) }
            }
            StatusWindowController.shared.hide()

            if let error = error {
                fail("Download failed: \(error.localizedDescription)")
                return
            }

            if let problem = UpdateChecker.httpProblem(response) {
                debugLog("Download failed: \(problem)")
                fail("Download failed: \(problem)")
                return
            }

            guard let tempURL = tempURL else {
                fail("Download failed: No file received")
                return
            }

            // Refuse to open anything that is not signed by the release
            // certificate. A compromised release or a redirected
            // download then fails closed instead of reaching the user.
            // The app does not open the releases page here, because the page
            // offers the same file.
            if let problem = UpdateChecker.signatureProblem(at: tempURL) {
                debugLog("Update rejected: \(problem)")
                try? FileManager.default.removeItem(at: tempURL)
                fail("The downloaded file is not signed by the G9 Helper release certificate (\(problem)). It was deleted and not opened. Try again later. You can open the releases page yourself (\(releasesPage)), but it can have the same file.")
                return
            }

            // Move to the Downloads folder. What has this name there stays, and the update gets a number.
            let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
            let name = dmgAsset.name as NSString
            var destURL = downloadsURL.appendingPathComponent(dmgAsset.name)
            var number = 2
            while (try? FileManager.default.attributesOfItem(atPath: destURL.path)) != nil {   // also a dead link
                destURL = downloadsURL.appendingPathComponent("\(name.deletingPathExtension) \(number).\(name.pathExtension)")
                number += 1
            }

            do {
                try FileManager.default.moveItem(at: tempURL, to: destURL)
            } catch {
                fail("Could not save update: \(error.localizedDescription)")
                return
            }
            debugLog("Downloaded to the Downloads folder: \(destURL.lastPathComponent)")

            DispatchQueue.main.async {
                // Open the DMG
                NSWorkspace.shared.open(destURL)

                // Show instructions
                self?.showInstallInstructions()
            }
        }
        downloadTask.resume()
    }

    /// Team ID on every G9 Helper release signature. A fork that signs with
    /// its own Developer ID changes this constant and ships its own releases.
    static let releaseTeamID = "D76ZAFG74A"

    /// Returns nil when the file at `url` carries a valid Developer ID
    /// signature from `releaseTeamID`. Otherwise returns a short reason.
    /// Works on the DMG itself, which create-dmg.sh signs before notarizing.
    static func signatureProblem(at url: URL) -> String? {
        var staticCode: SecStaticCode?
        let created = SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode)
        guard created == errSecSuccess, let code = staticCode else {
            return "no code signature, status \(created)"
        }
        // The two fields stand for Apple's Developer ID authority and for a
        // Developer ID Application certificate. The team alone also fits the
        // team's development certificates.
        let text = """
            anchor apple generic \
            and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
            and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
            and certificate leaf[subject.OU] = "\(releaseTeamID)"
            """ as CFString
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text, [], &requirement) == errSecSuccess,
              let req = requirement else {
            return "could not build the signature requirement"
        }
        let checked = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), req)
        return checked == errSecSuccess ? nil : "signature check failed, status \(checked)"
    }

    private func showInstallInstructions() {
        let alert = NSAlert()
        alert.messageText = "Update Downloaded"
        // Quit comes first: the new version closes itself while the old one
        // runs. A Quit also clears the active preset. The menu items are grey
        // while this message is open, so OK comes before Quit.
        alert.informativeText = "The update is downloaded and open in the Finder.\n\n1. Click OK, then choose Quit in the G9 Helper menu.\n2. Drag the new G9 Helper to Applications and replace the old one.\n3. Open G9 Helper and choose your preset again."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        present(alert)
    }
}

// GitHub API Response Models
struct GitHubRelease: Codable {
    let tagName: String
    let name: String?
    let htmlUrl: String
    let assets: [GitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlUrl = "html_url"
        case assets
    }
}

struct GitHubAsset: Codable {
    let name: String
    let browserDownloadUrl: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadUrl = "browser_download_url"
    }
}

@main
struct HiDPIDisplayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var quitsFromMenu = false       // Quit in the menu ends the preset. Each other end of the app keeps it
    private var currentPresetName = ""
    private var isActive = false
    private var currentVirtualID: CGDirectDisplayID = 0
    private var targetExternalDisplayID: CGDirectDisplayID = 0  // Track which external display we're mirroring to
    // Captured at mirror time, while the panel is still online and its mode
    // list is readable. Both are unreadable once the deep mirror takes the
    // target offline, so they must be remembered rather than re-queried.
    private var boundPanelHasAdaptiveSync = false
    private var boundPanelPinRate: Double = 0
    // Panel native size, captured for the same reason. Feeds the Monitor menu.
    private var boundPanelNativeWidth = 0
    private var boundPanelNativeHeight = 0
    private let monitorMenu = MonitorMenuController()
    private weak var monitorControlsItem: NSMenuItem?
    private weak var otherAppItem: NSMenuItem?
    private weak var endWaitItem: NSMenuItem?
    private weak var idleStatusItem: NSMenuItem?      // the first row without a preset
    var presetWaits = false, looksWithoutMonitor = 0   // for the end of another app, or for the wake. See restoreLater()

    // State persistence keys
    private let kLastPresetKey = "lastActivePreset"
    private let kWasCrashKey = "wasRunningWhenCrashed"
    private let kAutoRestoreKey = "autoRestoreOnCrash"
    private let kAutoApplyOnConnectKey = "autoApplyOnConnect"
    private let kRefreshRateKey = "customRefreshRate"  // 0.0 = auto-detect
    /// Set when a preset was applied as one of the panel's own modes.
    var panelOwnModeNote: (display: CGDirectDisplayID, pointWidth: Int, pointHeight: Int, pixelWidth: Int, title: String)?
    private let kKeepHDREnabledKey = "keepHDREnabledBeta"  // Beta: keep HDR on the mirror target
    private let kStreamBetaKey = "streamInsteadOfMirrorBeta"  // Experimental: show the virtual display with a screen stream, no mirror
    /// True while the stream, not a mirror, puts the virtual display on the panel.
    private var streamActive = false
    /// The stream ended while the screens were asleep, and the mirror waits for
    /// the wake. A display that is asleep takes no mirror: on a 57" G9 the
    /// attempt came back after about 20 seconds, and it failed in 5 of 9 sleeps.
    private var streamFallbackPending = false
    private var streamFallbackLookScheduled = false
    /// The panel's own mode from before the stream changed it.
    private var streamSavedPanelMode: CGDisplayMode?
    /// The panel that mode belongs to. The setup target is not known yet when a first setup fails.
    private var streamPanelID: CGDirectDisplayID = 0
    /// The preset the current virtual display was made for.
    private var virtualDisplayConfig: PresetConfig?
    /// Times of the latest mode corrections on the virtual display.
    private var virtualModeFixTimes: [Date] = []
    private var virtualModeRecheckPending = false
    /// The last virtual display whose mode was not readable, so that the log says it once.
    private var unreadableModeID: CGDirectDisplayID = 0
    private var lastPanelPlacement: Date?
    private let kKeepPrimaryDisplayKey = "keepExternalAsMainDisplay"  // Keep the external monitor as the main display (menu bar)
    private let kBoundMonitorVendorKey = "boundMonitorVendor"
    private let kBoundMonitorModelKey = "boundMonitorModel"
    private let kBoundMonitorSerialKey = "boundMonitorSerial"
    private let kBoundMonitorPixelsKey = "boundMonitorPixels"  // its native size, for example 5120x1440
    private let kSeenTogetherKey = "monitorsSeenTogether"      // see noteOtherMonitors()
    private let kSavedDisplayArrangementsKey = "savedDisplayArrangements"
    private let kSavedMainDisplayFingerprintKey = "savedMainDisplayFingerprint"
    private let kEnableNotchMenuBarKey = "enableNotchMenuBar"  // Experimental: a virtual display with a notch, see notchMenuBarWanted()
    private var saveArrangementTimer: Timer?
    private var suppressArrangementSaveUntil: Date = .distantPast
    /// True while an arrangement restore is on its way, or waits because another
    /// app holds a mode of its own on the monitor. Nothing is saved in that time.
    /// See restoreArrangementWhenPanelModeIsOurs().
    private var arrangementRestorePending = false
    private var arrangementRestoreRequests = 0
    private var arrangementWaitLogged = false
    /// Seen since the setup: in the mirror, the monitor has the size of the virtual
    /// display. Only then does another size mean that another app holds the monitor.
    private var mirroredPanelHasVirtualSize = false
    /// The displays next to the virtual display at the last look, as the key of
    /// their arrangement. See displaysChangedToKnownSet().
    private var lastArrangementKey: String?
    /// At the last look the monitor was not in the display list, or the mirror did
    /// not start. macOS often puts the mirror back by itself when the monitor
    /// returns, with places of its own for the other displays.
    private var monitorWasAway = false
    private var looksWithoutMirror = 0   // 30-second looks in a row that found monitorWasAway
    private var attachTimes: [Date] = []   // the last attempts to attach the mirror again

    func suppressArrangementSaving(for seconds: TimeInterval = 4.0) {
        suppressArrangementSaveUntil = Date().addingTimeInterval(seconds)
    }

    // Track if we're waiting for monitor reconnection
    private var wasDisconnected = false

    // Cache for skipping redundant display enumeration
    private var lastDisplayCount: UInt32 = 0
    private var lastRealMonitorID: CGDirectDisplayID = 0

    // Track if we're in the middle of setting up HiDPI (don't trigger cleanup during setup)
    private var isSettingUp = false
    private var isRestarting = false

    // Monotonic token for delayed setup closures. Every apply/restore/disable
    // path increments it; a delayed create/mirror step only runs if the
    // generation it captured is still current. Prevents an overlapping wake
    // restore, reconnect restore, or manual apply from firing a stale
    // performMirror with display IDs that no longer exist.
    private var setupGeneration = 0
    // 0: macOS does not have this value. A display without any identity has "unkn" as its vendor, and the app never saves that.
    typealias MonitorIdentity = (vendor: Int, model: Int, serial: Int)
    private var savedBeforeChoice: (generation: Int, monitor: MonitorIdentity?)?   // see applyPickedPreset()
    private var displayOfSetup: CGDirectDisplayID = 0   // see completeSavedMonitor()
    private var unnamedAtLastLook: Set<CGDirectDisplayID> = [], othersAtLastLook: Set<CGDirectDisplayID> = []   // see periodicDisplayCheck()

    // A disconnect confirmation pass is scheduled (debounce for transient
    // dropouts like DP link retraining on wake or monitor power-cycling).
    private var disconnectConfirmationPending = false
    private var disconnectConfirmations = 0   // each dropout has its own

    // The app stops after some failed setups in a row. A monitor that goes away during the
    // setup is no failure. But the setup can be the reason, so that has a limit too.
    private let maxMirrorRetries = 3, maxSetupDropouts = 6
    private var failedSetups = 0, setupDropouts = 0
    private var needsNewConnection = false    // the app stopped, or Auto-Apply was off. See lookForNewConnection()
    private var newConnections = 0            // after that, without a good setup
    private var monitorMissingSince: Date?    // distantFuture: it went away during the last setup
    private var seenBack = false              // by the 30-second look, before the display change of its return
    private var orphanStays = false           // the restart at the start of the app did not remove it

    // Display change observer
    private var displayObserver: Any?
    private var displayCheckTimer: Timer?
    private var wakeObserver: Any?
    private var screenSleepObserver: Any?
    private var screenWakeObserver: Any?

    // Screens are asleep (display sleep, not system sleep). The G9 drops off
    // the display list for the whole time the panel is dark, which is not a
    // disconnect. While this is set, disconnect handling is deferred; the
    // wake/display-change handlers repair the mirror when the screens return.
    private var screensAsleep = false

    /// True when the process runs from another program file than this one. After an update the old
    /// version can still run, and its file is in the Trash or gone.
    private func runsFromAnotherFile(_ pid: pid_t) -> Bool {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        // Without a path, the file is deleted (ENOENT) or the process ended just now (ESRCH).
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return errno == ENOENT }
        var theirs = stat(), ours = stat()
        guard let ourPath = Bundle.main.executablePath, stat(ourPath, &ours) == 0 else { return false }
        return stat(path, &theirs) != 0 || theirs.st_dev != ours.st_dev || theirs.st_ino != ours.st_ino
    }

    /// The user opened this copy, and it is about to close. Without a message it only seems to do nothing.
    private func showAnotherCopyRuns() {
        let alert = NSAlert()
        alert.messageText = "Another G9 Helper Is Running"
        alert.informativeText = "After an update, the other one is the old version.\n\n1. Click OK. This copy closes.\n2. Choose Quit in the G9 Helper menu.\n3. If you opened this copy from the disk image, drag it to Applications and replace the old one.\n4. Open G9 Helper from Applications and choose your preset again."
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        secondCopyMessageIsOpen = true
        alert.runModal()
        secondCopyMessageIsOpen = false
    }

    /// Cmd+Q works while the message is open. This copy has no display then, and the
    /// teardown would end the mirror of the other copy.
    private var secondCopyMessageIsOpen = false

    private func otherCopies() -> [NSRunningApplication] {
        guard let bundleID = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance guard: launchd RunAtLoad plus a manual open (or a
        // relaunch race) can start a second copy, and two instances fight over
        // virtual displays and mirroring. exit() directly — NSApp.terminate
        // would run applicationWillTerminate and tear down the OTHER
        // instance's mirror.
        if let other = otherCopies().first {
            debugLog("Another instance is already running (pid \(other.processIdentifier))")
            guard runsFromAnotherFile(other.processIdentifier) else { exit(0) }
            showAnotherCopyRuns()
            // With the message open, macOS starts no other copy. So when the user chose
            // Quit in the other one, this copy stays, or no G9 Helper runs at all.
            if !otherCopies().isEmpty { exit(0) }
            debugLog("The other instance has ended, this one stays")
        }

        rotateLogFileIfNeeded()
        debugLog("App launched")

        // Log which slice of the universal binary is running, plus version.
        // Helps diagnose Intel reports (the app ships arm64 + x86_64).
        #if arch(arm64)
        let runningArch = "arm64"
        #elseif arch(x86_64)
        let runningArch = "x86_64"
        #else
        let runningArch = "unknown"
        #endif
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        debugLog("Version \(appVersion), architecture: \(runningArch)")

        // Hide dock icon
        NSApp.setActivationPolicy(.accessory)

        // Create status bar item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "display", accessibilityDescription: "HiDPI Display")
        }

        // Restore wasDisconnected state from UserDefaults (persists across restart)
        wasDisconnected = UserDefaults.standard.bool(forKey: kWasDisconnectedKey)
        debugLog("Restored wasDisconnected state: \(wasDisconnected)")

        // Clean up any stale state from previous sessions
        cleanupStaleState()

        // If orphaned virtual displays exist from a previous crash and this
        // isn't already a cleanup restart, terminate and relaunch so macOS
        // reclaims the displays (we can't destroy cross-process displays via API)
        if hasOrphanedVirtualDisplay() && !isCleanupRestart() {
            debugLog("Orphaned virtual displays detected from previous crash, restarting to clean up...")
            markCleanupRestart()
            relaunchApp(planned: false)
            return
        }
        orphanStays = hasOrphanedVirtualDisplay()

        // Check for existing virtual display
        checkCurrentState()

        // Check if we should auto-restore after a crash OR after disconnect restart
        checkAndRestoreFromCrash()

        // Build menu
        rebuildMenu()

        // Mark that the app is running (for crash detection)
        UserDefaults.standard.set(true, forKey: kWasCrashKey)

        // Start monitoring for display changes (disconnect detection)
        startDisplayChangeMonitoring()
        lookForWaitingMonitor()

        // Check for updates in background
        UpdateChecker.shared.checkForUpdatesInBackground()
    }

    /// The monitor can be back already when the app starts. No display change
    /// follows then, and the periodic check looks only after 30 seconds.
    func lookForWaitingMonitor() {
        guard wasDisconnected else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self, self.wasDisconnected else { return }
            self.handleDisplayConfigurationChange()
        }
    }

    /// Keep /tmp/g9helper.log from growing without bound (launchd also appends
    /// stdout/stderr there). Checked once per launch — the app relaunches
    /// often enough for that to be sufficient.
    func rotateLogFileIfNeeded() {
        let logFile = "/tmp/g9helper.log"
        let maxSize: UInt64 = 5 * 1024 * 1024
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: logFile),
              let size = attrs[.size] as? UInt64, size > maxSize else { return }
        let oldFile = logFile + ".old"
        try? FileManager.default.removeItem(atPath: oldFile)
        try? FileManager.default.moveItem(atPath: logFile, toPath: oldFile)
    }

    func startDisplayChangeMonitoring() {
        // Use NotificationCenter to monitor screen configuration changes
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            debugLog(">>> Display change notification received")
            self?.handleDisplayConfigurationChange()
        }

        // Backup timer — notifications handle most changes, this catches edge cases
        displayCheckTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            self?.periodicDisplayCheck()
        }

        // Monitor for system wake to restore HiDPI configuration
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            debugLog(">>> System wake notification received")
            self?.handleWakeFromSleep()
        }

        // Track display sleep so a dark panel isn't treated as an unplug
        screenSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            debugLog(">>> Screens did sleep — deferring disconnect handling")
            self?.screensAsleep = true
        }

        screenWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            debugLog(">>> Screens did wake")
            self?.screensDidWake()
        }

        debugLog("Display change monitoring started (notification + timer + wake + screen sleep)")
    }

    func screensDidWake() {
        // Without a note of the sleep, the app started in it, and each failed setup was in the
        // sleep. Measured on macOS 27.2.1: macOS then made no virtual display.
        if !screensAsleep {
            if needsNewConnection { restoreLater() } else { forgetFailedSetups() }
        }
        monitorMissingSince = nil   // a dark monitor can leave the display list
        screensAsleep = false
        // A stream that ended during the sleep left the monitor without the
        // mirror. The monitor needs some seconds to show up again.
        scheduleStreamFallbackLook()
        // The panel takes a few seconds to re-enumerate; the display-change
        // notification then repairs the mirror if it broke. The periodic
        // check is the backstop if no notification arrives.
        if arrangementRestorePending { scheduleArrangementRestore() }
        lookForWaitingMonitor()
    }

    func stopDisplayChangeMonitoring() {
        if let observer = displayObserver {
            NotificationCenter.default.removeObserver(observer)
            displayObserver = nil
        }
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            wakeObserver = nil
        }
        if let observer = screenSleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            screenSleepObserver = nil
        }
        if let observer = screenWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            screenWakeObserver = nil
        }
        displayCheckTimer?.invalidate()
        displayCheckTimer = nil
        debugLog("Display change monitoring stopped")
    }

    /// The app waits for a monitor that is not there now. So that is a disconnect also for the next start.
    func noteDisconnect() {
        if wasDisconnected && !isActive && !screensAsleep && !UserDefaults.standard.bool(forKey: kWasDisconnectedKey)
            && !connectedMonitorMatchesSavedPreset() {
            UserDefaults.standard.set(true, forKey: kWasDisconnectedKey)
        }
    }

    func periodicDisplayCheck() {
        // Don't trigger cleanup during setup or pending restart
        if isSettingUp || isRestarting { return }

        noteDisconnect()
        if lookForWaitingPreset() { return }
        lookForNewConnection()

        // Backstop for a stream that ended with the screens asleep: awake, and the
        // mirror is still not back.
        if streamFallbackPending && !screensAsleep { scheduleStreamFallbackLook() }

        // Backstops for a mirror that did not start, and for an arrangement that
        // waits for another app to release the monitor. No display change has to
        // follow in either case.
        if isActive && !screensAsleep {
            // The mirror can also end without a display change.
            if !monitorWasAway && !streamFallbackPending && !monitorShowsVirtualDisplay() {
                debugLog(">>> Periodic check: The monitor does not show the virtual display")
                monitorWasAway = true
            }
            if monitorWasAway {
                // macOS refuses each mirror then. The end of the other app is not always a
                // display change, so the first look after it tries. Without a monitor, the
                // look goes on: the monitor can stay away, and then the preset ends.
                if findExternalDisplay() != nil && anotherAppHoldsADisplay() {
                    looksWithoutMirror = 0
                    return
                }
                // A virtual display that is gone needs a new one. When it is there, macOS
                // refused the mirror for another reason. A new one would fail too, and the
                // third failure ends the preset. So the app only tries the mirror again: at
                // each display change, and after 30 s, 1, 2 and 4 minutes, then each 4 minutes.
                // When macOS put the mirror back itself, only the arrangement has to follow.
                let virtualDisplayIsGone = !displayIsOnline(currentVirtualID)
                looksWithoutMirror += 1
                if virtualDisplayIsGone || monitorShowsVirtualDisplay() || [1, 2, 4].contains(looksWithoutMirror) || looksWithoutMirror % 8 == 0 {
                    attachTimes = []
                    handleDisplayConfigurationChange()
                    if virtualDisplayIsGone && monitorWasAway && !streamFallbackPending && findExternalDisplay() != nil {
                        rebuildAfterFailedMirror()
                    }
                    return
                }
            } else {
                looksWithoutMirror = 0
                completeSavedMonitor()
                // Another monitor can come in a sleep or during a game, and macOS does not always tell.
                let others = Set(displaysNextTo(currentVirtualID).map { $0.id }), before = othersAtLastLook
                noteOtherMonitors(stayed: others.intersection(before))
                othersAtLastLook = others
                // A change of its size is not always told either, and a correction can have no effect. The end of
                // a game is not always told, and then the set of displays that the app noted is an old one.
                // A display without an identity is about to go or has just come. If it stays, it is one of a hub.
                // One that had its identity at the last look is still at its place, and it needs no restore.
                let unnamed = displaysWithoutIdentity(), isKnown = unnamed.isSubset(of: unnamedAtLastLook)
                let otherSet = currentArrangementKey() != lastArrangementKey, otherDisplays = otherSet && isKnown
                if otherSet && !unnamed.isSubset(of: unnamedAtLastLook.union(before)) { lastArrangementKey = nil }
                unnamedAtLastLook = unnamed
                if !anotherAppHoldsADisplay() && (!virtualDisplayHasPresetSize() || otherDisplays) {
                    handleDisplayConfigurationChange()
                }
                if arrangementRestorePending { scheduleArrangementRestore() }
            }
        }

        // Skip if nothing changed since last check
        var rawDisplayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var currentDisplayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &rawDisplayList, &currentDisplayCount)

        if isActive && currentDisplayCount == lastDisplayCount && lastRealMonitorID != 0
            && (CGDisplayMirrorsDisplay(lastRealMonitorID) == currentVirtualID
                || (displayIsOnline(lastRealMonitorID) && canHoldMirror(lastRealMonitorID))) {
            return
        }

        let realMonitor = findRealPhysicalMonitor()

        lastDisplayCount = currentDisplayCount
        lastRealMonitorID = realMonitor ?? 0

        // Case 1: HiDPI active but monitor disconnected
        if isActive && realMonitor == nil {
            debugLog(">>> Periodic check: Physical monitor gone - confirming before cleanup")
            scheduleDisconnectConfirmation()
            return
        }

        // 30s backstop for the deep Adaptive Sync mirror forming without a
        // notification we acted on. Cheap no-op while the target is online.
        if isActive && realMonitor != nil {
            repinIfDeepMirrorFormed()
        }

        // Case 1b: Orphaned virtual display exists (monitor gone, but isActive is false)
        // This can happen if mirror failed or app state got out of sync. When a restart did
        // not remove it, the next one does not either, and the app must not go on with that.
        let orphan = hasOrphanedVirtualDisplay()
        if !orphan { orphanStays = false }
        if !isActive && realMonitor == nil && orphan && !orphanStays {
            debugLog(">>> Periodic check: Orphaned virtual display detected - confirming before cleanup")
            scheduleDisconnectConfirmation()
            return
        }

        // Case 2: HiDPI not active, monitor reconnected, auto-apply enabled
        if !isActive && wasDisconnected && realMonitor != nil {
            let autoApply = UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey)
            if autoApply, let lastPreset = UserDefaults.standard.string(forKey: kLastPresetKey), !lastPreset.isEmpty {
                if !connectedMonitorMatchesSavedPreset() {
                    debugLog(">>> Periodic check: Monitor present but doesn't match saved preset — skipping auto-apply")
                    return
                }
                debugLog(">>> Periodic check: Monitor reconnected - auto-applying \(lastPreset)")
                restorePreset(lastPreset, wasAway: stopWaitingForMonitor())
            }
        }
    }

    func handleWakeFromSleep() {
        // Don't restore during setup
        if isSettingUp || isRestarting {
            debugLog("Wake: Setup/restart in progress, skipping restore")
            return
        }

        // Check if we have a saved preset to restore
        guard let lastPreset = UserDefaults.standard.string(forKey: kLastPresetKey), !lastPreset.isEmpty else {
            debugLog("Wake: No saved preset to restore")
            return
        }

        debugLog(">>> Wake: assessing display state before deciding on restore")

        // Mark as setting up to prevent other handlers from interfering
        isSettingUp = true
        setupGeneration += 1
        let generation = setupGeneration
        // macOS can move the displays at a wake, and the changes of the next seconds
        // are not looked at. So a restore comes before the next save.
        if isActive { arrangementRestorePending = true }

        // Delay assessment to let the display system wake up, then decide the
        // LEAST destructive action. Destroying the virtual display evicts every
        // window living on it, which is why windows used to shuffle after sleep.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.assessDisplayStateAfterWake(preset: lastPreset, attempt: 1, generation: generation)
        }
    }

    /// Post-wake decision ladder: (1) mirror survived sleep — touch nothing;
    /// (2) virtual display alive but mirror broken — re-attach the mirror in
    /// place so windows stay put; (3) otherwise fall back to the full
    /// teardown + rebuild. The external monitor can take several seconds to
    /// re-enumerate after wake (DP link retraining), so retry before giving up.
    func assessDisplayStateAfterWake(preset: String, attempt: Int, generation: Int) {
        guard generation == setupGeneration else {
            debugLog("Wake: assessment superseded by newer setup, aborting")
            return
        }

        if streamFallbackPending && screensAsleep {
            // The screens went to sleep again before this look. A mirror attempt
            // would fail now, and a failure here starts a full rebuild.
            debugLog("Wake: the screens are asleep again, the mirror for the stream waits for the next wake")
            isSettingUp = false
            return
        }

        // Another monitor can be there first, and the saved one still needs some seconds.
        guard findRealPhysicalMonitor(verbose: attempt == 1) != nil, connectedMonitorMatchesSavedPreset() else {
            endMirrorOnOtherDisplays()
            if attempt < 5 {
                debugLog("Wake: the monitor is not enumerated yet (attempt \(attempt)/5), retrying in 2s")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    self?.assessDisplayStateAfterWake(preset: preset, attempt: attempt + 1, generation: generation)
                }
            } else {
                debugLog("Wake: the monitor is not there after \(attempt) attempts, leaving restore to reconnect handling")
                waitForMonitor()
            }
            return
        }

        // Cases 1 and 2: the virtual display survived sleep. Keeping it alive
        // keeps every window exactly where it was.
        if ensureMirrorIntact() {
            debugLog("Wake: virtual display intact — no rebuild needed, windows preserved")
            isSettingUp = false
            reassertPreferencesAfterSetup()
            return
        }

        if isActive && anotherAppHoldsADisplay() {
            debugLog("Wake: another app holds a display, the mirror waits for it")
            isSettingUp = false
            monitorWasAway = true
            return
        }

        // Case 3: virtual display gone (or re-mirror failed) — full rebuild.
        debugLog(">>> Wake: full rebuild required, restoring preset: \(preset)")
        forgetFailedSetups()
        restorePreset(preset)
    }

    /// No preset is on, for example because the wake stopped a restore that was about to start. The
    /// reconnect handling needs this mark to bring it back with the monitor, and that is a new start.
    func waitForMonitor() {
        isSettingUp = false
        forgetFailedSetups()
        // With Auto-Apply off nothing waits for the monitor, and the mark would only stop
        // the restore in a restart that the app makes itself.
        if isActive || !UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey) { return }
        wasDisconnected = true
        UserDefaults.standard.set(true, forKey: kWasDisconnectedKey)
    }

    /// A choice of the user, a good setup, or a new connection after the app stopped: it may try as often as
    /// the first time.
    func forgetFailedSetups() {
        failedSetups = 0
        setupDropouts = 0
        needsNewConnection = false
        newConnections = 0
    }

    /// The monitor is there without its preset, because the setups failed or Auto-Apply was off. When it is
    /// away for longer than a dropout, its return is a new connection, and the app tries again. A failed setup
    /// can also be the reason that the monitor goes away, so the app counts at most three new connections.
    /// The 30-second look does not know when a monitor came back, so there it counts only while it is away.
    func lookForNewConnection(atDisplayChange: Bool = false) {
        guard needsNewConnection, newConnections < 3, UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey) else { return }
        let isThere = !screensAsleep && connectedMonitorMatchesSavedPreset()
        if screensAsleep {
            monitorMissingSince = nil   // a dark monitor can leave the display list
        } else if let since = monitorMissingSince, Date().timeIntervalSince(since) >= 12, atDisplayChange || !isThere {
            let count = newConnections + 1
            debugLog("The monitor without its preset was disconnected, waiting for a new connection (\(count)/3)")
            waitForMonitor()
            newConnections = count
        } else if isThere {
            // The display change of its return can still be on its way. So the time stays until the next look.
            seenBack = !atDisplayChange && !seenBack && (monitorMissingSince.map { Date().timeIntervalSince($0) >= 12 } ?? false)
            if !seenBack { monitorMissingSince = nil }
        } else {
            seenBack = false
            monitorMissingSince = monitorMissingSince ?? Date()
        }
    }

    /// True if `displayID` is currently in the online display list.
    func displayIsOnline(_ displayID: CGDirectDisplayID) -> Bool {
        guard displayID != 0 else { return false }
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)
        return displayList[0..<Int(displayCount)].contains(displayID)
    }

    /// If our virtual display is still online, make sure the physical monitor
    /// mirrors it — re-attaching the mirror in place when the link broke
    /// (sleep/wake and transient dropouts often sever just the mirror). The
    /// virtual display is never destroyed here, so windows don't move.
    /// Returns false when there is nothing usable to re-attach.
    @discardableResult
    func ensureMirrorIntact(afterDisplayChange: Bool = false) -> Bool {
        // findExternalDisplay (not findRealPhysicalMonitor) so that with
        // multiple externals we re-attach to the fingerprint-matched monitor,
        // not whichever one CoreGraphics lists first.
        guard isActive, currentVirtualID != 0, displayIsOnline(currentVirtualID),
              let physical = findExternalDisplay() else {
            return false
        }
        // A stream that ended with the screens asleep left no mirror. A display that
        // is asleep takes none. Awake, this call puts the mirror back, and the wait
        // ends only when the mirror is there: a caller that gets false must recover.
        let afterStream = streamFallbackPending
        if afterStream && screensAsleep { return false }
        ensureVirtualDisplayMode()
        if streamActive {
            var healthy = false
            if #available(macOS 14.0, *) {
                healthy = StreamPresenter.shared.isHealthy && CGDisplayMirrorsDisplay(physical) == kCGNullDirectDisplay
            }
            if healthy {
                placePanelAtFarCorner(virtualID: currentVirtualID, externalID: physical)
                return true
            }
            debugLog("Stream is not intact, changing to the mirror")
            stopStream(restorePanel: false)
        }
        if CGDisplayMirrorsDisplay(physical) == currentVirtualID {
            // The monitor can come back under a new display ID, already in the mirror.
            if physical != targetExternalDisplayID && CGDisplayMirrorsDisplay(targetExternalDisplayID) != currentVirtualID {
                debugLog("The monitor has a new display ID: \(targetExternalDisplayID) -> \(physical)")
                targetExternalDisplayID = physical
            }
            if afterStream {
                // macOS put the mirror back by itself when the display woke (seen on a 57" G9).
                debugLog("Stream: after the wake the monitor mirrors the virtual display again")
                streamFallbackPending = false
                streamSavedPanelMode = nil
                targetExternalDisplayID = physical
                rebuildMenu()
            }
            return true
        }
        // An attempt that macOS refuses can set the mode of the monitor and set it back.
        // That is a display change too, and it starts the next attempt. A mirror that ends
        // again at once does the same. So the attempts at display changes make a pause
        // after five in 20 s. All others are real ones: after a refusal, their caller
        // makes a new virtual display.
        let now = Date()
        attachTimes.removeAll { now.timeIntervalSince($0) > 20 }
        if afterDisplayChange && attachTimes.count >= 5 {
            // Some seconds after the last attempt, this is a change by something else, for
            // example the end of the other app. So the next 30-second look tries.
            if let last = attachTimes.last, now.timeIntervalSince(last) > 3 { looksWithoutMirror = 0 }
            return false
        }
        debugLog("Mirror link broken — re-attaching \(currentVirtualID) -> \(physical) without rebuild")
        let manager = VirtualDisplayManager.shared()
        let rate = getDisplayRefreshRate(physical)
        logReturnedPanel(physical, rate: rate)
        // A refusal can be a display change too, and macOS can report it inside this call.
        // The look at that change can have put the mirror back then.
        let ok = manager.mirrorDisplay(currentVirtualID, toDisplay: physical, atRate: rate)
            || CGDisplayMirrorsDisplay(physical) == currentVirtualID
        debugLog("Re-attach mirror result: \(ok)")
        attachTimes.append(now)
        if attachTimes.count == 5 { debugLog("5 attempts to attach the mirror in 20 s, making a pause") }
        if ok {
            // When macOS says yes and nothing changes, another app keeps the monitor. No display change
            // follows then, and the next one can be the end of that app. So this attempt does not count.
            if CGDisplayMirrorsDisplay(physical) != currentVirtualID { attachTimes = [] }
            targetExternalDisplayID = physical
            scheduleAdaptiveSyncRepin(target: physical, rate: rate)
            if afterStream {
                streamFallbackPending = false
                streamSavedPanelMode = nil
                rebuildMenu()
            }
        }
        return ok
    }

    /// The monitor can come back with a shorter list of modes than at the setup.
    /// The mirror then has a lower rate or fewer pixels until the preset is
    /// applied again with the full list, so the log has to say it.
    func logReturnedPanel(_ panel: CGDirectDisplayID, rate: Double) {
        guard let size = nativePixelSize(panel), boundPanelNativeWidth > 0 else { return }
        let source = CGDisplayCopyDisplayMode(currentVirtualID)?.refreshRate ?? 0
        let sizeChanged = Int(size.width) != boundPanelNativeWidth || Int(size.height) != boundPanelNativeHeight
        guard sizeChanged || (source > 0 && abs(source - rate) > 0.5) else { return }
        debugLog("WARNING: panel \(panel) is back with native \(Int(size.width))x\(Int(size.height)) at \(rate) Hz. The setup had \(boundPanelNativeWidth)x\(boundPanelNativeHeight) at \(source) Hz")
    }

    /// Put the virtual display in the mode of its preset. macOS keeps the last
    /// mode of the display and uses it again for the next one, and another app
    /// can change it: PowerPoint was seen to set 800x600. No-op when the mode
    /// is correct.
    @discardableResult
    func ensureVirtualDisplayMode() -> Bool {
        guard currentVirtualID != 0, let config = virtualDisplayConfig else { return true }
        guard let current = CGDisplayCopyDisplayMode(currentVirtualID) else {
            // Nothing to compare the preset with, so a wrong mode would stay.
            if unreadableModeID != currentVirtualID {
                unreadableModeID = currentVirtualID
                debugLog("WARNING: virtual display \(currentVirtualID): mode not readable, a wrong mode is not corrected")
            }
            return true
        }
        let width = Int(config.logicalWidth), height = Int(config.logicalHeight), pixelWidth = Int(config.width)
        if current.width == width && current.height == height && current.pixelWidth == pixelWidth { return true }

        let was = "\(current.width)x\(current.height) on \(current.pixelWidth)x\(current.pixelHeight) pixels"
        // Another app can set the mode again each time. Keep the corrections
        // few (one in 2 s, five in a minute) and look again later when one is
        // skipped. Two change notifications also come for one mode change.
        let now = Date()
        virtualModeFixTimes.removeAll { now.timeIntervalSince($0) > 60 }
        let tooMany = virtualModeFixTimes.count >= 5
        if let last = virtualModeFixTimes.last, tooMany || now.timeIntervalSince(last) < 2 {
            if tooMany && !virtualModeRecheckPending {
                debugLog("Virtual display \(currentVirtualID) is at \(was) again, looking again in 60 s")
            }
            lookAtVirtualModeAgain(after: tooMany ? 60 : 2.5)
            return false
        }
        virtualModeFixTimes.append(now)

        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(currentVirtualID, options) as? [CGDisplayMode]) ?? []
        guard let mode = modes.first(where: { $0.width == width && $0.height == height && $0.pixelWidth == pixelWidth }) else {
            debugLog("WARNING: virtual display \(currentVirtualID) is at \(was) and has no \(width)x\(height) mode")
            return false
        }
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success else { return false }
        CGConfigureDisplayWithDisplayMode(configRef, currentVirtualID, mode, nil)
        let result = CGCompleteDisplayConfiguration(configRef, .forSession)
        debugLog("Virtual display \(currentVirtualID) was at \(was), set to \(width)x\(height): \(result == .success ? "ok" : "failed (\(result.rawValue))")")
        // macOS refuses this while another app has captured a display. The end of that
        // app is not always a display change. When it is one, the next attempt must not
        // wait, so an attempt that changed nothing does not count.
        if result != .success {
            if anotherAppHoldsADisplay() { virtualModeFixTimes.removeLast() }
            lookAtVirtualModeAgain(after: 30)
        }
        return result == .success
    }

    /// One look waits at a time. While another app has captured a display, it only waits on.
    func lookAtVirtualModeAgain(after seconds: Double) {
        if virtualModeRecheckPending { return }
        virtualModeRecheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self = self else { return }
            self.virtualModeRecheckPending = false
            if self.anotherAppHoldsADisplay() { self.lookAtVirtualModeAgain(after: 30) } else { self.ensureVirtualDisplayMode() }
        }
    }

    /// On an Adaptive Sync panel, re-assert the fixed native mode AFTER the
    /// mirror is (re)established. The mirror config re-modes the target into a
    /// synthesized VRR mirror mode that hides the hardware cursor (issue #7).
    ///
    /// The trigger is load-bearing, and it is a STATE, not a delay: macOS
    /// settles the mirror by dropping the target out of the online display
    /// list (the "deep" hardware mirror). Re-pinning after that transition
    /// completes restores a correct, visible cursor. Re-pinning while the
    /// target is still online — whether immediately or on a fixed timer —
    /// aborts the transition halfway and leaves the cursor drawn at the wrong
    /// scale and position (all three variants verified on a G95NC with
    /// Adaptive Sync on). So: poll until the target leaves the online list,
    /// then re-pin; if it never leaves, do NOT touch the mode.
    /// No-op for panels without Adaptive Sync. Generation-guarded like every
    /// other delayed setup step.
    func scheduleAdaptiveSyncRepin(target: CGDirectDisplayID, rate: Double) {
        boundPanelHasAdaptiveSync = VirtualDisplayManager.shared().displayHasAdaptiveSync(target)
        boundPanelPinRate = rate
        guard boundPanelHasAdaptiveSync else { return }
        debugLog("Adaptive Sync panel detected — waiting for the deep mirror to settle before re-pinning")
        pollAdaptiveSyncRepin(target: target, rate: rate, generation: setupGeneration, attempt: 1)
    }

    private func pollAdaptiveSyncRepin(target: CGDirectDisplayID, rate: Double, generation: Int, attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self, generation == self.setupGeneration else {
                debugLog("Adaptive Sync re-pin superseded by newer setup, skipping")
                return
            }
            guard self.isActive, CGDisplayMirrorsDisplay(target) == self.currentVirtualID else {
                debugLog("Adaptive Sync re-pin: mirror no longer active, skipping")
                return
            }
            if self.displayIsOnline(target) {
                if attempt < 60 {  // up to ~2 minutes
                    self.pollAdaptiveSyncRepin(target: target, rate: rate,
                                               generation: generation, attempt: attempt + 1)
                } else {
                    debugLog("Adaptive Sync re-pin: target \(target) never left the online list after \(attempt) checks — leaving mode alone")
                }
                return
            }
            debugLog("Adaptive Sync deep mirror settled after \(attempt * 2)s — re-pinning fixed mode")
            let ok = VirtualDisplayManager.shared().reassertFixedMode(onDisplay: target, atRate: rate)
            debugLog("Adaptive Sync re-pin result: \(ok)")
        }
    }

    /// Event-driven companion to the setup-time poll above: macOS can
    /// reorganize the mirror into the deep (offline) hardware clone at ANY
    /// point, not just during setup — e.g. after the panel renegotiates its
    /// link — and that state hides the cursor until the fixed mode is
    /// re-asserted. Going offline fires a display-change notification, so this
    /// runs from the notification handler: if our Adaptive Sync target is
    /// offline but still mirroring us, re-pin. No-ops in the online (shallow
    /// mirror) state, which needs no repair.
    func repinIfDeepMirrorFormed() {
        guard isActive, currentVirtualID != 0, targetExternalDisplayID != 0,
              CGDisplayMirrorsDisplay(targetExternalDisplayID) == currentVirtualID,
              !displayIsOnline(targetExternalDisplayID) else { return }
        // Not manager.displayHasAdaptiveSync(): the target is offline here, so
        // its mode list is unreadable and that query would always say NO.
        guard boundPanelHasAdaptiveSync else { return }
        let manager = VirtualDisplayManager.shared()
        let rate = boundPanelPinRate > 0 ? boundPanelPinRate
                                         : getDisplayRefreshRate(targetExternalDisplayID)
        _ = manager.reassertFixedMode(onDisplay: targetExternalDisplayID, atRate: rate)
    }

    /// Re-apply the optional HDR and main-display preferences after the mirror
    /// is (re)established. Shared by first apply, wake restore, and transient
    /// dropout recovery.
    func reassertPreferencesAfterSetup() {
        suppressArrangementSaving(for: 4.0)
        let generation = setupGeneration
        if UserDefaults.standard.bool(forKey: kKeepHDREnabledKey) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self = self, generation == self.setupGeneration else { return }
                self.applyHDRPreference()
            }
        }
        // HDR changes the mode of the monitor, so the arrangement comes after it.
        let settle = UserDefaults.standard.bool(forKey: kKeepHDREnabledKey) ? 2.5 : 2.0
        DispatchQueue.main.asyncAfter(deadline: .now() + settle) { [weak self] in
            guard let self = self, generation == self.setupGeneration else { return }
            self.monitorWasAway = !self.ensureMirrorIntact()
            self.arrangementRestorePending = true
            self.restoreArrangementWhenPanelModeIsOurs()
            self.lastArrangementKey = self.currentArrangementKey()
            self.completeSavedMonitor()
            self.noteOtherMonitors()
            self.isSettingUp = false
            debugLog("HiDPI setup and arrangement restore fully settled")
        }
    }

    func handleDisplayConfigurationChange() {
        debugLog("Display configuration changed, checking state...")
        othersAtLastLook.formIntersection(displaysNextTo(currentVirtualID).map { $0.id })   // one that went away did not stay

        // Don't trigger cleanup during setup or pending restart
        if isSettingUp || isRestarting {
            debugLog("Setup/restart in progress, skipping disconnect check")
            return
        }

        // Case 1: HiDPI is active, check if physical monitor was disconnected
        if isActive && currentVirtualID != 0 {
            // Only check if the real physical monitor is still connected
            // Don't check mirroring status - macOS can break mirroring unexpectedly
            let realMonitor = findRealPhysicalMonitor(verbose: true)

            if realMonitor == nil {
                debugLog("Physical monitor not found - confirming before cleanup")
                saveArrangementTimer?.invalidate()   // the places are those of macOS now
                monitorWasAway = true
                scheduleDisconnectConfirmation()
                return
            } else {
                debugLog("Physical monitor still connected: \(realMonitor!)")
                disconnectConfirmationPending = false   // the next dropout is a new one, and it gets the full time too
                if streamFallbackPending && screensAsleep {
                    debugLog("Stream ended and the screens are asleep, the mirror waits for the wake")
                    return
                }
                let physical = findExternalDisplay()
                // The stream has no mirror. There, only a stream that ended and
                // gave way to the mirror counts as a re-attach.
                let wasStreaming = streamActive
                let mirrorWasBroken = !wasStreaming && physical != nil
                    && (CGDisplayMirrorsDisplay(physical!) != currentVirtualID
                        || CGDisplayMirrorsDisplay(targetExternalDisplayID) != currentVirtualID)
                // Look before the repair too: another app can set a small mode on
                // the virtual display, and macOS then moves the other displays.
                let sizeWasOurs = virtualDisplayHasPresetSize()
                let mirrorOk = ensureMirrorIntact(afterDisplayChange: true)
                let sizeCorrected = !sizeWasOurs && virtualDisplayHasPresetSize()
                if streamFallbackPending && !mirrorOk {
                    // Awake, and the mirror is not there yet. The displays can still be
                    // on their way back, so look again in a moment. No save now: the
                    // monitor has neither the stream nor the mirror.
                    scheduleStreamFallbackLook()
                    return
                }
                let mirrorBroken = mirrorWasBroken || (wasStreaming && !streamActive)
                // If this notification was the panel dropping into the deep
                // (offline) Adaptive Sync mirror, restore the fixed mode.
                repinIfDeepMirrorFormed()
                guard mirrorOk else {
                    // The monitor is not in the mirror. What macOS shows now is not
                    // the arrangement of the user, so nothing is saved.
                    debugLog("Arrangement: no save, the mirror is not back")
                    saveArrangementTimer?.invalidate()
                    monitorWasAway = true
                    return
                }
                completeSavedMonitor()
                let cameBack = monitorWasAway
                monitorWasAway = false
                let otherDisplays = displaysChangedToKnownSet()
                if mirrorBroken || cameBack || sizeCorrected || otherDisplays {
                    let reason = mirrorBroken ? "the mirror was attached again" : cameBack ? "the monitor is back"
                        : sizeCorrected ? "the virtual display had another size" : "another display came or went"
                    debugLog("Arrangement: \(reason), no save, restore in 2 s")
                    scheduleArrangementRestore()
                } else if arrangementRestorePending {
                    // A later display change while the restore waits: look again.
                    scheduleArrangementRestore()
                } else {
                    scheduleSaveDisplayArrangement()
                }
            }
            return
        }

        // Case 2: HiDPI is not active, check if monitor was reconnected
        lookForNewConnection(atDisplayChange: true)
        let realMonitor = findRealPhysicalMonitor(verbose: true)
        if !isActive && realMonitor != nil && wasDisconnected {
            debugLog("External display reconnected")

            let autoApply = UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey)
            if autoApply, let lastPreset = UserDefaults.standard.string(forKey: kLastPresetKey), !lastPreset.isEmpty {
                if !connectedMonitorMatchesSavedPreset() {
                    debugLog("Display reconnected but doesn't match saved preset — still waiting for the saved monitor")
                    return
                }
                debugLog("Auto-applying last preset: \(lastPreset)")
                let wasAway = stopWaitingForMonitor()

                // Delay to let the display settle. Generation-guarded so a
                // manual apply during the delay isn't clobbered by this
                // stale reconnect restore.
                let generation = setupGeneration
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    guard let self = self, generation == self.setupGeneration else {
                        debugLog("Reconnect restore superseded by newer action, skipping")
                        return
                    }
                    guard UserDefaults.standard.bool(forKey: self.kAutoApplyOnConnectKey) else {
                        debugLog("Auto-apply was switched off, no restore")
                        return
                    }
                    self.restorePreset(lastPreset, wasAway: wasAway)
                }
            } else {
                debugLog("Auto-apply disabled or no saved preset")
                stopWaitingForMonitor()
            }
        }
    }

    // Find a real physical monitor (not built-in, not virtual, not a ghost/phantom display)
    func findRealPhysicalMonitor(verbose: Bool = false) -> CGDirectDisplayID? {
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)

        for i in 0..<Int(displayCount) {
            let displayID = displayList[i]
            let isBuiltin = CGDisplayIsBuiltin(displayID) != 0
            let vendorID = CGDisplayVendorNumber(displayID)

            // Our virtual displays (vendor 0x1234 or virtual notch display)
            let isVirtualDisplay = isOurVirtualDisplay(displayID)

            // Vendor 0x756E6B6E (1970170734) = "unkn" in ASCII — macOS placeholder for
            // displays whose EDID hasn't been read yet. These are ghost/phantom displays
            // from Thunderbolt hubs, USB-C ports, or DisplayPort MST during initialization.
            // Mirroring to them always fails.
            let isGhostDisplay = vendorID == 0x756E6B6E

            if verbose {
                // CGDisplayScreenSize on virtual displays kicks off ColorSync lookups that peg the CPU
                if !isVirtualDisplay {
                    let size = CGDisplayScreenSize(displayID)
                    debugLog("  Display \(displayID): builtin=\(isBuiltin), vendor=\(vendorID), virtual=\(isVirtualDisplay), ghost=\(isGhostDisplay), size=\(size.width)mm")
                } else {
                    debugLog("  Display \(displayID): builtin=\(isBuiltin), vendor=\(vendorID), virtual=\(isVirtualDisplay), size=skipped")
                }
            }

            // Real monitors are: not built-in, not virtual (0x1234), not ghost (0x756E6B6E "unkn")
            if !isBuiltin && !isVirtualDisplay && !isGhostDisplay && canHoldMirror(displayID) {
                if verbose {
                    debugLog("Found real physical monitor: \(displayID) (vendor: \(vendorID))")
                }
                return displayID
            }
        }

        // macOS can take the hardware-mirror target out of the online display
        // list entirely while our mirror is active — most visibly on panels
        // with Adaptive Sync enabled, but the same "deep" hardware mirror has
        // been observed with Adaptive Sync OFF in the monitor's OSD (G95NC on
        // a base M4 MacBook Pro). The mirror relationship is still queryable
        // on the offline display, so check it before concluding the monitor
        // was unplugged — otherwise every display-change notification reads as
        // a disconnect and tears down a healthy setup.
        if currentVirtualID != 0 && targetExternalDisplayID != 0 &&
           CGDisplayMirrorsDisplay(targetExternalDisplayID) == currentVirtualID {
            if verbose {
                debugLog("Monitor \(targetExternalDisplayID) is offline but still mirrors our virtual display (hardware mirror) — treating as connected")
            }
            return targetExternalDisplayID
        }

        if verbose {
            debugLog("No real physical monitor found")
        }
        return nil
    }

    // Check if there's an orphaned virtual display that we created
    func hasOrphanedVirtualDisplay() -> Bool {
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)

        for i in 0..<Int(displayCount) {
            let displayID = displayList[i]
            // Skip the display we currently own — it's not orphaned
            if currentVirtualID != 0 && displayID == currentVirtualID { continue }
            // Our virtual displays (vendor 0x1234 or virtual notch display)
            if isOurVirtualDisplay(displayID) {
                debugLog("Found orphaned virtual display: \(displayID)")
                return true
            }
        }
        return false
    }

    /// The monitor can vanish from the display list for a few seconds without
    /// being unplugged — DisplayPort link retraining on wake, the panel
    /// power-cycling, or EDID re-reads (it shows up as a ghost "unkn" display
    /// meanwhile). Tearing down the virtual display for those transients
    /// evicts every window from the desktop, so confirm the monitor is really
    /// gone across several checks before cleaning up. If it comes back, just
    /// repair the mirror in place.
    func scheduleDisconnectConfirmation() {
        if isSettingUp || isRestarting { return }
        endMirrorOnOtherDisplays()
        if disconnectConfirmationPending { return }
        if screensAsleep {
            debugLog("Monitor gone but screens are asleep — not a disconnect, deferring")
            return
        }
        disconnectConfirmationPending = true
        disconnectConfirmations += 1
        debugLog("Disconnect suspected — re-checking for \(3 * 4)s before tearing down")
        confirmDisconnect(attempt: 1)
    }

    /// The monitor is away, and another display has its mirror. Versions before 1.3.1 could
    /// put it there. macOS remembers that and does it again by itself each time the monitor
    /// is away (measured on macOS 27.2.1). After this, macOS remembers the new state.
    func endMirrorOnOtherDisplays() {
        guard currentVirtualID != 0, !screensAsleep else { return }
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)
        // "unkn" (0x756E6B6E) can be the monitor, before macOS has read its identity.
        for display in displayList[0..<Int(displayCount)]
        where CGDisplayMirrorsDisplay(display) == currentVirtualID && display != targetExternalDisplayID
            && CGDisplayIsBuiltin(display) == 0 && CGDisplayVendorNumber(display) != 0x756E6B6E {
            let ended = VirtualDisplayManager.shared().stopMirroring(forDisplay: display)
            debugLog("The monitor is away and display \(display) has its mirror, mirror ended: \(ended)")
        }
    }

    private func confirmDisconnect(attempt: Int) {
        let confirmation = disconnectConfirmations
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            guard let self = self, confirmation == self.disconnectConfirmations else { return }
            if self.isSettingUp || self.isRestarting || self.screensAsleep {
                self.disconnectConfirmationPending = false
                return
            }
            if self.findRealPhysicalMonitor() != nil {
                self.disconnectConfirmationPending = false
                debugLog("Monitor is back (transient dropout) — verifying mirror instead of cleaning up")
                if self.isActive && self.ensureMirrorIntact() {
                    // macOS can have put the mirror back itself, and no display
                    // change has to follow this look.
                    self.monitorWasAway = false
                    self.scheduleArrangementRestore()
                } else if self.isActive {
                    self.rebuildAfterFailedMirror()
                }
                return
            }
            // A display change saw it after the last check, so this is another dropout.
            guard self.disconnectConfirmationPending else { return self.scheduleDisconnectConfirmation() }
            if attempt < 3 {
                debugLog("Monitor still gone (check \(attempt)/3)")
                self.confirmDisconnect(attempt: attempt + 1)
                return
            }
            self.disconnectConfirmationPending = false
            debugLog("Disconnect confirmed after \(attempt) checks - cleaning up")
            self.wasDisconnected = true
            self.cleanupAfterDisconnect()
        }
    }

    /// Some games in full screen capture a display. Until they end, macOS refuses each
    /// change of the displays by another app, also when they have captured a third
    /// display (error 1004, measured on macOS 27.2.1). A setup fails then, and the third
    /// failure ends the preset. So the app must not start one. The end of the game is not
    /// always a display change, but the 30-second look sees it.
    func anotherAppHoldsADisplay() -> Bool {
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)
        return displayList[0..<Int(displayCount)].contains { VDMDisplayIsCaptured($0) }
    }

    /// The preset is off, and another app holds a display or the screens are asleep: bring the
    /// preset back after that. An attempt in that time was no failure of this Mac, so it does
    /// not count. The new connections stay counted.
    func restoreLater() {
        let connections = newConnections
        waitForMonitor()
        newConnections = connections
        presetWaits = true
        looksWithoutMonitor = 0
    }

    /// The 30-second look at a preset that waits for another app or for the wake. The user
    /// started it, so it comes back with Auto-Apply off too. True when this look tried it.
    func lookForWaitingPreset() -> Bool {
        guard presetWaits, !isActive, !screensAsleep,
              let preset = UserDefaults.standard.string(forKey: kLastPresetKey), !preset.isEmpty else { return false }
        if connectedMonitorMatchesSavedPreset() {
            looksWithoutMonitor = 0
            restorePreset(preset, wasAway: stopWaitingForMonitor())
            return true
        }
        // A dark monitor can leave the display list, and after a wake it needs some seconds.
        // When it is missing for longer, it was disconnected, and its return is a reconnect.
        looksWithoutMonitor += 1
        if looksWithoutMonitor > 2 { presetWaits = false }
        return false
    }

    /// A preset is saved but not on. It can come back without a choice of the user, for example with
    /// the monitor or after the next wake. So the menu has the row "Disable HiDPI" then too.
    func savedPresetIsOff() -> Bool {
        return !isActive && !isSettingUp && UserDefaults.standard.string(forKey: kLastPresetKey) != nil
    }

    /// The monitor is without its preset, because another app holds a display.
    func waitsForOtherApp() -> Bool {
        return (isActive ? !monitorShowsVirtualDisplay() : presetWaits) && anotherAppHoldsADisplay()
    }

    /// Virtual display didn't survive the dropout — full restore. The setup counts
    /// its failures and gives up after some of them.
    func rebuildAfterFailedMirror() {
        guard let preset = UserDefaults.standard.string(forKey: kLastPresetKey), !preset.isEmpty else { return }
        if anotherAppHoldsADisplay() {
            debugLog("Another app holds a display, the mirror waits for it")
            monitorWasAway = true
            return
        }
        debugLog("Mirror unrecoverable after dropout — rebuilding")
        isSettingUp = true
        setupGeneration += 1
        restorePreset(preset)
    }

    func cleanupAfterDisconnect() {
        // Re-entrancy guard: a second display-change notification during
        // cleanup used to spawn a second relaunch (observed in the wild —
        // two cleanups within one second).
        if isRestarting {
            debugLog("Disconnect cleanup already in progress, ignoring")
            return
        }
        saveCurrentDisplayArrangement(force: true)
        isRestarting = true
        debugLog(">>> Starting disconnect cleanup")

        // Mark that we're disconnected (for auto-restore on reconnect)
        UserDefaults.standard.set(true, forKey: kWasDisconnectedKey)

        // A restart removes every virtual display, also one of an earlier process, and
        // the next setup starts clean. (To release our own display removes it too, while
        // the app runs on: measured on macOS 27 after a stopped setup.)
        debugLog(">>> Restarting app to clean up virtual displays...")

        // Relaunch the app
        relaunchApp()
    }

    private let kWasDisconnectedKey = "wasDisconnected"
    /// Set for one start of the app: the app restarted itself, for example to change
    /// the preset. The setting "Auto-Restore After Crash" is not about that.
    private let kPlannedRestartKey = "restartWasPlanned"

    func relaunchApp(planned: Bool = true) {
        if planned { UserDefaults.standard.set(true, forKey: kPlannedRestartKey) }
        // Switching a preset (or cleaning up after a disconnect) restarts the app
        // so that the old virtual display is gone in every case.
        // Coming back reliably needs BOTH mechanisms below,
        // because neither covers every install on its own:
        //
        //  * Under the launch agent (com.hidpi.g9helper, KeepAlive with
        //    SuccessfulExit=false) a CLEAN exit (0) is read as "user quit" and the
        //    job is left dead. The old code called NSApp.terminate(nil), which
        //    exits 0, so picking a resolution killed the menu-bar app for good
        //    (looked like a crash). Reopening a KeepAlive-suppressed job with
        //    `open` is also refused, so the helper alone could not revive it.
        //    Exiting NON-ZERO flips launchd's decision to "relaunch" — the
        //    deterministic path.
        //
        //  * Drag-installed with no agent (or the Start-at-Login plist is written
        //    but not yet loaded, before the next login) a non-zero exit relaunches
        //    nothing, so a detached helper reopens the bundle. It waits for this
        //    process to fully exit, looks for a new one for 5 seconds, past the
        //    agent's ThrottleInterval, then reopens ONLY if nothing came back on its
        //    own — so it never spawns a duplicate alongside a launchd relaunch. It
        //    ends when it sees the new one, so a Quit in these seconds holds.
        //
        // The helper waits on this process by its ID. `pgrep` leaves out its own
        // ancestors, and this process is one of them, so a `pgrep` wait ended at
        // once. `open` then ran after 5 seconds, also against a process that was
        // still in its teardown, and nothing came back (measured once: a teardown
        // of 10 seconds across a sleep of the Mac). After this process ends, the
        // helper belongs to launchd, and `pgrep` then sees a new instance. It looks only
        // at the processes of this user: another user of the Mac can have the app open too.
        let bundlePath = Bundle.main.bundlePath
        let task = Process()
        task.launchPath = "/bin/sh"
        // The bundle path, the process ID and the user ID are passed as $0, $1 and $2, not
        // spliced into the script, so a path with shell syntax cannot change the script.
        task.arguments = ["-c", "i=0; while kill -0 \"$1\" 2>/dev/null && [ $i -lt 120 ]; do /bin/sleep 0.5; i=$((i+1)); done; i=0; while [ $i -lt 10 ]; do /bin/sleep 0.5; /usr/bin/pgrep -U \"$2\" -x HiDPIDisplay >/dev/null && exit 0; i=$((i+1)); done; /usr/bin/open \"$0\"", bundlePath, String(ProcessInfo.processInfo.processIdentifier), String(getuid())]
        task.launch()

        // Run the same teardown applicationWillTerminate would (exit() bypasses
        // it) so the preset is preserved for auto-restore, then exit non-zero so
        // the launch agent's KeepAlive brings us right back.
        stopDisplayChangeMonitoring()
        disableHiDPIForDisconnect()
        debugLog("Restarting to switch preset (exit non-zero; helper on standby)")
        exit(2)
    }

    private let cleanupMarkerPath = "/tmp/g9helper-cleanup-marker"

    /// Check if this launch is a cleanup restart (prevent infinite restart loops)
    func isCleanupRestart() -> Bool {
        guard FileManager.default.fileExists(atPath: cleanupMarkerPath) else { return false }
        // Only treat as cleanup restart if marker is recent (within 30 seconds)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: cleanupMarkerPath),
              let date = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(date) < 30 else {
            try? FileManager.default.removeItem(atPath: cleanupMarkerPath)
            return false
        }
        try? FileManager.default.removeItem(atPath: cleanupMarkerPath)
        return true
    }

    /// Mark that we're about to do a cleanup restart
    func markCleanupRestart() {
        FileManager.default.createFile(atPath: cleanupMarkerPath, contents: nil)
    }

    // Disable HiDPI when monitor is disconnected - preserves preset for auto-restore
    func disableHiDPIForDisconnect() {
        debugLog("Disabling HiDPI for disconnect (preserving preset) - currentVirtualID: \(currentVirtualID)")
        setupGeneration += 1  // Cancel any in-flight setup steps
        isSettingUp = false   // A cancelled setup step won't clear this itself

        // Without a preset, macOS shows a layout of its own.
        if !isRestarting && isActive {
            saveCurrentDisplayArrangement(force: true)
        }

        let manager = VirtualDisplayManager.shared()

        // Reset ALL mirroring to ensure clean state
        stopStream(restorePanel: true)
        manager.resetAllMirroring()

        // Destroy our virtual display
        manager.destroyAllVirtualDisplays()

        currentVirtualID = 0
        targetExternalDisplayID = 0
        isActive = false
        currentPresetName = ""

        // DO NOT clear saved preset - we want to restore it when monitor reconnects
        debugLog("HiDPI disabled (preset preserved for reconnection)")
    }

    // NOTE: earlier versions force-moved every window of every app to
    // {100,100} via System Events AppleScript whenever the display went away.
    // That erased macOS's own per-display window layout memory, so windows
    // never returned to their original screen on reconnect (issue #10), and it
    // triggered an Automation permission prompt. macOS already relocates
    // windows from a removed display and restores them when it returns, so we
    // let it.

    func checkAndRestoreFromCrash() {
        let wasRunning = UserDefaults.standard.bool(forKey: kWasCrashKey)
        let planned = UserDefaults.standard.bool(forKey: kPlannedRestartKey)
        let autoRestore = UserDefaults.standard.bool(forKey: kAutoRestoreKey) || planned
        UserDefaults.standard.removeObject(forKey: kPlannedRestartKey)

        // Default to auto-restore enabled
        if UserDefaults.standard.object(forKey: kAutoRestoreKey) == nil {
            UserDefaults.standard.set(true, forKey: kAutoRestoreKey)
        }

        // Default to auto-apply on reconnect enabled
        if UserDefaults.standard.object(forKey: kAutoApplyOnConnectKey) == nil {
            UserDefaults.standard.set(true, forKey: kAutoApplyOnConnectKey)
        }

        // With Auto-Apply off, nothing waits for the monitor. The mark then only keeps the preset off in
        // the restart that the app makes after a disconnect, and not at the next log in.
        if !planned && !UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey) { stopWaitingForMonitor() }

        // If we restarted after disconnect (not crash), don't try to restore here
        // Let the reconnect detection handle it when monitor is plugged back in
        if wasDisconnected {
            debugLog("Restarted after disconnect - waiting for monitor reconnection")
            return
        }

        if wasRunning && autoRestore {
            if let lastPreset = UserDefaults.standard.string(forKey: kLastPresetKey),
               !lastPreset.isEmpty {
                // Only restore if external display is connected
                if findExternalDisplay() != nil {
                    if !connectedMonitorMatchesSavedPreset() {
                        debugLog("Detected restart after crash, but connected monitor doesn't match saved preset — waiting for the saved monitor")
                        waitForMonitor()
                        return
                    }
                    debugLog("Detected restart after crash, auto-restoring preset: \(lastPreset)")

                    // Delay restoration to let the system settle.
                    // Generation-guarded against a manual apply in between.
                    let generation = setupGeneration
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                        guard let self = self, generation == self.setupGeneration else {
                            debugLog("Crash-restore superseded by newer action, skipping")
                            return
                        }
                        self.restorePreset(lastPreset)
                    }
                } else {
                    debugLog("Detected restart after crash, but no external display - waiting for reconnection")
                    waitForMonitor()
                }
            }
        }

        // Clear the crash flag (will be set again when app is running)
        UserDefaults.standard.set(false, forKey: kWasCrashKey)
    }

    // Map old preset names to new ones for backwards compatibility
    func migratePresetName(_ oldName: String) -> String {
        let migrations: [String: String] = [
            "g9-native-hidpi": "g9-57-3840x1080",
            "g9-5120x1440": "g9-57-5120x1440",
            "g9-4800x1350": "g9-57-4800x1350",
            "g9-4480x1260": "g9-57-4389x1234",  // closest match
            "g9-49-native": "g9-49-2560x720",
            "g9-49-3840x1080": "g9-49-3840x1080",  // same
            "uw34-2560x1080": "uw34-2293x960",  // closest match
            "4k-native": "4k-1920x1080",
            "4k-2560x1440": "4k-2560x1440",  // same
        ]
        return migrations[oldName] ?? oldName
    }

    /// `wasAway`: false when the app only tries again and the monitor did not go away.
    func restorePreset(_ presetName: String, wasAway: Bool = true) {
        let migratedName = migratePresetName(presetName)
        let config: PresetConfig

        if let standard = presetConfigs[migratedName] {
            config = standard
        } else if presetName.hasPrefix("custom-"),
                  let dict = UserDefaults.standard.dictionary(forKey: "customPresetConfig"),
                  let name = dict["name"] as? String,
                  let width = (dict["width"] as? NSNumber)?.uint32Value,
                  let height = (dict["height"] as? NSNumber)?.uint32Value,
                  let logicalWidth = (dict["logicalWidth"] as? NSNumber)?.uint32Value,
                  let logicalHeight = (dict["logicalHeight"] as? NSNumber)?.uint32Value,
                  let ppi = (dict["ppi"] as? NSNumber)?.uint32Value,
                  let hiDPI = dict["hiDPI"] as? Bool {
            config = PresetConfig(name: name, width: width, height: height, logicalWidth: logicalWidth, logicalHeight: logicalHeight, ppi: ppi, hiDPI: hiDPI)
        } else {
            debugLog("ERROR: Unknown preset for restore: \(presetName) (migrated: \(migratedName))")
            // Callers (e.g. the wake path) may have set isSettingUp before
            // calling us — clear it or disconnect/reconnect handling stays
            // disabled until the next app restart.
            isSettingUp = false
            return
        }

        // In a sleep, one attempt is enough.
        if anotherAppHoldsADisplay() || (presetWaits && screensAsleep) {
            debugLog("Another app holds a display or the screens are asleep, no restore now")
            restoreLater()
            // Only a monitor that went away is saved: after a crash, "Auto-Restore After Crash" decides.
            if !wasAway { UserDefaults.standard.set(false, forKey: kWasDisconnectedKey) }
            return
        }

        // Update saved preset to new name if migrated
        if migratedName != presetName {
            debugLog("Migrated preset name: \(presetName) -> \(migratedName)")
            saveCurrentPreset(migratedName)
        }

        debugLog(">>> Auto-restoring preset: \(presetName)")

        // Mark that we're setting up (don't trigger cleanup during setup)
        isSettingUp = true
        needsNewConnection = false   // the option can have set it before this setup
        setupGeneration += 1
        let generation = setupGeneration

        StatusWindowController.shared.show(message: "Restoring display configuration...")

        let manager = VirtualDisplayManager.shared()
        stopStream(restorePanel: true)
        manager.resetAllMirroring()
        manager.destroyAllVirtualDisplays()
        currentVirtualID = 0
        isActive = false
        currentPresetName = ""

        // Schedule creation
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            autoreleasepool {
                self?.createVirtualDisplayAsync(config: config, generation: generation)
            }
        }

        // Re-save the preset since we're using it
        saveCurrentPreset(presetName)
    }

    func saveCurrentPreset(_ presetName: String) {
        UserDefaults.standard.set(presetName, forKey: kLastPresetKey)
        UserDefaults.standard.set(true, forKey: kWasCrashKey)
        debugLog("Saved preset for crash recovery: \(presetName)")
    }

    func clearSavedPreset() {
        UserDefaults.standard.removeObject(forKey: kLastPresetKey)
        UserDefaults.standard.set(false, forKey: kWasCrashKey)
        presetWaits = false
        forgetFailedSetups()
        debugLog("Cleared saved preset")
    }

    func cleanupStaleState() {
        debugLog("Cleaning up stale display state...")
        let manager = VirtualDisplayManager.shared()

        // Check if we have an external display connected
        let hasExternalDisplay = findExternalDisplay() != nil
        debugLog("External display connected: \(hasExternalDisplay)")

        // Reset any existing mirroring that might be left over
        stopStream(restorePanel: true)
        manager.resetAllMirroring()

        // Destroy any virtual displays from previous session
        manager.destroyAllVirtualDisplays()

        debugLog("Stale state cleanup complete")
    }

    func applicationWillTerminate(_ notification: Notification) {
        if secondCopyMessageIsOpen { return }
        debugLog("App terminating - cleaning up...")

        // Stop monitoring. The teardown changes the displays, and the handler
        // answered that by attaching the mirror again.
        stopDisplayChangeMonitoring()
        removeMenuBarIcon()

        if quitsFromMenu {
            disableHiDPISync()
        } else {
            // Disable HiDPI but preserve preset for auto-restore on next launch
            noteDisconnect()
            disableHiDPIForDisconnect()
        }

        debugLog("Cleanup complete, terminating")
    }

    /// macOS 27 draws the menu bar icon again for each display when the displays
    /// change. The teardown changes them, and when the app ended at that moment,
    /// macOS opened it again to get the icon (measured: after 6 of 16 quits, with
    /// another display as the main display). So the icon goes first.
    /// Only call this while the app terminates: at each other time, AppKit also
    /// forgets the place that the user gave to the icon.
    private func removeMenuBarIcon() {
        guard #available(macOS 27, *), let item = statusItem else { return }
        statusItem = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    func checkCurrentState() {
        // Check if there's an active mirror setup
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)

        for i in 0..<Int(displayCount) {
            let displayID = displayList[i]
            let mirrorOf = CGDisplayMirrorsDisplay(displayID)
            if mirrorOf != kCGNullDirectDisplay {
                // Only claim mirror sets whose master is one of our virtual
                // displays — a mirror the user configured between two of
                // their own displays isn't ours and must not flip the app to "active".
                guard isOurVirtualDisplay(mirrorOf) else { continue }
                if let mode = CGDisplayCopyDisplayMode(mirrorOf) {
                    let width = mode.width
                    let height = mode.height
                    currentPresetName = "\(width)x\(height)"
                    isActive = true
                    currentVirtualID = mirrorOf
                    targetExternalDisplayID = displayID
                    debugLog("Found existing mirror: \(displayID) mirrors \(mirrorOf) at \(width)x\(height)")
                    scheduleSaveDisplayArrangement()
                }
                break
            }
        }
    }

    func rebuildMenu() {
        let menu = NSMenu()

        // Status header
        if isActive {
            let statusItem = NSMenuItem(title: "Active: \(currentPresetName)", action: nil, keyEquivalent: "")
            statusItem.isEnabled = false
            menu.addItem(statusItem)
            addOtherAppItem(to: menu)
            menu.addItem(NSMenuItem.separator())

            let disableItem = NSMenuItem(title: "Disable HiDPI", action: #selector(disableHiDPIAction), keyEquivalent: "")
            disableItem.target = self
            menu.addItem(disableItem)
            menu.addItem(NSMenuItem.separator())
        } else {
            let statusItem = NSMenuItem(title: panelOwnModeStatus() ?? "No HiDPI active", action: nil, keyEquivalent: "")
            statusItem.isEnabled = false
            menu.addItem(statusItem)
            idleStatusItem = statusItem
            addOtherAppItem(to: menu)
            // A preset that only waits can be switched off too.
            let disableItem = NSMenuItem(title: "Disable HiDPI", action: #selector(disableHiDPIAction), keyEquivalent: "")
            disableItem.target = self
            disableItem.isHidden = !savedPresetIsOff()
            menu.addItem(disableItem)
            endWaitItem = disableItem
            menu.addItem(NSMenuItem.separator())
        }

        // Samsung G9 57" (7680x2160) presets - ordered by scale factor (smaller = more space)
        let g9Menu = NSMenu()
        addPresetItem(to: g9Menu, preset: "g9-57-6144x1728", title: "6144×1728 (1.25x) - More Space")
        addPresetItem(to: g9Menu, preset: "g9-57-5908x1662", title: "5908×1662 (1.3x)")
        addPresetItem(to: g9Menu, preset: "g9-57-5632x1584", title: "5632×1584 (1.36x)")
        addPresetItem(to: g9Menu, preset: "g9-57-5486x1543", title: "5486×1543 (1.4x)")
        addPresetItem(to: g9Menu, preset: "g9-57-5297x1490", title: "5297×1490 (1.45x)")
        addPresetItem(to: g9Menu, preset: "g9-57-5120x1440", title: "5120×1440 (1.5x) ★ Recommended")
        addPresetItem(to: g9Menu, preset: "g9-57-4800x1350", title: "4800×1350 (1.6x)")
        addPresetItem(to: g9Menu, preset: "g9-57-4389x1234", title: "4389×1234 (1.75x)")
        addPresetItem(to: g9Menu, preset: "g9-57-3840x1080", title: "3840×1080 (2.0x) - Larger Text, no pink flashes")
        g9Menu.addItem(NSMenuItem.separator())
        addPresetItem(to: g9Menu, preset: "g9-57-native-5120x1440", title: "5120×1440 at 1x - not HiDPI, no pink flashes")
        g9Menu.addItem(NSMenuItem.separator())
        let flashNote = NSMenuItem(title: "The 1.25x to 1.75x presets can flash pink at 120 Hz", action: nil, keyEquivalent: "")
        flashNote.isEnabled = false
        g9Menu.addItem(flashNote)
        let flashHelp = NSMenuItem(title: "About Pink Flashes…", action: #selector(openPinkFlashesHelp), keyEquivalent: "")
        flashHelp.target = self
        g9Menu.addItem(flashHelp)
        addCustomScaleItem(to: g9Menu, nativeWidth: 7680, nativeHeight: 2160, ppi: 140)

        let g9Item = NSMenuItem(title: "Samsung G9 57\"", action: nil, keyEquivalent: "")
        g9Item.submenu = g9Menu
        menu.addItem(g9Item)

        // Samsung G9 49" (5120x1440) presets
        let g49Menu = NSMenu()
        addPresetItem(to: g49Menu, preset: "g9-49-4096x1152", title: "4096×1152 (1.25x) - More Space")
        addPresetItem(to: g49Menu, preset: "g9-49-3938x1108", title: "3938×1108 (1.3x)")
        addPresetItem(to: g49Menu, preset: "g9-49-3840x1080", title: "3840×1080 (1.33x) ★ Recommended")
        addPresetItem(to: g49Menu, preset: "g9-49-3413x960", title: "3413×960 (1.5x)")
        addPresetItem(to: g49Menu, preset: "g9-49-2926x823", title: "2926×823 (1.75x)")
        addPresetItem(to: g49Menu, preset: "g9-49-2560x720", title: "2560×720 (2.0x) - Larger Text")
        addCustomScaleItem(to: g49Menu, nativeWidth: 5120, nativeHeight: 1440, ppi: 109)

        let g49Item = NSMenuItem(title: "Samsung G9 49\"", action: nil, keyEquivalent: "")
        g49Item.submenu = g49Menu
        menu.addItem(g49Item)

        // 34" Ultrawide (3440x1440) presets
        let uwMenu = NSMenu()
        addPresetItem(to: uwMenu, preset: "uw34-2752x1152", title: "2752×1152 (1.25x) - More Space")
        addPresetItem(to: uwMenu, preset: "uw34-2646x1108", title: "2646×1108 (1.3x)")
        addPresetItem(to: uwMenu, preset: "uw34-2293x960", title: "2293×960 (1.5x) ★ Recommended")
        addPresetItem(to: uwMenu, preset: "uw34-1966x823", title: "1966×823 (1.75x)")
        addPresetItem(to: uwMenu, preset: "uw34-1720x720", title: "1720×720 (2.0x) - Larger Text")
        addCustomScaleItem(to: uwMenu, nativeWidth: 3440, nativeHeight: 1440, ppi: 110)

        let uwItem = NSMenuItem(title: "34\" Ultrawide (3440×1440)", action: nil, keyEquivalent: "")
        uwItem.submenu = uwMenu
        menu.addItem(uwItem)

        // 38" Ultrawide (3840x1600) presets
        let uw38Menu = NSMenu()
        addPresetItem(to: uw38Menu, preset: "uw38-3072x1280", title: "3072×1280 (1.25x) - More Space")
        addPresetItem(to: uw38Menu, preset: "uw38-2954x1231", title: "2954×1231 (1.3x)")
        addPresetItem(to: uw38Menu, preset: "uw38-2560x1067", title: "2560×1067 (1.5x) ★ Recommended")
        addPresetItem(to: uw38Menu, preset: "uw38-2194x914", title: "2194×914 (1.75x)")
        addPresetItem(to: uw38Menu, preset: "uw38-1920x800", title: "1920×800 (2.0x) - Larger Text")
        addCustomScaleItem(to: uw38Menu, nativeWidth: 3840, nativeHeight: 1600, ppi: 110)

        let uw38Item = NSMenuItem(title: "38\" Ultrawide (3840×1600)", action: nil, keyEquivalent: "")
        uw38Item.submenu = uw38Menu
        menu.addItem(uw38Item)

        // 4K (3840x2160) presets
        let k4Menu = NSMenu()
        addPresetItem(to: k4Menu, preset: "4k-3072x1728", title: "3072×1728 (1.25x) - More Space")
        addPresetItem(to: k4Menu, preset: "4k-2954x1662", title: "2954×1662 (1.3x)")
        addPresetItem(to: k4Menu, preset: "4k-2560x1440", title: "2560×1440 (1.5x) ★ Recommended")
        addPresetItem(to: k4Menu, preset: "4k-2194x1234", title: "2194×1234 (1.75x)")
        addPresetItem(to: k4Menu, preset: "4k-1920x1080", title: "1920×1080 (2.0x) - Larger Text")
        addCustomScaleItem(to: k4Menu, nativeWidth: 3840, nativeHeight: 2160, ppi: 163)

        let k4Item = NSMenuItem(title: "4K Displays (3840×2160)", action: nil, keyEquivalent: "")
        k4Item.submenu = k4Menu
        menu.addItem(k4Item)

        // Show cleanup option if orphaned virtual displays exist
        if hasOrphanedVirtualDisplay() {
            menu.addItem(NSMenuItem.separator())
            let cleanupItem = NSMenuItem(title: "Clean Up Phantom Displays", action: #selector(cleanUpDisplays), keyEquivalent: "")
            cleanupItem.target = self
            menu.addItem(cleanupItem)
        }

        menu.addItem(NSMenuItem.separator())

        // Monitor Controls submenu: DDC controls, experimental, shown for a G9
        // only. Diagnostics submenu: link readout and pink-box risk estimate.
        // Filled in when it opens, see MonitorTools.swift.
        monitorMenu.contextProvider = { [weak self] in self?.monitorContext() ?? MonitorContext() }
        let monitorItem = NSMenuItem(title: "Monitor Controls (Experimental)", action: nil, keyEquivalent: "")
        monitorItem.submenu = monitorMenu.makeMenu()
        monitorItem.isHidden = !g9IsPresent()
        menu.addItem(monitorItem)
        monitorControlsItem = monitorItem
        menu.delegate = self

        let diagnosticsItem = NSMenuItem(title: "Diagnostics", action: nil, keyEquivalent: "")
        diagnosticsItem.submenu = monitorMenu.makeDiagnosticsMenu()
        menu.addItem(diagnosticsItem)

        // Settings submenu
        let settingsMenu = NSMenu()

        let startAtLoginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleStartAtLogin(_:)), keyEquivalent: "")
        startAtLoginItem.target = self
        startAtLoginItem.state = LaunchAgentManager.shared.isInstalled ? .on : .off
        settingsMenu.addItem(startAtLoginItem)

        let autoApplyItem = NSMenuItem(title: "Auto-Apply on Reconnect", action: #selector(toggleAutoApply(_:)), keyEquivalent: "")
        autoApplyItem.target = self
        autoApplyItem.state = UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey) ? .on : .off
        settingsMenu.addItem(autoApplyItem)

        let autoRestoreItem = NSMenuItem(title: "Auto-Restore After Crash", action: #selector(toggleAutoRestore(_:)), keyEquivalent: "")
        autoRestoreItem.target = self
        autoRestoreItem.state = UserDefaults.standard.bool(forKey: kAutoRestoreKey) ? .on : .off
        settingsMenu.addItem(autoRestoreItem)

        // Keep the external monitor as the main display (menu bar). macOS moves
        // the menu bar back to the built-in screen after sleep/wake; this
        // re-asserts the external monitor as primary whenever the mirror is set up.
        let keepPrimaryItem = NSMenuItem(title: "Keep External as Main Display", action: #selector(toggleKeepPrimary(_:)), keyEquivalent: "")
        keepPrimaryItem.target = self
        keepPrimaryItem.state = UserDefaults.standard.bool(forKey: kKeepPrimaryDisplayKey) ? .on : .off
        settingsMenu.addItem(keepPrimaryItem)

        let autoUpdateItem = NSMenuItem(title: "Check for Updates Automatically", action: #selector(toggleAutoUpdate(_:)), keyEquivalent: "")
        autoUpdateItem.target = self
        autoUpdateItem.state = UpdateChecker.shared.autoCheckEnabled ? .on : .off
        settingsMenu.addItem(autoUpdateItem)

        // Hidden beta toggle — revealed only when the menu is opened with Option held
        // (it replaces the "Check for Updates Automatically" row). Keeps HDR enabled on
        // the physical mirror target across logins/reconnects, which macOS otherwise resets.
        let hdrBetaItem = NSMenuItem(title: "Keep HDR On (Beta)", action: #selector(toggleHDRBeta(_:)), keyEquivalent: "")
        hdrBetaItem.target = self
        hdrBetaItem.isAlternate = true
        hdrBetaItem.keyEquivalentModifierMask = [.option]
        hdrBetaItem.state = UserDefaults.standard.bool(forKey: kKeepHDREnabledKey) ? .on : .off
        settingsMenu.addItem(hdrBetaItem)

        if #available(macOS 14.0, *) {
            let streamItem = NSMenuItem(title: "Stream in Place of Mirror (Experimental)", action: #selector(toggleStreamBeta(_:)), keyEquivalent: "")
            streamItem.target = self
            streamItem.state = UserDefaults.standard.bool(forKey: kStreamBetaKey) ? .on : .off
            streamItem.toolTip = "Shows the virtual display with a screen stream. No pink flashes in tests. Uses more GPU, needs Screen Recording permission, and shows about 100 updates each second."
            settingsMenu.addItem(streamItem)
        }

        for item in notchMenuBarItems() { settingsMenu.addItem(item) }

        settingsMenu.addItem(NSMenuItem.separator())

        // Refresh rate submenu
        let refreshMenu = NSMenu()
        let currentRate = UserDefaults.standard.double(forKey: kRefreshRateKey)
        let rates: [(String, Double)] = [
            ("Auto (detect from monitor)", 0.0),
            ("60 Hz (fewer pink flashes)", 60.0),
            ("120 Hz", 120.0),
            ("144 Hz", 144.0),
            ("165 Hz", 165.0),
            ("240 Hz", 240.0),
        ]
        for (title, rate) in rates {
            let item = NSMenuItem(title: title, action: #selector(setRefreshRate(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = rate as NSNumber
            item.state = (currentRate == rate) ? .on : .off
            refreshMenu.addItem(item)
        }
        let refreshItem = NSMenuItem(title: "Refresh Rate", action: nil, keyEquivalent: "")
        refreshItem.submenu = refreshMenu
        settingsMenu.addItem(refreshItem)

        let settingsItem = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        settingsItem.submenu = settingsMenu
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        let checkUpdateItem = NSMenuItem(title: "Check for Updates...", action: #selector(checkForUpdates), keyEquivalent: "")
        checkUpdateItem.target = self
        menu.addItem(checkUpdateItem)

        let aboutItem = NSMenuItem(title: "About G9 Helper", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    /// The reason why the preset is not on the monitor. A window with a message would take
    /// the user out of the game, so only the menu says it.
    private func addOtherAppItem(to menu: NSMenu) {
        let item = NSMenuItem(title: "Waiting for an app in full screen", action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.isHidden = !waitsForOtherApp()
        menu.addItem(item)
        otherAppItem = item
    }

    /// The monitor can change between two rebuilds of the menu, and so can the other
    /// apps. So these rows are checked again each time the menu opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        monitorControlsItem?.isHidden = !g9IsPresent()
        otherAppItem?.isHidden = !waitsForOtherApp()
        endWaitItem?.isHidden = !savedPresetIsOff()
        idleStatusItem?.title = panelOwnModeStatus() ?? "No HiDPI active"
    }

    /// True when the monitor is a Samsung G9. It writes nothing to the log,
    /// because the menu asks at each open.
    func g9IsPresent() -> Bool {
        if isActive && targetExternalDisplayID != 0 { return monitorContext().isG9 }
        var list = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(32, &list, &count) == .success else { return false }
        return list.prefix(Int(count)).contains(where: isG9)
    }

    func isG9(_ displayID: CGDirectDisplayID) -> Bool {
        guard CGDisplayVendorNumber(displayID) == 0x4C2D else { return false }
        var width = 0, height = 0
        if !VDMNativePixelSize(displayID, &width, &height) {
            width = 0
            height = 0
        }
        return MonitorContext.isG9Panel(vendor: 0x4C2D, model: CGDisplayModelNumber(displayID), nativeWidth: width, nativeHeight: height)
    }

    /// A G9, or another monitor with its shape.
    func hasShapeOfG9(_ displayID: CGDirectDisplayID) -> Bool {
        return isG9(displayID) || (nativePixelSize(displayID).map { MonitorContext.isShapeOfG9(width: Int($0.width), height: Int($0.height)) } ?? false)
    }

    /// Panel and mirror state for the Monitor submenu, read when it opens.
    func monitorContext() -> MonitorContext {
        var context = MonitorContext()
        let mirrored = isActive && targetExternalDisplayID != 0
        guard let panel = mirrored ? targetExternalDisplayID : findExternalDisplay() else { return context }
        context.displayID = panel
        context.vendor = CGDisplayVendorNumber(panel)
        context.model = CGDisplayModelNumber(panel)
        context.hiDPIActive = mirrored && currentVirtualID != 0
        context.streamActive = context.hiDPIActive && streamActive

        var width = 0, height = 0
        if mirrored && boundPanelNativeWidth > 0 {
            width = boundPanelNativeWidth
            height = boundPanelNativeHeight
        } else if !VDMNativePixelSize(panel, &width, &height) {
            width = 0
            height = 0
        }
        context.nativeWidth = width
        context.nativeHeight = height
        // A mirrored panel can be offline, and its vendor is then not readable.
        // The preset was applied to the saved monitor, so that one counts.
        var savedVendor: UInt32?, savedModel: UInt32?
        if UserDefaults.standard.object(forKey: kBoundMonitorVendorKey) != nil {
            savedVendor = UInt32(truncatingIfNeeded: UserDefaults.standard.integer(forKey: kBoundMonitorVendorKey))
            savedModel = UInt32(truncatingIfNeeded: UserDefaults.standard.integer(forKey: kBoundMonitorModelKey))
        }
        let gate = MonitorContext.gateIdentity(liveVendor: context.vendor, liveModel: context.model, mirrored: mirrored,
                                               savedVendor: savedVendor, savedModel: savedModel)
        context.isG9 = MonitorContext.isG9Panel(vendor: gate.vendor, model: gate.model, nativeWidth: width, nativeHeight: height)
        context.hasShapeOfG9 = context.isG9 || MonitorContext.isShapeOfG9(width: width, height: height)
        context.isWide = context.hasShapeOfG9 || (width >= 3840 && width >= 3 * height)
        context.gateVendor = gate.vendor
        context.gateModel = gate.model

        if context.hiDPIActive, let mode = CGDisplayCopyDisplayMode(currentVirtualID) {
            context.virtualWidth = mode.pixelWidth
            context.virtualHeight = mode.pixelHeight
            context.refreshRate = boundPanelPinRate > 0 ? boundPanelPinRate : mode.refreshRate
        } else if let mode = CGDisplayCopyDisplayMode(panel) {
            // No mirror: report the signal the panel gets now. In a smaller mode
            // the Mac scales the picture and still sends the native size (measured
            // on an M4 Max with 5120x1440 at 1x on a 7680x2160 panel). The size of
            // the mode counts only when the panel has no native mode at this rate.
            context.refreshRate = mode.refreshRate
            let nativeRates = nativeRefreshRates(panel, includingVRR: true).map { Int($0.rounded()) }
            if !nativeRates.contains(Int(mode.refreshRate.rounded())) {
                context.nativeWidth = mode.pixelWidth
                context.nativeHeight = mode.pixelHeight
            }
            // The native size can be missing for a moment, and the monitor still has its shape.
            if width == 0 && MonitorContext.isShapeOfG9(width: mode.pixelWidth, height: mode.pixelHeight) {
                context.hasShapeOfG9 = true
                context.isWide = true
            }
        }
        return context
    }

    @objc func toggleStartAtLogin(_ sender: NSMenuItem) {
        let wasInstalled = LaunchAgentManager.shared.isInstalled
        let success: Bool
        if wasInstalled {
            success = LaunchAgentManager.shared.uninstall()
            debugLog("Start at Login disabled: \(success)")
        } else {
            success = LaunchAgentManager.shared.install()
            debugLog("Start at Login enabled: \(success)")
        }
        rebuildMenu()
        if !success {
            let alert = NSAlert()
            alert.messageText = wasInstalled ? "Could Not Disable Start at Login" : "Could Not Enable Start at Login"
            alert.informativeText = "Make sure G9 Helper.app is installed in /Applications and try again."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    @objc func toggleAutoApply(_ sender: NSMenuItem) {
        let current = UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey)
        UserDefaults.standard.set(!current, forKey: kAutoApplyOnConnectKey)
        debugLog("Auto-apply on reconnect: \(!current)")
        // A saved preset can be off. From now on it comes with its monitor, or with the next connection of it.
        if !current && savedPresetIsOff() {
            if connectedMonitorMatchesSavedPreset() {
                forgetFailedSetups()
                stopWaitingForMonitor()
                needsNewConnection = true
                monitorMissingSince = nil
            } else {
                waitForMonitor()
            }
        }
        rebuildMenu()
    }

    @objc func toggleAutoRestore(_ sender: NSMenuItem) {
        let current = UserDefaults.standard.bool(forKey: kAutoRestoreKey)
        UserDefaults.standard.set(!current, forKey: kAutoRestoreKey)
        debugLog("Auto-restore after crash: \(!current)")
        rebuildMenu()
    }

    @objc func toggleAutoUpdate(_ sender: NSMenuItem) {
        UpdateChecker.shared.autoCheckEnabled = !UpdateChecker.shared.autoCheckEnabled
        debugLog("Auto-check updates: \(UpdateChecker.shared.autoCheckEnabled)")
        rebuildMenu()
    }

    @objc func toggleHDRBeta(_ sender: NSMenuItem) {
        let newValue = !UserDefaults.standard.bool(forKey: kKeepHDREnabledKey)
        UserDefaults.standard.set(newValue, forKey: kKeepHDREnabledKey)
        debugLog("Keep HDR on (beta): \(newValue)")
        applyHDRPreference()
        rebuildMenu()
    }

    @objc func toggleKeepPrimary(_ sender: NSMenuItem) {
        let newValue = !UserDefaults.standard.bool(forKey: kKeepPrimaryDisplayKey)
        UserDefaults.standard.set(newValue, forKey: kKeepPrimaryDisplayKey)
        debugLog("Keep external as main display: \(newValue)")
        // Apply immediately so enabling it moves the menu bar without waiting
        // for the next mirror setup or wake.
        if newValue {
            applyPrimaryDisplayPreference()
        }
        rebuildMenu()
    }

    /// Apply the "Keep HDR On (Beta)" preference to the current physical mirror
    /// target. Enabling HDR re-applies the panel state macOS otherwise resets on
    /// login; disabling turns it back off. No-op when no mirror target is active
    /// or the target doesn't advertise HDR.
    func applyHDRPreference() {
        let target = targetExternalDisplayID
        guard target != 0 else {
            debugLog("HDR: no active mirror target, skipping")
            return
        }
        let manager = VirtualDisplayManager.shared()
        let want = UserDefaults.standard.bool(forKey: kKeepHDREnabledKey)
        guard manager.displaySupportsHDR(target) else {
            debugLog("HDR: display \(target) does not support HDR, skipping")
            return
        }
        if manager.isHDREnabled(forDisplay: target) == want {
            debugLog("HDR: display \(target) already \(want ? "on" : "off")")
            return
        }
        let ok = manager.setHDREnabled(want, forDisplay: target)
        debugLog("HDR: setHDREnabled(\(want)) for \(target) -> \(ok)")
    }

    // MARK: - Display Arrangement Management

    // Fingerprint based on EDID vendor, model, and serial. Two identical monitors
    // that both report serial zero have the same one. See arrangementKey().
    func displayFingerprint(_ displayID: CGDirectDisplayID) -> String {
        let vendor = CGDisplayVendorNumber(displayID)
        let model = CGDisplayModelNumber(displayID)
        let serial = CGDisplaySerialNumber(displayID)
        return "\(vendor)_\(model)_\(serial)"
    }

    /// The displays that the arrangement code handles: not the virtual display, not
    /// the monitor, not a display in a mirror, and none without an identity or a
    /// place on the desktop.
    func displaysNextTo(_ anchorID: CGDirectDisplayID) -> [(id: CGDirectDisplayID, key: String)] {
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        guard CGGetOnlineDisplayList(32, &displayList, &displayCount) == .success else { return [] }
        var found: [(id: CGDirectDisplayID, key: String)] = []
        for id in displayList[0..<Int(displayCount)] {
            if id == anchorID || id == targetExternalDisplayID { continue }
            if CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay { continue }
            let vendor = CGDisplayVendorNumber(id)
            if isOurVirtualDisplay(id) || vendor == 0x756E6B6E { continue }
            let bounds = CGDisplayBounds(id)
            guard bounds.width > 0 && bounds.height > 0 else { continue }
            found.append((id: id, key: displayFingerprint(id)))
        }
        return found
    }

    /// One arrangement for each size of the anchor and each set of displays next to
    /// it. macOS does the same: with one display more or less, the others have
    /// other places, and the places of two sets must not mix. nil when there is no
    /// other display, or when two of them have the same fingerprint: the app cannot
    /// tell them apart, so macOS places them.
    func arrangementKey(anchorSize: CGSize, displays: [String]) -> String? {
        guard anchorSize.width > 0, anchorSize.height > 0, !displays.isEmpty,
              Set(displays).count == displays.count else { return nil }
        return (["\(Int(anchorSize.width))x\(Int(anchorSize.height))"] + displays.sorted()).joined(separator: " ")
    }

    func currentArrangementKey() -> String? {
        guard currentVirtualID != 0 else { return nil }
        return arrangementKey(anchorSize: CGDisplayBounds(currentVirtualID).size,
                              displays: displaysNextTo(currentVirtualID).map { $0.key })
    }

    /// macOS cannot name a display at this moment, for example just before it goes away. So the set is not known.
    func displaysWithoutIdentity() -> Set<CGDirectDisplayID> {
        var list = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(32, &list, &count)
        return Set(list.prefix(Int(count)).filter { CGDisplayVendorNumber($0) == 0x756E6B6E })
    }

    func savedArrangements() -> [String: [String: [String: Int]]] {
        return UserDefaults.standard.dictionary(forKey: kSavedDisplayArrangementsKey) as? [String: [String: [String: Int]]] ?? [:]
    }

    /// True when another set of displays is online than at the last look, and the
    /// app has an arrangement for it: the lid opens or closes, or a dock monitor
    /// shows up late. Call it at each display change, because it also notes the set.
    func displaysChangedToKnownSet() -> Bool {
        let key = currentArrangementKey()
        let last = lastArrangementKey
        lastArrangementKey = key
        guard let known = key, known != last else { return false }
        return savedArrangements()[known] != nil
    }

    /// Save the relative position of all secondary displays relative to the primary/anchor display.
    /// This allows restoring the multi-monitor layout after virtual displays are recreated.
    func saveCurrentDisplayArrangement(force: Bool = false) {
        if !force {
            guard !isSettingUp && !isRestarting else { return }
        }
        // Displays leave the list one after the other when the screens go to sleep.
        if screensAsleep { return }
        // A game can set another size on the display that it has captured. macOS then
        // moves the others, until the game ends. That end is not always a display change.
        if anotherAppHoldsADisplay() {
            debugLog("Arrangement: save skipped, another app holds a display")
            scheduleSaveDisplayArrangement(after: 30)
            return
        }
        // While a restore waits, the displays are in a temporary layout of macOS or
        // of another app. That layout is not the arrangement of the user.
        if arrangementRestorePending {
            debugLog("Arrangement: save skipped, a restore comes first")
            return
        }
        // With the monitor gone or out of the mirror, macOS moves the other displays
        // to a layout of its own. That layout is not the arrangement of the user.
        if isActive && currentVirtualID != 0 && !monitorShowsVirtualDisplay() {
            debugLog("Arrangement: save skipped, the monitor does not show the virtual display")
            return
        }
        // A game can set another size on the virtual display. macOS then moves the
        // other displays, until the size of the preset is back.
        if isActive && !virtualDisplayHasPresetSize() {
            debugLog("Arrangement: save skipped, the virtual display has another size")
            return
        }

        // Not `now >= suppressArrangementSaveUntil`: the generic comparison of Date
        // uses a Foundation function that early betas of macOS 27.2 do not have.
        let wait = suppressArrangementSaveUntil.timeIntervalSince(Date())
        guard wait <= 0 else {
            let delay = max(0.1, wait + 0.1)
            debugLog("Arrangement: save suppressed during configuration transition, rescheduling in \(String(format: "%.2f", delay))s")
            saveArrangementTimer?.invalidate()
            saveArrangementTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                self?.saveCurrentDisplayArrangement()
            }
            return
        }

        let anchorID: CGDirectDisplayID
        if isActive && currentVirtualID != 0 {
            anchorID = currentVirtualID
        } else if let external = findExternalDisplay() {
            anchorID = external
        } else {
            return
        }

        noteOtherMonitors()
        let anchorBounds = CGDisplayBounds(anchorID)
        let others = displaysNextTo(anchorID)
        // With no second display there is nothing to save.
        guard let key = arrangementKey(anchorSize: anchorBounds.size, displays: others.map { $0.key }) else { return }
        // Another display came or went, and the look at that change is still to come. It
        // puts a known arrangement back. Until then, the places are those of macOS.
        if isActive && currentVirtualID != 0 && key != lastArrangementKey {
            debugLog("Arrangement: save skipped, another display came or went")
            return
        }
        var arrangements = savedArrangements()
        // Without a preset the monitor is the anchor, at the size that macOS picked.
        // It can have the size of a preset, and then the arrangement of the preset stays.
        if !isActive && arrangements[key] != nil { return }

        var places: [String: [String: Int]] = [:]
        for other in others {
            let bounds = CGDisplayBounds(other.id)
            let relX = Int(bounds.origin.x - anchorBounds.origin.x)
            let relY = Int(bounds.origin.y - anchorBounds.origin.y)
            places[other.key] = [
                "relX": relX,
                "relY": relY,
                "width": Int(bounds.width),
                "height": Int(bounds.height)
            ]
            debugLog("Arrangement: display \(other.id) is at (\(relX), \(relY)) from the anchor")
        }

        // The main display belongs to the arrangement of this set of displays. With
        // the lid closed, macOS picks another one, and that is not the user's choice.
        // The stream makes the virtual display the main display, and that is not
        // the user's choice either.
        let currentMainID = CGMainDisplayID()
        let mainIsAnchor = currentMainID == anchorID || CGDisplayMirrorsDisplay(currentMainID) == anchorID
        if !streamActive {
            var mainDisplays = UserDefaults.standard.dictionary(forKey: kSavedMainDisplayFingerprintKey) as? [String: String] ?? [:]
            mainDisplays[key] = mainIsAnchor ? "anchor" : displayFingerprint(currentMainID)
            UserDefaults.standard.set(mainDisplays, forKey: kSavedMainDisplayFingerprintKey)
        }

        arrangements[key] = places
        UserDefaults.standard.set(arrangements, forKey: kSavedDisplayArrangementsKey)
        debugLog("Arrangement: saved \(others.count) other display(s) for \(Int(anchorBounds.width))x\(Int(anchorBounds.height)), main display \(mainIsAnchor ? "is the anchor" : "\(currentMainID)")")
    }

    func scheduleSaveDisplayArrangement(after seconds: TimeInterval = 1.5) {
        saveArrangementTimer?.invalidate()
        saveArrangementTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.saveCurrentDisplayArrangement()
        }
    }

    /// Bring the arrangement of the user back in a moment. Until then nothing is
    /// saved: macOS or another app has just placed the displays.
    func scheduleArrangementRestore() {
        suppressArrangementSaving(for: 4.0)
        arrangementRestorePending = true
        arrangementRestoreRequests += 1
        let generation = setupGeneration, request = arrangementRestoreRequests
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            // Only the last request counts: macOS can still move displays before it.
            guard let self = self, generation == self.setupGeneration,
                  request == self.arrangementRestoreRequests else { return }
            self.restoreArrangementWhenPanelModeIsOurs()
        }
    }

    /// The monitor shows the virtual display, through the mirror or the stream.
    /// The mirror is readable on a monitor that is not in the online list, too.
    func monitorShowsVirtualDisplay() -> Bool {
        return streamActive || (targetExternalDisplayID != 0 && currentVirtualID != 0
            && CGDisplayMirrorsDisplay(targetExternalDisplayID) == currentVirtualID)
    }

    /// False while another app holds a small mode on the virtual display.
    func virtualDisplayHasPresetSize() -> Bool {
        guard currentVirtualID != 0, let config = virtualDisplayConfig else { return true }
        let size = CGDisplayBounds(currentVirtualID).size
        return Int(size.width) == Int(config.logicalWidth) && Int(size.height) == Int(config.logicalHeight)
    }

    /// Restore the arrangement after a mirror re-attach, but not while another
    /// app holds a mode of its own on the monitor. A PowerPoint slide show with
    /// a second display takes the monitor out of the mirror and sets it to
    /// 1920x1080, for PowerPoint only. A display configuration from this app at
    /// that time makes macOS keep that mode after PowerPoint releases it
    /// (measured on a 57" G9: the monitor stayed at 1920x1080 after the show).
    /// In a mirror that is ours, the monitor has the size of the virtual display.
    func restoreArrangementWhenPanelModeIsOurs() {
        // Asleep, the wake asks for this look again.
        guard arrangementRestorePending, isActive, currentVirtualID != 0, !screensAsleep else { return }
        // The size of a monitor that is not in the online list is not readable, and
        // with the stream the monitor has a size of its own.
        let panelSize = CGDisplayBounds(targetExternalDisplayID).size
        let virtualSize = CGDisplayBounds(currentVirtualID).size
        let sizeCounts = !streamActive && displayIsOnline(targetExternalDisplayID)
        if sizeCounts && panelSize == virtualSize { mirroredPanelHasVirtualSize = true }
        let anotherSize = sizeCounts && mirroredPanelHasVirtualSize && panelSize != virtualSize
        // macOS refuses to move a display while another app has captured one.
        if !monitorShowsVirtualDisplay() || anotherSize || anotherAppHoldsADisplay() {
            if !arrangementWaitLogged {
                arrangementWaitLogged = true
                debugLog("Arrangement: the monitor is at \(Int(panelSize.width))x\(Int(panelSize.height)), the virtual display is \(Int(virtualSize.width))x\(Int(virtualSize.height)); another app holds a display or the monitor is away, restore waits")
            }
            return
        }
        restoreArrangementNow()
    }

    /// Put the saved arrangement back. Without one for these displays, the setting
    /// for the main display counts, and what macOS shows now is saved.
    func restoreArrangementNow() {
        arrangementWaitLogged = false
        let result = restoreDisplayArrangement()
        if result == .inPlace { return }
        if UserDefaults.standard.bool(forKey: kKeepPrimaryDisplayKey) {
            applyPrimaryDisplayPreference()
        }
        if result == .nothingSaved { scheduleSaveDisplayArrangement() }
    }

    enum ArrangementRestore { case inPlace, nothingSaved, failed }

    /// Restore the relative arrangement of secondary displays with anchorID at (0, 0).
    func restoreDisplayArrangement() -> ArrangementRestore {
        arrangementRestorePending = false
        let anchorID = currentVirtualID != 0 ? currentVirtualID : targetExternalDisplayID
        guard anchorID != 0 else {
            debugLog("Arrangement: no active anchor display, skipping restore")
            return .failed
        }

        noteOtherMonitors()
        let currentAnchorBounds = CGDisplayBounds(anchorID)
        let anchorSize = "\(Int(currentAnchorBounds.width))x\(Int(currentAnchorBounds.height))"
        let others = displaysNextTo(anchorID)
        guard let key = arrangementKey(anchorSize: currentAnchorBounds.size, displays: others.map { $0.key }) else {
            debugLog(others.isEmpty ? "Arrangement: no other display"
                                    : "Arrangement: two of the \(others.count) other displays have the same identity, macOS places them")
            return .nothingSaved
        }
        guard let places = savedArrangements()[key] else {
            debugLog("Arrangement: none saved for \(anchorSize) with these \(others.count) other display(s), macOS places them")
            return .nothingSaved
        }

        var displaysToConfigure: [(id: CGDirectDisplayID, key: String, targetX: Int32, targetY: Int32)] = []
        var frames = [CGRect(origin: .zero, size: currentAnchorBounds.size)]
        for other in others {
            guard let relX = places[other.key]?["relX"], let relY = places[other.key]?["relY"] else { return .nothingSaved }
            displaysToConfigure.append((id: other.id, key: other.key, targetX: Int32(relX), targetY: Int32(relY)))
            frames.append(CGRect(origin: CGPoint(x: relX, y: relY), size: CGDisplayBounds(other.id).size))
        }
        // A display can have another resolution than at the save, and no longer fit.
        for i in frames.indices where frames[(i + 1)...].contains(where: { $0.intersects(frames[i]) }) {
            debugLog("Arrangement: the saved places overlap at the present resolutions, macOS places the displays")
            return .nothingSaved
        }

        // The stream needs the virtual display as the main display.
        let keepPrimary = UserDefaults.standard.bool(forKey: kKeepPrimaryDisplayKey) || streamActive
        let savedMain = (UserDefaults.standard.dictionary(forKey: kSavedMainDisplayFingerprintKey) as? [String: String])?[key]

        var shiftX: Int32 = 0
        var shiftY: Int32 = 0

        // If user didn't request anchor as main display, and target wasn't main when activated:
        if !keepPrimary && savedMain != "anchor" {
            if let mainSec = displaysToConfigure.first(where: { $0.key == savedMain }) {
                shiftX = -mainSec.targetX
                shiftY = -mainSec.targetY
                debugLog("Arrangement: display \(mainSec.id) stays the main display, shift (\(shiftX), \(shiftY))")
            } else {
                // The saved main display is not one of these displays.
                // Keep whichever display is currently main at (0, 0) so anchor is not promoted.
                let currentMain = CGMainDisplayID()
                if let curMainSec = displaysToConfigure.first(where: { $0.id == currentMain }) {
                    shiftX = -curMainSec.targetX
                    shiftY = -curMainSec.targetY
                    debugLog("Arrangement: saved main offline, keeping current main display \(currentMain) at (0, 0) via shift (\(shiftX), \(shiftY))")
                }
            }
        }

        let finalAnchorX = shiftX
        let finalAnchorY = shiftY
        for i in 0..<displaysToConfigure.count {
            displaysToConfigure[i].targetX += shiftX
            displaysToConfigure[i].targetY += shiftY
        }

        let anchorMatches = Int32(currentAnchorBounds.origin.x) == finalAnchorX && Int32(currentAnchorBounds.origin.y) == finalAnchorY
        let allSecondariesMatch = displaysToConfigure.allSatisfy { item in
            let bounds = CGDisplayBounds(item.id)
            return Int32(bounds.origin.x) == item.targetX && Int32(bounds.origin.y) == item.targetY
        }

        if anchorMatches && allSecondariesMatch {
            debugLog("Arrangement: displays already correctly positioned for \(anchorSize)")
            return .inPlace
        }

        debugLog("Arrangement: restoring positions for \(displaysToConfigure.count) display(s) on anchor \(anchorSize)...")

        suppressArrangementSaving(for: 4.0)

        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else {
            debugLog("Arrangement: begin display configuration failed")
            return .failed
        }

        let errAnchor = CGConfigureDisplayOrigin(config, anchorID, finalAnchorX, finalAnchorY)
        if errAnchor != .success {
            debugLog("Arrangement: configure origin failed for anchor \(anchorID) (\(errAnchor.rawValue))")
            CGCancelDisplayConfiguration(config)
            return .failed
        }

        for item in displaysToConfigure {
            let err = CGConfigureDisplayOrigin(config, item.id, item.targetX, item.targetY)
            if err != .success {
                debugLog("Arrangement: configure origin failed for display \(item.id) (\(err.rawValue))")
                CGCancelDisplayConfiguration(config)
                return .failed
            }
            debugLog("Arrangement: placed display \(item.id) at (\(item.targetX), \(item.targetY))")
        }

        let result = CGCompleteDisplayConfiguration(config, .forSession)
        let ok = (result == .success)
        debugLog("Arrangement: completed configuration -> \(ok ? "success" : "failed (\(result.rawValue))")")
        return ok ? .inPlace : .failed
    }

    /// Make the given display the main display (the one that owns the menu bar).
    /// macOS designates whichever display sits at global origin (0,0) as the main
    /// display, so we translate the whole arrangement by the target's current
    /// origin — keeping every display's relative position while landing the target
    /// at (0,0). Returns true if the target is (or becomes) the main display.
    func setMainDisplay(_ targetID: CGDirectDisplayID) -> Bool {
        guard targetID != 0 else { return false }

        if CGMainDisplayID() == targetID {
            debugLog("Primary: display \(targetID) is already the main display")
            return true
        }

        let targetOrigin = CGDisplayBounds(targetID).origin
        if targetOrigin == .zero {
            debugLog("Primary: display \(targetID) already at origin (0,0)")
            return true
        }

        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else {
            debugLog("Primary: begin display configuration failed")
            return false
        }

        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)

        suppressArrangementSaving(for: 4.0)

        for i in 0..<Int(displayCount) {
            let id = displayList[i]
            // It follows its source. A place of its own takes it out of the mirror.
            if CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay { continue }
            let bounds = CGDisplayBounds(id)
            let newX = Int32(bounds.origin.x - targetOrigin.x)
            let newY = Int32(bounds.origin.y - targetOrigin.y)
            let err = CGConfigureDisplayOrigin(config, id, newX, newY)
            if err != .success {
                // Abort rather than commit a partial arrangement (a display
                // can disappear mid-transaction during wake).
                debugLog("Primary: configure origin failed for display \(id) (\(err.rawValue)), cancelling")
                CGCancelDisplayConfiguration(config)
                return false
            }
        }

        // Session-scoped (not permanent) to avoid the ColorSync profile
        // persistence I/O that can stall the daemon — we re-assert on every
        // mirror setup and wake anyway.
        let result = CGCompleteDisplayConfiguration(config, .forSession)
        let ok = result == .success
        debugLog("Primary: set display \(targetID) as main -> \(ok ? "ok" : "failed (\(result.rawValue))")")
        return ok
    }

    /// Apply the "Keep External as Main Display" preference. macOS resets the
    /// main display back to the built-in screen after sleep/wake, so we re-assert
    /// the external monitor as primary once the mirror is established. The mirror
    /// set's master is the virtual display (the physical monitor mirrors it), so
    /// that's what we promote to origin (0,0). No-op when disabled or inactive.
    func applyPrimaryDisplayPreference() {
        guard UserDefaults.standard.bool(forKey: kKeepPrimaryDisplayKey) else { return }

        // Prefer the virtual display (the mirror master that owns the desktop);
        // fall back to the physical target if we somehow don't have it.
        let anchor = currentVirtualID != 0 ? currentVirtualID : targetExternalDisplayID
        guard anchor != 0 else {
            debugLog("Primary: no active display to promote, skipping")
            return
        }
        _ = setMainDisplay(anchor)
    }

    @objc func setRefreshRate(_ sender: NSMenuItem) {
        guard let rate = sender.representedObject as? NSNumber else { return }
        let oldRate = UserDefaults.standard.double(forKey: kRefreshRateKey)
        UserDefaults.standard.set(rate.doubleValue, forKey: kRefreshRateKey)
        debugLog("Refresh rate set to: \(rate.doubleValue == 0 ? "Auto" : "\(rate.doubleValue) Hz")")

        // The rate of a live virtual display cannot change, so we relaunch. The saved
        // preset is already in kLastPresetKey from when it was applied, so
        // checkAndRestoreFromCrash() will re-apply it with the new rate.
        if (isActive || hasOrphanedVirtualDisplay()) && oldRate != rate.doubleValue {
            debugLog("Active display present, relaunching to apply new refresh rate...")
            saveCurrentDisplayArrangement(force: true)
            isRestarting = true
            StatusWindowController.shared.show(message: "Applying refresh rate...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                relaunchApp()
            }
            return
        }
        rebuildMenu()
    }

    @objc func openPinkFlashesHelp() {
        if let url = URL(string: "https://github.com/knightynite/HiDPIVirtualDisplay/blob/main/docs/pink-flashes.md") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func checkForUpdates() {
        UpdateChecker.shared.checkForUpdatesManually()
    }

    @objc func showAbout() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let alert = NSAlert()
        alert.messageText = "G9 Helper"
        alert.informativeText = """
            Version \(version)

            Unlock crisp HiDPI scaling on Samsung Odyssey G9 and other large monitors.

            Created by AL in Dallas
            """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    func addPresetItem(to menu: NSMenu, preset: String, title: String) {
        let item = NSMenuItem(title: title, action: #selector(applyPreset(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = preset
        menu.addItem(item)
    }

    func addCustomScaleItem(to menu: NSMenu, nativeWidth: UInt32, nativeHeight: UInt32, ppi: UInt32) {
        menu.addItem(NSMenuItem.separator())
        let item = NSMenuItem(title: "Custom Scale...", action: #selector(showCustomScale(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = ["width": nativeWidth, "height": nativeHeight, "ppi": ppi] as [String: UInt32]
        menu.addItem(item)
    }

    @objc func showCustomScale(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String: UInt32],
              let nativeW = info["width"],
              let nativeH = info["height"],
              let ppi = info["ppi"] else { return }

        CustomScaleWindowController.shared.show(nativeWidth: nativeW, nativeHeight: nativeH, ppi: ppi) { [weak self] config in
            self?.applyCustomConfig(config)
        }
    }

    func applyCustomConfig(_ config: PresetConfig) {
        // Save custom config to UserDefaults for crash recovery
        let customDict: [String: Any] = [
            "name": config.name,
            "width": config.width,
            "height": config.height,
            "logicalWidth": config.logicalWidth,
            "logicalHeight": config.logicalHeight,
            "ppi": config.ppi,
            "hiDPI": config.hiDPI
        ]
        UserDefaults.standard.set(customDict, forKey: "customPresetConfig")
        applyPickedPreset(config, name: "custom-\(config.logicalWidth)x\(config.logicalHeight)")
    }

    /// A preset comes now, or none has to. A flag from an earlier disconnect would make the
    /// next start of the app wait for a display change. When the monitor is not there, that
    /// start sets the flag again. False when the monitor was not away.
    @discardableResult
    func stopWaitingForMonitor() -> Bool {
        let wasAway = UserDefaults.standard.bool(forKey: kWasDisconnectedKey)
        wasDisconnected = false
        UserDefaults.standard.set(false, forKey: kWasDisconnectedKey)
        return wasAway
    }

    @objc func applyPreset(_ sender: NSMenuItem) {
        guard let presetName = sender.representedObject as? String else { return }
        debugLog(">>> Applying preset: \(presetName)")

        guard let config = presetConfigs[presetName] else {
            debugLog("ERROR: Unknown preset \(presetName)")
            return
        }
        applyPickedPreset(config, name: presetName)
    }

    func applyPickedPreset(_ config: PresetConfig, name presetName: String) {
        forgetFailedSetups()
        presetWaits = false
        // The monitor that was saved before the choice. The user can choose again while a setup runs, and
        // that setup can have saved a monitor already.
        let before = isSettingUp && savedBeforeChoice?.generation == setupGeneration ? savedBeforeChoice?.monitor : savedMonitor()
        takeTheG9(for: config, savedBefore: before)
        // The preset is for the monitor that is there now, also when another one is saved. But a saved
        // G9 can be in a dropout, and then a preset with its shape waits for it. The menu has no other
        // preset for a monitor with 3840x1200, so that one does not wait.
        let waitsForG9 = config.hasShapeOfG9 && !monitorContext().isWide
            && UserDefaults.standard.integer(forKey: kBoundMonitorVendorKey) == 0x4C2D
        let pickedDisplay = waitsForG9 ? nil : findExternalDisplay()
        var picked = pickedDisplay.map(monitorIdentity)
        let pickedSize = pickedDisplay.flatMap(nativePixelSize)
        if let display = pickedDisplay, let monitor = picked { noteOtherMonitors(than: monitor, size: pickedSize, nextTo: display) }
        // After a restart or a crash the app knows only the saved monitor. With a preset on, that is the one in use.
        let restarts = isActive || hasOrphanedVirtualDisplay()
        if let picked = picked, savedMonitor() == nil || (restarts && !isActive) { saveMonitorFingerprint(picked, size: pickedSize) }

        // If a virtual display is already active, restart the app to switch. That removes
        // the old display in every case, also one of an earlier process, and
        // checkAndRestoreFromCrash() applies the new preset on relaunch.
        if restarts {
            debugLog("Active display exists, saving new preset and restarting to switch cleanly...")
            stopWaitingForMonitor()
            saveCurrentDisplayArrangement(force: true)
            setupGeneration += 1   // a restore that is about to start would save the old preset again
            isRestarting = true
            StatusWindowController.shared.show(message: "Switching preset...")
            saveCurrentPreset(presetName)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                relaunchApp()
            }
            return
        }

        // Mark that we're setting up (don't trigger cleanup during setup)
        saveCurrentDisplayArrangement()
        isSettingUp = true
        setupGeneration += 1
        let generation = setupGeneration
        savedBeforeChoice = (generation, before)

        // Show status window
        StatusWindowController.shared.show(message: "Preparing display configuration...")

        // Save the preset for crash recovery
        saveCurrentPreset(presetName)

        // Schedule creation after a delay using DispatchQueue instead of Timer
        // This gives us better control over autorelease pool behavior
        debugLog("Scheduling display creation in 1.5 seconds...")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self else { return }
            if generation == self.setupGeneration {
                // macOS can read the identity of the monitor some moments after the choice. What was
                // known at the choice stays: another monitor can have the display ID now.
                if let display = pickedDisplay, let first = picked, !self.isComplete(first),
                   !MonitorContext.vendorIsUnreadable(CGDisplayVendorNumber(display)), self.canBeTheSame(first, self.monitorIdentity(display)) {
                    picked = self.together(first, self.monitorIdentity(display))
                }
                // Without the saved monitor, the preset is for the one that was there at the choice.
                // When that one went away since then, another one must not get the preset. When none
                // was there, a G9 that came since then gets a preset with its shape.
                if !self.connectedMonitorMatchesSavedPreset() {
                    if let picked = picked { self.saveMonitorFingerprint(picked, size: pickedSize) } else { self.takeTheG9(for: config, savedBefore: before) }
                    let monitor = self.monitorContext()
                    if picked == nil && config.hasShapeOfG9 && monitor.hasShapeOfG9 { self.saveMonitor(monitor.displayID) }
                }
                // A monitor that went away since the choice keeps its preset.
                if self.connectedMonitorMatchesSavedPreset() { self.takeTheG9(for: config, savedBefore: before) }
            }
            autoreleasepool {
                self.createVirtualDisplayAsync(config: config, generation: generation)
            }
        }
    }

    /// The user picked a preset with the shape of a G9 (32:9). When a G9 is there and the setup
    /// would take another monitor, the G9 is the monitor of the preset from now on. Versions
    /// before 1.3.2 could save the other one, for example when the G9 dropped out during a setup.
    func takeTheG9(for config: PresetConfig, savedBefore: MonitorIdentity?) {
        guard config.hasShapeOfG9 else { return }
        // The monitor in use, or the one that the setup would take. The one in use can be out of the
        // display list, in the mirror or in a dropout. The context then has what the setup read.
        // Another maker can have a monitor of this shape too. It keeps the preset when it has it, or
        // when it was the saved one before the choice. If not, a G9 comes first.
        let monitor = monitorContext()
        if monitor.isG9 { return }
        if monitor.hasShapeOfG9 && (isActive || (savedBefore.map { matches($0, monitor.displayID) } ?? false)) { return }
        var list = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(32, &list, &count)
        // "unkn": macOS has not read the identity yet, so the app cannot save that one.
        let there = list.prefix(Int(count)).filter { !isOurVirtualDisplay($0) && CGDisplayVendorNumber($0) != 0x756E6B6E }
            .sorted { CGDisplayScreenSize($0).width > CGDisplayScreenSize($1).width }
        guard let wide = there.first(where: isG9) ?? (monitor.hasShapeOfG9 ? nil : there.first(where: hasShapeOfG9)) else { return }
        debugLog("A preset with the shape of a G9: it goes to display \(wide)")
        saveMonitor(wide)
    }

    // Disable HiDPI when user explicitly requests it - clears preset (no auto-restore)
    func disableHiDPISync() {
        debugLog("Disabling HiDPI (user action) - currentVirtualID: \(currentVirtualID)")
        setupGeneration += 1  // Cancel any in-flight setup steps
        isSettingUp = false   // A cancelled setup step won't clear this itself
        StatusWindowController.shared.hide()   // and won't close its window

        saveCurrentDisplayArrangement()

        let manager = VirtualDisplayManager.shared()

        // Reset ALL mirroring to ensure clean state
        stopStream(restorePanel: true)
        manager.resetAllMirroring()

        // Destroy our virtual display
        manager.destroyAllVirtualDisplays()

        currentVirtualID = 0
        targetExternalDisplayID = 0
        isActive = false
        currentPresetName = ""

        // Clear saved preset - user explicitly disabled, don't auto-restore
        clearSavedPreset()

        // Also clear the disconnected flag since user is taking explicit action
        wasDisconnected = false
        UserDefaults.standard.set(false, forKey: kWasDisconnectedKey)

        debugLog("HiDPI disabled (preset cleared)")
    }

    /// Find the highest refresh rate the panel supports *at its native pixel
    /// grid*. More reliable than CGDisplayCopyDisplayMode for "Auto" because the
    /// current mode can briefly report a transient low rate during the
    /// teardown/recreate window after a relaunch.
    ///
    /// Rates that only exist on smaller modes are deliberately excluded. Taking
    /// the max across every mode used to pick a rate the panel can only reach by
    /// shrinking, and the mirror pin would then drop the panel below native to
    /// reach it. On a bandwidth limited link (HDMI on a base M4 driving a dual
    /// 4K panel, say) that turned a 120 Hz request into a half-resolution
    /// desktop the monitor had to upscale.
    func maxSupportedRefreshRate(_ displayID: CGDirectDisplayID) -> Double {
        if let best = nativeRefreshRates(displayID).max() {
            return best
        }

        // Native size unreadable or it publishes no rate at all (some panels
        // report 0 Hz for their only mode). Fall back to the old whole-list max.
        // VRR modes are excluded here too — their advertised (maximum) rate is
        // one the pin can't hold the panel at, so handing it back would leave
        // the virtual source and the panel at different rates.
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] else {
            return 60.0
        }
        let rates = modes.compactMap { mode -> Double? in
            guard mode.refreshRate > 0, !VDMDisplayModeIsVRR(displayID, mode) else { return nil }
            return mode.refreshRate
        }
        return rates.max() ?? 60.0
    }

    /// Every refresh rate the panel offers on its native pixel grid, ascending.
    /// Empty when the native size can't be read or the panel publishes no rate
    /// there, in which case callers keep their pre-1.2.6 behavior.
    /// `includingVRR` adds the variable rates, for a readout only.
    func nativeRefreshRates(_ displayID: CGDirectDisplayID, includingVRR: Bool = false) -> [Double] {
        var nativeWidth = 0, nativeHeight = 0
        guard VDMNativePixelSize(displayID, &nativeWidth, &nativeHeight) else { return [] }
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] else {
            return []
        }
        // Same eligibility test the pin uses. A rate that only exists on a mode
        // the pin would skip is a rate we must not hand back, or the virtual
        // source and the panel end up running at different rates. That includes
        // VRR (Adaptive Sync) modes: with Adaptive Sync on in the monitor's OSD
        // the top rate may exist only as a variable mode, and pinning that mode
        // breaks the hardware cursor (issue #7).
        let rates = modes.compactMap { mode -> Double? in
            guard mode.isUsableForDesktopGUI(), mode.isNativeGrid(nativeWidth, nativeHeight),
                  mode.refreshRate > 0,
                  includingVRR || !VDMDisplayModeIsVRR(displayID, mode) else { return nil }
            return mode.refreshRate
        }
        return Array(Set(rates)).sorted()
    }

    /// Get the refresh rate for the virtual display.
    ///
    /// Auto = the panel's highest rate at native resolution. A custom rate is
    /// snapped to one the panel actually offers at native, never merely clamped:
    /// the same value pins the physical target, so handing back a rate the panel
    /// doesn't have at native would leave the virtual source and the panel
    /// running at different rates, which is the uneven pacing the pin exists to
    /// prevent. When the request falls between two supported rates we snap down,
    /// since a user who lowered the rate usually did so to stop flicker.
    func getDisplayRefreshRate(_ displayID: CGDirectDisplayID) -> Double {
        let maxRate = maxSupportedRefreshRate(displayID)
        let customRate = UserDefaults.standard.double(forKey: kRefreshRateKey)
        guard customRate > 0 else {
            debugLog("Auto: using \(maxRate) Hz, the panel's fastest mode at native resolution")
            return maxRate
        }

        let supported = nativeRefreshRates(displayID)
        guard !supported.isEmpty else {
            // Native rates unknown, so fall back to the old clamp.
            if customRate > maxRate + 0.5 {
                debugLog("Requested \(customRate) Hz exceeds panel max (\(maxRate) Hz), using \(maxRate) Hz")
                return maxRate
            }
            debugLog("Using custom refresh rate: \(customRate) Hz (native rates unknown)")
            return customRate
        }

        if let exact = supported.first(where: { abs($0 - customRate) <= 0.5 }) {
            debugLog("Using custom refresh rate: \(exact) Hz (panel offers \(supported) Hz at native)")
            return exact
        }

        let snapped = supported.last(where: { $0 < customRate }) ?? supported[0]
        debugLog("Requested \(customRate) Hz isn't available at native resolution (panel offers \(supported) Hz), using \(snapped) Hz")
        return snapped
    }

    func nativePixelSize(_ displayID: CGDirectDisplayID) -> CGSize? {
        var width = 0, height = 0
        guard VDMNativePixelSize(displayID, &width, &height) else { return nil }
        return CGSize(width: width, height: height)
    }

    /// One-line summary of what the panel offers, written to the log whenever we
    /// set up a mirror. Bug reports about softness or refresh rate are almost
    /// always answered by this line, and asking a reporter to enumerate modes by
    /// hand is a round trip nobody enjoys.
    func logPanelModeSummary(_ displayID: CGDirectDisplayID) -> CGSize? {
        guard let size = nativePixelSize(displayID) else {
            debugLog("Panel \(displayID): native size unreadable")
            return nil
        }
        let nativeWidth = Int(size.width), nativeHeight = Int(size.height)
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode]) ?? []
        let atNative = nativeRefreshRates(displayID).map { Int($0.rounded()) }
        let anyRates = Set(modes.compactMap { $0.refreshRate > 0 ? Int($0.refreshRate.rounded()) : nil }).sorted()
        let vrrCount = modes.filter { VDMDisplayModeIsVRR(displayID, $0) }.count
        debugLog("Panel \(displayID): native \(nativeWidth)x\(nativeHeight), fixed rates at native \(atNative) Hz, all rates \(anyRates) Hz, adaptive sync \(vrrCount > 0 ? "ON (\(vrrCount) VRR modes)" : "off")")
        return size
    }

    /// True when the panel has a fixed mode of its own with the preset's point
    /// and pixel size, and the preset either asks for it or would otherwise
    /// mirror a virtual display with exactly the panel's native pixels.
    func presetUsesPanelOwnMode(_ config: PresetConfig, panel: CGDirectDisplayID) -> Bool {
        var nativeWidth = 0, nativeHeight = 0
        let equalsNativeGrid = VDMNativePixelSize(panel, &nativeWidth, &nativeHeight)
            && Int(config.width) == nativeWidth && Int(config.height) == nativeHeight
        guard config.panelOwnMode || equalsNativeGrid else { return false }
        let offered = VirtualDisplayManager.shared().panel(
            panel,
            hasModeWithPointWidth: Int(config.logicalWidth), pointHeight: Int(config.logicalHeight),
            pixelWidth: Int(config.width), pixelHeight: Int(config.height))
        if !offered {
            debugLog("Panel \(panel) offers no \(config.logicalWidth)x\(config.logicalHeight) mode on \(config.width)x\(config.height) pixels")
        }
        // An explicit panel mode the panel lacks falls through to the caller,
        // which reports the failure. A 2.0x preset falls back to the mirror.
        return offered || config.panelOwnMode
    }

    /// Put the panel in its own mode and stop there. Nothing of ours stays
    /// attached afterwards, so there is no preset to restore and nothing to
    /// monitor: macOS remembers the mode for this panel like any other.
    func applyPanelOwnMode(config: PresetConfig, externalID: CGDirectDisplayID) {
        let rate = getDisplayRefreshRate(externalID)
        let label = "\(config.logicalWidth)×\(config.logicalHeight)\(config.hiDPI ? " HiDPI" : "")"
        debugLog("Preset needs no virtual display, switching panel \(externalID) to its own \(label) mode at \(rate) Hz")
        removeDisplayOfReplacedSetup()
        let ok = VirtualDisplayManager.shared().setPanelMode(
            externalID,
            pointWidth: Int(config.logicalWidth), pointHeight: Int(config.logicalHeight),
            pixelWidth: Int(config.width), pixelHeight: Int(config.height),
            atRate: rate)

        isSettingUp = false
        isActive = false
        currentPresetName = ""
        targetExternalDisplayID = 0
        wasDisconnected = false
        UserDefaults.standard.set(false, forKey: kWasDisconnectedKey)
        // Nothing to restore after a crash or a reconnect.
        clearSavedPreset()

        if ok {
            panelOwnModeNote = (externalID, Int(config.logicalWidth), Int(config.logicalHeight), Int(config.width), "Panel mode: \(label) (no virtual display)")
            debugLog(">>> Panel is in its own \(label) mode, no virtual display in use")
            StatusWindowController.shared.updateStatus("Panel set to \(label), no virtual display needed")
        } else {
            panelOwnModeNote = nil
            debugLog("ERROR: could not switch the panel to its own \(label) mode")
            StatusWindowController.shared.updateStatus(anotherAppHoldsADisplay()
                ? "An app in full screen blocks this change. Choose the preset again when it ends."
                : "The monitor does not offer \(label)")
        }
        StatusWindowController.shared.hide(after: 2.5)
        rebuildMenu()
    }

    /// Menu line for a panel we switched to its own mode, as long as the panel
    /// is still in it. Cheap: one mode read, no display enumeration.
    func panelOwnModeStatus() -> String? {
        guard let note = panelOwnModeNote, CGDisplayIsOnline(note.display) != 0,
              let mode = CGDisplayCopyDisplayMode(note.display),
              mode.width == note.pointWidth, mode.height == note.pointHeight,
              mode.pixelWidth == note.pixelWidth else { return nil }
        return note.title
    }

    /// The mirror was reported as set up but is not attached once the display
    /// configuration has settled. Seen with a virtual display whose pixels
    /// equal the panel's: the panel is left at its native grid at 1x, which on
    /// a dual 4K panel is unreadably small. Tear down, put the panel back in
    /// its default HiDPI mode and say so. One more attempt comes first, because
    /// another app can end the mirror too, and the preset must not go for that.
    func handleDroppedMirror(externalID: CGDirectDisplayID, virtualID: CGDirectDisplayID, config: PresetConfig, generation: Int, look: Int = 1) {
        guard generation == setupGeneration, isActive, currentVirtualID == virtualID, targetExternalDisplayID == externalID,
              CGDisplayMirrorsDisplay(externalID) != virtualID, !isAnotherMonitor(externalID) else { return }
        // A monitor that has left, or that macOS cannot name ("unkn"), cannot mirror. Nor can one in a sleep or a
        // game. So this end says nothing about the preset, and it stays. The looks each 30 s put the mirror back.
        let isAway = !displayIsOnline(externalID) || CGDisplayVendorNumber(externalID) == 0x756E6B6E
        if isAway || anotherAppHoldsADisplay() || screensAsleep {
            debugLog("The monitor is away, the screens are asleep or another app holds a display. The mirror waits")
            monitorWasAway = true
            return
        }
        let accepted = look >= 2 && ensureMirrorIntact()
        if accepted && CGDisplayMirrorsDisplay(externalID) != virtualID {
            debugLog("macOS accepts the mirror and nothing changes: another app keeps the monitor, for example for a slide show")
            monitorWasAway = true
            return
        }
        if look < 3 || (accepted && look < 5) {
            // When a game ends, macOS needs a moment to put the mirror back (measured: up to 0.4 s). And a mirror
            // that does not hold is gone after a second. One that the third look puts back gets time to show that too.
            DispatchQueue.main.asyncAfter(deadline: .now() + (look == 1 ? 1 : 2)) { [weak self] in
                self?.handleDroppedMirror(externalID: externalID, virtualID: virtualID, config: config, generation: generation, look: look + 1)
            }
            return
        }
        debugLog("ERROR: mirror \(virtualID) -> \(externalID) is not attached after setup, undoing")
        stopStream(restorePanel: true)
        let manager = VirtualDisplayManager.shared()
        manager.destroyVirtualDisplay(virtualID)
        currentVirtualID = 0
        isActive = false
        currentPresetName = ""
        targetExternalDisplayID = 0
        clearSavedPreset()
        wasDisconnected = false
        UserDefaults.standard.set(false, forKey: kWasDisconnectedKey)

        var nativeWidth = 0, nativeHeight = 0
        var restored = false
        if VDMNativePixelSize(externalID, &nativeWidth, &nativeHeight) {
            restored = manager.setPanelMode(
                externalID, pointWidth: nativeWidth / 2, pointHeight: nativeHeight / 2,
                pixelWidth: nativeWidth, pixelHeight: nativeHeight,
                atRate: getDisplayRefreshRate(externalID))
            debugLog("Panel restored to its default HiDPI mode: \(restored)")
        }
        let tail = restored ? "Display restored." : "Choose a resolution in System Settings > Displays."
        StatusWindowController.shared.show(message: "\(config.logicalWidth)×\(config.logicalHeight) did not hold on this Mac. \(tail)")
        StatusWindowController.shared.hide(after: 4)
        rebuildMenu()
    }

    /// A preset can be chosen while the setup of another one runs. That setup can have
    /// made its virtual display already, and then nothing else takes it away.
    func removeDisplayOfReplacedSetup() {
        guard currentVirtualID != 0 else { return }
        VirtualDisplayManager.shared().destroyVirtualDisplay(currentVirtualID)
        currentVirtualID = 0
    }

    func createVirtualDisplayAsync(config: PresetConfig, generation: Int) {
        guard generation == setupGeneration else {
            debugLog("Stale setup (create step) superseded, aborting")
            return
        }
        debugLog("Applying preset \(config.name): \(config.logicalWidth)x\(config.logicalHeight) on \(config.width)x\(config.height) pixels")

        StatusWindowController.shared.updateStatus("Detecting external display...")

        // The monitor can go away just before this, and another one must not get its preset.
        guard connectedMonitorMatchesSavedPreset(), let externalID = findExternalDisplay(),
              savedMonitor() == nil || displayMatchesSavedFingerprint(externalID) else {
            debugLog("The monitor of the preset is not there")
            removeDisplayOfReplacedSetup()
            isSettingUp = false  // Clear setup flag so reconnect detection works
            if screensAsleep || anotherAppHoldsADisplay() { restoreLater() }   // with Auto-Apply off too
            let waits = UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey)
            wasDisconnected = waits  // The preset is saved, so the app waits for the monitor
            UserDefaults.standard.set(waits, forKey: kWasDisconnectedKey)
            let monitor = UserDefaults.standard.object(forKey: kBoundMonitorVendorKey) == nil ? "a monitor" : "the saved monitor"
            StatusWindowController.shared.updateStatus(waits || presetWaits ? "Waiting for \(monitor)..." : "Could not find \(monitor)")
            StatusWindowController.shared.hide(after: 2)
            rebuildMenu()
            return
        }
        debugLog("Using external display: \(externalID)")
        // It can go away before the setup is complete, and then the app waits for this one.
        if UserDefaults.standard.object(forKey: kBoundMonitorVendorKey) == nil { saveMonitor(externalID) }
        let nativeSize = logPanelModeSummary(externalID)

        // A preset the panel can show by itself needs no virtual display. That
        // covers the explicit panel modes and every "2.0x" preset on the monitor
        // it was written for, where the virtual display would have exactly the
        // panel's own pixels. Mirroring such a display does not hold on some
        // Macs: setup reports success and the mirror is gone a second later.
        if presetUsesPanelOwnMode(config, panel: externalID) {
            applyPanelOwnMode(config: config, externalID: externalID)
            return
        }

        StatusWindowController.shared.updateStatus("Creating virtual display...")

        // Match the physical monitor's refresh rate to prevent flicker
        let refreshRate = getDisplayRefreshRate(externalID)
        debugLog("Will create virtual display at \(refreshRate) Hz to match physical monitor")

        // Create virtual display with color primaries matching the physical display.
        // This lets ColorSync use an identity transform instead of doing expensive
        // per-frame color conversion that was causing WindowServer deadlocks.
        let manager = VirtualDisplayManager.shared()
        manager.notchMenuBarEnabled = notchMenuBarWanted()
        debugLog("Calling createVirtualDisplay (matching display \(externalID))...")
        let virtualID = manager.createVirtualDisplay(
            withWidth: config.width,
            height: config.height,
            ppi: config.ppi,
            hiDPI: config.hiDPI,
            name: config.name,
            refreshRate: refreshRate,
            matchingDisplay: externalID
        )
        debugLog("createVirtualDisplay returned: \(virtualID)")
        if let reason = manager.notchFailure { debugLog("Notch menu bar: did not work, made the normal display (\(reason))") }

        if virtualID == 0 || virtualID == UInt32.max {
            debugLog("ERROR: Failed to create virtual display (returned \(virtualID))")
            finishSetup(success: false, virtualID: 0, externalID: externalID, config: config, pinRate: refreshRate)
            return
        }
        debugLog("Created virtual display: \(virtualID)")
        currentVirtualID = virtualID
        orphanStays = false   // this one goes away with the app
        virtualDisplayConfig = config
        virtualModeFixTimes = []
        mirroredPanelHasVirtualSize = false

        StatusWindowController.shared.updateStatus("Configuring display mirror...")

        // Wait for display to initialize
        debugLog("Scheduling mirror in 3 seconds...")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            autoreleasepool {
                self?.performMirror(virtualID: virtualID, externalID: externalID, config: config,
                                    generation: generation, refreshRate: refreshRate, nativeSize: nativeSize)
            }
        }
    }

    func performMirror(virtualID: CGDirectDisplayID, externalID: CGDirectDisplayID, config: PresetConfig,
                       generation: Int, refreshRate: Double, nativeSize: CGSize?) {
        guard generation == setupGeneration else {
            debugLog("Stale setup (mirror step) superseded, aborting")
            return
        }
        debugLog("Setting up mirror: \(virtualID) -> \(externalID)")
        // First, as before the panel check was added: the panel can mirror the
        // virtual display already, and the stored mode is corrected in any case.
        ensureVirtualDisplayMode()
        let manager = VirtualDisplayManager.shared()
        // The link can re-enumerate while the virtual display initializes.
        guard panelStillMatches(externalID, source: virtualID, rate: refreshRate, nativeSize: nativeSize) else {
            debugLog("Panel \(externalID) went offline, is another monitor or changed native size or refresh rate before mirroring")
            debugLog("Mirror result: false")
            finishSetup(success: false, virtualID: virtualID, externalID: externalID, config: config, pinRate: refreshRate)
            return
        }
        // Pin the physical target to the rate the virtual display was created at,
        // so the panel scans out at the requested rate instead of being left in
        // VRR mode (which can downgrade effective rate and break the cursor).
        let pinRate = refreshRate
        var panelWidth = 0, panelHeight = 0
        if VDMNativePixelSize(externalID, &panelWidth, &panelHeight) {
            boundPanelNativeWidth = panelWidth
            boundPanelNativeHeight = panelHeight
        }
        if streamWanted() {
            beginStream(virtualID: virtualID, externalID: externalID, rate: pinRate, generation: generation) { [weak self] ok in
                guard let self = self, generation == self.setupGeneration else { return }
                var success = ok
                if !ok {
                    // The stream can take some seconds to fail. Look at the panel again.
                    if self.panelStillMatches(externalID, source: virtualID, rate: pinRate, nativeSize: nativeSize) {
                        success = manager.mirrorDisplay(virtualID, toDisplay: externalID, atRate: pinRate)
                        debugLog("Stream not available, mirror result: \(success)")
                    } else {
                        debugLog("Stream not available, and panel \(externalID) went offline, is another monitor or changed native size or refresh rate")
                    }
                }
                self.finishSetup(success: success, virtualID: virtualID, externalID: externalID, config: config, pinRate: pinRate)
            }
            return
        }
        let success = manager.mirrorDisplay(virtualID, toDisplay: externalID, atRate: pinRate)
        debugLog("Mirror result: \(success)")
        finishSetup(success: success, virtualID: virtualID, externalID: externalID, config: config, pinRate: pinRate)
    }

    /// The panel is still the one the virtual display was made for: online, with
    /// the same native size and the same rate choice.
    func panelStillMatches(_ externalID: CGDirectDisplayID, source virtualID: CGDirectDisplayID,
                           rate: Double, nativeSize: CGSize?) -> Bool {
        if !displayIsOnline(externalID) {
            // macOS can take a hardware-mirror target out of the online list, and
            // its modes are then unreadable. A panel that already mirrors this
            // virtual display is that case, not a changed panel.
            return CGDisplayMirrorsDisplay(externalID) == virtualID
        }
        return !isAnotherMonitor(externalID) && nativePixelSize(externalID) == nativeSize
            && abs(getDisplayRefreshRate(externalID) - rate) <= 0.5
    }

    /// Another monitor can have the display ID of the one that went away. But macOS can also have
    /// read the identity of the same one, or a part of it, only since the choice of the preset.
    func isAnotherMonitor(_ displayID: CGDirectDisplayID) -> Bool {
        guard let saved = savedMonitor(), !MonitorContext.vendorIsUnreadable(CGDisplayVendorNumber(displayID)),
              !displayMatchesSavedFingerprint(displayID) else { return false }
        let now = monitorIdentity(displayID)
        // Without a serial number, the same monitor can have another product ID now.
        if saved.serial == 0 && saved.vendor == now.vendor { return false }
        return !canBeTheSame(saved, now)
    }

    /// Bookkeeping after the virtual display is on the panel (mirror or stream), or after that failed.
    func finishSetup(success: Bool, virtualID: CGDirectDisplayID, externalID: CGDirectDisplayID, config: PresetConfig, pinRate: Double) {
        let manager = VirtualDisplayManager.shared()

        if success {
            suppressArrangementSaving(for: 4.0)
            isActive = true
            currentPresetName = "\(config.logicalWidth)x\(config.logicalHeight)"
            targetExternalDisplayID = externalID  // Track target for disconnect detection
            displayOfSetup = externalID
            forgetFailedSetups()
            presetWaits = false
            wasDisconnected = false  // The preset is on, nothing waits for a monitor
            UserDefaults.standard.set(false, forKey: kWasDisconnectedKey)
            // Not readable at this moment: the saved one was right at the start of the setup.
            if identityIsReadable(externalID) {
                saveMonitorFingerprint(monitorIdentity(externalID))
            }
            if boundPanelNativeWidth > 0 {
                UserDefaults.standard.set("\(boundPanelNativeWidth)x\(boundPanelNativeHeight)", forKey: kBoundMonitorPixelsKey)
            }
            noteOtherMonitors()
            if !streamActive { scheduleAdaptiveSyncRepin(target: externalID, rate: pinRate) }
            StatusWindowController.shared.updateStatus("HiDPI enabled: \(config.logicalWidth)x\(config.logicalHeight)")
            debugLog(">>> HiDPI setup complete, monitoring for disconnect")
            // Link, DDC and risk readout for bug reports. Delayed: the monitor
            // answers DDC with stale replies for a few seconds after a mirror change.
            DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self] in
                self?.monitorMenu.logSnapshot { debugLog($0) }
            }

            // Verify actual backing scale after display configuration settles
            if config.hiDPI {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    self?.verifyBackingScale(externalID: externalID, config: config)
                }
            }

            // Re-apply HDR (beta) and main-display preferences once the mirror
            // has settled — macOS resets both on login/sleep-wake.
            reassertPreferencesAfterSetup()
        } else {
            isSettingUp = false
            debugLog("Mirror failed, cleaning up...")
            let refusedForOtherApp = anotherAppHoldsADisplay()   // it can hold the virtual display, which goes away now
            // "unkn", or no vendor any more: macOS cannot read the monitor now.
            let vendor = CGDisplayVendorNumber(externalID)
            let monitorWentAway = !displayIsOnline(externalID) || vendor == 0x756E6B6E || (vendor == 0 && savedMonitor()?.vendor != 0)
            stopStream(restorePanel: true)   // undo the stream arrangement, if one was made
            manager.destroyVirtualDisplay(virtualID)
            currentVirtualID = 0
            isActive = false
            currentPresetName = ""

            // Each kind of failure has its own count, and at the limit the app stops
            let limit = monitorWentAway ? maxSetupDropouts : maxMirrorRetries
            if monitorWentAway { setupDropouts += 1 } else { failedSetups += 1 }
            let attempt = monitorWentAway ? setupDropouts : failedSetups
            let reason = monitorWentAway ? "The monitor went away during the setup" : "Setup failure"
            let autoApply = UserDefaults.standard.bool(forKey: kAutoApplyOnConnectKey)

            if refusedForOtherApp || screensAsleep {
                debugLog(refusedForOtherApp ? "Another app holds a display, the preset waits for it" : "The screens are asleep, the preset waits for the wake")
                StatusWindowController.shared.updateStatus(refusedForOtherApp ? "Waiting for an app in full screen..." : "Waiting for display...")
                restoreLater()
                if !monitorWentAway { UserDefaults.standard.set(false, forKey: kWasDisconnectedKey) }   // as below
            } else if attempt < limit && (autoApply || presetWaits) {
                // Allow retry — set wasDisconnected so periodic check will auto-apply. A preset that
                // waited for another app or for the wake needs no mark: the next look tries it again.
                // Only a missing monitor is saved: after a crash, "Auto-Restore After Crash" decides.
                wasDisconnected = autoApply
                UserDefaults.standard.set(autoApply && monitorWentAway, forKey: kWasDisconnectedKey)
                debugLog("\(reason) \(attempt)/\(limit), will retry when monitor is ready")
                StatusWindowController.shared.updateStatus(monitorWentAway ? "Waiting for display..." : "Setup failed, trying again...")
            } else {
                needsNewConnection = true
                presetWaits = false
                monitorMissingSince = monitorWentAway ? .distantFuture : nil   // the setup can be the reason, so this is no disconnect
                wasDisconnected = false
                UserDefaults.standard.set(false, forKey: kWasDisconnectedKey)
                debugLog("\(reason) (attempt \(attempt)). Use menu to apply manually.")
                StatusWindowController.shared.updateStatus("Setup failed — apply manually from menu")
            }
        }

        // Hide status window after a short delay
        StatusWindowController.shared.hide(after: 1.5)

        rebuildMenu()
    }

    // MARK: - Stream in place of the mirror (experimental)

    func streamWanted() -> Bool {
        if #available(macOS 14.0, *) {
            return UserDefaults.standard.bool(forKey: kStreamBetaKey)
        }
        return false
    }

    /// Put the virtual display on the panel with a screen stream. `completion(false)`
    /// means the caller must use the mirror.
    func beginStream(virtualID: CGDirectDisplayID, externalID: CGDirectDisplayID, rate: Double, generation: Int,
                     completion: @escaping (Bool) -> Void) {
        guard #available(macOS 14.0, *) else { completion(false); return }
        debugLog("Stream: setting up \(virtualID) -> \(externalID) without a mirror")
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            debugLog("Stream: Screen Recording permission is not granted. Allow G9 Helper in System Settings, then apply the preset again. Using the mirror.")
            completion(false)
            return
        }
        guard arrangeForStream(virtualID: virtualID, externalID: externalID, rate: rate) else {
            debugLog("Stream: could not arrange the displays, using the mirror")
            completion(false)
            return
        }
        // The screen list needs a moment to show the panel as a separate screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self, generation == self.setupGeneration else { return }
            let presenter = StreamPresenter.shared
            presenter.onStopped = { [weak self] reason in self?.handleStreamStopped(reason) }
            presenter.start(source: virtualID, panel: externalID, fps: Int(rate.rounded())) { [weak self] ok, detail in
                guard let self = self, generation == self.setupGeneration else {
                    // A newer setup took over while the stream started.
                    StreamPresenter.shared.stop()
                    return
                }
                debugLog("Stream: start \(ok ? "ok" : "failed") (\(detail))")
                self.streamActive = ok
                completion(ok)
            }
        }
    }

    /// Break the mirror, put the panel in its full pixel grid at 1x, make the
    /// virtual display the main display, and put the panel where only a corner
    /// touches the desktop, so the pointer and new windows stay off it.
    /// The changes are for this app only: macOS undoes them when the app exits.
    func arrangeForStream(virtualID: CGDirectDisplayID, externalID: CGDirectDisplayID, rate: Double) -> Bool {
        var nativeWidth = 0, nativeHeight = 0
        guard VDMNativePixelSize(externalID, &nativeWidth, &nativeHeight) else { return false }

        var config: CGDisplayConfigRef?
        // macOS sometimes mirrors the panel by itself when the virtual display
        // appears. Mirror-off fails when there is no mirror, so skip it then.
        if CGDisplayIsInMirrorSet(externalID) != 0 {
            guard CGBeginDisplayConfiguration(&config) == .success else { return false }
            CGConfigureDisplayMirrorOfDisplay(config, externalID, kCGNullDirectDisplay)
            guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success else { return false }
        }
        streamSavedPanelMode = CGDisplayCopyDisplayMode(externalID)
        streamPanelID = externalID

        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(externalID, options) as? [CGDisplayMode] else { return false }
        let candidates = modes.filter {
            $0.pixelWidth == nativeWidth && $0.pixelHeight == nativeHeight &&
            $0.width == nativeWidth && $0.height == nativeHeight &&
            $0.isUsableForDesktopGUI() && !VDMDisplayModeIsVRR(externalID, $0)
        }
        guard let mode = candidates.min(by: { abs($0.refreshRate - rate) < abs($1.refreshRate - rate) }) else {
            debugLog("Stream: the panel has no fixed \(nativeWidth)x\(nativeHeight) mode")
            return false
        }

        let virtualBounds = CGDisplayBounds(virtualID)
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        CGConfigureDisplayWithDisplayMode(config, externalID, mode, nil)
        CGConfigureDisplayOrigin(config, virtualID, 0, 0)
        CGConfigureDisplayOrigin(config, externalID, Int32(virtualBounds.width), Int32(virtualBounds.height))
        guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success else { return false }

        let ok = CGDisplayMirrorsDisplay(externalID) == kCGNullDirectDisplay && CGMainDisplayID() == virtualID
        let panelBounds = CGDisplayBounds(externalID)
        debugLog("Stream: panel mode \(mode.pixelWidth)x\(mode.pixelHeight) @\(mode.refreshRate), panel origin (\(Int(panelBounds.origin.x)), \(Int(panelBounds.origin.y))), arranged: \(ok)")
        return ok
    }

    /// Put the panel back where only a corner touches the virtual display.
    /// macOS moves it when the size of the virtual display changes. No-op when
    /// the panel is there, or when the virtual display is not at its preset size.
    func placePanelAtFarCorner(virtualID: CGDirectDisplayID, externalID: CGDirectDisplayID) {
        let virtualBounds = CGDisplayBounds(virtualID), panelBounds = CGDisplayBounds(externalID)
        guard let preset = virtualDisplayConfig,
              Int(virtualBounds.width) == Int(preset.logicalWidth), Int(virtualBounds.height) == Int(preset.logicalHeight) else { return }
        if virtualBounds.origin == .zero && panelBounds.origin == CGPoint(x: virtualBounds.width, y: virtualBounds.height) { return }
        // Once in 5 s: this call makes a change notification of its own.
        if let last = lastPanelPlacement, Date().timeIntervalSince(last) < 5 { return }
        lastPanelPlacement = Date()

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        CGConfigureDisplayOrigin(config, virtualID, 0, 0)
        CGConfigureDisplayOrigin(config, externalID, Int32(virtualBounds.width), Int32(virtualBounds.height))
        let result = CGCompleteDisplayConfiguration(config, .forAppOnly)
        debugLog("Stream: panel was at (\(Int(panelBounds.origin.x)), \(Int(panelBounds.origin.y))), moved back to the corner: \(result == .success ? "ok" : "failed (\(result.rawValue))")")
    }

    /// Stop the stream. `restorePanel` puts the panel back in the mode it had
    /// before the stream; a mirror that follows sets its own mode and does not need it.
    func stopStream(restorePanel: Bool) {
        streamFallbackPending = false
        guard streamActive || streamSavedPanelMode != nil else { return }
        if #available(macOS 14.0, *) {
            StreamPresenter.shared.onStopped = nil
            StreamPresenter.shared.stop()
        }
        let panel = streamPanelID != 0 ? streamPanelID : targetExternalDisplayID
        streamPanelID = 0
        if restorePanel, let mode = streamSavedPanelMode, panel != 0,
           CGDisplayMirrorsDisplay(panel) == kCGNullDirectDisplay {
            var config: CGDisplayConfigRef?
            if CGBeginDisplayConfiguration(&config) == .success {
                CGConfigureDisplayWithDisplayMode(config, panel, mode, nil)
                CGCompleteDisplayConfiguration(config, .forAppOnly)
            }
        }
        streamSavedPanelMode = nil
        if streamActive { debugLog("Stream: stopped") }
        streamActive = false
    }

    /// The stream ended by itself. Without it the panel shows an empty desktop
    /// and every window is on a display nobody can see, so put the mirror back.
    func handleStreamStopped(_ reason: String) {
        streamActive = false
        if screensAsleep {
            // The stream ends when the displays sleep. A mirror attempt now can
            // fail, and the restart that follows then runs with the Mac asleep.
            debugLog("Stream: ended (\(reason)) with the screens asleep, the mirror waits for the wake")
            streamFallbackPending = true
            return
        }
        debugLog("Stream: ended (\(reason)), putting the mirror back")
        guard isActive, currentVirtualID != 0, displayIsOnline(currentVirtualID),
              let physical = findExternalDisplay() else {
            streamSavedPanelMode = nil
            return
        }
        let rate = getDisplayRefreshRate(physical)
        let ok = VirtualDisplayManager.shared().mirrorDisplay(currentVirtualID, toDisplay: physical, atRate: rate)
        debugLog("Stream: mirror fallback result: \(ok)")
        if ok {
            streamSavedPanelMode = nil
            targetExternalDisplayID = physical
            scheduleAdaptiveSyncRepin(target: physical, rate: rate)
            rebuildMenu()
            return
        }
        if anotherAppHoldsADisplay() {
            // macOS refuses each mirror until the other app ends. The 30-second look tries again.
            debugLog("Stream: another app holds a display, the mirror waits for it")
            streamFallbackPending = true
            return
        }
        // No stream and no mirror: every window is on a display nobody can see.
        // Start again from a clean state; the restore applies the preset again.
        debugLog("Stream: the mirror did not start, restarting to recover")
        isRestarting = true
        relaunchApp()
    }

    /// After a wake, put the mirror back for a stream that ended during the
    /// sleep. After a sleep of the Mac the wake assessment does this through
    /// `ensureMirrorIntact`, and this function then finds nothing to do.
    /// One look, 3 s from now, at a stream that ended with the screens asleep. The
    /// screen wake, a display change without the mirror and the periodic check ask
    /// for it. Only one waits at a time.
    func scheduleStreamFallbackLook() {
        guard streamFallbackPending, !streamFallbackLookScheduled else { return }
        streamFallbackLookScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self else { return }
            self.streamFallbackLookScheduled = false
            self.finishStreamFallback(attempt: 1)
        }
    }

    func finishStreamFallback(attempt: Int) {
        guard streamFallbackPending, !screensAsleep else { return }
        if isRestarting || !isActive || currentVirtualID == 0 {
            streamFallbackPending = false
            return
        }
        // The wake assessment has the mirror while it runs. The monitor and the
        // virtual display can take some seconds to show up.
        let noMonitor = isSettingUp || findExternalDisplay() == nil
        if (noMonitor || !displayIsOnline(currentVirtualID)) && attempt < 8 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.finishStreamFallback(attempt: attempt + 1)
            }
            return
        }
        if noMonitor {
            debugLog("Stream: no monitor for the mirror after \(attempt) looks, the next look puts the mirror back")
            return
        }
        debugLog("Stream: the screens are awake, putting the mirror back")
        if ensureMirrorIntact() { return }
        if anotherAppHoldsADisplay() {
            debugLog("Stream: another app holds a display, the mirror waits for it")
            return
        }
        streamFallbackPending = false
        debugLog("Stream: the mirror did not start, restarting to recover")
        isRestarting = true
        relaunchApp()
    }

    @objc func toggleStreamBeta(_ sender: NSMenuItem) {
        let newValue = !UserDefaults.standard.bool(forKey: kStreamBetaKey)
        UserDefaults.standard.set(newValue, forKey: kStreamBetaKey)
        debugLog("Stream in place of mirror (experimental): \(newValue)")
        if newValue, !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        }
        // Same reason as a refresh rate change: a live virtual display cannot be
        // re-attached in a different way, so relaunch and let the restore re-apply.
        // A setup in progress read the old value, so it gets the same treatment.
        if (isActive && currentVirtualID != 0) || isSettingUp {
            saveCurrentDisplayArrangement()  // does nothing while a setup runs
            isRestarting = true
            StatusWindowController.shared.show(message: newValue ? "Changing to the stream..." : "Changing to the mirror...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                relaunchApp()
            }
            return
        }
        rebuildMenu()
    }

    // MARK: - Notch menu bar (experimental)

    /// True when the next virtual display is to be the notch display. The two
    /// experimental options were never run together, so the stream option wins.
    func notchMenuBarWanted() -> Bool {
        guard UserDefaults.standard.bool(forKey: kEnableNotchMenuBarKey) else { return false }
        debugLog("Notch menu bar (experimental): \(streamWanted() ? "not used, the stream option is on" : "on")")
        return !streamWanted()
    }

    /// The row in the Settings menu, and a line below it when the option cannot
    /// work now. Nothing before macOS 15, or without the private classes for it.
    func notchMenuBarItems() -> [NSMenuItem] {
        guard VirtualDisplayManager.notchMenuBarAvailable() else { return [] }
        let isOn = UserDefaults.standard.bool(forKey: kEnableNotchMenuBarKey)
        let item = NSMenuItem(title: "Notch Menu Bar (Experimental)", action: streamWanted() ? nil : #selector(toggleNotchMenuBar(_:)), keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        item.toolTip = "Makes a virtual display with a notch, so macOS gives it the tall menu bar of a MacBook. Uses private macOS classes. A full-screen app can keep a black bar at the top."

        var note: String?
        if streamWanted() {
            note = "Not available with the stream option"
        } else if isOn && panelOwnModeStatus() != nil {
            note = "No effect now: this panel mode has no virtual display"
        } else if isOn && currentVirtualID != 0 && VirtualDisplayManager.shared().notchFailure != nil {
            note = "Did not work: the normal virtual display is in use"
        }
        guard let title = note else { return [item] }
        let noteItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        noteItem.isEnabled = false
        noteItem.indentationLevel = 1
        return [item, noteItem]
    }

    @objc func toggleNotchMenuBar(_ sender: NSMenuItem) {
        let newValue = !UserDefaults.standard.bool(forKey: kEnableNotchMenuBarKey)
        UserDefaults.standard.set(newValue, forKey: kEnableNotchMenuBarKey)
        debugLog("Notch menu bar (experimental): \(newValue)")
        // As for the stream option: a virtual display stays what it is, so restart
        // and let the restore apply the preset again. A setup in progress read the
        // old value, so it gets the same treatment.
        if (isActive && currentVirtualID != 0) || isSettingUp {
            saveCurrentDisplayArrangement()  // does nothing while a setup runs
            isRestarting = true
            StatusWindowController.shared.show(message: newValue ? "Changing to the notch menu bar..." : "Changing to the normal menu bar...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                relaunchApp()
            }
            return
        }
        rebuildMenu()
    }

    /// For bug reports: what macOS reports for the notch display, and the space it
    /// keeps for the notch at the top. 0 points means a normal menu bar. The mode is
    /// in the line because a test tool got none for a display that it had made itself.
    /// Without a mode, ensureVirtualDisplayMode() cannot correct a wrong one.
    func logNotchDisplay() {
        guard VirtualDisplayManager.shared().notchDisplayInUse else { return }
        let id = currentVirtualID
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == id
        }
        let mode = CGDisplayCopyDisplayMode(id).map {
            "mode \($0.width)x\($0.height) on \($0.pixelWidth)x\($0.pixelHeight) pixels"
        } ?? "mode not readable"
        debugLog(String(format: "  Notch display %u: IDs %04X %04X %04X, built-in %d, known as ours: %@, %@, space for the notch: %@", id,
                        CGDisplayVendorNumber(id), CGDisplayModelNumber(id), CGDisplaySerialNumber(id), CGDisplayIsBuiltin(id),
                        isOurVirtualDisplay(id) ? "yes" : "NO", mode, screen.map { "\($0.safeAreaInsets.top) points" } ?? "no screen found"))
    }

    func verifyBackingScale(externalID: CGDirectDisplayID, config: PresetConfig) {
        var actualScale: CGFloat = 0
        var matchedScreen: NSScreen?

        for screen in NSScreen.screens {
            let deviceDesc = screen.deviceDescription
            if let screenNumber = deviceDesc[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
                // The panel's own screen wins. It exists next to the virtual
                // display's screen only when the panel does not mirror it, and
                // then its scale is the one the user sees.
                if screenNumber == externalID && !streamActive {
                    matchedScreen = screen
                    actualScale = screen.backingScaleFactor
                    break
                }
                if screenNumber == currentVirtualID && matchedScreen == nil {
                    matchedScreen = screen
                    actualScale = screen.backingScaleFactor
                }
            }
        }

        // Mirrors collapse into a single NSScreen, fall back to main
        if matchedScreen == nil {
            if let main = NSScreen.main {
                matchedScreen = main
                actualScale = main.backingScaleFactor
            }
        }

        let isActuallyHiDPI = actualScale >= 2.0
        debugLog("Backing scale verification: scale=\(actualScale), isHiDPI=\(isActuallyHiDPI)")

        if let screen = matchedScreen {
            let frame = screen.frame
            let visibleFrame = screen.visibleFrame
            debugLog("  Screen frame: \(frame.width)x\(frame.height), visible: \(visibleFrame.width)x\(visibleFrame.height)")
        }
        logNotchDisplay()

        // Not HiDPI and the panel is not mirroring our display: the mirror did
        // not hold. Look again once things have settled before undoing it.
        if !streamActive, !isActuallyHiDPI, isActive, currentVirtualID != 0,
           CGDisplayMirrorsDisplay(externalID) != currentVirtualID {
            let virtualID = currentVirtualID
            let generation = setupGeneration
            debugLog("WARNING: panel \(externalID) is not mirroring virtual display \(virtualID), rechecking in 2 s")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.handleDroppedMirror(externalID: externalID, virtualID: virtualID, config: config, generation: generation)
            }
        }

        if isActuallyHiDPI {
            debugLog("Verified: display is running at \(actualScale)x backing scale (true HiDPI)")
            currentPresetName = "\(config.logicalWidth)x\(config.logicalHeight)"
            StatusWindowController.shared.updateStatus("HiDPI active: \(config.logicalWidth)x\(config.logicalHeight) @\(Int(actualScale))x")
        } else {
            debugLog("WARNING: backing scale is \(actualScale)x — display is NOT in true HiDPI mode")
            currentPresetName = "\(config.logicalWidth)x\(config.logicalHeight) (1x)"
            StatusWindowController.shared.updateStatus("\(config.logicalWidth)x\(config.logicalHeight) active (not HiDPI — \(actualScale)x scale)")
        }

        rebuildMenu()

        StatusWindowController.shared.hide(after: 2)
    }

    func findExternalDisplay() -> CGDirectDisplayID? {
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)

        debugLog("findExternalDisplay: found \(displayCount) displays, currentVirtualID=\(currentVirtualID)")

        // Same offline-mirror rule as in findRealPhysicalMonitor: the active
        // hardware-mirror target is offline (not enumerated) but still ours.
        // This occurs on non-Adaptive Sync panels too, so don't gate on it. It comes
        // first, because another monitor that matches too must not get the mirror as well.
        let targetIsInMirror = currentVirtualID != 0 && targetExternalDisplayID != 0
            && CGDisplayMirrorsDisplay(targetExternalDisplayID) == currentVirtualID
        if targetIsInMirror && !displayIsOnline(targetExternalDisplayID) {
            debugLog("  -> Mirror target \(targetExternalDisplayID) offline but mirror intact — using it")
            return targetExternalDisplayID
        }

        // Collect candidate displays with their physical sizes
        var candidates: [(id: CGDirectDisplayID, size: CGSize)] = []

        for i in 0..<Int(displayCount) {
            let displayID = displayList[i]
            let isBuiltin = CGDisplayIsBuiltin(displayID) != 0
            let vendorID = CGDisplayVendorNumber(displayID)
            let isVirtualDisplay = isOurVirtualDisplay(displayID)
            let isGhostDisplay = vendorID == 0x756E6B6E  // "unkn" — phantom display without EDID

            // Skip builtin, virtual, and ghost/phantom displays
            if !isBuiltin && !isVirtualDisplay && !isGhostDisplay {
                // Only call CGDisplayScreenSize on real displays — calling it on
                // virtual displays triggers expensive ColorSync profile lookups
                // that can deadlock colorsync.displayservices and freeze WindowServer.
                let size = CGDisplayScreenSize(displayID)
                debugLog("  Display \(displayID): builtin=\(isBuiltin), vendor=\(vendorID), size=\(size.width)x\(size.height)mm")
                candidates.append((id: displayID, size: size))
            } else {
                debugLog("  Display \(displayID): builtin=\(isBuiltin), vendor=\(vendorID), isVirtual=\(isVirtualDisplay) — skipped")
            }
        }

        // Prefer displays with large physical size (real monitors vs virtual)
        // G9 57" is about 1400mm wide, G9 49" is about 1200mm wide
        // Sort by width descending to prefer larger displays
        candidates.sort { $0.size.width > $1.size.width }

        // With multiple externals, prefer the monitor the saved preset was
        // applied to — otherwise the fingerprint check can pass on one display
        // while setup mirrors a different one. Two displays can match: a G9 on two
        // cables, or two monitors of one model. Stay on the one in use then, or take the one
        // with the same product ID and serial number. The next ones are the saved monitor on
        // another cable, another monitor of the same model, and one that only has the same
        // serial number: some makers give each monitor the same one.
        let matching = candidates.map { $0.id }.filter { displayMatchesSavedFingerprint($0) }
        if let bound = matching.first(where: { isActive && $0 == targetExternalDisplayID })
            ?? matching.first(where: { displayIsExactlyTheSavedOne($0) })
            ?? matching.first(where: { isSavedMonitorOnAnotherCable($0) })
            ?? matching.first(where: { Int(CGDisplayModelNumber($0)) == savedMonitor()?.model }) ?? matching.first {
            debugLog("  -> Selected external display: \(bound) (matches saved monitor fingerprint)")
            return bound
        }

        if let best = candidates.first(where: { canHoldMirror($0.id) }) {
            debugLog("  -> Selected external display: \(best.id) (\(best.size.width)mm wide)")
            return best.id
        }

        // macOS cannot name it at this moment, but it is in the mirror.
        if targetIsInMirror { return targetExternalDisplayID }

        debugLog("  -> No external display found")
        return nil
    }

    func monitorIdentity(_ displayID: CGDirectDisplayID) -> MonitorIdentity {
        return (Int(CGDisplayVendorNumber(displayID)), Int(CGDisplayModelNumber(displayID)), Int(CGDisplaySerialNumber(displayID)))
    }

    /// False if macOS has no vendor or no product ID for the display, for example just after its connection.
    func identityIsReadable(_ displayID: CGDirectDisplayID) -> Bool {
        return !MonitorContext.vendorIsUnreadable(CGDisplayVendorNumber(displayID)) && CGDisplayModelNumber(displayID) != 0
    }

    func saveMonitor(_ displayID: CGDirectDisplayID) {
        saveMonitorFingerprint(monitorIdentity(displayID), size: nativePixelSize(displayID))
    }

    func saveMonitorFingerprint(_ monitor: MonitorIdentity, size: CGSize? = nil) {
        // "unkn": macOS has not read the identity yet. 0xFFFFFFFF: the display is out of the list.
        if monitor.vendor == 0x756E6B6E || monitor.vendor == 0xFFFFFFFF { return }
        UserDefaults.standard.set(monitor.vendor, forKey: kBoundMonitorVendorKey)
        UserDefaults.standard.set(monitor.model, forKey: kBoundMonitorModelKey)
        UserDefaults.standard.set(monitor.serial, forKey: kBoundMonitorSerialKey)
        UserDefaults.standard.set(size.map { "\(Int($0.width))x\(Int($0.height))" }, forKey: kBoundMonitorPixelsKey)
        debugLog("Saved monitor fingerprint: \(monitor.vendor)_\(monitor.model)_\(monitor.serial)")
    }

    /// True when `displayID` is the monitor the saved preset was applied to.
    /// Vendor must match; then model OR EDID serial. The G9 57 reports a
    /// different product ID depending on the negotiated display mode
    /// (observed 29814 vs 29818 on the same panel), so model alone would
    /// wrongly block auto-restore. Serial is the stable identifier. On a link
    /// that gives no serial, the known product IDs of the G9 57 count as one.
    /// A monitor that was there together with the saved one and has another serial is another monitor.
    func displayMatchesSavedFingerprint(_ displayID: CGDirectDisplayID) -> Bool {
        guard let saved = savedMonitor() else { return false }
        return matches(saved, displayID)
    }

    func matches(_ saved: MonitorIdentity, _ displayID: CGDirectDisplayID) -> Bool {
        guard Int(CGDisplayVendorNumber(displayID)) == saved.vendor else { return false }
        let model = CGDisplayModelNumber(displayID), serial = Int(CGDisplaySerialNumber(displayID))
        let otherSerial = saved.serial != 0 && serial != 0 && serial != saved.serial
        if Int(model) == saved.model { return !(otherSerial && (wasSeenWith(saved, displayID) || wasNextToTheMonitor(displayID))) }
        let savedIsG957 = saved.vendor == 0x4C2D && MonitorContext.g9ProductIDs.contains(UInt32(truncatingIfNeeded: saved.model))
        if savedIsG957 && MonitorContext.g9ProductIDs.contains(model) { return !otherSerial }
        // Another model with the same serial number is the monitor on another cable. Or it is another monitor: some
        // makers give each one the same number. Two that were there at the same time have to have the same size.
        guard saved.serial != 0, serial == saved.serial, !savedIsG957 || hasShapeOfG9(displayID) else { return false }
        return !wasSeenWith(saved, displayID) || hasSizeOfSavedMonitor(displayID) != false
    }

    /// The monitor that the saved preset belongs to. nil: the preset is for each monitor.
    func savedMonitor() -> MonitorIdentity? {
        guard UserDefaults.standard.object(forKey: kBoundMonitorVendorKey) != nil else { return nil }
        return (UserDefaults.standard.integer(forKey: kBoundMonitorVendorKey), UserDefaults.standard.integer(forKey: kBoundMonitorModelKey),
                UserDefaults.standard.integer(forKey: kBoundMonitorSerialKey))
    }

    func isComplete(_ monitor: MonitorIdentity) -> Bool {
        return monitor.vendor != 0 && monitor.model != 0
    }

    /// Two readings of one display, some seconds apart: no value that is known in both is different.
    func canBeTheSame(_ first: MonitorIdentity, _ now: MonitorIdentity) -> Bool {
        return (first.vendor == 0 || now.vendor == 0 || first.vendor == now.vendor)
            && (first.model == 0 || now.model == 0 || first.model == now.model)
            && (first.serial == 0 || now.serial == 0 || first.serial == now.serial)
    }

    /// What two such readings know together.
    func together(_ first: MonitorIdentity, _ now: MonitorIdentity) -> MonitorIdentity {
        return (now.vendor == 0 ? first.vendor : now.vendor, now.model == 0 ? first.model : now.model, now.serial == 0 ? first.serial : now.serial)
    }

    /// macOS can read the identity of the monitor, or a part of it, only after the setup. The app needs it at the next
    /// connection. Another monitor of the same model can have the mirror since then, and its serial number is not the right one.
    func completeSavedMonitor() {
        guard targetExternalDisplayID == displayOfSetup, let saved = savedMonitor(), identityIsReadable(displayOfSetup) else { return }
        let now = monitorIdentity(targetExternalDisplayID)
        guard canBeTheSame(saved, now), together(saved, now) != saved else { return }
        let size = UserDefaults.standard.string(forKey: kBoundMonitorPixelsKey)
        saveMonitorFingerprint(together(saved, now))
        UserDefaults.standard.set(size, forKey: kBoundMonitorPixelsKey)
    }

    /// nil: macOS had no list of the modes, or the setup was with a version before 1.3.2.
    func sizeOfSavedMonitor() -> CGSize? {
        let size = UserDefaults.standard.string(forKey: kBoundMonitorPixelsKey)?.components(separatedBy: "x").compactMap { Int($0) } ?? []
        return size.count == 2 ? CGSize(width: size[0], height: size[1]) : nil
    }

    /// nil when no size is saved.
    func hasSizeOfSavedMonitor(_ displayID: CGDirectDisplayID) -> Bool? {
        return sizeOfSavedMonitor().map { nativePixelSize(displayID) == $0 }
    }

    /// The same serial number, and the same size or the shape of a G9.
    func isSavedMonitorOnAnotherCable(_ displayID: CGDirectDisplayID) -> Bool {
        guard let saved = savedMonitor(), saved.serial != 0, Int(CGDisplaySerialNumber(displayID)) == saved.serial else { return false }
        return MonitorContext.g9ProductIDs.contains(CGDisplayModelNumber(displayID)) || hasSizeOfSavedMonitor(displayID) == true
            || bothHaveShapeOfG9(sizeOfSavedMonitor(), displayID)
    }

    /// A G9 can have another size on another cable, for example 3840x1080 and not 5120x1440.
    func bothHaveShapeOfG9(_ size: CGSize?, _ displayID: CGDirectDisplayID) -> Bool {
        return size.map { MonitorContext.isShapeOfG9(width: Int($0.width), height: Int($0.height)) } == true && hasShapeOfG9(displayID)
    }

    /// Notes which monitors of the same maker are there together with the one of the preset. They are other monitors, or it
    /// is on two cables. With the same serial number, only another native size tells them apart. When the cable of a G9
    /// changes, macOS can have both for a moment. So a second G9 with that number counts only when it stays for 30 seconds.
    /// In a swap of two monitors, the first one is away already when the second one comes. Then nothing is noted.
    func noteOtherMonitors(stayed: Set<CGDirectDisplayID> = []) {
        let isThere = displayIsOnline(targetExternalDisplayID) || CGDisplayMirrorsDisplay(targetExternalDisplayID) == currentVirtualID
        guard isActive, isThere, let saved = savedMonitor() else { return }
        noteOtherMonitors(than: saved, size: sizeOfSavedMonitor(), nextTo: currentVirtualID, stayed: stayed)
    }

    func noteOtherMonitors(than monitor: MonitorIdentity, size: CGSize?, nextTo displayID: CGDirectDisplayID, stayed: Set<CGDirectDisplayID> = []) {
        guard isComplete(monitor) else { return }
        let others = displaysNextTo(displayID).filter {
            let other = monitorIdentity($0.id)
            guard other.vendor == monitor.vendor else { return false }
            if other.serial != monitor.serial { return true }
            guard let size = size, let itsSize = nativePixelSize($0.id), itsSize != size else { return false }
            return stayed.contains($0.id) || !bothHaveShapeOfG9(size, $0.id)
        }
        let known = UserDefaults.standard.stringArray(forKey: kSeenTogetherKey) ?? []
        let new = Set(others.map { pair(monitor, $0.key) }).subtracting(known)
        if !new.isEmpty { UserDefaults.standard.set(known + new.sorted(), forKey: kSeenTogetherKey) }
    }

    /// The keys of the saved arrangements name the displays next to the monitor of the preset, also
    /// those of versions before 1.3.2. That one can have been another monitor then, or on another cable.
    func wasNextToTheMonitor(_ displayID: CGDirectDisplayID) -> Bool {
        let fingerprint = displayFingerprint(displayID)
        return savedArrangements().keys.contains { $0.components(separatedBy: " ").dropFirst().contains(fingerprint) }
    }

    func wasSeenWith(_ saved: MonitorIdentity, _ displayID: CGDirectDisplayID) -> Bool {
        return UserDefaults.standard.stringArray(forKey: kSeenTogetherKey)?.contains(pair(saved, displayFingerprint(displayID))) ?? false
    }

    func pair(_ saved: MonitorIdentity, _ fingerprint: String) -> String {
        return ["\(saved.vendor)_\(saved.model)_\(saved.serial)", fingerprint].sorted().joined(separator: " ")
    }

    func displayIsExactlyTheSavedOne(_ displayID: CGDirectDisplayID) -> Bool {
        guard let saved = savedMonitor() else { return false }
        return saved == monitorIdentity(displayID)
    }

    /// While a preset is active, only the monitor that it was applied to can hold
    /// the mirror. Another external monitor does not replace it.
    func canHoldMirror(_ displayID: CGDirectDisplayID) -> Bool {
        return !isActive || UserDefaults.standard.object(forKey: kBoundMonitorVendorKey) == nil
            || displayMatchesSavedFingerprint(displayID)
    }

    func connectedMonitorMatchesSavedPreset() -> Bool {
        guard UserDefaults.standard.object(forKey: kBoundMonitorVendorKey) != nil else {
            return findExternalDisplay() != nil   // none is saved, so the preset is for each monitor
        }

        // An offline-but-mirrored target (hardware mirror — seen on panels
        // both with and without Adaptive Sync) can't be fingerprinted from
        // the online list, but it IS the monitor the preset was applied to —
        // we set the mirror up on it.
        if currentVirtualID != 0 && targetExternalDisplayID != 0 &&
           CGDisplayMirrorsDisplay(targetExternalDisplayID) == currentVirtualID {
            return true
        }

        let savedVendor = UserDefaults.standard.integer(forKey: kBoundMonitorVendorKey)
        let savedModel = UserDefaults.standard.integer(forKey: kBoundMonitorModelKey)
        let savedSerial = UserDefaults.standard.integer(forKey: kBoundMonitorSerialKey)

        // Check every connected real monitor — with multiple externals the
        // saved G9 may not be the first one CoreGraphics returns. Setup
        // targets the fingerprint-matching display (see findExternalDisplay).
        var displayList = [CGDirectDisplayID](repeating: 0, count: 32)
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(32, &displayList, &displayCount)

        var seen: [String] = []
        for i in 0..<Int(displayCount) {
            let displayID = displayList[i]
            let vendorID = CGDisplayVendorNumber(displayID)
            let isBuiltin = CGDisplayIsBuiltin(displayID) != 0
            let isVirtualDisplay = isOurVirtualDisplay(displayID)
            let isGhostDisplay = vendorID == 0x756E6B6E
            if isBuiltin || isVirtualDisplay || isGhostDisplay { continue }
            if displayMatchesSavedFingerprint(displayID) {
                return true
            }
            seen.append(displayFingerprint(displayID))
        }

        if !seen.isEmpty {
            debugLog("Monitor mismatch: saved=\(savedVendor)_\(savedModel)_\(savedSerial) connected=\(seen.joined(separator: " ")) — skipping auto-apply")
        }
        return false
    }

    @objc func cleanUpDisplays() {
        debugLog("Manual cleanup requested by user")
        saveCurrentDisplayArrangement(force: true)
        isRestarting = true
        StatusWindowController.shared.show(message: "Cleaning up phantom displays...")

        // Reset mirroring and destroy any in-process displays
        let manager = VirtualDisplayManager.shared()
        stopStream(restorePanel: true)
        manager.resetAllMirroring()
        manager.destroyAllVirtualDisplays()

        isActive = false
        currentPresetName = ""
        currentVirtualID = 0

        // Keep kLastPresetKey — user wants to clean phantoms, not lose their preset.
        // checkAndRestoreFromCrash() will re-apply it after the restart.

        StatusWindowController.shared.updateStatus("Restarting to finish cleanup...")

        // Restart the app — macOS reclaims virtual displays from the dead process
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            markCleanupRestart()
            relaunchApp()
        }
    }

    @objc func disableHiDPIAction() {
        // A restart removes every virtual display, also one of an earlier process
        if isActive || hasOrphanedVirtualDisplay() {
            StatusWindowController.shared.show(message: "Disabling HiDPI...")
            saveCurrentDisplayArrangement(force: true)
            setupGeneration += 1   // Cancel any in-flight setup steps, also a restore that is about to start
            isRestarting = true
            // Clear preset so relaunch does NOT restore
            clearSavedPreset()
            wasDisconnected = false
            UserDefaults.standard.set(false, forKey: kWasDisconnectedKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                relaunchApp()
            }
            return
        }
        // No active display — just clean up in-process state
        disableHiDPISync()
        rebuildMenu()
    }

    @objc func quitApp() {
        debugLog("Quit requested by user")
        // applicationWillTerminate() does the teardown.
        quitsFromMenu = true
        NSApp.terminate(nil)
    }
}

// MARK: - Preset Configurations

extension CGDisplayMode {
    /// A real scanout mode sitting exactly on the panel's native grid. Mirrors
    /// the one-to-one test the pin uses, so the rate we pick and the mode we pin
    /// can never disagree about what counts as native.
    func isNativeGrid(_ nativeWidth: Int, _ nativeHeight: Int) -> Bool {
        return pixelWidth == nativeWidth && pixelHeight == nativeHeight &&
               width == pixelWidth && height == pixelHeight
    }
}

/// True for a virtual display that this app made, by the IDs that macOS reports.
/// The normal one has vendor 0x1234. The notch display has the vendor and product
/// of an Apple panel, so its serial number must be ours as well: a real Apple
/// display does not pass. VDMIsOurVirtualDisplay() in VirtualDisplayManager.m is
/// the same rule, and App/Tests/notch-menu-bar.sh runs both on the same displays.
func isOurVirtualDisplay(_ displayID: CGDirectDisplayID) -> Bool {
    let vendor = CGDisplayVendorNumber(displayID)
    if vendor == 0x1234 { return true }
    return vendor == 0x0610 && CGDisplayModelNumber(displayID) == 0x0F93
        && CGDisplaySerialNumber(displayID) == 0x4871 && CGDisplayIsBuiltin(displayID) == 0
}

struct PresetConfig {
    let name: String
    let width: UInt32      // Framebuffer width
    let height: UInt32     // Framebuffer height
    let logicalWidth: UInt32
    let logicalHeight: UInt32
    let ppi: UInt32
    let hiDPI: Bool
    /// The panel offers this mode itself: switch the panel, create nothing.
    var panelOwnMode: Bool = false
    /// 32:9
    var hasShapeOfG9: Bool { return logicalWidth >= 3 * logicalHeight }
}

let presetConfigs: [String: PresetConfig] = [
    // Samsung G9 57" (7680x2160 native) - Fractional scaling options
    // Scale factor = native / logical, e.g., 7680/5120 = 1.5x
    "g9-57-6144x1728": PresetConfig(name: "G9-57-6144", width: 12288, height: 3456, logicalWidth: 6144, logicalHeight: 1728, ppi: 140, hiDPI: true),  // 1.25x
    "g9-57-5908x1662": PresetConfig(name: "G9-57-5908", width: 11816, height: 3324, logicalWidth: 5908, logicalHeight: 1662, ppi: 140, hiDPI: true),  // 1.3x
    "g9-57-5632x1584": PresetConfig(name: "G9-57-5632", width: 11264, height: 3168, logicalWidth: 5632, logicalHeight: 1584, ppi: 140, hiDPI: true),  // 1.36x
    "g9-57-5486x1543": PresetConfig(name: "G9-57-5486", width: 10972, height: 3086, logicalWidth: 5486, logicalHeight: 1543, ppi: 140, hiDPI: true),  // 1.4x
    "g9-57-5297x1490": PresetConfig(name: "G9-57-5297", width: 10594, height: 2980, logicalWidth: 5297, logicalHeight: 1490, ppi: 140, hiDPI: true),  // 1.45x
    "g9-57-5120x1440": PresetConfig(name: "G9-57-5120", width: 10240, height: 2880, logicalWidth: 5120, logicalHeight: 1440, ppi: 140, hiDPI: true),  // 1.5x (recommended)
    "g9-57-4800x1350": PresetConfig(name: "G9-57-4800", width: 9600, height: 2700, logicalWidth: 4800, logicalHeight: 1350, ppi: 140, hiDPI: true),   // 1.6x
    "g9-57-4389x1234": PresetConfig(name: "G9-57-4389", width: 8778, height: 2468, logicalWidth: 4389, logicalHeight: 1234, ppi: 140, hiDPI: true),   // 1.75x
    "g9-57-3840x1080": PresetConfig(name: "G9-57-3840", width: 7680, height: 2160, logicalWidth: 3840, logicalHeight: 1080, ppi: 140, hiDPI: true),   // 2.0x (native HiDPI)

    // The panel's own 5120x1440 mode at 1x: the monitor upscales it. No virtual display and no mirror,
    // so none of the mirror's cost or artifacts. Text is not HiDPI.
    "g9-57-native-5120x1440": PresetConfig(name: "G9-57-Native-5120", width: 5120, height: 1440, logicalWidth: 5120, logicalHeight: 1440, ppi: 140, hiDPI: false, panelOwnMode: true),

    // Samsung G9 49" (5120x1440 native) - Fractional scaling options
    "g9-49-4096x1152": PresetConfig(name: "G9-49-4096", width: 8192, height: 2304, logicalWidth: 4096, logicalHeight: 1152, ppi: 109, hiDPI: true),   // 1.25x
    "g9-49-3938x1108": PresetConfig(name: "G9-49-3938", width: 7876, height: 2216, logicalWidth: 3938, logicalHeight: 1108, ppi: 109, hiDPI: true),   // 1.3x
    "g9-49-3840x1080": PresetConfig(name: "G9-49-3840", width: 7680, height: 2160, logicalWidth: 3840, logicalHeight: 1080, ppi: 109, hiDPI: true),   // 1.33x
    "g9-49-3413x960": PresetConfig(name: "G9-49-3413", width: 6826, height: 1920, logicalWidth: 3413, logicalHeight: 960, ppi: 109, hiDPI: true),     // 1.5x (recommended)
    "g9-49-2926x823": PresetConfig(name: "G9-49-2926", width: 5852, height: 1646, logicalWidth: 2926, logicalHeight: 823, ppi: 109, hiDPI: true),     // 1.75x
    "g9-49-2560x720": PresetConfig(name: "G9-49-2560", width: 5120, height: 1440, logicalWidth: 2560, logicalHeight: 720, ppi: 109, hiDPI: true),     // 2.0x (native HiDPI)

    // 34" Ultrawide (3440x1440 native) - Fractional scaling options
    "uw34-2752x1152": PresetConfig(name: "UW34-2752", width: 5504, height: 2304, logicalWidth: 2752, logicalHeight: 1152, ppi: 110, hiDPI: true),     // 1.25x
    "uw34-2646x1108": PresetConfig(name: "UW34-2646", width: 5292, height: 2216, logicalWidth: 2646, logicalHeight: 1108, ppi: 110, hiDPI: true),     // 1.3x
    "uw34-2293x960": PresetConfig(name: "UW34-2293", width: 4586, height: 1920, logicalWidth: 2293, logicalHeight: 960, ppi: 110, hiDPI: true),       // 1.5x (recommended)
    "uw34-1966x823": PresetConfig(name: "UW34-1966", width: 3932, height: 1646, logicalWidth: 1966, logicalHeight: 823, ppi: 110, hiDPI: true),       // 1.75x
    "uw34-1720x720": PresetConfig(name: "UW34-1720", width: 3440, height: 1440, logicalWidth: 1720, logicalHeight: 720, ppi: 110, hiDPI: true),       // 2.0x (native HiDPI)

    // 38" Ultrawide (3840x1600 native) - Fractional scaling options
    "uw38-3072x1280": PresetConfig(name: "UW38-3072", width: 6144, height: 2560, logicalWidth: 3072, logicalHeight: 1280, ppi: 110, hiDPI: true),     // 1.25x
    "uw38-2954x1231": PresetConfig(name: "UW38-2954", width: 5908, height: 2462, logicalWidth: 2954, logicalHeight: 1231, ppi: 110, hiDPI: true),     // 1.3x
    "uw38-2560x1067": PresetConfig(name: "UW38-2560", width: 5120, height: 2134, logicalWidth: 2560, logicalHeight: 1067, ppi: 110, hiDPI: true),     // 1.5x (recommended)
    "uw38-2194x914": PresetConfig(name: "UW38-2194", width: 4388, height: 1828, logicalWidth: 2194, logicalHeight: 914, ppi: 110, hiDPI: true),       // 1.75x
    "uw38-1920x800": PresetConfig(name: "UW38-1920", width: 3840, height: 1600, logicalWidth: 1920, logicalHeight: 800, ppi: 110, hiDPI: true),       // 2.0x (native HiDPI)

    // 4K (3840x2160 native) - Fractional scaling options
    "4k-3072x1728": PresetConfig(name: "4K-3072", width: 6144, height: 3456, logicalWidth: 3072, logicalHeight: 1728, ppi: 163, hiDPI: true),         // 1.25x
    "4k-2954x1662": PresetConfig(name: "4K-2954", width: 5908, height: 3324, logicalWidth: 2954, logicalHeight: 1662, ppi: 163, hiDPI: true),         // 1.3x
    "4k-2560x1440": PresetConfig(name: "4K-2560", width: 5120, height: 2880, logicalWidth: 2560, logicalHeight: 1440, ppi: 163, hiDPI: true),         // 1.5x (recommended)
    "4k-2194x1234": PresetConfig(name: "4K-2194", width: 4388, height: 2468, logicalWidth: 2194, logicalHeight: 1234, ppi: 163, hiDPI: true),         // 1.75x
    "4k-1920x1080": PresetConfig(name: "4K-1920", width: 3840, height: 2160, logicalWidth: 1920, logicalHeight: 1080, ppi: 163, hiDPI: true),         // 2.0x (native HiDPI)
]
