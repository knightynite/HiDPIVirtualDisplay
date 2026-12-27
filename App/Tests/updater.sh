#!/bin/bash
# Runs the updater of the app without a network and without a window. The answers of GitHub are made up,
# the messages are invisible and close by themselves, and the Downloads folder is a temporary one.
#   Tests/updater.sh                                all checks that need no release
#   Tests/updater.sh build/G9.Helper-v1.2.3.dmg     also: the updater saves and opens this signed DMG
# APP_SOURCE can name another HiDPIDisplayApp.swift, for example the one of an older version.
set -euo pipefail
dmg=""
if [ $# -gt 0 ]; then dmg="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; [ -f "$dmg" ] || { echo "No file $1" >&2; exit 1; }; fi
cd "$(dirname "$0")/.."
source="${APP_SOURCE:-Sources/HiDPIDisplayApp.swift}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home/Downloads"

{
cat <<'SWIFT'
import AppKit
import Security

let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? "none"
let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
guard downloads.path == home + "/Downloads" else { print("Stopped: this is not the temporary Downloads folder"); exit(2) }

// ---- Stand-ins for what the updater uses
setvbuf(stdout, nil, _IOLBF, 0)
let lock = NSLock()
var log: [String] = [], opened: [URL] = [], alerts: [(title: String, text: String)] = []
var events = 0, lastEvent = "", openAlerts = 0
var userAnswers = { true }          // asked again and again while a message is open
func event(_ text: String, _ change: () -> Void = {}) { lock.lock(); change(); events += 1; lastEvent = text; lock.unlock() }
func debugLog(_ message: String) { event(message) { log.append(message) } }
struct StatusWindowController {
    static let shared = Self()
    func show(message: String) {}
    func hide() {}
}
final class UserDefaults {
    static let standard = UserDefaults()
    var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    func double(forKey key: String) -> Double { values[key] as? Double ?? 0 }
    func string(forKey key: String) -> String? { values[key] as? String }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
final class NSWorkspace {
    static let shared = NSWorkspace()
    @discardableResult func open(_ url: URL) -> Bool { opened.append(url); return true }
}
/// The modal loop is the one of AppKit, on a window that nobody can see. It always takes the first button.
final class NSAlert {
    enum Style { case informational, warning }
    var messageText = "", informativeText = "", alertStyle = Style.informational
    func addButton(withTitle title: String) {}
    @discardableResult func runModal() -> NSApplication.ModalResponse {
        event(messageText) { alerts.append((messageText, informativeText)) }
        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 1, height: 1), styleMask: .borderless, backing: .buffered, defer: true)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        let end = Timer(timeInterval: 0.05, repeats: true) { _ in
            guard userAnswers() else { return }
            NSApp.stopModal()
            NSApp.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                               context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: true)
        }
        RunLoop.main.add(end, forMode: .modalPanel)
        openAlerts += 1
        NSApp.runModal(for: window)
        end.invalidate()
        openAlerts -= 1; event(messageText + ", answered")
        window.orderOut(nil)
        return .alertFirstButtonReturn
    }
}
struct Reply { var status = 200, body = Data() }
var releaseReply = Reply(), fileReply = Reply()
final class MadeUpGitHub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let reply = request.url!.host == "api.github.com" ? releaseReply : fileReply
        let head = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: head, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

// ---- From the app
SWIFT
sed -n '/^class UpdateChecker {/,/^}/p; /^struct GitHubRelease: Codable {/,/^}/p; /^struct GitHubAsset: Codable {/,/^}/p' "$source"
cat <<'SWIFT'

// ---- Checks
URLProtocol.registerClass(MadeUpGitHub.self)
NSApplication.shared.setActivationPolicy(.prohibited)
var failures = 0, checks = 0
func check(_ name: String, _ passed: Bool) {
    checks += 1
    if !passed { failures += 1; print("FAIL \(name)\n     messages: \(alerts.map { $0.title + ": " + $0.text })\n     log: \(log)") }
}
let fileName = "G9.Helper-v9.9.9.dmg", savedFile = downloads.appendingPathComponent(fileName)
let secondFile = downloads.appendingPathComponent("G9.Helper-v9.9.9 2.dmg"), thirdFile = downloads.appendingPathComponent("G9.Helper-v9.9.9 3.dmg")
func release(_ version: String, fileName: String = fileName) -> Reply {
    Reply(body: """
        {"tag_name":"v\(version)","name":"G9 Helper \(version)","html_url":"https://github.com/o/r/releases/tag/v\(version)",
         "assets":[{"name":"\(fileName)","browser_download_url":"https://github.com/o/r/releases/download/v\(version)/\(fileName)"}]}
        """.data(using: .utf8)!)
}
var keepFiles = false
let errorPage = "{\"message\":\"Not Found\",\"documentation_url\":\"https://docs.github.com/\"}".data(using: .utf8)!
/// One check for updates from the start to the last message. The version of this program is 0.0.0.
/// The answer to a request can take seconds on a busy Mac. A check without an answer ends after 30 seconds.
func run(_ api: Reply, file: Reply = Reply(), manual: Bool = true, olderFile: String? = nil) {
    (log, opened, alerts, lastEvent) = ([], [], [], "")
    UserDefaults.standard.values = [:]
    if !keepFiles { for file in [savedFile, secondFile, thirdFile] { try? FileManager.default.removeItem(at: file) } }
    if let text = olderFile { try! text.write(to: savedFile, atomically: true, encoding: .utf8) }
    (releaseReply, fileReply) = (api, file)
    if manual { UpdateChecker.shared.checkForUpdatesManually() } else { UpdateChecker.shared.checkForUpdatesInBackground() }
    var last = -1, quiet = 0
    let limit = Date(timeIntervalSinceNow: 30)
    while quiet < 4 {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        lock.lock()
        let waits = lastEvent.isEmpty || lastEvent == "Manual update check initiated" || lastEvent.hasPrefix("Downloading: ")
        quiet = events == last && openAlerts == 0 && (!waits || Date() > limit) ? quiet + 1 : 0
        last = events
        lock.unlock()
    }
}

for status in [204, 403, 404, 429, 500] {
    let error = Reply(status: status, body: errorPage)
    run(error)
    check("manual check, HTTP \(status): one message with the status", alerts.count == 1 && alerts[0].text.contains("HTTP status \(status)"))
    run(error, manual: false)
    check("automatic check, HTTP \(status): no message, one log line",
          alerts.isEmpty && log.filter { $0.contains("HTTP status \(status)") }.count == 1)
    run(release("9.9.9"), file: error, olderFile: "older")
    check("download, HTTP \(status): not saved, the older file stays, nothing opens",
          alerts.count == 2 && alerts[1].text.contains("HTTP status \(status)") && opened.isEmpty
          && (try? String(contentsOf: savedFile, encoding: .utf8)) == "older")
}
run(release("0.0.0"))
check("the same version: no offer", alerts.count == 1 && alerts[0].title == "You're Up to Date")

run(release("9.9.9", fileName: "G9.Helper-v9.9.9.zip"))
check("no disk image in the release: its page opens", alerts.count == 1 && opened.map { $0.lastPathComponent } == ["v9.9.9"])
run(release("9.9.9", fileName: "G9.Helper-v9.9.9.DMG"), file: Reply(status: 404))
check("a name in .DMG is a disk image too", alerts.count == 2 && alerts[1].text.contains("HTTP status 404") && opened.isEmpty)

let unsigned = "not a disk image".data(using: .utf8)!
run(release("9.9.9"), file: Reply(body: unsigned))
check("download without a signature: refused by the signature check, not saved, no page opens",
      alerts.count == 2 && alerts[1].text.contains("(signature check failed") && opened.isEmpty
      && !FileManager.default.fileExists(atPath: savedFile.path))

for (name, path) in [("a file without a signature", home + "/plain.txt"), ("an ad-hoc signature", home + "/adhoc"), ("a signature of Apple", "/bin/ls")] {
    check("\(name) is refused", UpdateChecker.signatureProblem(at: URL(fileURLWithPath: path)) != nil)
}

// The app brings the saved preset back with a block of the main queue. An open offer must not stop it.
var ranWithOpenOffer = false, looks = true
func look() {
    ranWithOpenOffer = ranWithOpenOffer || openAlerts > 0
    if looks { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: look) }
}
let started = Date()
userAnswers = { ranWithOpenOffer || Date().timeIntervalSince(started) > 5 }
look()
run(release("9.9.9"), file: Reply(status: 404), manual: false)
check("the main queue goes on while the offer is open", ranWithOpenOffer)
looks = false
userAnswers = { true }

if CommandLine.arguments.count > 1 {
    let dmg = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    run(release("9.9.9"), file: Reply(body: dmg))
    check("the DMG is saved and opened", alerts.count == 2 && alerts[1].title == "Update Downloaded"
          && opened.map { $0.lastPathComponent } == [fileName] && (try? Data(contentsOf: savedFile)) == dmg)
    run(release("9.9.9"), file: Reply(body: dmg), olderFile: "older")
    check("a file with this name is there: it stays, and the DMG gets a number", alerts.count == 2 && alerts[1].title == "Update Downloaded"
          && opened.map { $0.lastPathComponent } == [secondFile.lastPathComponent] && (try? Data(contentsOf: secondFile)) == dmg
          && (try? String(contentsOf: savedFile, encoding: .utf8)) == "older")
    // A link to a file that is not there takes a name too.
    keepFiles = true
    try! FileManager.default.removeItem(at: secondFile)
    try! FileManager.default.createSymbolicLink(at: secondFile, withDestinationURL: downloads.appendingPathComponent("gone.dmg"))
    run(release("9.9.9"), file: Reply(body: dmg))
    check("a file and a link to nothing are there: both stay", opened.map { $0.lastPathComponent } == [thirdFile.lastPathComponent]
          && (try? Data(contentsOf: thirdFile)) == dmg && (try? FileManager.default.destinationOfSymbolicLink(atPath: secondFile.path)) != nil)
    for file in [secondFile, thirdFile] { try! FileManager.default.removeItem(at: file) }
    try! dmg.write(to: secondFile)
    // Now both names are taken, and this one is a folder.
    let inFolder = savedFile.appendingPathComponent("notes.txt")
    try! FileManager.default.removeItem(at: savedFile)
    try! FileManager.default.createDirectory(at: savedFile, withIntermediateDirectories: false)
    try! "notes".write(to: inFolder, atomically: true, encoding: .utf8)
    run(release("9.9.9"), file: Reply(body: dmg))
    check("a folder with this name and a second file are there: both stay", opened.map { $0.lastPathComponent } == [thirdFile.lastPathComponent]
          && (try? Data(contentsOf: thirdFile)) == dmg && (try? Data(contentsOf: secondFile)) == dmg && (try? String(contentsOf: inFolder, encoding: .utf8)) == "notes")
    keepFiles = false
    var changed = dmg
    changed[changed.count / 2] ^= 1
    run(release("9.9.9"), file: Reply(body: changed))
    check("the DMG with one changed byte is refused", alerts.count == 2 && alerts[1].text.contains("(signature check failed")
          && opened.isEmpty && !FileManager.default.fileExists(atPath: savedFile.path))
}
print("\(failures) failures in \(checks) updater checks")
if CommandLine.arguments.count == 1 { print("The checks that save and open an update did not run. They need a signed DMG as the argument.") }
exit(failures == 0 ? 0 : 1)
SWIFT
} > "$work/main.swift"

echo "text" > "$work/home/plain.txt"
cp /usr/bin/true "$work/home/adhoc"
codesign --force --sign - "$work/home/adhoc" 2>/dev/null
swiftc -Onone -suppress-warnings -o "$work/updater" "$work/main.swift"
CFFIXED_USER_HOME="$work/home" "$work/updater" ${dmg:+"$dmg"}
