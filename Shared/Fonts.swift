import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Vazirmatn, an open-source Persian face, for every piece of text on iPhone, iPad, Apple Watch
/// and the widgets, scaling with Dynamic Type and one weight heavier when Bold Text is on.
extension Font {
    static func display(_ style: Font.TextStyle, heavy: Bool = false) -> Font {
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 23
        case .title3: size = 21
        case .headline: size = 18
        default: size = 17
        }
        #if os(watchOS)
        let scale: CGFloat = 0.85
        #else
        let scale: CGFloat = 1
        #endif
        return .custom(face(heavy ? .heavy : .bold), size: size * scale, relativeTo: style)
    }

    static func vz(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font {
        let size: CGFloat
        var w = weight
        #if os(watchOS)
        switch style {
        case .largeTitle: size = 32
        case .title: size = 26
        case .title2: size = 22
        case .title3: size = 19
        case .headline: size = 16; w = w ?? .semibold
        case .subheadline, .callout: size = 15
        case .footnote, .caption: size = 14
        case .caption2: size = 13
        default: size = 16
        }
        #else
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline: size = 17; w = w ?? .semibold
        case .subheadline: size = 15
        case .callout: size = 16
        // Persian at 11–12 pt is hard to read: the small styles are a point larger than SF's.
        case .footnote: size = 14
        case .caption: size = 13
        case .caption2: size = 12
        default: size = 17
        }
        #endif
        return .custom(face(w ?? .regular), size: size, relativeTo: style)
    }

    #if !os(iOS)
    /// watchOS has no Bold Text query outside a view: the root view sets this from the environment.
    nonisolated(unsafe) static var boldText = false
    #endif

    /// The Vazirmatn face for a weight, one step heavier when the system's Bold Text is on.
    static func face(_ weight: Font.Weight) -> String {
        let order: [Font.Weight] = [.regular, .medium, .semibold, .bold, .heavy]
        var i = order.firstIndex(of: weight) ?? (weight == .black ? 4 : 0)
        #if os(iOS)
        if UIAccessibility.isBoldTextEnabled { i = min(i + 1, order.count - 1) }
        #else
        if boldText { i = min(i + 1, order.count - 1) }
        #endif
        return ["Vazirmatn-Regular", "Vazirmatn-Medium", "Vazirmatn-SemiBold", "Vazirmatn-Bold", "Vazirmatn-ExtraBold"][i]
    }
}
