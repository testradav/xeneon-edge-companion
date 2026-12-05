import Foundation

/// The Edge's own orientation sensor, on its Corsair control interface (`EdgeIdentity.controlVendorID`
/// and `controlProductID`). Reports are 64 bytes with report ID 1: `[01][message][00 00 00][length][payload…]`.
/// The panel says nothing until asked once; it answers with where it stands, then reports by itself
/// each time it is turned a quarter.
public enum EdgeOrientation {
  /// The interface that carries the sensor, among the control device's interfaces.
  public static let usagePage = 0xFF1B
  public static let usage = 0x91

  public static let reportID: UInt8 = 0x01
  public static let reportLength = 64
  static let message: UInt8 = 0x11

  /// The output report that asks for the orientation, report ID included.
  public static var query: [UInt8] {
    var report = [UInt8](repeating: 0, count: reportLength)
    report[0] = reportID
    report[1] = message
    return report
  }

  /// How far to turn the picture, in degrees as `CGDisplayRotation` counts them, for an orientation
  /// report (report ID first); nil for any other report. The sensor's codes 0–3 are quarter turns:
  /// lying, standing, lying upside down, standing the other way.
  public static func rotation(fromReport report: [UInt8]) -> Int? {
    guard report.count >= 8, report[0] == reportID, report[1] == message, report[5] == 2, report[7] < 4 else { return nil }
    return Int(report[7]) * 90
  }
}
