import SwiftUI

/// How strong the bars of a ribbon are drawn, from 0 to 1.
struct RibbonShade {
  /// What was recorded today stays visible while nothing is recorded, but quieter.
  let isQuiet: Bool
  let increasesContrast: Bool

  var resting: Double { increasesContrast ? 0.3 : 0.15 }

  /// With increased contrast also a little activity is far from none.
  func filled(_ amount: Double) -> Double {
    guard amount > 0 else { return 0 }
    return (increasesContrast ? 0.5 + 0.5 * amount : amount) * strength
  }

  private var strength: Double {
    guard isQuiet else { return 1 }
    return increasesContrast ? 0.75 : 0.55
  }
}

extension RibbonShade {
  init(isQuiet: Bool = false, contrast: ColorSchemeContrast) {
    self.init(isQuiet: isQuiet, increasesContrast: contrast == .increased)
  }
}
