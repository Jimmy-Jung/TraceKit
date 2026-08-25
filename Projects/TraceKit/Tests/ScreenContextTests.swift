// ScreenContextTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("화면 컨텍스트 — scene 범위 격리 (R-6, DoD 7·14)")
struct ScreenContextTests {
    @Test("같은 contextID 안에서 previousScreen이 이어진다")
    func linksPreviousScreenWithinSameContext() async throws {
        let analyticsSpy = SpyAnalyticsDestination()
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(analyticsSpy)
            .build()

        let contextID = TraceContextID("scene-A")
        await kit.trackScreen("Cart", contextID: contextID)
        await kit.trackScreen("Checkout", contextID: contextID)
        await kit.flush()

        let screens = await analyticsSpy.screens
        #expect(screens.map(\.name) == ["Cart", "Checkout"])
        #expect(screens[0].previousScreen == nil)
        #expect(screens[1].previousScreen == "Cart")
    }

    @Test("서로 다른 scene의 화면 상태가 섞이지 않는다")
    func isolatesScreenStateAcrossScenes() async throws {
        let analyticsSpy = SpyAnalyticsDestination()
        let errorSpy = SpyErrorDestination()
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(analyticsSpy)
            .addErrorDestination(errorSpy)
            .build()

        let sceneA = TraceContextID("scene-A")
        let sceneB = TraceContextID("scene-B")

        await kit.trackScreen("Cart", contextID: sceneA)
        await kit.trackScreen("Search", contextID: sceneB)
        await kit.trackScreen("Checkout", contextID: sceneA)

        await kit.record(TestPaymentError.timeout, category: "Payment", contextID: sceneA)
        await kit.flush()

        let recorded = try #require(await errorSpy.recorded.first)
        #expect(recorded.metadata["screen"] == .string("Checkout"))
    }

    @Test("이벤트에 같은 scene의 현재 화면이 자동 주입된다")
    func injectsCurrentScreenIntoEvents() async throws {
        let analyticsSpy = SpyAnalyticsDestination()
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(analyticsSpy)
            .build()

        let contextID = TraceContextID("scene-A")
        await kit.trackScreen("Cart", contextID: contextID)
        await kit.track(
            "checkout_button_tap",
            contextID: contextID,
            properties: ["element_id": .string("btn_checkout")]
        )
        await kit.flush()

        let event = try #require(await analyticsSpy.events.first)
        #expect(event.properties["screen"] == .string("Cart"))
        #expect(event.properties["element_id"] == .string("btn_checkout"))
    }

    @Test("contextID가 nil이면 화면을 임의로 추론하지 않는다")
    func doesNotInferScreenWithoutContext() async throws {
        let analyticsSpy = SpyAnalyticsDestination()
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(analyticsSpy)
            .build()

        await kit.trackScreen("Cart", contextID: TraceContextID("scene-A"))
        await kit.track("bg_refresh", contextID: nil)
        await kit.flush()

        let event = try #require(await analyticsSpy.events.first)
        #expect(event.properties["screen"] == nil)
    }

    @Test("호출부가 직접 넣은 screen 값을 덮어쓰지 않는다")
    func doesNotOverrideExplicitScreenProperty() async throws {
        let analyticsSpy = SpyAnalyticsDestination()
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(analyticsSpy)
            .build()

        let contextID = TraceContextID("scene-A")
        await kit.trackScreen("Cart", contextID: contextID)
        await kit.track("tap", contextID: contextID, properties: ["screen": .string("Manual")])
        await kit.flush()

        let event = try #require(await analyticsSpy.events.first)
        #expect(event.properties["screen"] == .string("Manual"))
    }

    @Test("화면 진입은 breadcrumb 로그도 함께 남긴다")
    func emitsBreadcrumbLogForScreen() async throws {
        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .build()

        await kit.trackScreen("Cart", contextID: TraceContextID("scene-A"))
        await kit.flush()

        let message = try #require(await logSpy.messages.first { $0.category == "Screen" })
        #expect(message.message == "화면 진입: Cart")
    }

    @Test("screenClass와 isSensitive가 어댑터까지 전달된다")
    func forwardsScreenClassAndSensitivityHint() async throws {
        let analyticsSpy = SpyAnalyticsDestination()
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(analyticsSpy)
            .build()

        await kit.trackScreen(
            "CardInput",
            contextID: TraceContextID("scene-A"),
            screenClass: "CardInputViewController",
            isSensitive: true
        )
        await kit.flush()

        let screen = try #require(await analyticsSpy.screens.first)
        #expect(screen.screenClass == "CardInputViewController")
        #expect(screen.isSensitive)
    }

    @Test("파사드 removeScreenContext가 scene 컨텍스트를 정리한다 (리뷰 M4)")
    func facadeRemovesScreenContext() async throws {
        let analyticsSpy = SpyAnalyticsDestination()
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(analyticsSpy)
            .build()

        let contextID = TraceContextID("scene-A")
        await kit.trackScreen("Cart", contextID: contextID)
        await kit.removeScreenContext(for: contextID)

        // 정리 후 재진입 — previousScreen이 이어지지 않아야 한다
        await kit.trackScreen("Home", contextID: contextID)
        await kit.flush()

        let screens = await analyticsSpy.screens
        #expect(screens.last?.name == "Home")
        #expect(screens.last?.previousScreen == nil)
    }

    @Test("ScreenContextStore는 scene 제거를 지원한다")
    func storeSupportsContextRemoval() async {
        let store = ScreenContextStore()
        let contextID = TraceContextID("scene-A")

        await store.setCurrentScreen("Cart", for: contextID)
        #expect(await store.trackedContextCount == 1)

        await store.removeContext(contextID)
        #expect(await store.currentScreen(for: contextID) == nil)
        #expect(await store.trackedContextCount == 0)
    }
}
