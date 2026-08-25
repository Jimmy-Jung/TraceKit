// IntegrationScenariosModelTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-25.

@testable import TraceKitDemo
import XCTest

@MainActor
final class IntegrationScenariosModelTests: XCTestCase {
    func testBeginSelectsScenarioAndStartsAtBrowsing() {
        let model = IntegrationScenariosModel()

        model.begin(.success)

        XCTAssertEqual(model.selectedScenario, .success)
        XCTAssertEqual(model.step, .browsing)
        XCTAssertEqual(model.progress, 0.25, accuracy: 0.001)
        XCTAssertTrue(model.isRunning)
    }

    func testProgressFollowsScenarioStep() {
        let model = IntegrationScenariosModel()

        model.begin(.paymentFailure)
        model.advance(to: .cart)
        XCTAssertEqual(model.progress, 0.5, accuracy: 0.001)

        model.advance(to: .payment)
        XCTAssertEqual(model.progress, 0.75, accuracy: 0.001)

        model.finish(as: .failed, message: "결제 실패 시나리오 종료")
        XCTAssertEqual(model.progress, 1, accuracy: 0.001)
        XCTAssertFalse(model.isRunning)
    }

    func testCancelledStateCompletesProgress() {
        let model = IntegrationScenariosModel()

        model.begin(.cancellation)
        model.finish(as: .cancelled, message: "사용자 취소로 종료")

        XCTAssertEqual(model.step, .cancelled)
        XCTAssertEqual(model.progress, 1, accuracy: 0.001)
        XCTAssertEqual(model.statusMessage, "사용자 취소로 종료")
        XCTAssertFalse(model.isRunning)
    }

    func testResetRestoresIdleState() {
        let model = IntegrationScenariosModel()
        model.begin(.success)
        model.advance(to: .payment)

        model.reset()

        XCTAssertNil(model.selectedScenario)
        XCTAssertEqual(model.step, .idle)
        XCTAssertEqual(model.progress, 0, accuracy: 0.001)
        XCTAssertEqual(model.statusMessage, IntegrationScenariosModel.idleMessage)
        XCTAssertFalse(model.isRunning)
    }
}
