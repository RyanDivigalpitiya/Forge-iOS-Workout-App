import SwiftUI

// iPhone Duo layout helpers.
//
// Forge designs two layouts, not one per pose: compact width (the Duo's
// outer display, and every other iPhone) and regular width (the Duo's
// inner display, either orientation). On top of that, iOS 27.1 moves
// toolbars into a vertical column on the outer display and on the inner
// display in landscape. Views read the two signals below instead of
// device idioms, orientation or UIScreen.main.

extension EnvironmentValues {
    /// True where iOS lays this view's bars out vertically, in the side
    /// column (iPhone Duo's outer display, and its inner display in
    /// landscape). Always false before iOS 27.1, and when built with an
    /// Xcode older than 27 (Swift 6.4), which lacks the API.
    ///
    /// Read it in the view that declares `.toolbar`, never inside the
    /// toolbar content: a toolbar item whose content reads the
    /// environment becomes a custom view, and custom views stay
    /// horizontal.
    var forgeBarsAreVertical: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            return toolbarVerticalEdge != nil
        }
        #endif
        return false
    }
}

extension View {
    /// Turns the side-column bar off for a presentation whose only control
    /// is a Close/Dismiss button (Apple's guidance for the outer display):
    /// the sheet then runs the full width instead of leaving an 84pt
    /// column for one icon. No effect before iOS 27.1.
    @ViewBuilder
    func forgeHorizontalBarsOnly() -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            self.toolbarVerticalBehavior(.disabled)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

extension View {
    /// Reads this view's width into `width` as it lays out. For layouts
    /// that used to size themselves from UIScreen.main: on iPhone Duo the
    /// screen is not the window, and sheets on the open Duo are centred and
    /// narrower than the screen. Attach it to a view whose width does not
    /// depend on the value read (a sheet's root), or layout can loop.
    func readingWidth(into width: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
            width.wrappedValue = newWidth
        }
    }
}
