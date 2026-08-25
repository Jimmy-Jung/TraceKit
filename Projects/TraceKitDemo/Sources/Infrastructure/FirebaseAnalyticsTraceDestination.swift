// FirebaseAnalyticsTraceDestination.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import FirebaseAnalytics
import Foundation
import TraceKit

/// Firebase Analytics(GA4) 레퍼런스 어댑터
///
/// 지원 채널: 분석(이벤트 + 화면).
///
/// ## 화면 추적은 예약 이벤트로 보낸다
/// GA는 화면을 예약 이벤트 `screen_view` + 예약 파라미터로만 집계한다.
/// 범용 `logEvent("screen")`으로는 화면 리포트(체류·경로)에 잡히지 않는다.
///
/// ## 자동 수집과 이중 집계 방지
/// `Info.plist`에 `FirebaseAutomaticScreenReportingEnabled = false`를 넣어
/// **화면 자동 보고만** 끄고 `TraceKit.trackScreen()`으로 단일화한다.
/// 전체 수집(`FIREBASE_ANALYTICS_COLLECTION_ENABLED`)은 끄지 않는다 —
/// `first_open`·`session_start` 같은 자동 이벤트까지 죽어 세션·리텐션 리포트가 사라진다.
///
/// ## GA 제약
/// 이름 40자·파라미터 25개·파라미터 값 100자. 어댑터가 절단하고 경고를 남긴다.
/// 벤더 예약 접두사(`firebase_`, `ga_`, `google_`) 이벤트는 거부한다.
///
/// 자세한 규약은 [ADAPTER_GUIDE.md](ADAPTER_GUIDE.md) 참고.
actor FirebaseAnalyticsTraceDestination: TraceAnalyticsDestination {
    nonisolated let identifier = "firebase.analytics"

    /// GA 이벤트 이름 최대 길이
    private let maxEventNameLength = 40

    /// GA 파라미터 최대 개수
    private let maxParameterCount = 25

    /// GA 파라미터 문자열 값 최대 길이
    private let maxParameterValueLength = 100

    /// 벤더 예약 접두사
    private let reservedPrefixes = ["firebase_", "ga_", "google_"]

    /// 거부·절단 경고 핸들러 (기본은 stderr 출력)
    private let warn: @Sendable (String) -> Void

    init(warn: @escaping @Sendable (String) -> Void = { message in
        fputs("⚠️ [FirebaseAnalytics] \(message)\n", stderr)
    }) {
        self.warn = warn
    }

    // MARK: - 이벤트

    func track(_ event: TraceEvent) async {
        guard let name = validatedEventName(event.name) else { return }
        Analytics.logEvent(name, parameters: parameters(from: event.properties))
    }

    // MARK: - 화면

    func track(_ screen: TraceScreenView) async {
        var parameters = parameters(from: screen.properties)

        // 예약 파라미터가 있어야 GA 화면 리포트에 집계된다.
        parameters[AnalyticsParameterScreenName] = truncate(screen.name)
        if let screenClass = screen.screenClass {
            parameters[AnalyticsParameterScreenClass] = truncate(screenClass)
        }
        if let previousScreen = screen.previousScreen {
            parameters["previous_screen"] = truncate(previousScreen)
        }

        Analytics.logEvent(AnalyticsEventScreenView, parameters: parameters)
    }

    // MARK: - Private

    /// GA 제약을 검사하고 필요하면 절단한다. 예약 접두사는 거부한다.
    private func validatedEventName(_ name: String) -> String? {
        let lowercased = name.lowercased()
        if let reserved = reservedPrefixes.first(where: { lowercased.hasPrefix($0) }) {
            warn("예약 접두사 '\(reserved)'를 쓴 이벤트 '\(name)'를 전송하지 않습니다")
            return nil
        }

        guard name.count > maxEventNameLength else { return name }

        let truncated = String(name.prefix(maxEventNameLength))
        warn("이벤트 이름이 \(maxEventNameLength)자를 넘어 '\(truncated)'로 절단했습니다")
        return truncated
    }

    private func parameters(from properties: [String: TraceMetadataValue]) -> [String: Any] {
        var result: [String: Any] = [:]

        // 파라미터 개수 제한을 결정적으로 적용하기 위해 키를 정렬한다.
        for key in properties.keys.sorted() {
            guard let value = properties[key] else { continue }

            guard result.count < maxParameterCount else {
                warn("파라미터가 \(maxParameterCount)개를 넘어 '\(key)' 이후를 버렸습니다")
                break
            }

            result[key] = analyticsValue(for: value)
        }

        return result
    }

    /// GA는 문자열·숫자만 파라미터로 받는다. 컬렉션은 문자열로 접는다.
    private func analyticsValue(for value: TraceMetadataValue) -> Any {
        switch value {
        case let .int(number): return number
        case let .double(number): return number
        case let .string(text): return truncate(text)
        case let .bool(flag): return flag ? 1 : 0
        case .null: return ""
        case .array, .dictionary: return truncate(value.description)
        }
    }

    private func truncate(_ text: String) -> String {
        guard text.count > maxParameterValueLength else { return text }
        return String(text.prefix(maxParameterValueLength))
    }
}
