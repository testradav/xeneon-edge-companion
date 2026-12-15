import CoreGraphics
import Testing
@testable import EdgeCore

@Suite struct PageCornerTests {
  private typealias C = CardFrame.Corners
  private let card = CGRect(x: 100, y: 50, width: 306, height: 340)

  private func touches(_ x: CGFloat, _ y: CGFloat, _ corners: C = .all(.round, 0)) -> Bool {
    PageCorner.contains(CGPoint(x: x, y: y), in: card, corners: corners)
  }

  @Test func squareCornerTurnsWithinItsReach() {
    #expect(PageCorner.reach(for: .all(.round, 0)) == 92.0)
    let reach = CGFloat(PageCorner.reach(for: .all(.round, 0)))
    #expect(touches(card.maxX - 1, card.maxY - 1))
    #expect(touches(card.maxX - reach / 2, card.maxY - reach / 2))
    #expect(touches(card.maxX - reach + 1, card.maxY - 0.5))
    #expect(touches(card.maxX - 0.5, card.maxY - reach + 1))
    #expect(!touches(card.maxX - reach / 2 - 1, card.maxY - reach / 2 - 1))
  }

  @Test func onlyTheBottomRightCornerOfTheCardTurns() {
    #expect(!touches(card.maxX + 1, card.maxY - 1))
    #expect(!touches(card.maxX - 1, card.maxY + 1))
    #expect(!touches(card.minX + 1, card.maxY - 1))
    #expect(!touches(card.maxX - 1, card.minY + 1))
    #expect(!touches(card.midX, card.midY))
  }

  /// The fold shows past whatever the theme cuts or rounds off, and a touch on it always turns.
  @Test func foldClearsEveryCornerStyle() {
    for style in [C.Style.round, .cut, .scoop, .notch] {
      for size in [0.0, 12, 22, 44] {
        let corners = C.all(style, size)
        let leg = PageCorner.leg(for: corners), depth = PageCorner.depth(of: corners)
        #expect(leg >= 36)
        #expect(leg - depth >= 24)
        // The far edge of the fold is its mirror image of the corner, 2 × leg - depth in.
        #expect(PageCorner.reach(for: corners) >= 2 * leg - depth + 16)
      }
    }
  }

  @Test func depthFollowsTheCornerShape() {
    #expect(PageCorner.depth(of: .all(.round, 0)) == 0)
    #expect(abs(PageCorner.depth(of: .all(.round, 44)) - 25.77) < 0.01)
    #expect(PageCorner.depth(of: .all(.cut, 20)) == 20)
    #expect(abs(PageCorner.depth(of: .all(.scoop, 14)) - 19.80) < 0.01)
    #expect(PageCorner.depth(of: .all(.notch, 12)) == 24)
    // Only the bottom-right corner counts.
    #expect(PageCorner.depth(of: .diagonal(.round, 44, 8)) == PageCorner.depth(of: .all(.round, 44)))
    #expect(PageCorner.depth(of: .diagonal(.round, 8, 44)) == PageCorner.depth(of: .all(.round, 8)))
  }
}
