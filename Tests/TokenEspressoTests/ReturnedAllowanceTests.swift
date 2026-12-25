import XCTest
@testable import TokenEspresso

/// The provider can give an allowance back and keep the reset date.
final class ReturnedAllowanceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_797_000_000)
    private var reset: Date { start.addingTimeInterval(7 * 86_400) }

    private func snapshot(_ used: Double) -> RateLimitSnapshot {
        RateLimitSnapshot(limitId: "general", limitName: "General", primary: nil,
            secondary: RateLimitWindow(usedPercent: used, windowDurationMins: 10_080, resetDate: reset),
            credits: nil, planType: nil, rateLimitReachedType: nil)
    }

    private func sample(_ date: Date, _ used: Double) -> QuotaSample {
        QuotaSample(capturedAt: date, limitId: "general", limitName: "General", usedPercent: used, windowMinutes: 10_080,
            resetsAt: reset, planType: nil)
    }

    func testLowerReadingsThatLastReplaceTheTrustedLevel() throws {
        var policy = QuotaSnapshotContinuityPolicy(trustedSnapshot: snapshot(52))
        XCTAssertEqual(policy.evaluate(snapshot(0), capturedAt: start), .pending)
        XCTAssertEqual(policy.evaluate(snapshot(2), capturedAt: start.addingTimeInterval(300)), .pending)
        guard case let .accepted(run) = policy.evaluate(snapshot(3), capturedAt: start.addingTimeInterval(600)) else {
            return XCTFail("Three lower readings over ten minutes are the new level")
        }
        XCTAssertEqual(run.compactMap { $0.snapshot.secondary?.usedPercent }, [0, 2, 3])
        XCTAssertEqual(policy.trustedSnapshot, snapshot(3))
    }

    func testAShortOrUnsteadyDropKeepsTheTrustedLevel() {
        for readings in [[0.0, 0, 52, 0, 0], [0, 4, 1, 1], [0, 0]] {
            var policy = QuotaSnapshotContinuityPolicy(trustedSnapshot: snapshot(52))
            for (index, used) in readings.enumerated() {
                _ = policy.evaluate(snapshot(used), capturedAt: start.addingTimeInterval(Double(index) * 300))
                XCTAssertEqual(policy.trustedSnapshot, snapshot(52), "\(readings) at \(index)")
            }
        }
        // Many fast readings of one stale answer.
        var policy = QuotaSnapshotContinuityPolicy(trustedSnapshot: snapshot(52))
        for second in stride(from: 0.0, through: 480, by: 60) {
            XCTAssertEqual(policy.evaluate(snapshot(0), capturedAt: start.addingTimeInterval(second)), .pending)
        }
    }

    /// Consumers repair and compact the stored history again and again, also after a merge from another Mac.
    func testRepairAndCompactionKeepTheReturn() {
        let before = (0..<40).map { sample(start.addingTimeInterval(Double($0) * 900), Double($0)) }
        let back = start.addingTimeInterval(40 * 900)
        for cadence in [60.0, 300] {
            var stored = QuotaSnapshotContinuityPolicy.repairedSamples(before)
            var policy = QuotaSnapshotContinuityPolicy(trustedSnapshot: snapshot(39))
            for step in 0..<Int(7_200 / cadence) {
                let date = back.addingTimeInterval(Double(step) * cadence)
                guard case let .accepted(run) = policy.evaluate(snapshot((Double(step) * cadence / 1_800).rounded(.down)),
                    capturedAt: date) else { continue }
                stored = QuotaSampleStore.compactedSamples(QuotaSnapshotContinuityPolicy.repairedSamples(
                    QuotaSampleStore.mergedSamples(stored + run.compactMap { QuotaSample(snapshot: $0.snapshot, capturedAt: $0.capturedAt) })))
                XCTAssertEqual(stored.last?.usedPercent, run.last?.snapshot.secondary?.usedPercent, "cadence \(cadence) step \(step)")
            }
            XCTAssertEqual(stored.last?.usedPercent, 3)
            XCTAssertTrue(stored.contains { $0.capturedAt < back && $0.usedPercent == 38 }, "The earlier readings stay")
            XCTAssertEqual(QuotaSnapshotContinuityPolicy.bootstrap(from: stored)?.snapshot.secondary?.usedPercent, 3)
        }
    }

    /// A week with twelve busy hours a day, 9 points each day. The allowance comes back on the sixth morning.
    func testTheForecastKnowsTheWholeWeek() throws {
        let back = start.addingTimeInterval(5.4 * 86_400), now = back.addingTimeInterval(3_900)
        func used(_ date: Date) -> Double {
            let days = date.timeIntervalSince(start) / 86_400
            return ((days.rounded(.down) + min(1, days.truncatingRemainder(dividingBy: 1) * 2)) * 9).rounded()
        }
        let before = stride(from: 0.0, to: back.timeIntervalSince(start), by: 900).map { start.addingTimeInterval($0) }
            .map { sample($0, used($0)) }
        // Each level twice at least: one reading never confirms a rise.
        let after = (0...13).map { sample(back.addingTimeInterval(Double($0) * 300), (Double($0) / 3).rounded(.down)) }
        for policy in [UsagePredictionPolicy.display, .verifiedReporting] {
            let result = UsagePredictionEngine.evaluate(snapshot: snapshot(4), samples: before + after, now: now, policy: policy)
            let cycle = try XCTUnwrap(result.projection.cycleRunForecast)
            XCTAssertEqual(result.evidence.status, .available)
            XCTAssertEqual(result.projection.currentUsedPercent, 4, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(result.evidence.recentRatePercentPointsPerHour), 4, accuracy: 0.001)
            XCTAssertTrue((10...45).contains(cycle.lowProjectedUsedPercentAtReset), "Two more days bring about 18 points")
            XCTAssertLessThan(cycle.highProjectedUsedPercentAtReset, 100, "One busy hour does not end the week")
            XCTAssertTrue(cycle.earliestLineSegments.allSatisfy { $0.startUsedPercent >= 3.9 })
            XCTAssertEqual(result.samples.map(\.usedPercent).max(), before.last?.usedPercent, "The chart shows the drop")
            XCTAssertEqual(result.samples.last?.usedPercent, 4)
        }
        // One stale answer is no return: the evidence stays inconsistent.
        let stale = before + [sample(back, 0), sample(now, used(before.last!.capturedAt))]
        XCTAssertEqual(UsagePredictionEngine.evaluate(snapshot: snapshot(used(before.last!.capturedAt)), samples: stale, now: now,
            policy: .verifiedReporting).evidence.reason, "history_usage_mismatch")
    }
}
