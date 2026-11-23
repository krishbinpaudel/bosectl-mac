import AppKit
import SwiftUI

/// A native slider with a tick under every whole step, which snaps to the
/// ticks. SwiftUI's `Slider` draws no ticks on macOS; AppKit's are placed by
/// the control itself, so they line up with the knob exactly.
struct SteppedSlider: NSViewRepresentable {
    let value: Int
    let range: ClosedRange<Int>
    /// Called for each new step while dragging and once more on release.
    let onChange: (Int) -> Void
    let onEditingChanged: (Bool) -> Void

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(value: Double(value), minValue: Double(range.lowerBound),
                              maxValue: Double(range.upperBound),
                              target: context.coordinator, action: #selector(Coordinator.moved(_:)))
        slider.numberOfTickMarks = range.count
        slider.allowsTickMarkValuesOnly = true
        slider.tickMarkPosition = .below
        slider.controlSize = .small
        slider.isContinuous = true
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.parent = self
        if !context.coordinator.editing, slider.integerValue != value {
            slider.integerValue = value
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor final class Coordinator: NSObject {
        var parent: SteppedSlider
        var editing = false

        init(parent: SteppedSlider) { self.parent = parent }

        @objc func moved(_ slider: NSSlider) {
            let released = NSApp.currentEvent?.type == .leftMouseUp
            if !editing, !released {
                editing = true
                parent.onEditingChanged(true)
            }
            parent.onChange(slider.integerValue)
            if released, editing {
                editing = false
                parent.onEditingChanged(false)
            }
        }
    }
}
