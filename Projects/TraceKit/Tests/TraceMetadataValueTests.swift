// TraceMetadataValueTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("TraceMetadataValue — AnyCodable 대체 (M-6)")
struct TraceMetadataValueTests {
    @Test("리터럴로 모든 케이스를 표현")
    func literalsProduceExpectedCases() {
        let values: [String: TraceMetadataValue] = [
            "string": "text",
            "int": 42,
            "double": 1.5,
            "bool": true,
            "null": nil,
            "array": ["a", 1],
            "dictionary": ["nested": "value"],
        ]

        #expect(values["string"] == .string("text"))
        #expect(values["int"] == .int(42))
        #expect(values["double"] == .double(1.5))
        #expect(values["bool"] == .bool(true))
        #expect(values["null"] == .null)
        #expect(values["array"] == .array([.string("a"), .int(1)]))
        #expect(values["dictionary"] == .dictionary(["nested": .string("value")]))
    }

    @Test("중첩 구조 round-trip 인코딩")
    func encodesAndDecodesNestedStructure() throws {
        let original: TraceMetadataValue = .dictionary([
            "items": .array([.string("SKU-100"), .int(3), .bool(false), .null]),
            "total": .double(9900.5),
        ])

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TraceMetadataValue.self, from: data)

        #expect(decoded == original)
    }

    @Test("벤더 SDK 전달용 anyValue 변환")
    func bridgesToFoundationValues() throws {
        #expect(TraceMetadataValue.string("a").anyValue as? String == "a")
        #expect(TraceMetadataValue.int(1).anyValue as? Int == 1)
        #expect(TraceMetadataValue.double(1.5).anyValue as? Double == 1.5)
        #expect(TraceMetadataValue.bool(true).anyValue as? Bool == true)
        #expect(TraceMetadataValue.null.anyValue is NSNull)

        let array = try #require(TraceMetadataValue.array([.int(1)]).anyValue as? [Any])
        #expect(array.count == 1)

        let dictionary = try #require(
            TraceMetadataValue.dictionary(["k": .string("v")]).anyValue as? [String: Any]
        )
        #expect(dictionary["k"] as? String == "v")
    }

    @Test("스칼라만 stringValue를 제공")
    func stringValueOnlyForScalars() {
        #expect(TraceMetadataValue.string("a").stringValue == "a")
        #expect(TraceMetadataValue.int(7).stringValue == "7")
        #expect(TraceMetadataValue.bool(false).stringValue == "false")
        #expect(TraceMetadataValue.null.stringValue == nil)
        #expect(TraceMetadataValue.array([.int(1)]).stringValue == nil)
        #expect(TraceMetadataValue.dictionary([:]).stringValue == nil)
    }

    @Test("dictionary description은 키 정렬 순서로 결정적")
    func descriptionIsDeterministic() {
        let value: TraceMetadataValue = .dictionary(["b": .int(2), "a": .int(1)])
        #expect(value.description == "[a: 1, b: 2]")
    }

    @Test("디코딩 불가 payload는 오류")
    func rejectsUndecodablePayload() {
        // JSON 최상위가 숫자·문자열·배열·객체·null 중 어느 것도 아닌 경우는
        // JSONDecoder 단계에서 걸러진다. 여기서는 빈 데이터로 실패를 확인한다.
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(TraceMetadataValue.self, from: Data())
        }
    }
}
