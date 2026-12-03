import CoreGraphics
import Foundation
import ImageIO
import Metal
import Testing
@testable import EdgeCore

@Suite struct WeatherSceneTests {
  private static let berlin = (latitude: 52.52, longitude: 13.41)

  private func date(_ text: String) throws -> Date { try #require(ISO8601DateFormatter().date(from: text)) }

  @Test func followsTheSun() throws {
    func sun(_ text: String, _ latitude: Double, _ longitude: Double) throws -> SunPosition {
      SunPosition(at: try date(text), latitude: latitude, longitude: longitude)
    }
    // Solar noon in Berlin: 90° − latitude ± the tilt of the Earth's axis.
    let june = try sun("2026-06-21T11:08:00Z", Self.berlin.latitude, Self.berlin.longitude)
    #expect(abs(june.elevation - 60.9) < 0.2)
    #expect(abs(june.hourAngle) < 1)
    let december = try sun("2026-12-21T11:04:00Z", Self.berlin.latitude, Self.berlin.longitude)
    #expect(abs(december.elevation - 14.1) < 0.2)
    #expect(try sun("2026-12-21T23:00:00Z", Self.berlin.latitude, Self.berlin.longitude).elevation < -50)
    // The other side of the date line.
    #expect(try sun("2026-03-20T00:00:00Z", 0, -179).elevation > 80)
    #expect(try sun("2026-03-20T00:00:00Z", 0, 179).elevation > 80)
  }

  @Test func sunIsAtTheHorizonWhenItRisesAndSets() throws {
    for (latitude, longitude, zone) in [(52.52, 13.41, "Europe/Berlin"), (-33.87, 151.21, "Australia/Sydney"), (40.71, -74.01, "America/New_York")] {
      let noon = try date("2026-10-05T12:00:00Z")
      guard case let .day(sunrise, sunset) = SunTimes(on: noon, latitude: latitude, longitude: longitude, timeZone: try #require(TimeZone(identifier: zone)))
      else { Issue.record("no sunrise in \(zone)"); continue }
      for time in [sunrise, sunset] {
        #expect(abs(SunPosition(at: time, latitude: latitude, longitude: longitude).elevation + 0.833) < 0.3, "\(zone)")
      }
      #expect(SunPosition(at: sunrise, latitude: latitude, longitude: longitude).hourAngle < 0)
      #expect(SunPosition(at: sunset, latitude: latitude, longitude: longitude).hourAngle > 0)
    }
  }

  @Test func sunAndMoonCrossTheSky() throws {
    func progress(_ text: String) throws -> Double {
      WeatherScene(.clear, wind: nil, latitude: Self.berlin.latitude, longitude: Self.berlin.longitude, at: try date(text)).progress
    }
    #expect(try progress("2026-06-21T06:00:00Z") < 0.4)
    #expect(try abs(progress("2026-06-21T11:08:00Z") - 0.5) < 0.02)
    #expect(try progress("2026-06-21T18:00:00Z") > 0.8)
    // The night before and after midnight.
    #expect(try progress("2026-12-21T18:00:00Z") < 0.3)
    #expect(try progress("2026-12-22T05:00:00Z") > 0.7)
  }

  @Test func conditionsDecideWhatFalls() throws {
    let now = try date("2026-06-21T11:00:00Z")
    func scene(_ c: WeatherCondition?, wind: Double? = nil) -> WeatherScene {
      WeatherScene(c, wind: wind, latitude: Self.berlin.latitude, longitude: Self.berlin.longitude, at: now)
    }
    #expect(WeatherCondition.allCases.filter { scene($0).rain > 0 } == [.drizzle, .rain, .heavyRain, .sleet, .thunderstorm])
    #expect(WeatherCondition.allCases.filter { scene($0).snow > 0 } == [.sleet, .snow])
    #expect(WeatherCondition.allCases.filter { scene($0).hasLightning } == [.thunderstorm])
    #expect(WeatherCondition.allCases.filter { scene($0).clouds == 0 } == [.clear])
    #expect(scene(.drizzle).rain < scene(.rain).rain)
    #expect(scene(.rain).rain < scene(.heavyRain).rain)
    #expect(scene(nil) == scene(.clear))
    #expect(scene(.clear, wind: 500).wind == 1)
    #expect(scene(.clear, wind: 30).wind == 0.5)
  }
}

/// Draws the sky in every condition with the Mac's GPU.
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) struct WeatherDrawingTests {
  private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/Themes").standardizedFileURL
  private static let renderer = Result {
    try LiveRenderer(device: MTLCreateSystemDefaultDevice()!, source: LiveRenderer.source(in: folder))
  }

  /// Night, dawn, a low sun and noon in Berlin.
  private static let hours = ["2026-06-20T23:00:00Z", "2026-06-21T02:20:00Z", "2026-06-21T03:20:00Z", "2026-06-21T11:00:00Z"]

  @Test(arguments: WeatherCondition.allCases) func movesAndKeepsTextReadable(_ condition: WeatherCondition) throws {
    let renderer = try Self.renderer.get(), sky = try renderer.loadWeather()
    let width = 640, height = 340
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LiveRenderer.pixelFormat, width: width, height: height, mipmapped: false)
    descriptor.usage = .renderTarget
    descriptor.storageMode = .shared
    let target = try #require(renderer.device.makeTexture(descriptor: descriptor))
    for hour in Self.hours {
      let scene = WeatherScene(condition, wind: 25, latitude: 52.52, longitude: 13.41, at: try #require(ISO8601DateFormatter().date(from: hour)))
      var first: [UInt8]?
      // Close together, for strokes of lightning, and the fade at the end.
      for second in stride(from: 0, to: 40, by: 0.7).map({ $0 }) + [LiveScene.loop - 2] {
        let commands = try #require(renderer.queue.makeCommandBuffer())
        renderer.draw(sky, scene, size: CGSize(width: width, height: height), at: second, into: target, with: commands)
        commands.commit()
        commands.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        // Compared outside #expect, which would take minutes to describe the difference.
        if let first {
          let moved = pixels != first
          #expect(moved, "stands still at \(hour), \(second) s")
        } else { first = pixels }
        let brightest = Self.letters(pixels, width: width, height: height).max { $0.luminance < $1.luminance } ?? .black
        for (color, least) in [(WeatherInk.primary, 4.5), (WeatherInk.secondary, 3.5), (WeatherInk.tertiary, 2.8), (WeatherInk.rain, 3), (WeatherInk.warm, 2.5)] {
          let contrast = color.over(brightest).contrast(with: brightest)
          #expect(contrast >= least, "\(color) at \(hour), \(second) s")
        }
      }
    }
  }

  /// Averages of 20 × 20 pixels, about a letter each, where the widget may write.
  private static func letters(_ pixels: [UInt8], width: Int, height: Int) -> [ThemeColor] {
    let opening = WeatherLayout.opening(card: CGSize(width: width, height: height)).insetBy(dx: -WeatherLayout.clearance, dy: -WeatherLayout.clearance)
    return stride(from: 0, to: height, by: 20).flatMap { top in
      stride(from: 0, to: width, by: 20).compactMap { left in
        if opening.intersects(CGRect(x: left, y: top, width: 20, height: 20)) { return nil }
        var sum = (0, 0, 0)
        for y in top ..< top + 20 {
          for x in left ..< left + 20 {
            let i = (y * width + x) * 4
            sum = (sum.0 + Int(pixels[i + 2]), sum.1 + Int(pixels[i + 1]), sum.2 + Int(pixels[i]))
          }
        }
        return ThemeColor(Double(sum.0) / 102_000, Double(sum.1) / 102_000, Double(sum.2) / 102_000)
      }
    }
  }
}
