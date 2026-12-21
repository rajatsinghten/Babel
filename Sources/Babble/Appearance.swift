// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI

extension NSWindow {
    func styleForBabble(_ name: String) {
        title = name
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
    }
}

extension View {
    func babbleHeading() -> some View {
        font(.system(size: 24, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }

    func babbleSurface() -> some View {
        padding(14)
            .background(.quinary, in: RoundedRectangle(cornerRadius: 12))
    }
}
