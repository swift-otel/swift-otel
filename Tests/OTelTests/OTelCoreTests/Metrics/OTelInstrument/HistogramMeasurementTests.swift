//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift OTel open source project
//
// Copyright (c) 2024 the Swift OTel project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

@testable import OTel
import XCTest

final class HistogramMeasurementTests: XCTestCase {
    func test_measure_returnsCumulativeHistogram() throws {
        let histogram = DurationHistogram(name: "my_histogram", attributes: [], buckets: [
            .milliseconds(100),
            .milliseconds(250),
            .milliseconds(500),
            .seconds(1),
        ])
        try XCTUnwrap(histogram.measure()).data.assertIsCumulativeHistogramWith(
            count: 0,
            sum: 0.0,
            bucketCounts: [0, 0, 0, 0, 0],
            explicitBounds: [0.1, 0.25, 0.5, 1.0]
        )

        histogram.record(.milliseconds(400))
        try XCTUnwrap(histogram.measure()).data.assertIsCumulativeHistogramWith(
            count: 1,
            sum: 0.4,
            bucketCounts: [0, 0, 1, 0, 0],
            explicitBounds: [0.1, 0.25, 0.5, 1.0]
        )

        histogram.record(.milliseconds(600))
        try XCTUnwrap(histogram.measure()).data.assertIsCumulativeHistogramWith(
            count: 2,
            sum: 1.0,
            bucketCounts: [0, 0, 1, 1, 0],
            explicitBounds: [0.1, 0.25, 0.5, 1.0]
        )

        histogram.record(.milliseconds(1200))
        try XCTUnwrap(histogram.measure()).data.assertIsCumulativeHistogramWith(
            count: 3,
            sum: 2.2,
            bucketCounts: [0, 0, 1, 1, 1],
            explicitBounds: [0.1, 0.25, 0.5, 1.0]
        )

        histogram.record(.milliseconds(80))
        try XCTUnwrap(histogram.measure()).data.assertIsCumulativeHistogramWith(
            count: 4,
            sum: 2.28,
            bucketCounts: [1, 0, 1, 1, 1],
            explicitBounds: [0.1, 0.25, 0.5, 1.0]
        )
    }

    func test_measure_followingConcurrentRecord_returnsCumulativeHistogram() async throws {
        let histogram = DurationHistogram(name: "my_histogram", attributes: [], buckets: [.milliseconds(500)])
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 100_000 {
                group.addTask {
                    histogram.record(.milliseconds(400))
                }
            }
            for _ in 0 ..< 100_000 {
                group.addTask {
                    histogram.record(.milliseconds(600))
                }
            }
        }
        try XCTUnwrap(histogram.measure()).data.assertIsCumulativeHistogramWith(
            count: 200_000,
            sum: 100_000,
            bucketCounts: [100_000, 100_000],
            explicitBounds: [0.5]
        )
    }

    func test_measure_measurementIncludesIdentifyingFields() {
        let histogram = DurationHistogram(name: "my_histogram", unit: "bytes", description: "some description", attributes: [], buckets: [])
        XCTAssertEqual(histogram.measure()?.name, "my_histogram")
        XCTAssertEqual(histogram.measure()?.unit, "bytes")
        XCTAssertEqual(histogram.measure()?.description, "some description")
    }

    func test_measure_measurementIncludesLabelsAsAttributes() throws {
        let labels = [("A", "one"), ("B", "two")]
        let histogram = DurationHistogram(name: "my_histogram", attributes: labels, buckets: [])
        let attributes = try XCTUnwrap(histogram.measure()?.data.asHistogram?.points.first?.attributes)
        for (key, value) in labels {
            XCTAssert(attributes.contains { $0.key == key && $0.value == value })
        }
    }

    func test_measure_measurementIncludesTimestamp() throws {
        let histogram = DurationHistogram(name: "my_histogram", attributes: [], buckets: [])
        XCTAssertEqual(histogram.measure(instant: .constant(42))?.data.asHistogram?.points.first?.timeNanosecondsSinceEpoch, 42)
    }

    func test_measure_withDeltaTemporality_returnsDeltaHistogram() throws {
        let histogram = DurationHistogram(name: "my_histogram", attributes: [], buckets: [
            .milliseconds(100),
            .milliseconds(500),
            .seconds(1),
        ], temporality: .delta)

        histogram.record(.milliseconds(400))
        histogram.record(.milliseconds(600))
        try XCTUnwrap(histogram.measure()).data.assertIsDeltaHistogramWith(
            count: 2, sum: 1.0,
            bucketCounts: [0, 1, 1, 0],
            explicitBounds: [0.1, 0.5, 1.0],
        )

        XCTAssertNil(histogram.measure())

        histogram.record(.milliseconds(50))
        try XCTUnwrap(histogram.measure()).data.assertIsDeltaHistogramWith(
            count: 1, sum: 0.05,
            bucketCounts: [1, 0, 0, 0],
            explicitBounds: [0.1, 0.5, 1.0],
        )
    }

    func test_measure_withDeltaTemporality_whenNothingRecorded_advancesStartTime() throws {
        let histogram = ValueHistogram(name: "my_histogram", attributes: [], buckets: [], temporality: .delta)
        XCTAssertNil(histogram.measure(instant: .constant(42)))

        histogram.record(1.0)
        let point = try XCTUnwrap(histogram.measure(instant: .constant(43))?.data.asHistogram?.points.first)
        XCTAssertEqual(point.startTimeNanosecondsSinceEpoch, 42)
    }
}
