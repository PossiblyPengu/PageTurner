import SwiftUI

/// Settings → Goals & stats: the day's, the week's and the year's goals in one place — the same ones the Reading tab's
/// goal card offers in its menu — and the reading time this iPhone keeps to count them with.
struct GoalsSettingsPage: View {
    @AppStorage("daily-goal-min") private var daily = 20
    @AppStorage("weekly-goal-min") private var weekly = 0
    @AppStorage("stats-tracking") private var statsTracking = true
    @State private var confirmReset = false

    var body: some View {
        PTForm {
            Section {
                Picker("Every day", selection: $daily) {
                    ForEach(ReadingGoalCard.dailyChoices, id: \.self) { Text("\($0) minutes").tag($0) }
                }
                Picker("Every week", selection: $weekly) {
                    Text("Off").tag(0)
                    ForEach(ReadingGoalCard.weeklyChoices, id: \.self) { Text("\($0 / 60) hours").tag($0) }
                }
            } header: {
                PTRunningHead(title: "Time")
            } footer: {
                Text("The Read tab’s goal card fills towards the day’s goal, and celebrates once a day when it’s reached.")
            }
            YearGoalSection()
            Section {
                Toggle("Track reading time on this iPhone", isOn: $statsTracking)
            } header: {
                PTRunningHead(title: "Stats")
            } footer: {
                Text("The goals, streaks and Reading Stats are counted from it. It stays on this phone.")
            }
            Section {
                Button("Reset Reading Stats…", role: .destructive) { confirmReset = true }
            } footer: {
                Text("Clears the reading time and streaks on this phone. BookMaster keeps its own.")
            }
        }
        .navigationTitle("Goals & stats")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Reset reading stats?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Stats", role: .destructive) { ReadingLog.shared.clear() }
        } message: {
            Text("Clears the reading time and streaks on this phone.")
        }
    }
}
