// TraceDestination.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 모든 목적지가 공유하는 최소 계약
///
/// 지원 채널은 아래 채널별 protocol 채택으로 표현합니다.
/// 선택 메서드·capability 플래그·기본 no-op은 두지 않습니다(ISP).
/// 어댑터가 실제로 지원하지 않는 채널에 등록하는 실수는 컴파일 에러가 됩니다.
///
/// - Note: `Actor` 제약을 요구하지 않습니다(M-5). 어댑터는 actor, 값 타입,
///   `@MainActor` 클래스 중 무엇이든 될 수 있으며 `identifier`는 actor hop 없이 읽힙니다.
public protocol TraceDestination: Sendable {
    /// 목적지 고유 식별자
    ///
    /// ordered delivery lane의 key입니다. 같은 어댑터가 여러 채널에 등록되어도
    /// 하나의 lane에서 순서가 이어집니다. 중복 identifier는 빌드 단계에서 거부됩니다.
    var identifier: String { get }
}

// MARK: - 채널별 프로토콜

/// 로그·breadcrumb 채널
public protocol TraceLogDestination: TraceDestination {
    func log(_ message: TraceMessage) async

    /// 목적지가 소유한 미기록 데이터를 강제로 내보냅니다.
    func flush() async
}

/// 에러 채널 — Crashlytics/Sentry의 non-fatal 보고
public protocol TraceErrorDestination: TraceDestination {
    func record(_ error: TraceError) async
}

/// 제품 분석 채널
public protocol TraceAnalyticsDestination: TraceDestination {
    func track(_ event: TraceEvent) async
    func track(_ screen: TraceScreenView) async
}

/// 성능 채널 — start/end lifecycle을 그대로 받는다
///
/// 어댑터는 `spanStarted`에서 벤더 native handle을 열고 `spanEnded`에서
/// 정확히 한 번 닫습니다. 알 수 없는 ID의 종료·중복 종료 처리 정책이 필요합니다.
public protocol TracePerformanceDestination: TraceDestination {
    func spanStarted(_ span: TraceSpanStarted) async
    func spanEnded(_ span: TraceSpanEnded) async
}

/// 사용자 컨텍스트 채널 — 변경 시점에만 1회 동기화
public protocol TraceUserContextDestination: TraceDestination {
    func setUserContext(_ context: UserContext?) async
}

/// OS 진단 채널 — MetricKit 등이 정규화한 payload 수신
public protocol TraceDiagnosticDestination: TraceDestination {
    func record(_ diagnostic: TraceDiagnostic) async
}
