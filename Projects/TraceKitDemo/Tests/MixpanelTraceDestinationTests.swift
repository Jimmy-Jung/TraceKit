// MixpanelTraceDestinationTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
import TraceKit
@testable import TraceKitDemo

@Suite("Mixpanel adapter")
struct MixpanelTraceDestinationTests {
    @Test("분석 이벤트 이름과 프로퍼티를 그대로 전달한다")
    func tracksAnalyticsEvent() async {
        let client = MixpanelClientSpy()
        let destination = MixpanelTraceDestination(client: client)

        await destination.track(TraceEvent(
            name: "checkout_completed",
            properties: ["item_count": .int(3)]
        ))

        #expect(await client.actions == [
            .track(event: "checkout_completed", properties: ["item_count": .int(3)]),
        ])
    }

    @Test("화면 시멘틱을 Mixpanel 관례 이벤트로 매핑한다")
    func tracksScreenView() async {
        let client = MixpanelClientSpy()
        let destination = MixpanelTraceDestination(client: client)

        await destination.track(TraceScreenView(
            contextID: TraceContextID("scene-1"),
            name: "Cart",
            screenClass: "CartView",
            previousScreen: "Home",
            properties: ["Screen Name": .string("잘못된 호출부 값"), "item_count": .int(3)]
        ))

        #expect(await client.actions == [
            .track(
                event: "Screen Viewed",
                properties: [
                    "Screen Name": .string("Cart"),
                    "Screen Class": .string("CartView"),
                    "Previous Screen": .string("Home"),
                    "item_count": .int(3),
                ]
            ),
        ])
    }

    @Test("같은 사용자는 다시 식별하지 않고 계정 전환과 로그아웃에서만 reset한다")
    func synchronizesUserIdentityOnlyWhenItChanges() async {
        let client = MixpanelClientSpy()
        let destination = MixpanelTraceDestination(
            client: client,
            allowedUserPropertyKeys: ["plan"]
        )

        await destination.setUserContext(.minimal(
            userId: "user-1",
            customAttributes: ["plan": .string("basic")]
        ))
        await destination.setUserContext(.minimal(
            userId: "user-1",
            customAttributes: ["plan": .string("pro")]
        ))
        await destination.setUserContext(.minimal(userId: "user-2"))
        await destination.setUserContext(nil)

        #expect(await client.actions == [
            .identify(distinctID: "user-1"),
            .setUserProperties(["plan": .string("basic")]),
            .setUserProperties(["plan": .string("pro")]),
            .reset,
            .identify(distinctID: "user-2"),
            .unsetUserProperties(["plan"]),
            .reset,
        ])
    }

    @Test("식별 전 익명 컨텍스트는 Mixpanel 익명 ID를 초기화하지 않는다")
    func keepsAnonymousIdentityBeforeLogin() async {
        let client = MixpanelClientSpy()
        let destination = MixpanelTraceDestination(client: client)

        await destination.setUserContext(.minimal())
        await destination.setUserContext(nil)

        #expect(await client.actions.isEmpty)
    }

    @Test("SDK에 복원된 이전 사용자는 익명 컨텍스트에서 reset한다")
    func resetsPersistedIdentityBeforeAnonymousTracking() async {
        let client = MixpanelClientSpy(userID: "persisted-user")
        let destination = MixpanelTraceDestination(client: client)

        await destination.setUserContext(.minimal())

        #expect(await client.actions == [.reset])
    }

    @Test("복원된 이전 사용자를 첫 화면 이벤트 전에 reset한다")
    func resetsPersistedIdentityBeforeFirstScreenView() async {
        let client = MixpanelClientSpy(userID: "persisted-user")
        let destination = MixpanelTraceDestination(client: client)

        await destination.track(TraceScreenView(
            contextID: TraceContextID("scene-1"),
            name: "Home"
        ))

        #expect(await client.actions == [
            .reset,
            .track(
                event: "Screen Viewed",
                properties: ["Screen Name": .string("Home")]
            ),
        ])
    }

    @Test("사용자 컨텍스트에서 사라진 프로퍼티를 People 프로필에서도 제거한다")
    func removesStaleUserProperties() async {
        let client = MixpanelClientSpy()
        let destination = MixpanelTraceDestination(
            client: client,
            allowedUserPropertyKeys: ["plan", "team"]
        )

        await destination.setUserContext(.minimal(
            userId: "user-1",
            customAttributes: ["plan": .string("basic"), "team": .string("ios")]
        ))
        await destination.setUserContext(.minimal(
            userId: "user-1",
            customAttributes: ["plan": .string("pro")]
        ))

        #expect(await client.actions == [
            .identify(distinctID: "user-1"),
            .setUserProperties(["plan": .string("basic"), "team": .string("ios")]),
            .unsetUserProperties(["team"]),
            .setUserProperties(["plan": .string("pro")]),
        ])
    }

    @Test("새 adapter에서도 현재 컨텍스트에 없는 People 프로퍼티를 제거한다")
    func removesStaleUserPropertiesAfterRelaunch() async {
        let client = MixpanelClientSpy(userID: "user-1")
        let destination = MixpanelTraceDestination(
            client: client,
            allowedUserPropertyKeys: ["plan"]
        )

        await destination.setUserContext(.minimal(userId: "user-1"))

        #expect(await client.actions == [
            .unsetUserProperties(["plan"]),
        ])
    }

    @Test("마스킹된 식별자는 여러 사용자를 같은 People 프로필로 병합하지 않는다")
    func rejectsRedactedUserIdentifier() async {
        let client = MixpanelClientSpy()
        let destination = MixpanelTraceDestination(client: client)

        await destination.setUserContext(.minimal(userId: "[EMAIL_REDACTED]"))

        #expect(await client.actions.isEmpty)
    }

    @Test("문자열 일부가 마스킹된 식별자도 People 프로필에 사용하지 않는다")
    func rejectsUserIdentifierContainingRedactionMarker() async {
        let client = MixpanelClientSpy()
        let destination = MixpanelTraceDestination(client: client)

        await destination.setUserContext(.minimal(userId: "email:[EMAIL_REDACTED]"))

        #expect(await client.actions.isEmpty)
    }

    @Test("People 프로퍼티는 명시적 허용 목록만 전달한다")
    func filtersUserPropertiesWithAllowlist() async {
        let client = MixpanelClientSpy()
        let destination = MixpanelTraceDestination(
            client: client,
            allowedUserPropertyKeys: ["plan"]
        )

        await destination.setUserContext(.minimal(
            userId: "user-1",
            customAttributes: ["email": .string("user@example.com"), "plan": .string("pro")]
        ))

        #expect(await client.actions == [
            .identify(distinctID: "user-1"),
            .setUserProperties(["plan": .string("pro")]),
        ])
    }

    @Test("TraceMetadataValue를 Mixpanel 지원 타입으로 변환하고 유한하지 않은 수를 제거한다")
    func convertsMixpanelProperties() {
        let properties = MixpanelSDKClient.mixpanelProperties(from: [
            "string": .string("value"),
            "int": .int(3),
            "double": .double(1.5),
            "bool": .bool(true),
            "array": .array([.string("item"), .double(.infinity)]),
            "dictionary": .dictionary(["nested": .int(1)]),
            "null": .null,
            "invalid": .double(.nan),
        ])

        #expect(properties["string"] as? String == "value")
        #expect(properties["int"] as? Int == 3)
        #expect(properties["double"] as? Double == 1.5)
        #expect(properties["bool"] as? Bool == true)
        #expect(properties["array"] == nil)
        #expect(properties["dictionary"]?.isValidNestedTypeAndValue() == true)
        #expect(properties["null"] is NSNull)
        #expect(properties["invalid"] == nil)
    }
}

private actor MixpanelClientSpy: MixpanelClient {
    enum Action: Sendable, Equatable {
        case track(event: String, properties: [String: TraceMetadataValue])
        case identify(distinctID: String)
        case setUserProperties([String: TraceMetadataValue])
        case unsetUserProperties(Set<String>)
        case reset
    }

    private(set) var actions: [Action] = []
    private var userID: String?

    init(userID: String? = nil) {
        self.userID = userID
    }

    func currentUserID() -> String? {
        userID
    }

    func track(event: String, properties: [String: TraceMetadataValue]) {
        actions.append(.track(event: event, properties: properties))
    }

    func identify(distinctID: String) {
        userID = distinctID
        actions.append(.identify(distinctID: distinctID))
    }

    func setUserProperties(_ properties: [String: TraceMetadataValue]) {
        actions.append(.setUserProperties(properties))
    }

    func unsetUserProperties(_ keys: Set<String>) {
        actions.append(.unsetUserProperties(keys))
    }

    func reset() {
        userID = nil
        actions.append(.reset)
    }
}
