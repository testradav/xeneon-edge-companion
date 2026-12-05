import EdgeCore
import Foundation
import IOKit.hid

/// Hears the Edge's own orientation sensor (see `EdgeOrientation`) on the main run loop. The control
/// interface is opened without seizing it, so Corsair's software or another app can use it as well.
/// Each time the interface appears (connecting, waking) it is asked once, so the current way the
/// panel stands is always reported, and every quarter turn after that.
final class OrientationSensor {
  /// Degrees to turn the picture, as `CGDisplayRotation` counts them; main thread.
  var onRotation: ((Int) -> Void)?

  private var manager: IOHIDManager?
  private var device: IOHIDDevice?
  private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: EdgeOrientation.reportLength)

  deinit {
    stop()
    buffer.deallocate()
  }

  func setEnabled(_ enabled: Bool) {
    if enabled { start() } else { stop() }
  }

  private func start() {
    guard manager == nil else { return }
    let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    IOHIDManagerSetDeviceMatching(m, [
      kIOHIDVendorIDKey: EdgeIdentity.controlVendorID,
      kIOHIDProductIDKey: EdgeIdentity.controlProductID,
      kIOHIDPrimaryUsagePageKey: EdgeOrientation.usagePage,
      kIOHIDPrimaryUsageKey: EdgeOrientation.usage,
    ] as CFDictionary)
    let ctx = Unmanaged.passUnretained(self).toOpaque()
    IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, _, _, device in
      guard let ctx else { return }
      Unmanaged<OrientationSensor>.fromOpaque(ctx).takeUnretainedValue().attach(device)
    }, ctx)
    IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, device in
      guard let ctx else { return }
      Unmanaged<OrientationSensor>.fromOpaque(ctx).takeUnretainedValue().detach(device)
    }, ctx)
    IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    manager = m
  }

  private func stop() {
    if let device { close(device) }
    if let m = manager {
      IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
      IOHIDManagerRegisterDeviceMatchingCallback(m, nil, nil)
      IOHIDManagerRegisterDeviceRemovalCallback(m, nil, nil)
    }
    manager = nil
  }

  private func attach(_ device: IOHIDDevice) {
    guard self.device == nil else { return }
    let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
    guard result == kIOReturnSuccess else {
      Log.error(.display, String(format: "orientation sensor: open failed 0x%08X", result))
      return
    }
    self.device = device
    let ctx = Unmanaged.passUnretained(self).toOpaque()
    IOHIDDeviceRegisterInputReportCallback(device, buffer, EdgeOrientation.reportLength, { ctx, result, _, _, _, report, length in
      guard let ctx, result == kIOReturnSuccess else { return }
      let bytes = Array(UnsafeBufferPointer(start: report, count: length))
      Unmanaged<OrientationSensor>.fromOpaque(ctx).takeUnretainedValue().received(bytes)
    }, ctx)
    IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    let query = EdgeOrientation.query
    let sent = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(EdgeOrientation.reportID), query, query.count)
    if sent != kIOReturnSuccess { Log.error(.display, String(format: "orientation sensor: query failed 0x%08X", sent)) }
  }

  private func detach(_ device: IOHIDDevice) {
    guard device === self.device else { return }
    close(device)
  }

  private func close(_ device: IOHIDDevice) {
    IOHIDDeviceRegisterInputReportCallback(device, buffer, EdgeOrientation.reportLength, nil, nil)
    IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    self.device = nil
  }

  private func received(_ report: [UInt8]) {
    // Other messages share the interface; only orientation reports count.
    guard let degrees = EdgeOrientation.rotation(fromReport: report) else { return }
    Log.info(.display, "orientation sensor: \(degrees)°")
    onRotation?(degrees)
  }
}
