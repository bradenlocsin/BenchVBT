import CoreGraphics

/// Shared by the SwiftUI wordmark and Design/make-icon.swift.
/// Design coordinates have a top-left origin, with a common baseline for the three reps.
enum RepvelMark {
    static let size = CGSize(width: 108, height: 90)
    static let colors: [[CGFloat]] = [
        [0.18, 0.88, 0.68], [0.18, 0.88, 0.68], [0.34, 0.77, 1]
    ]

    static func bar(_ index: Int, in rect: CGRect) -> CGPath {
        let height: CGFloat = [46, 68, 90][index]
        let width: CGFloat = 25
        let base = CGRect(x: 1 + 33 * CGFloat(index), y: 90 - height, width: width, height: height)
        let sx = rect.width / size.width, sy = rect.height / size.height
        var transform = CGAffineTransform(a: sx, b: 0, c: -0.18 * sx, d: sy,
                                          tx: rect.minX + 16.2 * sx, ty: rect.minY)
        return CGPath(roundedRect: base, cornerWidth: width / 2, cornerHeight: width / 2, transform: &transform)
    }
}
