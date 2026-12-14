import SwiftUI

/// Steps 1–3 (body and meal count, weight goal, protein goal), the daily
/// targets they give, and each meal's share. Edits a draft (Ryan,
/// 2026-12-13): Save keeps it (asking first while the meals don't add up to
/// the daily targets), Cancel puts everything back (asking first when
/// something changed). Nothing is saved before Save; leaving any other way
/// discards. The wheels are the short kind, three rows.
struct SetMealTargetsView: View {

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var bodyWeight: BodyWeightViewModel
    @EnvironmentObject var settings: GlobalSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.forgeBarsAreVertical) private var barsAreVertical

    @State private var width: CGFloat = 0
    @State private var showMismatchAlert = false
    @State private var showDiscardAlert = false
    @State private var pendingMealCount: Int?

    /// Open Duo, wide: steps on the left, targets on the right.
    private var isSplit: Bool { width >= 760 }
    /// Open Duo, tall: one scroll, steps 2 and 3 and the meals in two columns.
    private var isTwoColumn: Bool { !isSplit && width >= 600 }
    private var unit: WeightUnit { settings.weightUnit }

    var body: some View {
        Group {
            if let targets = mealPlan.targets, let daily = mealPlan.daily {
                if isSplit {
                    splitLayout(targets, daily)
                } else {
                    singleLayout(targets, daily)
                }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear {
            // Before starting first targets, so Cancel on a first visit
            // leaves none behind.
            mealPlan.beginTargetsEdit()
            mealPlan.startTargetsIfNeeded(weightLbs: bodyWeight.entries.first?.weightLbs,
                                          heightCm: settings.heightCm)
        }
        // Gone without Save (no back button or swipe here, so only if
        // something above closed it): nothing changes.
        .onDisappear { mealPlan.cancelTargetsEdit() }
        // Hiding the back button also turns off the swipe back, which would
        // have left without Save or Cancel.
        .navigationBarBackButtonHidden(true)
        .toolbar {
            if barsAreVertical {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: attemptCancel) {
                        Label("Cancel", systemImage: "xmark")
                    }
                    .tint(settings.fgColor)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: attemptSave) {
                        Label("Save", systemImage: "checkmark")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(settings.fgColor)
                }
            }
        }
        .toolbarVisibility(barsAreVertical ? .automatic : .hidden, for: .navigationBar)
        .alert("Daily targets not met", isPresented: $showMismatchAlert) {
            Button("Save Anyway", role: .destructive) { save() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Your meals add up to \(mealDifferenceText(mealPlan.targetsMismatch)) than your daily targets.")
        }
        .alert("Discard changes?", isPresented: $showDiscardAlert) {
            Button("Discard Changes", role: .destructive) { discard() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Your meal targets go back to how they were when you opened this screen.")
        }
        .alert(removalTitle, isPresented: Binding(get: { pendingMealCount != nil },
                                                  set: { if !$0 { pendingMealCount = nil } })) {
            Button("Remove", role: .destructive) {
                if let count = pendingMealCount { mealPlan.setMealCount(count) }
                pendingMealCount = nil
            }
            Button("Cancel", role: .cancel) { pendingMealCount = nil }
        } message: {
            Text(removalMessage)
        }
    }

    // MARK: - layouts

    private func singleLayout(_ t: MealTargetsSettings, _ daily: MealTargetsCalculator.Daily) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                header(proxy: proxy)
                    .padding(16)
                ScrollView {
                    VStack(spacing: 18) {
                        steps(t)
                        targetsList(t, daily)
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private func splitLayout(_ t: MealTargetsSettings, _ daily: MealTargetsCalculator.Daily) -> some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    header(proxy: proxy)
                        .padding(16)
                    ScrollView {
                        steps(t)
                            .padding(16)
                    }
                }
            }
            .frame(width: 400)
            Rectangle().fill(MealStyle.card).frame(width: 1)
            ScrollView {
                targetsList(t, daily)
                    .padding(24)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - header

    private func header(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                // Cancel and Save here; in the side column when bars are vertical.
                Group {
                    if !barsAreVertical {
                        Button(action: attemptCancel) {
                            Text("Cancel")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(settings.fgColor)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Puts your meal targets back as they were")
                    }
                }
                .frame(width: 72, alignment: .leading)
                Text("Set Meal Targets")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(MealStyle.titleGrey)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                Group {
                    if !barsAreVertical {
                        Button(action: attemptSave) {
                            Text("Save")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(10)
                                .background(settings.fgColor, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(width: 72, alignment: .trailing)
            }
            Text("Complete these steps:")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MealStyle.secondary)
            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { n in
                    if n > 1 {
                        Rectangle().fill(MealStyle.faint).frame(width: 22, height: 2)
                    }
                    Button {
                        withAnimation { proxy.scrollTo("step\(n)", anchor: .top) }
                    } label: {
                        StepBadge(number: n, size: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Go to step \(n)")
                }
            }
        }
    }

    // MARK: - steps

    private func steps(_ t: MealTargetsSettings) -> some View {
        VStack(spacing: 14) {
            stepOne(t).id("step1")
            if isTwoColumn {
                HStack(alignment: .top, spacing: 14) {
                    stepTwo(t).id("step2")
                    stepThree(t).id("step3")
                }
            } else {
                stepTwo(t).id("step2")
                stepThree(t).id("step3")
            }
        }
    }

    private func stepHeading(_ n: Int, _ title: String) -> some View {
        HStack(spacing: 8) {
            StepBadge(number: n)
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(settings.fgColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func stepOne(_ t: MealTargetsSettings) -> some View {
        VStack(spacing: 12) {
            stepHeading(1, "Set Weight, Height, & Daily Meal #")
            HStack(alignment: .top, spacing: 8) {
                labelledWheel("Meals") {
                    WheelStepperColumn(label: "Meals per day", selection: mealCountBinding(t),
                                       options: Array(MealTargetsSettings.mealCountRange.reversed()),
                                       display: { "\($0)" }, width: stepOneColumnWidth,
                                       wheelHeight: Self.wheelHeight)
                }
                labelledWheel("Weight") {
                    WheelStepperColumn(label: "Weight", selection: weightBinding(t), options: weightOptions,
                                       display: { "\($0) \(unit.pluralLabel)" }, width: stepOneColumnWidth,
                                       wheelHeight: Self.wheelHeight)
                }
                labelledWheel("Height") {
                    WheelStepperColumn(label: "Height", selection: heightBinding(t), options: heightOptions,
                                       display: heightText, width: stepOneColumnWidth,
                                       wheelHeight: Self.wheelHeight)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .mealCard()
    }

    private func labelledWheel<W: View>(_ title: String, @ViewBuilder wheel: () -> W) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MealStyle.secondary)
            wheel()
        }
        .frame(maxWidth: .infinity)
    }

    private func stepTwo(_ t: MealTargetsSettings) -> some View {
        VStack(spacing: 12) {
            stepHeading(2, "Set Weight Goal")
            Picker("Weight goal", selection: Binding(get: { t.goal },
                                                     set: { goal in mealPlan.updateInputs { $0.goal = goal } })) {
                ForEach(WeightGoal.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                Group {
                    if t.goal == .maintain {
                        Text("Stay at ") + Text(weightText(t.weightLbs)).foregroundColor(settings.fgColor).bold()
                    } else {
                        Text(t.goal.title + " ") + Text(rateText(t)).foregroundColor(settings.fgColor).bold() + Text(" per week")
                    }
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(MealStyle.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                if t.goal != .maintain {
                    StepperCapsule(label: "weekly rate",
                                   canDecrease: rateStep(t, by: -1) < t.ratePerWeekLbs - 0.001,
                                   canIncrease: rateStep(t, by: 1) > t.ratePerWeekLbs + 0.001,
                                   onMinus: { let r = rateStep(t, by: -1); mealPlan.updateInputs { $0.ratePerWeekLbs = r } },
                                   onPlus: { let r = rateStep(t, by: 1); mealPlan.updateInputs { $0.ratePerWeekLbs = r } })
                        .frame(width: 85)
                }
            }
            .frame(minHeight: 32)
        }
        .frame(maxWidth: .infinity)
        .mealCard()
    }

    private func stepThree(_ t: MealTargetsSettings) -> some View {
        VStack(spacing: 12) {
            stepHeading(3, "Set Daily Protein Goal")
            HStack(spacing: 10) {
                (Text(proteinText(t)).foregroundColor(settings.fgColor).bold() + Text(" per \(unit.shortLabel) body weight"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(MealStyle.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                StepperCapsule(label: "protein per \(unit.shortLabel)",
                               canDecrease: proteinStep(t, by: -1) < t.proteinPerLb - 0.0001,
                               canIncrease: proteinStep(t, by: 1) > t.proteinPerLb + 0.0001,
                               onMinus: { let p = proteinStep(t, by: -1); mealPlan.updateInputs { $0.proteinPerLb = p } },
                               onPlus: { let p = proteinStep(t, by: 1); mealPlan.updateInputs { $0.proteinPerLb = p } })
                    .frame(width: 85)
            }
            .frame(minHeight: 32)
        }
        .frame(maxWidth: .infinity)
        .mealCard()
    }

    // MARK: - daily + meal targets

    private func targetsList(_ t: MealTargetsSettings, _ daily: MealTargetsCalculator.Daily) -> some View {
        let mismatch = mealPlan.targetsMismatch
        return VStack(spacing: 18) {
            VStack(spacing: 10) {
                if !isSplit {
                    ChevronIcon(pointsDown: true, width: 28)
                }
                Text("Daily Targets")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(MealStyle.titleGrey)
                    .accessibilityAddTraits(.isHeader)
                Text(dailyNote(t, daily))
                    .font(.system(size: 13))
                    .foregroundStyle(MealStyle.secondary)
                    .multilineTextAlignment(.center)
                HStack(alignment: .top, spacing: 8) {
                    ForEach(MacroKind.allCases) { kind in
                        VStack(spacing: 8) {
                            MacroIcon(kind: kind, size: 30)
                            MacroLabelChip(text: kind.title)
                            Text(kind.format(daily.macros[kind]))
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            if !mismatch.isZero {
                                Text(kind.formatSigned(mismatch[kind]))
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(mismatch[kind] == 0 ? MealStyle.onTargetGreen : MealStyle.offTargetRed)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
                if !mismatch.isZero {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(MealStyle.offTargetRed)
                        Text("Your meals add up to \(mealDifferenceText(mismatch)) than your daily targets. Change an unlocked meal, or unlock one.")
                            .font(.system(size: 14))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .background(MealStyle.offTargetRed.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Capsule().fill(MealStyle.track).frame(width: 44, height: 2)

            VStack(spacing: 12) {
                VStack(spacing: 4) {
                    Text("Meal Targets")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(MealStyle.titleGrey)
                        .accessibilityAddTraits(.isHeader)
                    Text("Split evenly. A meal's protein, carbs and fat move with its calories, and the unlocked meals make up the difference.")
                        .font(.system(size: 13))
                        .foregroundStyle(MealStyle.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation { mealPlan.resetMealSplit() }
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(settings.fgColor)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(mealPlan.mealSplitIsEven)
                    .opacity(mealPlan.mealSplitIsEven ? 0.4 : 1)
                    .accessibilityHint("Unlocks every meal and splits the daily targets evenly again")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top),
                                         count: isTwoColumn ? 2 : 1), spacing: 14) {
                    ForEach(t.meals.indices, id: \.self) { slot in
                        mealTargetCard(t, slot: slot)
                    }
                }
            }
        }
    }

    private func mealTargetCard(_ t: MealTargetsSettings, slot: Int) -> some View {
        let target = t.meals[slot]
        // Whole numbers that add up; the stored targets carry fractions of a gram.
        let shown = mealPlan.mealTarget(at: slot) ?? target.macros.rounded
        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text("Meal \(slot + 1)")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Toggle("Lock", isOn: Binding(get: { target.locked }, set: { if $0 != target.locked { mealPlan.toggleLock(slot: slot) } }))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(MealStyle.secondary)
                    .tint(Color.green)
                    .fixedSize()
                    .accessibilityLabel("Lock Meal \(slot + 1)")
            }
            HStack(alignment: .top, spacing: 6) {
                ForEach(MacroKind.allCases) { kind in
                    VStack(spacing: 8) {
                        MacroLabelChip(text: kind.title)
                        WheelStepperColumn(label: "Meal \(slot + 1) \(kind.title.lowercased())",
                                           selection: Binding(get: { Int(shown[kind]) },
                                                              set: { mealPlan.setMealTarget(slot: slot, kind: kind, to: Double($0)) }),
                                           options: mealTargetOptions(kind, current: shown[kind]),
                                           display: { "\($0)" + kind.unitSuffix },
                                           width: mealColumnWidth,
                                           wheelHeight: Self.wheelHeight)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .mealCard()
    }

    // MARK: - wheels

    /// Three rows (the value and one either side), not the editor's five.
    private static var wheelHeight: CGFloat { WheelStepperColumn<Int>.compactWheelHeight }

    /// Step 1's three wheels: the exercise editor's 100pt, narrower if the card is.
    private var stepOneColumnWidth: CGFloat {
        let card = isSplit ? 400 : width
        return max(60, min(100, (card - 32 - 32 - 16) / 3))
    }

    /// Four wheels to a meal card.
    private var mealColumnWidth: CGFloat {
        let card: CGFloat
        if isSplit {
            card = width - 401 - 48
        } else if isTwoColumn {
            card = (width - 32 - 14) / 2
        } else {
            card = width - 32
        }
        return max(56, min(100, (card - 32 - 18) / 4))
    }

    /// A window around the meal's value (±400 cal, ±60 g) in notches, largest
    /// first. Sixteen wheels listing 0 to the whole day's total each made the
    /// page heavy; the window moves with the value as it changes.
    private func mealTargetOptions(_ kind: MacroKind, current: Double) -> [Int] {
        let notch = Int(kind.targetNotch)
        let now = Int(current.rounded())
        let reach = kind == .calories ? 400 : 60
        let top = now + reach
        let bottom = max(0, now - reach)
        var values = Array(stride(from: top, through: bottom, by: -notch))
        if !values.contains(now) { values.append(now); values.sort(by: >) }
        return values
    }

    private func mealCountBinding(_ t: MealTargetsSettings) -> Binding<Int> {
        Binding(get: { t.mealCount }, set: { newCount in
            if newCount < t.mealCount, !mealPlan.slotsLosingMeals(ifCountBecomes: newCount).isEmpty {
                pendingMealCount = newCount
            } else {
                mealPlan.setMealCount(newCount)
            }
        })
    }

    private var weightOptions: [Int] {
        switch unit {
        case .lb: return Array((50...500).reversed())
        case .kg: return Array((23...227).reversed())
        }
    }

    private func weightBinding(_ t: MealTargetsSettings) -> Binding<Int> {
        Binding(get: {
            unit == .lb ? Int(t.weightLbs.rounded()) : Int((t.weightLbs / MealTargetsCalculator.lbsPerKg).rounded())
        }, set: { value in
            let lbs = unit == .lb ? Double(value) : Double(value) * MealTargetsCalculator.lbsPerKg
            mealPlan.updateInputs { $0.weightLbs = lbs }
        })
    }

    /// Inches (lb) or centimetres (kg), tallest first.
    private var heightOptions: [Int] {
        switch unit {
        case .lb: return Array((48...96).reversed())
        case .kg: return Array((122...244).reversed())
        }
    }

    private func heightBinding(_ t: MealTargetsSettings) -> Binding<Int> {
        Binding(get: {
            unit == .lb ? Int((t.heightCm / 2.54).rounded()) : Int(t.heightCm.rounded())
        }, set: { value in
            let cm = unit == .lb ? Double(value) * 2.54 : Double(value)
            mealPlan.updateInputs { $0.heightCm = cm }
        })
    }

    private func heightText(_ value: Int) -> String {
        unit == .lb ? "\(value / 12)\u{2032} \(value % 12)\u{2033}" : "\(value) cm"
    }

    // MARK: - goal + protein in the display unit

    private func weightText(_ lbs: Double) -> String {
        unit == .lb ? "\(Int(lbs.rounded())) lbs"
                    : "\(Int((lbs / MealTargetsCalculator.lbsPerKg).rounded())) kg"
    }

    /// "+1 lb" / "−0.5 kg".
    private func rateText(_ t: MealTargetsSettings) -> String {
        let sign = t.goal == .gain ? "+" : "\u{2212}"
        switch unit {
        case .lb: return sign + trimmed(t.ratePerWeekLbs) + " lb"
        case .kg: return sign + String(format: "%.1f", t.ratePerWeekLbs / MealTargetsCalculator.lbsPerKg) + " kg"
        }
    }

    /// The next weekly rate: quarter pounds in lb, tenths of a kilo in kg.
    private func rateStep(_ t: MealTargetsSettings, by direction: Int) -> Double {
        switch unit {
        case .lb:
            let next = ((t.ratePerWeekLbs + Double(direction) * 0.25) / 0.25).rounded() * 0.25
            return next.clamped(to: 0.25...2.0)
        case .kg:
            let kg = t.ratePerWeekLbs / MealTargetsCalculator.lbsPerKg
            let next = (((kg + Double(direction) * 0.1) * 10).rounded() / 10).clamped(to: 0.1...0.9)
            return next * MealTargetsCalculator.lbsPerKg
        }
    }

    /// "1.2 g" per lb, or per kg.
    private func proteinText(_ t: MealTargetsSettings) -> String {
        let perUnit = unit == .lb ? t.proteinPerLb : t.proteinPerLb * MealTargetsCalculator.lbsPerKg
        return String(format: "%.1f g", perUnit)
    }

    private func proteinStep(_ t: MealTargetsSettings, by direction: Int) -> Double {
        switch unit {
        case .lb:
            return (((t.proteinPerLb + Double(direction) * 0.1) * 10).rounded() / 10)
                .clamped(to: MealTargetsSettings.proteinPerLbRange)
        case .kg:
            let perKg = t.proteinPerLb * MealTargetsCalculator.lbsPerKg
            let next = ((perKg + Double(direction) * 0.1) * 10).rounded() / 10
            return (next / MealTargetsCalculator.lbsPerKg).clamped(to: MealTargetsSettings.proteinPerLbRange)
        }
    }

    private func dailyNote(_ t: MealTargetsSettings, _ daily: MealTargetsCalculator.Daily) -> String {
        var note = "Maintenance \(Int(daily.maintenance).formatted()) cal"
        if t.goal != .maintain {
            let sign = daily.adjustment > 0 ? " + " : " \u{2212} "
            let rate = unit == .lb ? trimmed(t.ratePerWeekLbs) + " lb"
                                   : String(format: "%.1f", t.ratePerWeekLbs / MealTargetsCalculator.lbsPerKg) + " kg"
            note += sign + Int(abs(daily.adjustment)).formatted() + " to \(t.goal == .gain ? "gain" : "lose") \(rate) a week"
        }
        if daily.floored { note += " · raised to the 1,500 cal minimum" }
        if daily.proteinAndFatExcess > 0 {
            note += ". Protein and fat alone come to \(Int(daily.proteinAndFatExcess).formatted()) cal over the target, so carbs are 0: lower the protein goal or the weekly loss"
        }
        return note
    }

    private func trimmed(_ value: Double) -> String {
        let r = (value * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    // MARK: - Save, Cancel, removing meals

    private func attemptSave() {
        if mealPlan.mealTargetsAddUp {
            save()
        } else {
            showMismatchAlert = true
        }
    }

    private func save() {
        mealPlan.saveTargetsEdit()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }

    private func attemptCancel() {
        if mealPlan.targetsEditHasChanges {
            showDiscardAlert = true
        } else {
            discard()
        }
    }

    private func discard() {
        mealPlan.cancelTargetsEdit()
        dismiss()
    }

    private var removalTitle: String {
        guard let count = pendingMealCount else { return "" }
        let slots = mealPlan.slotsLosingMeals(ifCountBecomes: count)
        return slots.count == 1 ? "Remove Meal \(slots[0] + 1)?" : "Remove \(slots.count) planned meals?"
    }

    private var removalMessage: String {
        guard let count = pendingMealCount else { return "" }
        let names = mealPlan.slotsLosingMeals(ifCountBecomes: count).map { slot -> String in
            let name = mealPlan.meal(at: slot)?.name ?? ""
            return name.isEmpty ? "Meal \(slot + 1)" : "Meal \(slot + 1), \(name)"
        }
        return names.joined(separator: "; ") + " will be removed from your plan when you save. Cancel keeps them."
    }
}
