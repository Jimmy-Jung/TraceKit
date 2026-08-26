// TraceSignals.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

// MARK: - TraceError

/// 에러 시멘틱 — Crashlytics/Sentry의 `recordError`·이슈 그루핑에 대응
///
/// 원래 `Error`의 동적 타입을 어댑터까지 보존합니다. 벤더는 타입 정보로
/// 이슈를 그루핑하므로, 문자열로 재합성하면 모든 에러가 한두 개 이슈로 뭉개집니다(C-1).
///
/// - Important: Swift의 일반 `Error` 값은 throw 지점의 스택을 자동 보관하지 않습니다.
///   벤더 SDK가 잡는 스택은 대개 `record(error:)` 호출 지점입니다.
///   throw-site 스택이 필요하면 오류 생성 시점에 stack snapshot을 `metadata`로 직접 담으세요.
///
/// - Warning: **privacy 경계는 `metadata`만 정제합니다.** 감싼 `error` 자체 —
///   `NSError.userInfo`, `localizedDescription`, associated value — 는 마스킹 없이
///   벤더 SDK로 원본 그대로 전달됩니다. Error payload에 PII를 담지 마세요.
///   ``TracePrivacyPolicy/allowedErrorTypeNames``는 **타입 이름만** 판정하며
///   payload 내용은 검사하지 않습니다.
public struct TraceError: Sendable {
    /// 원본 에러 — privacy policy가 허용한 경우 동적 타입 그대로 전달됩니다.
    public let error: any Error

    /// 심각도 (`.error` 또는 `.fatal`)
    public let severity: TraceLevel

    /// 분류 카테고리 (예: "Payment")
    public let category: String

    /// scene/session 범위 식별자. UI 문맥이 없으면 nil
    public let contextID: TraceContextID?

    /// 추가 메타데이터
    public let metadata: [String: TraceMetadataValue]

    /// 발생 시각
    public let timestamp: Date

    /// 에러 기록 지점의 파일 (`#fileID` 형식의 `모듈/파일.swift`)
    public let file: String
    public let function: String
    public let line: Int

    public init(
        error: any Error,
        severity: TraceLevel = .error,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue] = [:],
        timestamp: Date = Date(),
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) {
        self.error = error
        self.severity = severity
        self.category = category
        self.contextID = contextID
        self.metadata = metadata
        self.timestamp = timestamp
        self.file = file
        self.function = function
        self.line = line
    }

    /// 원본 에러의 동적 타입 이름 (privacy allowlist 판정 키)
    public var errorTypeName: String {
        String(reflecting: type(of: error))
    }

    /// 필드를 교체한 사본 — privacy boundary 전용
    public func with(
        error newError: (any Error)? = nil,
        metadata newMetadata: [String: TraceMetadataValue]? = nil
    ) -> TraceError {
        TraceError(
            error: newError ?? error,
            severity: severity,
            category: category,
            contextID: contextID,
            metadata: newMetadata ?? metadata,
            timestamp: timestamp,
            file: file,
            function: function,
            line: line
        )
    }
}

/// 미등록 에러 타입을 대체하는 안전 envelope
///
/// `UnknownErrorPolicy.replaceWithSafeEnvelope`가 적용될 때 원본 payload 없이
/// 타입 이름만 남겨 전달합니다.
public struct TraceRedactedError: Error, Sendable, Equatable {
    /// 원본 에러의 타입 이름 (payload는 포함하지 않음)
    public let originalTypeName: String

    public init(originalTypeName: String) {
        self.originalTypeName = originalTypeName
    }
}

extension TraceRedactedError: CustomStringConvertible {
    public var description: String { "TraceRedactedError(\(originalTypeName))" }
}

// MARK: - TraceEvent

/// 분석 이벤트 시멘틱 — Mixpanel/Amplitude/Firebase Analytics의 `track`에 대응
public struct TraceEvent: Sendable, Equatable {
    /// 이벤트 이름 — 명명 규약은 `snake_case`, `<대상>_<동작>`
    public let name: String

    /// scene/session 범위 식별자
    public let contextID: TraceContextID?

    /// 이벤트 프로퍼티. 같은 contextID의 현재 화면이 `screen` 키로 자동 주입됩니다.
    public let properties: [String: TraceMetadataValue]

    public let timestamp: Date

    public init(
        name: String,
        contextID: TraceContextID? = nil,
        properties: [String: TraceMetadataValue] = [:],
        timestamp: Date = Date()
    ) {
        self.name = name
        self.contextID = contextID
        self.properties = properties
        self.timestamp = timestamp
    }

    /// 프로퍼티를 교체한 사본
    public func with(properties newProperties: [String: TraceMetadataValue]) -> TraceEvent {
        TraceEvent(name: name, contextID: contextID, properties: newProperties, timestamp: timestamp)
    }
}

// MARK: - TraceScreenView

/// 화면 조회 시멘틱
///
/// 도구마다 화면 추적 형태가 다릅니다 — GA는 예약 이벤트, UXCam/Countly는 전용 API.
/// 범용 `track()`으로 흉내낼 수 없어 별도 시멘틱으로 둡니다.
public struct TraceScreenView: Sendable, Equatable {
    /// scene/session 범위 식별자
    public let contextID: TraceContextID?

    /// 논리적 화면 이름 (예: "Cart")
    public let name: String

    /// 구현 클래스 — GA `screen_class` 대응
    public let screenClass: String?

    /// 같은 contextID 안에서 계산된 직전 화면
    public let previousScreen: String?

    /// 민감 화면 힌트
    ///
    /// - Important: 분석 payload의 힌트일 뿐 실제 화면 마스킹 보장이 아닙니다.
    ///   UXCam/PostHog/Sentry의 view occlusion은 UI 계층을 아는 클라이언트 adapter 책임입니다.
    public let isSensitive: Bool

    public let properties: [String: TraceMetadataValue]

    public let timestamp: Date

    public init(
        contextID: TraceContextID?,
        name: String,
        screenClass: String? = nil,
        previousScreen: String? = nil,
        isSensitive: Bool = false,
        properties: [String: TraceMetadataValue] = [:],
        timestamp: Date = Date()
    ) {
        self.contextID = contextID
        self.name = name
        self.screenClass = screenClass
        self.previousScreen = previousScreen
        self.isSensitive = isSensitive
        self.properties = properties
        self.timestamp = timestamp
    }

    /// 프로퍼티를 교체한 사본
    public func with(properties newProperties: [String: TraceMetadataValue]) -> TraceScreenView {
        TraceScreenView(
            contextID: contextID,
            name: name,
            screenClass: screenClass,
            previousScreen: previousScreen,
            isSensitive: isSensitive,
            properties: newProperties,
            timestamp: timestamp
        )
    }
}

// MARK: - Span lifecycle

/// 스팬 시작 — 어댑터는 이 시점에 벤더 native handle을 연다
///
/// 완료된 스팬 하나를 사후 전달하면 벤더 native span을 실제 작업 시작 시점에
/// 열 수 없어 0ms로 측정됩니다(C-3).
public struct TraceSpanStarted: Sendable, Equatable {
    public let id: UUID
    public let name: String
    public let category: String
    public let contextID: TraceContextID?

    /// 경과 시간 계산 전용 monotonic 값
    ///
    /// - Warning: uptime 기반이므로 실제 날짜·시각이 아닙니다.
    ///   wall-clock timestamp가 필요한 벤더에는 `startedAt`을 전달하세요.
    public let monotonicStartNanoseconds: UInt64

    /// wall-clock 시작 시각 — 벤더 API가 실제 시각을 요구할 때 사용
    public let startedAt: Date

    public let metadata: [String: TraceMetadataValue]

    public init(
        id: UUID = UUID(),
        name: String,
        category: String = "Performance",
        contextID: TraceContextID? = nil,
        monotonicStartNanoseconds: UInt64 = DispatchTime.now().uptimeNanoseconds,
        startedAt: Date = Date(),
        metadata: [String: TraceMetadataValue] = [:]
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.contextID = contextID
        self.monotonicStartNanoseconds = monotonicStartNanoseconds
        self.startedAt = startedAt
        self.metadata = metadata
    }

    /// 메타데이터를 교체한 사본
    public func with(metadata newMetadata: [String: TraceMetadataValue]) -> TraceSpanStarted {
        TraceSpanStarted(
            id: id,
            name: name,
            category: category,
            contextID: contextID,
            monotonicStartNanoseconds: monotonicStartNanoseconds,
            startedAt: startedAt,
            metadata: newMetadata
        )
    }
}

/// 스팬 종료 — 어댑터는 이 시점에 native handle을 정확히 한 번 닫는다
public struct TraceSpanEnded: Sendable, Equatable {
    public let id: UUID

    /// 시작과 같은 monotonic 시계의 종료 값
    public let monotonicEndNanoseconds: UInt64

    public let status: TraceSpanStatus

    public let metadata: [String: TraceMetadataValue]

    public init(
        id: UUID,
        monotonicEndNanoseconds: UInt64 = DispatchTime.now().uptimeNanoseconds,
        status: TraceSpanStatus,
        metadata: [String: TraceMetadataValue] = [:]
    ) {
        self.id = id
        self.monotonicEndNanoseconds = monotonicEndNanoseconds
        self.status = status
        self.metadata = metadata
    }

    /// 메타데이터를 교체한 사본
    public func with(metadata newMetadata: [String: TraceMetadataValue]) -> TraceSpanEnded {
        TraceSpanEnded(
            id: id,
            monotonicEndNanoseconds: monotonicEndNanoseconds,
            status: status,
            metadata: newMetadata
        )
    }
}

/// 스팬 종료 상태
public enum TraceSpanStatus: String, Sendable, Codable, Equatable, CaseIterable {
    case success
    case failure
    case cancelled
}

// MARK: - TraceDiagnostic

/// OS 진단 payload — MetricKit 등 입력 source가 정규화해 전달
public struct TraceDiagnostic: Sendable, Equatable {
    /// 중복 처리 방지 키
    public let id: String

    public let kind: TraceDiagnosticKind

    public let occurredAt: Date

    public let metadata: [String: TraceMetadataValue]

    public init(
        id: String,
        kind: TraceDiagnosticKind,
        occurredAt: Date,
        metadata: [String: TraceMetadataValue] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.occurredAt = occurredAt
        self.metadata = metadata
    }

    /// 메타데이터를 교체한 사본
    public func with(metadata newMetadata: [String: TraceMetadataValue]) -> TraceDiagnostic {
        TraceDiagnostic(id: id, kind: kind, occurredAt: occurredAt, metadata: newMetadata)
    }
}

/// 진단 유형 — 시그널이 발생하지 않아 크래시 핸들러가 잡지 못하는 종료를 포함
public enum TraceDiagnosticKind: String, Sendable, Codable, Equatable, CaseIterable {
    case crash
    case hang
    case cpuException
    case diskWriteException
}

// MARK: - Channel / Signal

/// 시멘틱 채널
public enum TraceChannel: String, Sendable, Codable, Equatable, CaseIterable {
    case log
    case error
    case analytics
    case performance
    case userContext
    case diagnostic
}

/// Router가 라우팅하는 시멘틱 아이템
public enum TraceSignal: Sendable {
    case log(TraceMessage)
    case error(TraceError)
    case event(TraceEvent)
    case screenView(TraceScreenView)
    case spanStarted(TraceSpanStarted)
    case spanEnded(TraceSpanEnded)
    case userContext(UserContext?)
    case diagnostic(TraceDiagnostic)

    /// 이 시그널이 전달될 채널
    public var channel: TraceChannel {
        switch self {
        case .log: return .log
        case .error: return .error
        case .event, .screenView: return .analytics
        case .spanStarted, .spanEnded: return .performance
        case .userContext: return .userContext
        case .diagnostic: return .diagnostic
        }
    }

    /// 레벨 기반 정책(`minimumLevel`) 판정에 쓰는 레벨. 레벨 개념이 없으면 nil
    public var level: TraceLevel? {
        switch self {
        case let .log(message): return message.level
        case let .error(error): return error.severity
        case .event, .screenView, .spanStarted, .spanEnded, .userContext, .diagnostic:
            return nil
        }
    }
}
