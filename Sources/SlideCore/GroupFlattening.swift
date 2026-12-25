import Foundation

extension Element {
    /// グループの子を、グループと同じ座標系に置き直す。入れ子の座標系を持たない形式へ書くときに使う。
    package var absoluteChildren: [Element] {
        guard case .group(let group) = content else { return [] }
        let source = group.childFrame, target = frame ?? source
        let sx = source.width > 0 ? target.width / source.width : 1, sy = source.height > 0 ? target.height / source.height : 1
        let isIdentity = source == target && rotation == 0 && !isFlippedHorizontally && !isFlippedVertically
        return group.children.map { child in
            var child = child
            if child.fill == .group { child.fill = fill }
            guard !isIdentity, var f = child.frame else { return child }
            f = .init(x: target.x + (f.x - source.x) * sx, y: target.y + (f.y - source.y) * sy, width: f.width * sx, height: f.height * sy)
            var turn = child.rotation
            if isFlippedHorizontally { f.x = 2 * target.midX - f.maxX; child.isFlippedHorizontally.toggle(); turn = -turn }
            if isFlippedVertically { f.y = 2 * target.midY - f.maxY; child.isFlippedVertically.toggle(); turn = -turn }
            if rotation != 0 {
                let a = rotation * .pi / 180, x = f.midX - target.midX, y = f.midY - target.midY
                f.x = target.midX + x * cos(a) - y * sin(a) - f.width / 2; f.y = target.midY + x * sin(a) + y * cos(a) - f.height / 2
                turn += rotation
            }
            child.frame = f; child.rotation = turn.truncatingRemainder(dividingBy: 360)
            return child
        }
    }
    /// 回転後の外接矩形。
    package var boundingFrame: Rect? {
        guard let frame else { return nil }
        guard rotation != 0 else { return frame }
        let a = rotation * .pi / 180, w = abs(frame.width * cos(a)) + abs(frame.height * sin(a)), h = abs(frame.width * sin(a)) + abs(frame.height * cos(a))
        return .init(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h)
    }
}
extension [Rect] {
    package var union: Rect? {
        guard let first else { return nil }
        let x = map(\.minX).min() ?? first.x, y = map(\.minY).min() ?? first.y
        return .init(x: x, y: y, width: (map(\.maxX).max() ?? x) - x, height: (map(\.maxY).max() ?? y) - y)
    }
}
