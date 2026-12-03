import Foundation

let usage = """
maczadig — Zadig-style USB helper for macOS

macOS needs no driver install for libusb (that is all Zadig does on Windows).
What blocks libusb on a Mac is a process or driver already holding the device,
for cameras usually Apple's Image Capture daemon `ptpcamerad`.

USAGE
  maczadig list [--all]                 USB devices, VID:PID, and who holds them
  maczadig test <vid:pid>               open with libusb and try to claim every interface
  maczadig free <vid:pid> [--persist] [--force]
                                        stop the processes holding the device
      --persist   also disable ptpcamerad in launchd so it does not grab the device again
                  (Photos / Image Capture stop seeing cameras until `maczadig restore`)
      --force     also stop non-Apple holders (e.g. Imaging Edge, Lightroom)
  maczadig restore                      re-enable ptpcamerad (undo --persist)

EXAMPLE (Sony A7 III, vendor 054c)
  maczadig list
  maczadig free 054c:xxxx --persist
  maczadig test 054c:xxxx
"""

func parseVidPid(_ s: String) -> (Int, Int)? {
    let parts = s.lowercased().split(separator: ":")
    guard parts.count == 2, let v = Int(parts[0], radix: 16), let p = Int(parts[1], radix: 16),
          (0...0xffff).contains(v), (0...0xffff).contains(p) else { return nil }
    return (v, p)
}

func describe(_ holders: Set<Holder>) -> String {
    holders.sorted { $0.pid < $1.pid }.map { "\($0.name) (pid \($0.pid))" }.joined(separator: ", ")
}

func status(of d: USBDevice) -> String {
    if !d.allHolders.isEmpty { return "HELD by \(describe(d.allHolders))" }
    if !d.allDrivers.isEmpty { return "kernel driver: \(d.allDrivers.joined(separator: ", "))" }
    return "free"
}

func interfaceClassName(_ c: Int) -> String {
    switch c {
    case 1: return "audio"
    case 2: return "CDC"
    case 3: return "HID"
    case 6: return "still-image/PTP"
    case 7: return "printer"
    case 8: return "mass-storage"
    case 9: return "hub"
    case 10: return "CDC-data"
    case 14: return "video"
    case 0xff: return "vendor"
    default: return String(format: "class 0x%02x", c)
    }
}

func cmdList(all: Bool) {
    let devices = USBRegistry.enumerate().filter { all || ($0.deviceClass != 9 && !$0.interfaces.contains { $0.cls == 9 }) }
    if devices.isEmpty {
        print("No USB devices found\(all ? "" : " (hubs hidden; try --all)"). Is the camera on and in USB mode?")
        return
    }
    for d in devices {
        let name = [d.vendorName, d.productName].filter { !$0.isEmpty }.joined(separator: " ")
        let tag = d.isStillImage ? "  [camera/PTP]" : ""
        print("\(d.vidpid)  \(name.isEmpty ? "(no name)" : name)\(tag)")
        print("    location 0x\(String(d.locationID, radix: 16))  status: \(status(of: d))")
        for i in d.interfaces {
            var line = "    if\(i.number): \(interfaceClassName(i.cls)) (\(i.cls)/\(i.subclass)/\(i.proto))"
            if !i.holders.isEmpty { line += "  held by \(describe(i.holders))" }
            if !i.drivers.isEmpty { line += "  driver \(i.drivers.joined(separator: ","))" }
            print(line)
        }
    }
    if Release.isPTPCameradDisabled() {
        print("\nnote: ptpcamerad is disabled (maczadig free --persist). Run `maczadig restore` to undo.")
    }
}

func devices(matching vid: Int, _ pid: Int) -> [USBDevice] {
    USBRegistry.enumerate().filter { $0.vendorID == vid && $0.productID == pid }
}

func cmdTest(vid: Int, pid: Int) -> Int32 {
    let r = ClaimTest.run(vendorID: vid, productID: pid)
    let id = String(format: "%04x:%04x", vid, pid)
    guard r.opened else {
        print("\(id): cannot open — \(r.openError ?? "unknown")")
        return 1
    }
    if let e = r.openError { print("\(id): opened, but \(e)"); return 1 }
    for i in r.interfaces { print("\(id) if\(i.number): claim \(i.result)") }
    if r.allClaimed {
        print("READY: libusb owns every interface. libgphoto2 / your own PTP code can talk to it.")
        return 0
    }
    print("BLOCKED: something still holds the device. Run `maczadig free \(id)`.")
    return 2
}

func cmdFree(vid: Int, pid: Int, persist: Bool, force: Bool) -> Int32 {
    let id = String(format: "%04x:%04x", vid, pid)
    let found = devices(matching: vid, pid)
    guard !found.isEmpty else { print("\(id): not connected"); return 1 }

    if persist {
        let r = Release.disablePTPCamerad()
        print(r.ok ? "launchd: \(Release.ptpLabel) disabled for this user (undo: maczadig restore)"
                   : "launchd: could not disable \(Release.ptpLabel): \(r.output.trimmingCharacters(in: .whitespacesAndNewlines))")
    }

    let holders = found.reduce(Set<Holder>()) { $0.union($1.allHolders) }
    if holders.isEmpty {
        let drivers = Set(found.flatMap { $0.allDrivers })
        if drivers.isEmpty { print("\(id): already free") }
        else {
            print("\(id): no process holds it, but kernel driver(s) are bound: \(drivers.sorted().joined(separator: ", "))")
            print("  libusb can only detach those as root with the com.apple.vm.device-access entitlement.")
        }
        return 0
    }

    let out = Release.stopHolders(holders, force: force)
    for h in out.stopped { print("stopped \(h.name) (pid \(h.pid))") }
    for h in out.skipped { print("skipped \(h.name) (pid \(h.pid)) — not an Apple camera daemon; quit it or use --force") }
    for (h, e) in out.failed { print("failed to stop \(h.name) (pid \(h.pid)): \(e)") }

    Thread.sleep(forTimeInterval: 1.5)
    let after = devices(matching: vid, pid).reduce(Set<Holder>()) { $0.union($1.allHolders) }
    if after.isEmpty {
        print("\(id): free. Check with `maczadig test \(id)`.")
        return 0
    }
    print("\(id): still held by \(describe(after))")
    if !persist && after.contains(where: { $0.name == "ptpcamerad" }) {
        print("  launchd restarted ptpcamerad. Use `maczadig free \(id) --persist`.")
    }
    return 2
}

// MARK: - entry

var args = Array(CommandLine.arguments.dropFirst())
let flags = Set(args.filter { $0.hasPrefix("--") })
args.removeAll { $0.hasPrefix("--") }

guard let command = args.first else { print(usage); exit(0) }

func requireVidPid() -> (Int, Int) {
    guard args.count >= 2, let vp = parseVidPid(args[1]) else {
        FileHandle.standardError.write("expected <vid:pid> in hex, e.g. 054c:0c34\n".data(using: .utf8)!)
        exit(64)
    }
    return vp
}

switch command {
case "list":
    cmdList(all: flags.contains("--all"))
case "test":
    let (v, p) = requireVidPid()
    exit(cmdTest(vid: v, pid: p))
case "free":
    let (v, p) = requireVidPid()
    exit(cmdFree(vid: v, pid: p, persist: flags.contains("--persist"), force: flags.contains("--force")))
case "restore":
    let r = Release.enablePTPCamerad()
    print(r.ok ? "\(Release.ptpLabel) re-enabled. Photos / Image Capture will see cameras again (replug the camera)."
               : "could not re-enable: \(r.output)")
    exit(r.ok ? 0 : 1)
case "help", "-h":
    print(usage)
default:
    print(usage); exit(64)
}
