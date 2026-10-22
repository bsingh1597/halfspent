import Testing
import UsageCore

struct UsageLevelTests {
  @Test(arguments: [
    (0.0, UsageLevel.normal),
    (69.9, .normal),
    (70, .warning),
    (89.9, .warning),
    (90, .critical),
    (100, .critical),
  ])
  func levelFollowsThe70And90PercentThresholds(percent: Double, level: UsageLevel) {
    #expect(UsageLevel(usedPercent: percent) == level)
  }
}
