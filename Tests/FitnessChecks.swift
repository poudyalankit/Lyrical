import Foundation

@main
struct FitnessChecks {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let windows = [720..<840, 1020..<1200, 1260..<1440]
        // Include both daylight-saving transitions and a year boundary.
        for day in [(2026, 3, 1), (2026, 10, 25), (2026, 12, 25)] {
            let start = calendar.date(from: DateComponents(year: day.0, month: day.1, day: day.2))!
            let plan = FitnessReminderSchedule(now: start, calendar: calendar, savedTimes: [:])
            assert(plan.upcoming.count == 60)
            assert(Set(plan.upcoming.map(\.id)).count == 60)
            for (index, item) in plan.upcoming.enumerated() {
                let minute = calendar.component(.hour, from: item.date) * 60 + calendar.component(.minute, from: item.date)
                assert(windows[index % 3].contains(minute))
            }
            let reopened = FitnessReminderSchedule(now: start, calendar: calendar, savedTimes: plan.times)
            assert(reopened.times == plan.times)
            let afterFirst = plan.upcoming[0].date.addingTimeInterval(1)
            let refreshed = FitnessReminderSchedule(now: afterFirst, calendar: calendar, savedTimes: plan.times)
            assert(!refreshed.upcoming.contains { $0.id == plan.upcoming[0].id })
            assert(refreshed.times == plan.times)
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: start)!
            let nextDay = FitnessReminderSchedule(now: tomorrow, calendar: calendar, savedTimes: plan.times)
            assert(nextDay.upcoming.count == 60)
            for (id, minute) in nextDay.times where plan.times[id] != nil {
                assert(plan.times[id] == minute)
            }
        }

        let original = FitnessWorkoutLog(
            id: UUID(), date: Date(), templateID: nil, templateName: "Run", programVersion: 2,
            kind: .run, durationMinutes: 32.2, runDistanceMiles: 3, exercises: [], notes: ""
        )
        assert(original.effectiveRunPace == 644)
        for kind in [FitnessWorkoutKind.liftA, .liftB, .run] {
            var workout = original
            workout.kind = kind
            workout.exercises.append(.machineCrunch())
            workout.exercises[0].sets[0].weight = 80
            workout.exercises[0].sets[0].reps = 12
            workout.exercises[0].name = "Cable Crunch"
            let decoded = try JSONDecoder().decode(FitnessWorkoutLog.self, from: JSONEncoder().encode(workout))
            assert(decoded == workout)
            assert(decoded.exercises[0].isAbsExercise)
            assert(decoded.exercises[0].sets.count == 2)
            workout.exercises.removeAll(where: \.isAbsExercise)
            assert(workout.kind == kind && workout.exercises.isEmpty)
        }

        // Old data lacks the new optional fields and must remain readable.
        let oldJSON = """
        {"id":"00000000-0000-0000-0000-000000000001","date":0,"templateName":"Run + Abs",
         "programVersion":1,"kind":"runAbs","durationMinutes":20,"runDistanceMiles":2,
         "exercises":[{"id":"00000000-0000-0000-0000-000000000002","name":"Machine Crunch","sets":[]}],"notes":""}
        """
        let oldWorkout = try JSONDecoder().decode(FitnessWorkoutLog.self, from: Data(oldJSON.utf8))
        assert(oldWorkout.kind.isRun && oldWorkout.exercises[0].isAbsExercise)
        assert(oldWorkout.effectiveRunPace == 600)
        print("Passed: reminder windows, DST, midnight, refill, no duplicate slots, abs persistence, pace, and existing-data decoding.")
    }
}
