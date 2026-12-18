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

final class CounterMeasurementTests: XCTestCase {
    func test_measure_returnsCumulativeSum() throws {
        let counter = Counter(name: "my_counter", attributes: [])
        try XCTUnwrap(counter.measure()).data.assertIsCumulativeSumWithOneValue(.int64(0))

        counter.increment(by: 0)
        try XCTUnwrap(counter.measure()).data.assertIsCumulativeSumWithOneValue(.int64(0))

        counter.increment()
        try XCTUnwrap(counter.measure()).data.assertIsCumulativeSumWithOneValue(.int64(1))

        counter.increment(by: 1)
        try XCTUnwrap(counter.measure()).data.assertIsCumulativeSumWithOneValue(.int64(2))

        counter.increment(by: 2)
        try XCTUnwrap(counter.measure()).data.assertIsCumulativeSumWithOneValue(.int64(4))

        counter.reset()
        try XCTUnwrap(counter.measure()).data.assertIsCumulativeSumWithOneValue(.int64(0))
    }

    func test_measure_followingConcurrentIncrement_returnsCumulativeSum() async throws {
        let counter = Counter(name: "my_counter", attributes: [])
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 100_000 {
                group.addTask {
                    counter.increment(by: 2)
                }
            }
        }
        try XCTUnwrap(counter.measure()).data.assertIsCumulativeSumWithOneValue(.int64(200_000))
    }

    func test_measure_measurementIncludesIdentifyingFields() {
        let counter = Counter(name: "my_counter", unit: "bytes", description: "some description", attributes: [])
        XCTAssertEqual(counter.measure()?.name, "my_counter")
        XCTAssertEqual(counter.measure()?.unit, "bytes")
        XCTAssertEqual(counter.measure()?.description, "some description")
    }

    func test_measure_measurementIncludesLabelsAsAttributes() throws {
        let attributes = [("A", "one"), ("B", "two")]
        let counter = Counter(name: "my_counter", attributes: attributes)
        let point = try XCTUnwrap(counter.measure()?.data.asSum?.points.first)
        for (key, value) in attributes {
            XCTAssert(point.attributes.contains { $0.key == key && $0.value == value })
        }
    }

    func test_measure_measurementIncludesTimestamp() throws {
        let counter = Counter(name: "my_counter", attributes: [])
        XCTAssertEqual(counter.measure(instant: .constant(42))?.data.asSum?.points.first?.timeNanosecondsSinceEpoch, 42)
    }

    func test_measure_withDeltaTemporality_returnsDeltaSum() throws {
        let counter = Counter(name: "my_counter", attributes: [], temporality: .delta)
        XCTAssertNil(counter.measure())

        counter.increment(by: 5)
        try XCTUnwrap(counter.measure()).data.assertIsDeltaSumWithOneValue(.int64(5))

        XCTAssertNil(counter.measure())

        counter.increment(by: 3)
        counter.increment(by: 2)
        try XCTUnwrap(counter.measure()).data.assertIsDeltaSumWithOneValue(.int64(5))

        // Recording zero is still a measurement, so it is reported.
        counter.increment(by: 0)
        try XCTUnwrap(counter.measure()).data.assertIsDeltaSumWithOneValue(.int64(0))

        // Recording zero doesn't affect what else is recorded in the same interval.
        counter.increment(by: 0)
        counter.increment(by: 3)
        try XCTUnwrap(counter.measure()).data.assertIsDeltaSumWithOneValue(.int64(3))
    }

    func test_measure_withDeltaTemporality_whenNothingRecorded_advancesStartTime() throws {
        let counter = Counter(name: "my_counter", attributes: [], temporality: .delta)
        XCTAssertNil(counter.measure(instant: .constant(42)))

        counter.increment()
        let point = try XCTUnwrap(counter.measure(instant: .constant(43))?.data.asSum?.points.first)
        XCTAssertEqual(point.startTimeNanosecondsSinceEpoch, 42)
    }

    func test_measure_withDeltaTemporality_followingConcurrentIncrement_returnsDeltaSum() async throws {
        let counter = Counter(name: "my_counter", attributes: [], temporality: .delta)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 100_000 {
                group.addTask {
                    counter.increment(by: 1)
                }
            }
        }
        try XCTUnwrap(counter.measure()).data.assertIsDeltaSumWithOneValue(.int64(100_000))
        XCTAssertNil(counter.measure())
    }
}
