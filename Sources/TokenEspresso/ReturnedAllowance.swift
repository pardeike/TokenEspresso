import Foundation

/// A window in which the provider gave an allowance back and kept the reset date.
///
/// The use before that moment no longer counts, but it shows how the person works. The forecast therefore reads the window
/// as one line that never falls, against a limit that lies higher by what came back. `percent` leads back to the provider's scale.
struct ReturnedAllowance {
    /// The window's samples as the provider reported them, with the drop.
    let reported: [QuotaSample]
    let joined: [QuotaSample]
    let joinedSnapshot: RateLimitSnapshot
    private let returnedPoints: Double
    private var scale: Double { 100 / (100 + returnedPoints) }

    /// Nil when nothing came back inside the current window.
    init?(snapshot: RateLimitSnapshot?, samples: [QuotaSample], now: Date) {
        guard let snapshot, let window = snapshot.secondary, window.usedPercent < 100,
              let reset = window.resetDate, let minutes = window.windowDurationMins, minutes > 0 else { return nil }
        let start = reset.addingTimeInterval(-Double(minutes) * 60)
        let current = samples.filter {
            $0.limitId == (snapshot.limitId ?? "codex") && $0.windowMinutes == minutes &&
            UsageHistoryContract.matchesReset($0.resetsAt, live: reset) &&
            (snapshot.planType == nil || $0.planType == snapshot.planType) &&
            $0.capturedAt >= start && $0.capturedAt <= now
        }.sorted { $0.capturedAt < $1.capturedAt }
        guard zip(current, current.dropFirst()).contains(where: { $1.usedPercent < $0.usedPercent }) else { return nil }
        // One stale answer is no return. The continuity policy decides.
        let reported = QuotaSnapshotContinuityPolicy.repairedSamples(current)
        var points = 0.0
        let line = zip(reported, [nil] + reported.map(Optional.some)).map { sample, previous in
            points += max(0, (previous?.usedPercent ?? 0) - sample.usedPercent)
            return sample.usedPercent + points
        }
        guard points > 0 else { return nil }
        let scale = 100 / (100 + points)
        self.reported = reported
        returnedPoints = points
        joined = zip(reported, line).map { sample, used in
            QuotaSample(capturedAt: sample.capturedAt, limitId: sample.limitId, limitName: sample.limitName,
                usedPercent: used * scale, windowMinutes: sample.windowMinutes, resetsAt: sample.resetsAt,
                primaryUsedPercent: sample.primaryUsedPercent, primaryWindowMinutes: sample.primaryWindowMinutes,
                primaryResetsAt: sample.primaryResetsAt, planType: sample.planType,
                rateLimitReachedType: sample.rateLimitReachedType)
        }
        joinedSnapshot = RateLimitSnapshot(limitId: snapshot.limitId, limitName: snapshot.limitName, primary: snapshot.primary,
            secondary: RateLimitWindow(usedPercent: (window.usedPercent + points) * scale, windowDurationMins: minutes, resetDate: reset),
            credits: snapshot.credits, planType: snapshot.planType, rateLimitReachedType: snapshot.rateLimitReachedType,
            extraUsageBudget: snapshot.extraUsageBudget)
    }

    /// A level of the joined line on the provider's scale.
    func percent(_ joined: Double) -> Double { max(0, joined / scale - returnedPoints) }

    /// A difference between two levels on the provider's scale.
    func points(_ joined: Double) -> Double { joined / scale }
}

extension QuotaProjection {
    /// The same forecast with each level converted. The even pace follows the clock and stays.
    func converted(_ percent: (Double) -> Double) -> QuotaProjection {
        QuotaProjection(currentUsedPercent: percent(currentUsedPercent), idealUsedPercent: idealUsedPercent,
            projectedUsedPercentAtReset: projectedUsedPercentAtReset.map(percent),
            cycleRunForecast: cycleRunForecast?.converted(percent), resetDate: resetDate,
            windowStartDate: windowStartDate, paceState: paceState)
    }
}

private extension QuotaCycleRunForecast {
    func converted(_ percent: (Double) -> Double) -> QuotaCycleRunForecast {
        func runs(_ values: [QuotaForecastRun]) -> [QuotaForecastRun] {
            values.map { QuotaForecastRun(startDate: $0.startDate, endDate: $0.endDate,
                startUsedPercent: percent($0.startUsedPercent), endUsedPercent: percent($0.endUsedPercent)) }
        }
        func segments(_ values: [QuotaForecastLineSegment]) -> [QuotaForecastLineSegment] {
            values.map { QuotaForecastLineSegment(startDate: $0.startDate, endDate: $0.endDate,
                startUsedPercent: percent($0.startUsedPercent), endUsedPercent: percent($0.endUsedPercent), kind: $0.kind) }
        }
        return QuotaCycleRunForecast(projectedUsedPercentAtReset: percent(projectedUsedPercentAtReset),
            lowProjectedUsedPercentAtReset: percent(lowProjectedUsedPercentAtReset),
            highProjectedUsedPercentAtReset: percent(highProjectedUsedPercentAtReset),
            ghostRuns: runs(ghostRuns), averageRuns: runs(averageRuns), lineSegments: segments(lineSegments),
            lowLineSegments: segments(lowLineSegments), highLineSegments: segments(highLineSegments),
            earliestLineSegments: segments(earliestLineSegments), latestLineSegments: segments(latestLineSegments),
            corridorPoints: corridorPoints.map { QuotaForecastCorridorPoint(date: $0.date,
                averageUsedPercent: percent($0.averageUsedPercent), lowerUsedPercent: percent($0.lowerUsedPercent),
                upperUsedPercent: percent($0.upperUsedPercent)) },
            observedIntensityRuns: runs(observedIntensityRuns))
    }
}
