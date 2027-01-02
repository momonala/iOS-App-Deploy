import SwiftUI

/// MenuBarExtra's window grows to fit taller content but never shrinks back, so resize it to the
/// content height ourselves, keeping the top edge under the menu bar.
struct WindowHeightFitter: NSViewRepresentable {
    func makeNSView(context: Context) -> FittingView { FittingView() }
    func updateNSView(_ nsView: FittingView, context: Context) {}

    final class FittingView: NSView {
        override func layout() {
            super.layout()
            fitWindow()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            fitWindow()
        }

        private func fitWindow() {
            guard let window, bounds.height > 0 else { return }
            let target = window.frameRect(forContentRect: NSRect(origin: .zero, size: bounds.size)).height
            guard abs(window.frame.height - target) > 0.5 else { return }
            var frame = window.frame
            frame.origin.y += frame.height - target
            frame.size.height = target
            DispatchQueue.main.async { window.setFrame(frame, display: true) }
        }
    }
}
