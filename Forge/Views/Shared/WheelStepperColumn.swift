import SwiftUI

/// One wheel with its − | + capsule underneath: the Sets / Lbs / Reps column
/// of the exercise editor (`HomogeneousSetPicker`), shared so every wheel in
/// Forge looks and steps the same (Meal Plans uses it too).
///
/// `options` are in display order, largest first (the top of the wheel), as
/// the exercise editor's are; − moves one option down the list, + one up.
struct WheelStepperColumn<Value: Hashable>: View {
    /// Names the wheel and its buttons for VoiceOver ("Sets", "Weight").
    let label: String
    @Binding var selection: Value
    let options: [Value]
    let display: (Value) -> String
    /// The exercise editor's columns are 100pt; narrower where four share a row.
    var width: CGFloat = 100
    /// The wheel's height. The default shows five rows (the exercise
    /// editor's); `compactWheelHeight` hides the top and bottom ones, leaving
    /// the value and one row either side (Set Meal Targets, where sixteen
    /// full wheels made a long page that was easy to turn by accident).
    var wheelHeight: CGFloat = 150

    static var compactWheelHeight: CGFloat { 96 }

    @EnvironmentObject var settings: GlobalSettings
    private let feedbackGenerator = UIImpactFeedbackGenerator(style: .light)

    private let buttonPlusMinusIconSize: CGFloat = 15
    private let buttonPlusMinusWidth: CGFloat = 85
    private let buttonPlusMinusHeight: CGFloat = 30
    private let buttonPlusMinusSize: CGFloat = 5
    private let wheelSelectorSize: CGFloat = 150

    var body: some View {
        VStack {
            if wheelHeight < wheelSelectorSize {
                // Shorter than the wheel draws itself: clip, so the hidden rows
                // neither show nor take touches outside the frame.
                wheel
                    .frame(height: wheelHeight)
                    .clipped()
                    .contentShape(Rectangle())
            } else {
                wheel
                    .frame(maxHeight: wheelSelectorSize)
            }

            HStack() {
                // DECREMENT
                Button(action: decrement) {
                    Image(systemName: "minus")
                        .foregroundColor(.black)
                        .font(.system(size: buttonPlusMinusIconSize))
                        .bold()
                        .padding(buttonPlusMinusSize)
                }
                .accessibilityLabel("Less \(label)")

                Rectangle().frame(width: 1, height: 18).foregroundColor(.black).opacity(0.3)

                // INCREMENT
                Button(action: increment) {
                    Image(systemName: "plus")
                        .foregroundColor(.black)
                        .font(.system(size: buttonPlusMinusIconSize))
                        .bold()
                        .padding(buttonPlusMinusSize)
                }
                .accessibilityLabel("More \(label)")
            }
            .frame(width: min(buttonPlusMinusWidth, width), height: buttonPlusMinusHeight)
            .background(settings.fgColor)
            .cornerRadius(settings.cornerRadiusSmall)
        }
    }

    private var wheel: some View {
        Picker(selection: $selection, label: Text(label)) {
            ForEach(options, id: \.self) { value in
                Text(display(value))
                    .foregroundColor(settings.fgColor)
                    .tag(value)
            }
        }
        .pickerStyle(WheelPickerStyle())
        .frame(width: width)
    }

    private var index: Int? { options.firstIndex(of: selection) }

    /// One option toward the bottom of the list (smaller).
    private func decrement() {
        guard let i = index, i + 1 < options.count else { return }
        selection = options[i + 1]
        feedbackGenerator.impactOccurred()
    }

    /// One option toward the top of the list (larger).
    private func increment() {
        guard let i = index, i - 1 >= 0 else { return }
        selection = options[i - 1]
        feedbackGenerator.impactOccurred()
    }
}
