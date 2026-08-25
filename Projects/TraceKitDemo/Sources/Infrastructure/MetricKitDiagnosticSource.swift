// MetricKitDiagnosticSource.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import TraceKit

#if canImport(MetricKit) && os(iOS)
    import MetricKit
#endif

/// MetricKit 진단 **입력 source**
///
/// MetricKit은 데이터를 내보내는 destination이 아니다. OS가 주는 진단 payload를
/// **수신**해 ``TraceDiagnostic``으로 정규화하고 privacy boundary를 거쳐
/// 진단 채널로 보낸다(R-2).
///
/// ## 왜 필요한가
/// 시그널 기반 크래시 감지는 시그널이 발생하지 않는 종료(OOM, watchdog kill)에서
/// 마커를 남기지 못한다. MetricKit은 이 사각지대를 무료로 메운다.
///
/// ## OS 지원
/// iOS 15 배포 타깃에서는 `MXMetricManagerSubscriber`(iOS 13+/진단 payload는 iOS 14+)를
/// 기본 계약으로 유지한다. 더 새로운 MetricKit API를 도입할 때는 availability gate 안에서만
/// 사용하고 기존 subscriber 경로를 fallback으로 남긴다.
///
/// ## 중복 방지
/// 같은 payload가 재전달될 수 있어 처리한 진단 ID를 `UserDefaults`에 남긴다.
/// 벤더 SDK가 같은 MetricKit payload를 자동 수집한다면 **진단 destination 등록을 생략**해
/// 이중 보고를 막는다.
///
/// ## 개인정보
/// `callStackTree` 원본 JSON은 기본으로 싣지 않는다. 심볼·경로에 사용자 데이터가
/// 섞일 수 있어 코어가 일반적으로 안전하게 재작성할 수 없다.
/// 필요하면 앱이 명시적으로 허용 정책을 정한 뒤 metadata에 담는다.
public final class MetricKitDiagnosticSource: NSObject {
    /// 앱 수명주기 동안 하나만 유지한다 — 구독 소유권을 명확히 하기 위함.
    public static let shared = MetricKitDiagnosticSource()

    /// 처리 완료한 진단 ID 저장 키
    private static let processedIDsKey = "tracekit.metrickit.processed_ids"

    /// 보관할 최근 진단 ID 수
    private static let processedIDCapacity = 200

    private let userDefaults: UserDefaults
    private var isStarted = false

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        super.init()
    }

    // MARK: - 수명주기

    /// 구독을 시작한다. 중복 호출은 무시된다.
    @MainActor
    public func start() {
        guard !isStarted else { return }
        isStarted = true

        #if canImport(MetricKit) && os(iOS)
            MXMetricManager.shared.add(self)
        #endif
    }

    /// 구독을 해제한다.
    @MainActor
    public func stop() {
        guard isStarted else { return }
        isStarted = false

        #if canImport(MetricKit) && os(iOS)
            MXMetricManager.shared.remove(self)
        #endif
    }

    // MARK: - 정규화 (테스트 가능 경계)

    /// 이미 처리한 진단인지 확인하고, 아니면 처리 완료로 표시한다.
    ///
    /// - Returns: 이번에 새로 처리해야 하면 `true`
    func markProcessedIfNeeded(id: String) -> Bool {
        var processed = userDefaults.stringArray(forKey: Self.processedIDsKey) ?? []
        guard !processed.contains(id) else { return false }

        processed.append(id)
        if processed.count > Self.processedIDCapacity {
            processed.removeFirst(processed.count - Self.processedIDCapacity)
        }
        userDefaults.set(processed, forKey: Self.processedIDsKey)
        return true
    }

    /// 정규화된 진단을 코어로 보낸다.
    func submit(_ diagnostic: TraceDiagnostic) async {
        guard markProcessedIfNeeded(id: diagnostic.id) else { return }
        await TraceKit.record(diagnostic)
    }
}

#if canImport(MetricKit) && os(iOS)

    @available(iOS 14.0, *)
    extension MetricKitDiagnosticSource: MXMetricManagerSubscriber {
        /// 성능 지표 payload — 진단 채널 대상이 아니므로 사용하지 않는다.
        public func didReceive(_: [MXMetricPayload]) {}

        public func didReceive(_ payloads: [MXDiagnosticPayload]) {
            let diagnostics = payloads.flatMap(Self.normalize(_:))
            Task {
                for diagnostic in diagnostics {
                    await submit(diagnostic)
                }
            }
        }

        /// MetricKit payload를 ``TraceDiagnostic`` 목록으로 정규화한다.
        static func normalize(_ payload: MXDiagnosticPayload) -> [TraceDiagnostic] {
            let occurredAt = payload.timeStampEnd
            var result: [TraceDiagnostic] = []

            for (index, crash) in (payload.crashDiagnostics ?? []).enumerated() {
                var metadata: [String: TraceMetadataValue] = [
                    "app_version": .string(crash.metaData.applicationBuildVersion),
                    "os_version": .string(crash.metaData.osVersion),
                    "device_type": .string(crash.metaData.deviceType),
                ]
                if let signal = crash.signal {
                    metadata["signal"] = .int(signal.intValue)
                }
                if let exceptionType = crash.exceptionType {
                    metadata["exception_type"] = .int(exceptionType.intValue)
                }
                if let terminationReason = crash.terminationReason {
                    metadata["termination_reason"] = .string(terminationReason)
                }

                result.append(TraceDiagnostic(
                    id: identifier(kind: "crash", occurredAt: occurredAt, index: index),
                    kind: .crash,
                    occurredAt: occurredAt,
                    metadata: metadata
                ))
            }

            for (index, hang) in (payload.hangDiagnostics ?? []).enumerated() {
                result.append(TraceDiagnostic(
                    id: identifier(kind: "hang", occurredAt: occurredAt, index: index),
                    kind: .hang,
                    occurredAt: occurredAt,
                    metadata: [
                        "app_version": .string(hang.metaData.applicationBuildVersion),
                        "hang_duration_ms": .double(
                            hang.hangDuration.converted(to: .milliseconds).value
                        ),
                    ]
                ))
            }

            for (index, cpu) in (payload.cpuExceptionDiagnostics ?? []).enumerated() {
                result.append(TraceDiagnostic(
                    id: identifier(kind: "cpu", occurredAt: occurredAt, index: index),
                    kind: .cpuException,
                    occurredAt: occurredAt,
                    metadata: [
                        "app_version": .string(cpu.metaData.applicationBuildVersion),
                        "total_cpu_time_s": .double(
                            cpu.totalCPUTime.converted(to: .seconds).value
                        ),
                    ]
                ))
            }

            for (index, disk) in (payload.diskWriteExceptionDiagnostics ?? []).enumerated() {
                result.append(TraceDiagnostic(
                    id: identifier(kind: "disk", occurredAt: occurredAt, index: index),
                    kind: .diskWriteException,
                    occurredAt: occurredAt,
                    metadata: [
                        "app_version": .string(disk.metaData.applicationBuildVersion),
                        "writes_caused_mb": .double(
                            disk.totalWritesCaused.converted(to: .megabytes).value
                        ),
                    ]
                ))
            }

            return result
        }

        /// 재전달된 payload를 같은 키로 인식하기 위한 결정적 ID
        private static func identifier(kind: String, occurredAt: Date, index: Int) -> String {
            "\(kind)-\(Int(occurredAt.timeIntervalSince1970))-\(index)"
        }
    }

#endif
