import CoreGraphics
import Foundation

/// Turns a display the way the Rotation menu in System Settings › Displays does. There is no public
/// API for it, so this goes through `MPDisplayMgr` in the private MonitorPanel framework, which
/// System Settings itself uses; it is looked up at run time, and every key is checked before it is
/// read, because asking an object for a key it lacks raises an exception Swift cannot catch.
/// The change shows up afterwards as an ordinary display reconfiguration.
enum DisplayRotator {
  private static let framework = "/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel"

  /// Main thread. Returns a reason when the display can't be turned.
  @discardableResult
  static func rotate(_ id: CGDirectDisplayID, to degrees: Int) -> String? {
    guard dlopen(framework, RTLD_NOW) != nil, let managerClass = NSClassFromString("MPDisplayMgr") as? NSObject.Type else {
      return "MonitorPanel isn't available"
    }
    let manager = managerClass.init()
    guard manager.responds(to: NSSelectorFromString("displays")), let displays = manager.value(forKey: "displays") as? [NSObject] else {
      return "no display list"
    }
    let display = displays.first { candidate in
      candidate.responds(to: NSSelectorFromString("displayID")) && (candidate.value(forKey: "displayID") as? NSNumber)?.uint32Value == id
    }
    guard let display else { return "display \(id) isn't listed" }
    guard display.responds(to: NSSelectorFromString("canChangeOrientation")),
          display.responds(to: NSSelectorFromString("setOrientation:")),
          display.value(forKey: "canChangeOrientation") as? Bool == true else {
      return "display \(id) can't be turned"
    }
    display.setValue(degrees, forKey: "orientation")
    return nil
  }
}
