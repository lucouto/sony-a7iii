import Foundation
import IOKit

/// A process holding an IOKit user client on a USB device or interface.
struct Holder: Hashable {
    let pid: Int32
    let name: String
}

struct USBInterface {
    let number: Int
    let cls: Int
    let subclass: Int
    let proto: Int
    /// Kernel / DriverKit drivers attached to the interface (IOService class names).
    var drivers: [String] = []
    var holders: Set<Holder> = []
}

struct USBDevice {
    let vendorID: Int
    let productID: Int
    let vendorName: String
    let productName: String
    let serial: String
    let locationID: Int
    let deviceClass: Int
    var interfaces: [USBInterface] = []
    /// User clients opened on the device node itself.
    var deviceHolders: Set<Holder> = []

    var vidpid: String { String(format: "%04x:%04x", vendorID, productID) }

    var allHolders: Set<Holder> {
        interfaces.reduce(deviceHolders) { $0.union($1.holders) }
    }

    var allDrivers: [String] {
        Array(Set(interfaces.flatMap { $0.drivers })).sorted()
    }

    /// Device exposes a Still Image (PTP/MTP) interface: class 6.
    var isStillImage: Bool { interfaces.contains { $0.cls == 6 } }
}

enum USBRegistry {
    static func enumerate() -> [USBDevice] {
        var devices: [USBDevice] = []
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else {
            return devices
        }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let p = properties(of: service)
            var dev = USBDevice(
                vendorID: int(p["idVendor"]),
                productID: int(p["idProduct"]),
                vendorName: str(p["USB Vendor Name"] ?? p["kUSBVendorString"]),
                productName: str(p["USB Product Name"] ?? p["kUSBProductString"]),
                serial: str(p["USB Serial Number"] ?? p["kUSBSerialNumberString"]),
                locationID: int(p["locationID"]),
                deviceClass: int(p["bDeviceClass"])
            )
            walk(service, into: &dev, currentInterface: nil, depth: 0)
            devices.append(dev)
        }
        return devices.sorted { $0.locationID < $1.locationID }
    }

    /// Walk the IOService subtree of one device. Stops at nested USB devices (hub children).
    private static func walk(_ entry: io_registry_entry_t, into dev: inout USBDevice, currentInterface: Int?, depth: Int) {
        guard depth < 8 else { return }
        var children: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &children) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(children) }

        while case let child = IOIteratorNext(children), child != 0 {
            defer { IOObjectRelease(child) }
            if IOObjectConformsTo(child, "IOUSBHostDevice") != 0 { continue }

            if IOObjectConformsTo(child, "IOUSBHostInterface") != 0 {
                let p = properties(of: child)
                let iface = USBInterface(
                    number: int(p["bInterfaceNumber"]),
                    cls: int(p["bInterfaceClass"]),
                    subclass: int(p["bInterfaceSubClass"]),
                    proto: int(p["bInterfaceProtocol"])
                )
                dev.interfaces.append(iface)
                walk(child, into: &dev, currentInterface: dev.interfaces.count - 1, depth: depth + 1)
                continue
            }

            if IOObjectConformsTo(child, "IOUserClient") != 0 {
                if let holder = holder(of: child) {
                    if let i = currentInterface { dev.interfaces[i].holders.insert(holder) }
                    else { dev.deviceHolders.insert(holder) }
                }
                continue
            }

            // Any other service under an interface is a driver bound to it.
            if let i = currentInterface {
                let name = className(of: child)
                if !ignoredDriverClasses.contains(name) {
                    dev.interfaces[i].drivers.append(name)
                }
            }
            walk(child, into: &dev, currentInterface: currentInterface, depth: depth + 1)
        }
    }

    /// Plumbing objects that are not drivers.
    private static let ignoredDriverClasses: Set<String> = ["IOUSBHostPipe", "AppleUSBHostPipe"]

    /// "IOUserClientCreator" looks like "pid 79968, ptpcamerad".
    private static func holder(of entry: io_registry_entry_t) -> Holder? {
        guard let creator = IORegistryEntryCreateCFProperty(entry, "IOUserClientCreator" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String else { return nil }
        let parts = creator.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts[0].hasPrefix("pid "), let pid = Int32(parts[0].dropFirst(4)) else { return nil }
        return Holder(pid: pid, name: parts[1])
    }

    private static func className(of entry: io_registry_entry_t) -> String {
        var buf = [CChar](repeating: 0, count: 128)
        IOObjectGetClass(entry, &buf)
        return String(cString: buf)
    }

    private static func properties(of entry: io_registry_entry_t) -> [String: Any] {
        var dict: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &dict, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = dict?.takeRetainedValue() as? [String: Any] else { return [:] }
        return d
    }

    private static func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? -1 }
    private static func str(_ v: Any?) -> String { (v as? String) ?? "" }
}
