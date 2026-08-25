// FirebasePerformanceTraceDestination.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import FirebasePerformance
import Foundation
import TraceKit

/// Firebase Performance 레퍼런스 어댑터
///
/// 지원 채널: 성능(스팬 lifecycle).
///
/// ## 문자열 역파싱을 하지 않는다
/// As-Is 구현은 `"[name] completed in X.XXms"` 로그를 정규식으로 되짚어 스팬을 복원했다.
/// 로그 포맷이 바뀌면 무음으로 파손되고, `startTrace()` 직후 `stop()`을 호출해
/// Firebase가 측정하는 duration이 **항상 ~0ms**였다(C-3).
///
/// 이 구현은 `spanStarted`에서 native `Trace`를 열고 `spanEnded`에서 정확히 한 번 닫는다.
/// duration이 실제 작업 시간과 일치한다.
///
/// ## handle 수명주기 계약
/// - 샘플링은 코어가 시작에서 한 번만 결정하고, 시작을 받은 목적지에만 종료가 온다.
/// - 스팬 도중 목적지가 비활성화돼도 종료는 도달한다 — 열린 handle 정리를 보장한다.
/// - 알 수 없는 ID의 종료·중복 종료는 조용히 무시한다.
/// - 앱 종료 시 남은 handle은 ``cancelOpenTraces()``로 정리한다.
actor FirebasePerformanceTraceDestination: TracePerformanceDestination {
    nonisolated let identifier = "firebase.performance"

    /// Firebase Trace 이름 최대 길이
    private let maxTraceNameLength = 100

    /// Firebase 속성 이름 최대 길이
    private let maxAttributeNameLength = 40

    /// Firebase Trace당 커스텀 속성 최대 개수
    private let maxAttributeCount = 5

    /// span ID → 열려 있는 native handle
    private var openTraces: [UUID: Trace] = [:]

    /// 시작 시각 — duration 메트릭 계산용
    private var startTimestamps: [UUID: UInt64] = [:]

    /// 이 어댑터가 활성 상태인지 (Firebase 미구성 환경에서 no-op)
    private let isEnabled: Bool

    init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
    }

    // MARK: - TracePerformanceDestination

    func spanStarted(_ span: TraceSpanStarted) async {
        guard isEnabled else { return }
        guard let trace = Performance.startTrace(name: sanitizedTraceName(span.name)) else {
            return
        }

        applyAttributes(span.metadata, to: trace)
        trace.setValue(sanitizedAttributeName(span.category), forAttribute: "category")

        openTraces[span.id] = trace
        startTimestamps[span.id] = span.monotonicStartNanoseconds
    }

    func spanEnded(_ span: TraceSpanEnded) async {
        // 미상 ID·중복 종료 방어 — 어느 쪽도 크래시를 내지 않는다.
        guard let trace = openTraces.removeValue(forKey: span.id) else { return }
        let startTimestamp = startTimestamps.removeValue(forKey: span.id)

        trace.setValue(span.status == .success ? 1 : 0, forMetric: "success")
        trace.setValue(sanitizedAttributeName(span.status.rawValue), forAttribute: "status")

        if let startTimestamp {
            let durationMilliseconds =
                Int64((span.monotonicEndNanoseconds &- startTimestamp) / 1_000_000)
            trace.setValue(durationMilliseconds, forMetric: "duration_ms")
        }

        trace.stop()
    }

    // MARK: - 수명주기 정리

    /// 열린 채로 남은 handle 수 — 누수 검증용
    var openTraceCount: Int { openTraces.count }

    /// 앱 백그라운드 진입·종료 시 남은 handle을 정리한다.
    ///
    /// 정리하지 않으면 Firebase가 다음 실행까지 미완료 trace를 들고 있게 된다.
    func cancelOpenTraces() {
        for trace in openTraces.values {
            trace.setValue(0, forMetric: "success")
            trace.setValue("abandoned", forAttribute: "status")
            trace.stop()
        }
        openTraces.removeAll()
        startTimestamps.removeAll()
    }

    // MARK: - Private

    /// Firebase Trace 이름 규칙: 100자 이내, 영문자로 시작, 영숫자·언더스코어만
    private func sanitizedTraceName(_ name: String) -> String {
        let sanitized = name
            .prefix(maxTraceNameLength)
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "", options: .regularExpression)

        guard let first = sanitized.first, first.isLetter else {
            return "trace_\(sanitized)"
        }
        return sanitized
    }

    /// Firebase 속성 이름·값 규칙: 40자 이내, 영숫자·언더스코어만
    private func sanitizedAttributeName(_ name: String) -> String {
        String(
            name
                .prefix(maxAttributeNameLength)
                .replacingOccurrences(of: " ", with: "_")
                .replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "", options: .regularExpression)
        )
    }

    /// 스팬 메타데이터를 속성으로 싣는다.
    ///
    /// Firebase는 Trace당 속성 5개 제한이 있고 `category`·`status`를 예약해 두므로
    /// 사용자 메타데이터는 정렬 순서로 3개까지만 싣는다.
    private func applyAttributes(_ metadata: [String: TraceMetadataValue], to trace: Trace) {
        var remaining = maxAttributeCount - 2

        for key in metadata.keys.sorted() {
            guard remaining > 0 else { return }
            guard let value = metadata[key]?.stringValue else { continue }

            trace.setValue(
                sanitizedAttributeName(value),
                forAttribute: sanitizedAttributeName(key)
            )
            remaining -= 1
        }
    }
}
