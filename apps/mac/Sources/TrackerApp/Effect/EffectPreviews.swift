#if DEBUG
  import SwiftUI

  struct EffectPreview: View {
    let state: AssignEffect.State
    var failure: Explanation?
    var isAssignPrimary = true

    var body: some View {
      AssignEffectView(
        state: state, failure: failure, isAssignPrimary: isAssignPrimary, assign: {}, cancel: {}, undo: {}
      )
      .padding(Look.Popover.padding)
      .frame(width: Look.Popover.width)
    }
  }

  #Preview("Effect, idle after a failure, dark") {
    EffectPreview(state: .idle, failure: EffectSample.notCalculated).preferredColorScheme(.dark)
  }
  #Preview("Effect, idle after a failure, light") {
    EffectPreview(state: .idle, failure: EffectSample.notCalculated).preferredColorScheme(.light)
  }
  #Preview("Effect, loading, dark") {
    EffectPreview(state: .loading(EffectSample.asked)).preferredColorScheme(.dark)
  }
  #Preview("Effect, loading, light") {
    EffectPreview(state: .loading(EffectSample.asked)).preferredColorScheme(.light)
  }
  #Preview("Effect, one line, dark") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.one)).preferredColorScheme(.dark)
  }
  #Preview("Effect, one line, light") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.one)).preferredColorScheme(.light)
  }
  #Preview("Effect, many lines, dark") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.many)).preferredColorScheme(.dark)
  }
  #Preview("Effect, many lines, light") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.many)).preferredColorScheme(.light)
  }
  #Preview("Effect, nothing changes, dark") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.unchanged)).preferredColorScheme(.dark)
  }
  #Preview("Effect, nothing changes, light") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.unchanged)).preferredColorScheme(.light)
  }
  #Preview("Effect, not stored, dark") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.one), failure: EffectSample.failure)
      .preferredColorScheme(.dark)
  }
  #Preview("Effect, not stored, light") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.one), failure: EffectSample.failure)
      .preferredColorScheme(.light)
  }
  #Preview("Effect, storing, dark") {
    EffectPreview(state: .storing(EffectSample.asked, EffectSample.one)).preferredColorScheme(.dark)
  }
  #Preview("Effect, storing, light") {
    EffectPreview(state: .storing(EffectSample.asked, EffectSample.one)).preferredColorScheme(.light)
  }
  #Preview("Effect, assigned, dark") {
    EffectPreview(state: .assigned(EffectSample.asked)).preferredColorScheme(.dark)
  }
  #Preview("Effect, assigned, light") {
    EffectPreview(state: .assigned(EffectSample.asked)).preferredColorScheme(.light)
  }
  #Preview("Effect, reverting, dark") {
    EffectPreview(state: .reverting(EffectSample.asked)).preferredColorScheme(.dark)
  }
  #Preview("Effect, reverting, light") {
    EffectPreview(state: .reverting(EffectSample.asked)).preferredColorScheme(.light)
  }
  #Preview("Effect, refused, dark") {
    EffectPreview(state: .refused(EffectSample.asked, .correctionsChanged)).preferredColorScheme(.dark)
  }
  #Preview("Effect, refused, light") {
    EffectPreview(state: .refused(EffectSample.asked, .correctionsChanged)).preferredColorScheme(.light)
  }
  #Preview("Effect, another action is primary, dark") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.one), isAssignPrimary: false)
      .preferredColorScheme(.dark)
  }
  #Preview("Effect, another action is primary, light") {
    EffectPreview(state: .ready(EffectSample.asked, EffectSample.one), isAssignPrimary: false)
      .preferredColorScheme(.light)
  }
#endif
