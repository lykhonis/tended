import AppKit
import Testing

@testable import TrackerApp

@MainActor @Suite struct MenuBarImageTests {
  private static let side = 18.0
  private static let grid = 1024.0

  private let base = NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
    NSColor.black.setFill()
    bounds.fill()
    return true
  }

  private func opacity(of image: NSImage, x: Double, y: Double) throws -> Double {
    let pixels = Int(Self.side) * 2
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    bitmap.size = image.size
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(origin: .zero, size: image.size))
    let scale = Double(pixels) / Self.grid
    return try #require(bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))).alphaComponent
  }

  @Test func theResultIsATemplateOfTheSameSize() {
    let image = MenuBarImage.withDot(base)
    #expect(image.size == base.size)
    #expect(image.isTemplate)
  }

  @Test func theDotIsFullWithAClearRingAndTheRestStays() throws {
    let image = MenuBarImage.withDot(base)
    let center = MenuBarDotLook.center * Self.grid
    let ring = (MenuBarDotLook.radius + MenuBarDotLook.clearRadius) / 2 * Self.grid
    let outside = MenuBarDotLook.clearRadius * Self.grid * 1.3
    #expect(try opacity(of: image, x: center, y: center) == 1)
    for (x, y) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] {
      #expect(try opacity(of: image, x: center + x * ring, y: center + y * ring) == 0, "\(x), \(y)")
    }
    for (x, y) in [(-1.0, 0.0), (0, -1)] {
      #expect(try opacity(of: image, x: center + x * outside, y: center + y * outside) == 1, "\(x), \(y)")
    }
    #expect(try opacity(of: image, x: 844, y: 335) == opacity(of: base, x: 844, y: 335))
  }

  @Test func theDotOnAFaintSymbolIsStillFull() throws {
    let faint = NSImage(size: base.size, flipped: false) { bounds in
      NSColor.black.withAlphaComponent(0.34).setFill()
      bounds.fill()
      return true
    }
    let image = MenuBarImage.withDot(faint)
    #expect(try opacity(of: image, x: MenuBarDotLook.center * Self.grid, y: MenuBarDotLook.center * Self.grid) == 1)
    #expect(try opacity(of: image, x: 844, y: 335) == opacity(of: faint, x: 844, y: 335))
  }
}
