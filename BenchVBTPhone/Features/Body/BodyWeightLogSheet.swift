import SwiftData
import SwiftUI

/// Sheet to log one body-weight reading.
struct BodyWeightLogSheet: View {
    let lastWeight: Double

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("body.saveToHealth") private var saveToHealth = true

    @State private var weight: Double = 185
    @State private var text = ""
    @State private var date = Date.now
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                HStack(spacing: 18) {
                    stepButton("minus") { nudge(-0.2) }
                    VStack(spacing: 2) {
                        TextField("185.0", text: $text)
                            .keyboardType(.decimalPad)
                            .focused($focused)
                            .multilineTextAlignment(.center)
                            .heroNumberFont()
                            .monospacedDigit()
                            .frame(maxWidth: 200)
                            .onChange(of: text) { _, new in
                                if let v = Double(new.replacingOccurrences(of: ",", with: ".")) { weight = v }
                            }
                        Text("lb").font(.headline).foregroundStyle(.secondary)
                    }
                    stepButton("plus") { nudge(0.2) }
                }
                .padding(.top, 8)

                VStack(spacing: 0) {
                    DatePicker("Date", selection: $date, in: ...Date.now)
                        .padding(.vertical, 10)
                    Divider()
                    Toggle(isOn: $saveToHealth) {
                        Label("Save to Apple Health", systemImage: "heart.fill")
                            .foregroundStyle(.primary)
                    }
                    .tint(Theme.accent)
                    .padding(.vertical, 10)
                }
                .padding(.horizontal, Theme.cardPadding)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.innerCornerRadius, style: .continuous))

                if let error {
                    Text(error).font(.caption).foregroundStyle(Theme.danger)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.screenPadding)
            .screenBackground()
            .navigationTitle("Log Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .fontWeight(.semibold)
                        .disabled(saving || !(50...700).contains(Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0))
                }
            }
            .onAppear {
                weight = lastWeight
                text = BodyFmt.lb(lastWeight)
            }
        }
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .frame(width: 48, height: 48)
                .background(Theme.accent.opacity(0.15), in: Circle())
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(symbol == "plus" ? "Increase" : "Decrease")
    }

    private func nudge(_ delta: Double) {
        weight = ((weight + delta) * 10).rounded() / 10
        text = BodyFmt.lb(weight)
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let lb = (weight * 10).rounded() / 10
        let entry = BodyWeightEntry(date: date, weightLb: lb)
        error = nil
        context.insert(entry)
        do { try context.commitChanges() }
        catch { self.error = "Couldn’t save locally. Try again."; return }
        if saveToHealth && HealthService.shared.isAvailable {
            do {
                entry.healthSampleID = try await HealthService.shared.saveBodyWeight(lb: lb, date: date)
                do { try context.commitChanges() } catch { self.error = "Saved in both places. Couldn’t link the readings." }
            } catch {
                // Still keep the reading locally; Health access may have been declined.
                self.error = "Saved here, but not to Apple Health."
            }
        }
        if error == nil { dismiss() } else {
            try? await Task.sleep(for: .seconds(1.2))
            dismiss()
        }
    }
}
