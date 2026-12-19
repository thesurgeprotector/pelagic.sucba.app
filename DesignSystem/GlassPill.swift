import SwiftUI

extension View {
    /// A floating control group in a rounded pill: Liquid Glass on iOS 26
    /// and later, frosted material before that.
    @ViewBuilder
    func glassPill() -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            self.background(.regularMaterial, in: Capsule())
        }
    }
}
