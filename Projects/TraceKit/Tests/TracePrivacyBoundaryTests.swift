// TracePrivacyBoundaryTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("TracePrivacyBoundary — 전 시멘틱 공통 정제 경계 (R-5, DoD 8)")
struct TracePrivacyBoundaryTests {
    @Test("metadata allowlist 밖 키는 제거")
    func dropsMetadataKeysOutsideAllowlist() throws {
        let boundary = TracePrivacyBoundary(
            policy: TracePrivacyPolicy(allowedMetadataKeys: ["screen", "amount"])
        )

        let sanitized = boundary.sanitize([
            "screen": .string("Cart"),
            "amount": .int(9900),
            "card_number": .string("4111-1111-1111-1111"),
        ])

        #expect(sanitized.keys.sorted() == ["amount", "screen"])
        #expect(sanitized["card_number"] == nil)
    }

    @Test("allowlist 미지정(nil)이면 키 필터링을 하지 않는다")
    func keepsAllKeysWhenAllowlistIsUnset() {
        let boundary = TracePrivacyBoundary(policy: .default)
        let sanitized = boundary.sanitize(["any_key": .int(1)])

        #expect(sanitized["any_key"] == .int(1))
    }

    @Test("allowsUserIdentifier false면 userId가 제거된다")
    func removesUserIdentifierWhenDisallowed() {
        let boundary = TracePrivacyBoundary(
            policy: TracePrivacyPolicy(allowsUserIdentifier: false, sanitizer: nil)
        )

        let context = UserContext.minimal(userId: "user-123", sessionId: "session-1")
        let sanitized = boundary.sanitize(context)

        #expect(sanitized.userId == nil)
        #expect(sanitized.sessionId == "session-1")
    }

    @Test("등록된 error 타입은 동적 타입 그대로 통과 (C-1)")
    func preservesAllowedErrorType() throws {
        let boundary = TracePrivacyBoundary(
            policy: TracePrivacyPolicy(
                allowedErrorTypeNames: [String(reflecting: TestPaymentError.self)],
                sanitizer: nil
            )
        )

        let sanitized = try #require(
            boundary.sanitize(TraceError(error: TestPaymentError.declined(code: 51)))
        )

        #expect(sanitized.error as? TestPaymentError == .declined(code: 51))
    }

    @Test("미등록 error 타입은 안전 envelope로 대체")
    func replacesUnknownErrorWithSafeEnvelope() throws {
        let boundary = TracePrivacyBoundary(
            policy: TracePrivacyPolicy(
                allowedErrorTypeNames: [],
                unknownErrorPolicy: .replaceWithSafeEnvelope,
                sanitizer: nil
            )
        )

        let sanitized = try #require(
            boundary.sanitize(TraceError(error: TestPaymentError.timeout))
        )

        let redacted = try #require(sanitized.error as? TraceRedactedError)
        #expect(redacted.originalTypeName == String(reflecting: TestPaymentError.self))
        #expect(sanitized.error as? TestPaymentError == nil)
    }

    @Test("unknownErrorPolicy가 drop이면 시그널 자체가 사라진다")
    func dropsUnknownErrorWhenPolicyIsDrop() {
        let boundary = TracePrivacyBoundary(
            policy: TracePrivacyPolicy(
                allowedErrorTypeNames: [],
                unknownErrorPolicy: .drop,
                sanitizer: nil
            )
        )

        #expect(boundary.sanitize(TraceError(error: TestPaymentError.timeout)) == nil)
    }

    @Test("이벤트·화면·스팬·진단 payload도 같은 경계를 지난다", arguments: [0, 1, 2, 3])
    func sanitizesEverySemanticPayload(caseIndex: Int) throws {
        let boundary = TracePrivacyBoundary(
            policy: TracePrivacyPolicy(allowedMetadataKeys: ["safe"])
        )

        let secret: [String: TraceMetadataValue] = [
            "safe": .string("ok"),
            "secret": .string("leak"),
        ]

        let signal: TraceSignal
        switch caseIndex {
        case 0:
            signal = .event(TraceEvent(name: "e", properties: secret))
        case 1:
            signal = .screenView(TraceScreenView(contextID: nil, name: "s", properties: secret))
        case 2:
            signal = .spanStarted(TraceSpanStarted(name: "sp", metadata: secret))
        default:
            signal = .diagnostic(
                TraceDiagnostic(id: "d", kind: .hang, occurredAt: Date(), metadata: secret)
            )
        }

        let sanitized = try #require(boundary.sanitize(signal))

        let resultMetadata: [String: TraceMetadataValue]
        switch sanitized {
        case let .event(event): resultMetadata = event.properties
        case let .screenView(screen): resultMetadata = screen.properties
        case let .spanStarted(span): resultMetadata = span.metadata
        case let .diagnostic(diagnostic): resultMetadata = diagnostic.metadata
        default:
            Issue.record("예상하지 못한 시그널")
            return
        }

        #expect(resultMetadata["safe"] == .string("ok"))
        #expect(resultMetadata["secret"] == nil)
    }

    @Test("sanitizer가 로그 본문·메타데이터·컨텍스트를 함께 마스킹")
    func masksMessageMetadataAndContext() throws {
        let boundary = TracePrivacyBoundary(policy: .default)
        let message = makeTestMessage(
            message: "문의: user@example.com",
            metadata: ["contact": .string("owner@example.com")]
        ).withUserContext(UserContext.minimal(userId: "person@example.com"))

        let sanitized = boundary.sanitize(message)

        #expect(sanitized.message.contains("[EMAIL_REDACTED]"))
        #expect(sanitized.metadata?["contact"] == .string("[EMAIL_REDACTED]"))
        #expect(sanitized.userContext?.userId == "[EMAIL_REDACTED]")
    }

    @Test("allowsPersistence가 경계에 그대로 노출된다")
    func exposesPersistenceFlag() {
        #expect(TracePrivacyBoundary(policy: .default).allowsPersistence)
        #expect(
            !TracePrivacyBoundary(
                policy: TracePrivacyPolicy(allowsPersistence: false)
            ).allowsPersistence
        )
    }
}
