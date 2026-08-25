// FirebaseCrashlyticsTraceDestination.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import FirebaseCrashlytics
import Foundation
import TraceKit

/// Firebase Crashlytics 레퍼런스 어댑터
///
/// 지원 채널: 로그(breadcrumb) · 에러 · 사용자 컨텍스트.
/// 분석·성능 채널은 채택하지 않으므로 해당 슬롯에 등록하면 컴파일 에러가 난다(ISP).
///
/// ## 설계 근거
/// - 에러는 **원본 동적 타입 그대로** `record(error:)`에 넘긴다.
///   `NSError(domain:code:)`로 재합성하면 domain+code가 고정되어 모든 에러가
///   한두 개 이슈로 뭉개진다(C-1).
/// - 사용자 컨텍스트는 user-context 채널에서 **변경 시점에만** 동기화한다.
///   로그 1건마다 SDK를 호출하지 않는다(M-3).
/// - `sendUnsentReports()`를 자동 호출하지 않는다. 배터리·네트워크를 소모하고
///   Crashlytics의 배치 정책을 깨뜨린다. 필요하면 사용자 액션에 명시적으로 연결한다.
///
/// 자세한 규약은 [ADAPTER_GUIDE.md](ADAPTER_GUIDE.md) 참고.
actor FirebaseCrashlyticsTraceDestination:
    TraceLogDestination,
    TraceErrorDestination,
    TraceUserContextDestination
{
    nonisolated let identifier = "firebase.crashlytics"

    private let crashlytics: Crashlytics

    /// 마지막으로 동기화한 커스텀 키 — 이전 컨텍스트의 잔상을 지우기 위해 보관한다.
    private var syncedCustomKeys: Set<String> = []

    init(crashlytics: Crashlytics = Crashlytics.crashlytics()) {
        self.crashlytics = crashlytics
    }

    // MARK: - TraceLogDestination

    /// 로그를 Crashlytics breadcrumb로 남긴다.
    ///
    /// 레벨·샘플링 필터는 `DestinationPolicy`가 담당하므로 여기서 다시 거르지 않는다.
    func log(_ message: TraceMessage) async {
        crashlytics.log(breadcrumb(from: message))
    }

    /// Crashlytics는 자체 배치 업로드를 소유하므로 강제 flush를 하지 않는다.
    func flush() async {}

    // MARK: - TraceErrorDestination

    /// 에러를 non-fatal로 기록한다.
    ///
    /// `TraceError.error`는 privacy policy를 통과한 원본 타입이다.
    /// 어댑터는 타입을 바꾸지 않는다 — 그래야 Crashlytics 이슈 그루핑이 타입별로 갈린다.
    func record(_ error: TraceError) async {
        crashlytics.record(error: error.error, userInfo: additionalUserInfo(for: error))
    }

    // MARK: - TraceUserContextDestination

    /// 사용자 컨텍스트를 변경 시점에만 1회 동기화한다.
    func setUserContext(_ context: UserContext?) async {
        guard let context else {
            crashlytics.setUserID(nil)
            clearSyncedCustomKeys()
            return
        }

        crashlytics.setUserID(context.userId)

        let attributes = context.customAttributes
        for (key, value) in attributes {
            crashlytics.setCustomValue(value.anyValue, forKey: key)
        }

        // 이전 컨텍스트에만 있던 키는 비워 벤더 대시보드에 잔상이 남지 않게 한다.
        for staleKey in syncedCustomKeys.subtracting(attributes.keys) {
            crashlytics.setCustomValue("", forKey: staleKey)
        }
        syncedCustomKeys = Set(attributes.keys)
    }

    // MARK: - Private

    private func breadcrumb(from message: TraceMessage) -> String {
        "[\(message.level.name)] [\(message.category)] \(message.message)"
    }

    /// 에러 메타데이터를 Crashlytics userInfo로 변환한다.
    ///
    /// 그루핑에 쓰이는 domain·code는 건드리지 않고 **부가 정보만** 싣는다.
    private func additionalUserInfo(for error: TraceError) -> [String: Any] {
        // 사용자 metadata를 먼저 싣고 trace_* 예약 키를 나중에 쓴다 —
        // metadata에 같은 이름의 키가 있어도 예약 키가 이긴다 (리뷰 L2).
        var userInfo: [String: Any] = [:]
        for (key, value) in error.metadata {
            userInfo[key] = value.anyValue
        }

        userInfo["trace_category"] = error.category
        userInfo["trace_severity"] = error.severity.name
        userInfo["trace_location"] = "\(error.file):\(error.line)"

        if let contextID = error.contextID {
            userInfo["trace_context_id"] = contextID.rawValue
        }

        return userInfo
    }

    private func clearSyncedCustomKeys() {
        for key in syncedCustomKeys {
            crashlytics.setCustomValue("", forKey: key)
        }
        syncedCustomKeys = []
    }
}
