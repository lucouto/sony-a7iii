import CLibUSB

/// Opens a device with libusb and tries to claim every interface of its active configuration.
/// This is the check that matters: if it passes, libusb / libgphoto2 code can drive the device.
enum ClaimTest {
    struct Result {
        let opened: Bool
        let openError: String?
        let interfaces: [(number: Int, result: String)]
        var allClaimed: Bool { opened && !interfaces.isEmpty && interfaces.allSatisfy { $0.result == "OK" } }
    }

    static func run(vendorID: Int, productID: Int) -> Result {
        var ctx: OpaquePointer?
        let rc = libusb_init_context(&ctx, nil, 0)
        guard rc == 0 else { return Result(opened: false, openError: errorName(rc), interfaces: []) }
        defer { libusb_exit(ctx) }

        guard let handle = libusb_open_device_with_vid_pid(ctx, UInt16(vendorID), UInt16(productID)) else {
            return Result(opened: false, openError: "open failed (device absent, or access denied)", interfaces: [])
        }
        defer { libusb_close(handle) }

        var config: UnsafeMutablePointer<libusb_config_descriptor>?
        let crc = libusb_get_active_config_descriptor(libusb_get_device(handle), &config)
        guard crc == 0, let cfg = config else {
            return Result(opened: true, openError: "config descriptor: \(errorName(crc))", interfaces: [])
        }
        defer { libusb_free_config_descriptor(cfg) }

        var results: [(Int, String)] = []
        for i in 0..<Int(cfg.pointee.bNumInterfaces) {
            let r = libusb_claim_interface(handle, Int32(i))
            results.append((i, r == 0 ? "OK" : errorName(r)))
            if r == 0 { libusb_release_interface(handle, Int32(i)) }
        }
        return Result(opened: true, openError: nil, interfaces: results)
    }

    private static func errorName(_ code: Int32) -> String {
        String(cString: libusb_error_name(code))
    }
}
