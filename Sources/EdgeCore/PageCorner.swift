import CoreGraphics

/// The turned-up bottom-right corner of a dashboard card, like the corner of a page: touching it
/// turns the card over at once.
///
/// Distances into the corner are measured as `x + y`, with x and y how far a point is from the right
/// and bottom edges, so the fold's crease is the line `x + y = leg`.
public enum PageCorner {
  /// How far the fold runs along the bottom and right edges. Longer where the theme already takes
  /// the corner away, so the same amount of fold always shows.
  public static func leg(for corners: CardFrame.Corners) -> Double {
    max(36, depth(of: corners) + 24)
  }

  /// How far into the corner a touch turns the card: the whole fold and a finger's width past it.
  public static func reach(for corners: CardFrame.Corners) -> Double {
    2 * leg(for: corners) - depth(of: corners) + 20
  }

  /// Whether a touch at `point` turns the card in `frame`. Both are in the same coordinates, y down.
  public static func contains(_ point: CGPoint, in frame: CGRect, corners: CardFrame.Corners) -> Bool {
    guard frame.contains(point) else { return false }
    return Double((frame.maxX - point.x) + (frame.maxY - point.y)) <= reach(for: corners)
  }

  /// How far into the corner the theme's bottom-right corner takes the card away.
  static func depth(of corners: CardFrame.Corners) -> Double {
    let size = max(corners.bottomRight, 0)
    switch corners.style {
    // Where the arc crosses the diagonal, size × (1 - 1/√2) from each edge.
    case .round: return size * (2 - 2.squareRoot())
    case .cut: return size
    case .scoop: return size * 2.squareRoot()
    case .notch: return size * 2
    }
  }
}
