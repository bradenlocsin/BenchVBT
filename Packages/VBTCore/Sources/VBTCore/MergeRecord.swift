import Foundation

extension SetRecord {
    /// Merge independent edits. The original sensor observations belong to the watch and
    /// must survive round trips through a companion which doesn't understand the new fields.
    public func merging(_ incoming: Self) -> Self {
        guard id == incoming.id else { return self }
        var result = self
        if let seconds = incoming.weightEditedAtSeconds, seconds > (weightEditedAtSeconds ?? -.infinity) {
            result.weightLb = incoming.weightLb
            result.weightEditedAtSeconds = seconds
        }
        if result.measurement == nil, let measurement = incoming.measurement {
            result.measurement = measurement
            result.repMCVs = incoming.repMCVs
            result.repPeakVelocities = incoming.repPeakVelocities
            result.repDurations = incoming.repDurations
            result.thresholdPercent = incoming.thresholdPercent
        }
        // A legacy sender cannot describe an edit involving missing or failed reps.
        if (edits == nil || incoming.edits != nil),
           EditSync.incomingWins(localEditedAt: spottedEditedAt, incomingEditedAt: incoming.spottedEditedAt) {
            result.reps = incoming.reps
            result.spottedReps = incoming.spottedReps
            result.bestMCV = incoming.bestMCV
            result.velocityLossPercent = incoming.velocityLossPercent
            result.spottedEditedAt = incoming.spottedEditedAt
            result.edits = incoming.edits
        }
        if EditSync.incomingWins(localEditedAt: exerciseEditedAt, incomingEditedAt: incoming.exerciseEditedAt) {
            result.exercise = incoming.exercise
            result.exerciseEditedAt = incoming.exerciseEditedAt
        }
        let max = LastRepWasMaxSync.merge(local: lastRepWasMax, localEditedAt: lastRepWasMaxEditedAt,
                                          incoming: incoming.lastRepWasMaxIfKnown,
                                          incomingEditedAt: incoming.lastRepWasMaxEditedAt)
        result.lastRepWasMax = result.reps > 0 && max.value
        result.lastRepWasMaxEditedAt = max.editedAt
        return result
    }
}
