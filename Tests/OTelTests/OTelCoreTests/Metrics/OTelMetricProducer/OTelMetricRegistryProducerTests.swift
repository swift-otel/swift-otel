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

final class OTelMetricRegistryProducerTests: XCTestCase {
    func test_produce_noMetrics_returnsNoPoints() {
        let registry = OTelMetricRegistry()
        XCTAssertEqual(registry.produce().count, 0)
    }

    func test_produce_returnsOnePointPerRegisteredInstrument() {
        let registry = OTelMetricRegistry()

        XCTAssertEqual(registry.produce().count, 0)

        let counter = registry.makeCounter(name: "c")
        XCTAssertEqual(registry.produce().count, 1)
        counter.increment()
        XCTAssertEqual(registry.produce().count, 1)
        counter.increment(by: 3)
        XCTAssertEqual(registry.produce().count, 1)
        counter.increment(by: 42)
        XCTAssertEqual(registry.produce().count, 1)
        registry.unregisterCounter(counter)
        XCTAssertEqual(registry.produce().count, 0)

        let floatingPointCounter = registry.makeFloatingPointCounter(name: "f")
        XCTAssertEqual(registry.produce().count, 1)
        floatingPointCounter.increment()
        XCTAssertEqual(registry.produce().count, 1)
        floatingPointCounter.increment(by: 3.14)
        XCTAssertEqual(registry.produce().count, 1)
        floatingPointCounter.increment(by: 42)
        XCTAssertEqual(registry.produce().count, 1)
        registry.unregisterFloatingPointCounter(floatingPointCounter)
        XCTAssertEqual(registry.produce().count, 0)

        let gauge = registry.makeGauge(name: "g")
        XCTAssertEqual(registry.produce().count, 1)
        gauge.set(1.0)
        XCTAssertEqual(registry.produce().count, 1)
        gauge.set(to: 3.14)
        XCTAssertEqual(registry.produce().count, 1)
        gauge.set(Int64(42))
        XCTAssertEqual(registry.produce().count, 1)
        registry.unregisterGauge(gauge)
        XCTAssertEqual(registry.produce().count, 0)

        let valueHistogram = registry.makeValueHistogram(name: "v", buckets: [])
        XCTAssertEqual(registry.produce().count, 1)
        valueHistogram.record(1.0)
        XCTAssertEqual(registry.produce().count, 1)
        valueHistogram.record(Int64(42))
        XCTAssertEqual(registry.produce().count, 1)
        registry.unregisterValueHistogram(valueHistogram)
        XCTAssertEqual(registry.produce().count, 0)

        let durationHistogram = registry.makeDurationHistogram(name: "d", buckets: [])
        XCTAssertEqual(registry.produce().count, 1)
        durationHistogram.record(.seconds(1))
        XCTAssertEqual(registry.produce().count, 1)
        durationHistogram.record(.milliseconds(42))
        XCTAssertEqual(registry.produce().count, 1)
        durationHistogram.recordNanoseconds(1234)
        XCTAssertEqual(registry.produce().count, 1)
        registry.unregisterDurationHistogram(durationHistogram)
        XCTAssertEqual(registry.produce().count, 0)

        let valueExpoHistogram = registry.makeValueExponentialHistogram(name: "ve")
        XCTAssertEqual(registry.produce().count, 1)
        valueExpoHistogram.record(1.0)
        XCTAssertEqual(registry.produce().count, 1)
        valueExpoHistogram.record(Int64(42))
        XCTAssertEqual(registry.produce().count, 1)
        registry.unregisterValueExponentialHistogram(valueExpoHistogram)
        XCTAssertEqual(registry.produce().count, 0)

        let durationExpoHistogram = registry.makeDurationExponentialHistogram(name: "de")
        XCTAssertEqual(registry.produce().count, 1)
        durationExpoHistogram.record(.seconds(1))
        XCTAssertEqual(registry.produce().count, 1)
        durationExpoHistogram.record(.milliseconds(42))
        XCTAssertEqual(registry.produce().count, 1)
        durationExpoHistogram.recordNanoseconds(1234)
        XCTAssertEqual(registry.produce().count, 1)
        registry.unregisterDurationExponentialHistogram(durationExpoHistogram)
        XCTAssertEqual(registry.produce().count, 0)
    }

    func test_produce_groupsAttributeSetsOfSameInstrumentIntoOnePoint() {
        let registry = OTelMetricRegistry()

        // Each instrument is recorded with two distinct attribute sets, so each is two instruments
        // sharing one identifier (name, unit, description, kind). The OTLP data model expects each
        // to be emitted as a single metric stream with one data point per attribute set, not as
        // separate metric points that happen to share a name. Registering several instruments in
        // one registry also checks that grouping is keyed per identifier and never merges across
        // different identifiers.
        registry.makeCounter(name: "c", attributes: Set([("route", "a")])).increment()
        registry.makeCounter(name: "c", attributes: Set([("route", "b")])).increment()
        registry.makeGauge(name: "g", attributes: Set([("route", "a")])).set(1.0)
        registry.makeGauge(name: "g", attributes: Set([("route", "b")])).set(2.0)
        registry.makeValueHistogram(
            name: "v",
            attributes: Set([("route", "a")]),
            buckets: []
        ).record(1.0)
        registry.makeValueHistogram(
            name: "v",
            attributes: Set([("route", "b")]),
            buckets: []
        ).record(2.0)

        let points = registry.produce()
        XCTAssertEqual(points.count, 3)

        guard case .sum(let sum) = points.first(where: { $0.name == "c" })?.data.data else {
            return XCTFail("Expected a single sum metric point named 'c', got \(points)")
        }
        XCTAssertEqual(sum.points.count, 2)

        guard case .gauge(let gauge) = points.first(where: { $0.name == "g" })?.data.data else {
            return XCTFail("Expected a single gauge metric point named 'g', got \(points)")
        }
        XCTAssertEqual(gauge.points.count, 2)

        guard case .histogram(let histogram) = points.first(where: { $0.name == "v" })?.data.data else {
            return XCTFail("Expected a single histogram metric point named 'v', got \(points)")
        }
        XCTAssertEqual(histogram.points.count, 2)
    }

    func test_produce_withDeltaTemporality_omitsInstrumentsWithNothingRecorded() {
        let registry = OTelMetricRegistry(temporality: .delta, logger: ._otelDisabled)
        let counter = registry.makeCounter(name: "c")
        counter.increment()
        registry.makeFloatingPointCounter(name: "f").increment()
        registry.makeValueHistogram(name: "v", buckets: []).record(1.0)
        registry.makeDurationHistogram(name: "d", buckets: []).record(.seconds(1))
        registry.makeValueExponentialHistogram(name: "ve").record(1.0)
        registry.makeDurationExponentialHistogram(name: "de").record(.seconds(1))
        registry.makeGauge(name: "g").set(to: 1.0)
        XCTAssertEqual(registry.produce().count, 7)

        // Nothing recorded since: only the gauge, whose value carries over, is reported.
        XCTAssertEqual(registry.produce().map(\.name), ["g"])

        counter.increment()
        XCTAssertEqual(Set(registry.produce().map(\.name)), ["c", "g"])
    }

    func test_produce_withDeltaTemporality_omitsOnlyTheAttributeSetsWithNothingRecorded() {
        let registry = OTelMetricRegistry(temporality: .delta, logger: ._otelDisabled)
        registry.makeCounter(name: "c", attributes: Set([("route", "a")])).increment()
        let routeB = registry.makeCounter(name: "c", attributes: Set([("route", "b")]))
        routeB.increment()
        _ = registry.produce()

        routeB.increment()
        let points = registry.produce()
        XCTAssertEqual(points.count, 1)
        guard case .sum(let sum) = points.first?.data.data else {
            return XCTFail("Expected a single sum metric point, got \(points)")
        }
        XCTAssertEqual(sum.points.map(\.attributes), [[OTelAttribute(key: "route", value: "b")]])
    }
}
