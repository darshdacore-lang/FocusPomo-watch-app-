import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = TimerModel()
    @ScaledMetric(relativeTo: .largeTitle) private var timeSize: CGFloat = 40

    var body: some View {
        TabView {
            timerPage
            settingsPage
        }
        .tabViewStyle(.verticalPage)
        .task(id: model.isRunning) {
            guard model.isRunning else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                model.tick()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Raising the wrist brings the app back to .active; catch up then.
            if newPhase == .active { model.sync() }
        }
        .sensoryFeedback(.success, trigger: model.phaseCompletions)
    }

    // MARK: - Page 1: timer

    private var timerPage: some View {
        VStack(spacing: 8) {
            header

            Text(model.timeString)
                .font(.system(size: timeSize, weight: .light, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.default, value: model.secondsRemaining)
                .accessibilityLabel(
                    Duration.seconds(model.secondsRemaining)
                        .formatted(.units(allowed: [.minutes, .seconds], width: .wide))
                    + " remaining"
                )

            ProgressView(value: model.progress)
                .tint(model.phase.tint)
                .scaleEffect(x: 1, y: 1.6, anchor: .center)
                .padding(.horizontal, 8)
                .accessibilityLabel("\(model.phase.label.capitalized) progress")

            Button(action: model.toggle) {
                Label(model.isRunning ? "Pause" : "Start",
                      systemImage: model.isRunning ? "pause.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(model.phase.tint)
            .buttonStyle(.borderedProminent)

            Text("\(model.sessionCount) session\(model.sessionCount == 1 ? "" : "s") today")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.phase.tint)
                .frame(width: 7, height: 7)
            Text(model.phase.label)
                .font(.caption.weight(.bold))
                .tracking(1.5)
            Spacer()
            if model.isRunning {
                Image(systemName: "waveform")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .symbolEffect(.variableColor.iterative, isActive: model.isRunning)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(model.phase.tint)
    }

    // MARK: - Page 2: settings (Steppers respond to the Digital Crown)

    @ViewBuilder
    private var settingsPage: some View {
        @Bindable var model = model

        List {
            Section {
                Stepper(value: $model.focusMinutes, in: TimerModel.focusRange, step: 5) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Focus").font(.caption2).foregroundStyle(.secondary)
                        Text("\(model.focusMinutes) min").monospacedDigit()
                    }
                }
                Stepper(value: $model.breakMinutes, in: TimerModel.breakRange, step: 1) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Break").font(.caption2).foregroundStyle(.secondary)
                        Text("\(model.breakMinutes) min").monospacedDigit()
                    }
                }
                Toggle("Auto-start next", isOn: $model.autoStartNextPhase)
                    .tint(.accent)
            } footer: {
                if model.isRunning { Text("Durations lock while running.") }
            }
            .disabled(model.isRunning)

            Section {
                Button("Reset", systemImage: "arrow.counterclockwise", action: model.reset)
                Button("Skip to \(model.phase == .focus ? "break" : "focus")",
                       systemImage: "forward.end.fill",
                       action: model.skip)
            }
        }
    }
}

#Preview {
    ContentView()
}
