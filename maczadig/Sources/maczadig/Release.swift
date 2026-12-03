import Foundation

/// Frees USB devices from the macOS processes that claim them.
/// The macOS counterpart of Zadig's "replace the driver" step: there is no driver to install,
/// only Apple's Image Capture daemons to get out of the way.
enum Release {
    /// Apple camera daemons that are safe to stop: launchd/icdd restart them on demand.
    static let appleCameraDaemons: Set<String> = ["ptpcamerad", "mscamerad-xpc"]
    static let ptpLabel = "com.apple.ptpcamerad"

    static var guiDomain: String { "gui/\(getuid())" }

    struct Outcome {
        var stopped: [Holder] = []
        var skipped: [Holder] = []
        var failed: [(Holder, String)] = []
    }

    static func stopHolders(_ holders: Set<Holder>, force: Bool) -> Outcome {
        var out = Outcome()
        for h in holders.sorted(by: { $0.pid < $1.pid }) {
            guard appleCameraDaemons.contains(h.name) || force else {
                out.skipped.append(h)
                continue
            }
            if kill(h.pid, SIGTERM) == 0 {
                out.stopped.append(h)
            } else {
                out.failed.append((h, String(cString: strerror(errno))))
            }
        }
        return out
    }

    /// Stops launchd from starting ptpcamerad again (until `restore`).
    /// Side effect: Photos / Image Capture no longer see PTP cameras while disabled.
    @discardableResult
    static func disablePTPCamerad() -> (ok: Bool, output: String) {
        launchctl(["disable", "\(guiDomain)/\(ptpLabel)"])
    }

    @discardableResult
    static func enablePTPCamerad() -> (ok: Bool, output: String) {
        launchctl(["enable", "\(guiDomain)/\(ptpLabel)"])
    }

    static func isPTPCameradDisabled() -> Bool {
        let r = launchctl(["print-disabled", guiDomain])
        return r.output.contains("\"\(ptpLabel)\" => disabled") || r.output.contains("\"\(ptpLabel)\" => true")
    }

    private static func launchctl(_ args: [String]) -> (ok: Bool, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (false, "\(error)") }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }
}
