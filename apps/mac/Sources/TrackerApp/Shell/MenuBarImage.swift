import AppKit

enum MenuBarImage {
  static func withDot(_ base: NSImage) -> NSImage {
    let image = NSImage(size: base.size, flipped: false) { bounds in
      let outsideTheRing = NSBezierPath(rect: bounds)
      outsideTheRing.append(circle(MenuBarDotLook.clearRadius, in: bounds))
      outsideTheRing.windingRule = .evenOdd
      NSGraphicsContext.saveGraphicsState()
      outsideTheRing.addClip()
      base.draw(in: bounds)
      NSGraphicsContext.restoreGraphicsState()
      NSColor.black.setFill()
      circle(MenuBarDotLook.radius, in: bounds).fill()
      return true
    }
    image.isTemplate = true
    return image
  }

  private static func circle(_ radius: CGFloat, in bounds: NSRect) -> NSBezierPath {
    let center = NSPoint(
      x: bounds.minX + MenuBarDotLook.center * bounds.width, y: bounds.maxY - MenuBarDotLook.center * bounds.height)
    let reach = radius * bounds.width
    return NSBezierPath(
      ovalIn: NSRect(x: center.x - reach, y: center.y - reach, width: 2 * reach, height: 2 * reach))
  }
}
