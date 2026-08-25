// SentryTraceDestination.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import TraceKit

#if canImport(Sentry)

    import Sentry

    /// Sentry 레퍼런스 어댑터 — 추상화 검증용 두 번째 벤더 구현 (C-5)
    ///
    /// 지원 채널: 로그(breadcrumb) · 에러 · 성능 · 사용자 컨텍스트.
    /// 분석 채널은 채택하지 않는다 — Sentry는 제품 분석 도구가 아니다(ISP).
    ///
    /// ## 교체 시나리오
    /// 크래시 슬롯을 Crashlytics → Sentry로 옮길 때 변경 범위는
    /// **이 파일 1개 + 빌더 registration**이다. `record`/`track`/`measure` 호출부는 0줄 수정(DoD 2).
    ///
    /// ```swift
    /// let sentry = SentryTraceDestination()
    /// builder
    ///     .addLogDestination(sentry)
    ///     .addErrorDestination(
    ///         sentry,
    ///         policy: .init(minimumLevel: .warning, sampleRate: 0.1, rateLimit: .perMinute(60))
    ///     )
    ///     .addPerformanceDestination(sentry)
    ///     .addUserContextDestination(sentry)
    /// ```
    ///
    /// 같은 identifier이므로 네 채널이 **하나의 ordered lane**을 공유한다 —
    /// user context → screen breadcrumb → error 순서가 유지된다.
    ///
    /// - Note: Sentry SDK가 프로젝트에 없으면 이 파일 전체가 컴파일 대상에서 빠진다.
    ///   `#if canImport(Sentry)` 가드는 레퍼런스 카탈로그를 데모 빌드에 안전하게 두기 위한 것으로,
    ///   실제 클라이언트는 복사한 뒤 가드를 제거해도 된다.
    actor SentryTraceDestination:
        TraceLogDestination,
        TraceErrorDestination,
        TracePerformanceDestination,
        TraceUserContextDestination
    {
        nonisolated let identifier = "sentry"

        /// span ID → 열려 있는 native transaction
        private var transactions: [UUID: any Span] = [:]

        /// flush 대기 시간 (초)
        private let flushTimeout: TimeInterval

        init(flushTimeout: TimeInterval = 2) {
            self.flushTimeout = flushTimeout
        }

        // MARK: - 로그 → breadcrumb

        func log(_ message: TraceMessage) async {
            let crumb = Breadcrumb(level: sentryLevel(for: message.level), category: message.category)
            crumb.message = message.message
            crumb.data = message.metadata?.mapValues(\.anyValue)
            SentrySDK.addBreadcrumb(crumb)
        }

        func flush() async {
            SentrySDK.flush(timeout: flushTimeout)
        }

        // MARK: - 에러

        /// privacy policy를 통과한 원본 동적 타입을 그대로 넘긴다.
        func record(_ error: TraceError) async {
            SentrySDK.capture(error: error.error) { scope in
                scope.setLevel(error.severity == .fatal ? .fatal : .error)
                scope.setTag(value: error.category, key: "category")

                if let contextID = error.contextID {
                    scope.setTag(value: contextID.rawValue, key: "trace_context_id")
                }

                for (key, value) in error.metadata {
                    scope.setExtra(value: value.anyValue, key: key)
                }
            }
        }

        // MARK: - 성능

        func spanStarted(_ span: TraceSpanStarted) async {
            let transaction = SentrySDK.startTransaction(
                name: span.name,
                operation: span.category
            )
            for (key, value) in span.metadata {
                transaction.setData(value: value.anyValue, key: key)
            }
            transactions[span.id] = transaction
        }

        func spanEnded(_ span: TraceSpanEnded) async {
            // 미상 ID·중복 종료 방어 — 어느 쪽도 크래시를 내지 않는다.
            guard let transaction = transactions.removeValue(forKey: span.id) else { return }
            transaction.finish(status: sentryStatus(for: span.status))
        }

        /// 앱 종료 시 남은 transaction 정리
        func cancelOpenTransactions() {
            for transaction in transactions.values {
                transaction.finish(status: .cancelled)
            }
            transactions.removeAll()
        }

        // MARK: - 사용자 컨텍스트

        func setUserContext(_ context: UserContext?) async {
            guard let context else {
                SentrySDK.setUser(nil)
                return
            }

            let user = User()
            user.userId = context.userId
            user.data = context.customAttributes.mapValues(\.anyValue)
            SentrySDK.setUser(user)
        }

        // MARK: - Private

        private func sentryLevel(for level: TraceLevel) -> SentryLevel {
            switch level {
            case .verbose, .debug: return .debug
            case .info: return .info
            case .warning: return .warning
            case .error: return .error
            case .fatal: return .fatal
            }
        }

        private func sentryStatus(for status: TraceSpanStatus) -> SentrySpanStatus {
            switch status {
            case .success: return .ok
            case .failure: return .internalError
            case .cancelled: return .cancelled
            }
        }
    }

#endif
