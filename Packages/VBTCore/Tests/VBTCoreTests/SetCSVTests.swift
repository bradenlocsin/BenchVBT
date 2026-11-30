import Foundation
import Testing
@testable import VBTCore

@Suite("CSV export")
struct SetCSVTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func csvHasExerciseColumnAndRowsInDateOrder() {
        let utc = TimeZone(identifier: "UTC")!
        let later = SetRecord(date: t0.addingTimeInterval(60), weightLb: 92.5, reps: 1, isManualEntry: true,
                              exercise: .curl)
        let first = SetRecord(date: t0, weightLb: 225, reps: 2, repMCVs: [0.5, 0.4, 0.3], bestMCV: 0.5,
                              velocityLossPercent: 20, spottedReps: 1, exercise: .overheadPress)
        let lines = SetCSV.document([later, first], timeZone: utc).split(separator: "\n").map(String.init)
        #expect(lines.count == 3)
        #expect(lines[0] == "date,exercise,weight_lb,reps,spotted_reps,best_mcv,first_rep_mcv,velocity_loss_pct,rep_mcvs,manual")
        #expect(lines[1] == "2027-01-15T08:00:00Z,ohp,225,2,1,0.500,0.500,20.0,0.500;0.400;0.300,false")
        #expect(lines[2] == "2027-01-15T08:01:00Z,curl,92.5,1,0,,,,,true")
        for line in lines { #expect(line.split(separator: ",", omittingEmptySubsequences: false).count == SetCSV.columns.count) }
    }
}
