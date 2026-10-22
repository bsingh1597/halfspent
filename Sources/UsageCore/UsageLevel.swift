public enum UsageLevel: Sendable {
  case normal
  case warning
  case critical

  public init(usedPercent: Double) {
    switch usedPercent {
    case ..<70: self = .normal
    case ..<90: self = .warning
    default: self = .critical
    }
  }
}
