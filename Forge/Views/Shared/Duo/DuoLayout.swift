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

    /// For a sheet that draws its own header (no system toolbar). Closed,
    /// the Duo's sheet covers the side column, yet its content still gets
    /// the column as a trailing safe-area inset: the content sat off-centre
    /// with an empty strip down the right. Lay it out across the whole
    /// sheet instead. No effect where there is no side inset (every iPhone).
    func forgeSheetSpansSideColumn() -> some View {
        ignoresSafeArea(.container, edges: .horizontal)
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

/// Where a partial fold divides a view, in that view's own coordinates.
/// iPhone Duo reports the fold as an active "division" reserved region
/// while it is partly open. Flat, the hinge is still there as an inactive
/// division (read with `includingInactive`); closed there is none.
struct FoldDivision: Equatable {
    /// The region to keep controls out of (margins included).
    let frame: CGRect
    /// Held like a book: a vertical strip, content side by side.
    var isVertical: Bool { frame.height > frame.width }
    /// Propped like a laptop: a horizontal strip, content above and below.
    var isHorizontal: Bool { !isVertical }
}

extension View {
    /// Reads the active fold (if any) crossing this view into `fold`.
    /// `includingInactive` also reads the hinge while the Duo is flat, for
    /// a layout that should split there either way (Apple: use inactive
    /// regions for decisions like an even column count). Apple: lay out
    /// around the fold with reserved regions, never from the hinge angle.
    /// No-op before iOS 27.1 or without the Xcode 27 SDK.
    @ViewBuilder
    func readingFold(into fold: Binding<FoldDivision?>, includingInactive: Bool = false) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            onGeometryChange(for: FoldDivision?.self) { proxy in
                let regions = proxy.reservedRegions(kind: .division,
                                                    options: includingInactive ? .includeInactive : [])
                return (regions.first(where: \.isActive) ?? (includingInactive ? regions.first : nil))
                    .map { FoldDivision(frame: $0.frame) }
            } action: { newFold in
                fold.wrappedValue = newFold
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
