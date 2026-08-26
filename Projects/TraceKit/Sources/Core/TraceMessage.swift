// TraceMessage.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 로그 메시지 값 객체
/// - Note: 불변 구조체로 스레드 안전성 보장
public struct TraceMessage: Codable, Sendable, Identifiable, Equatable {
    /// 고유 식별자
    public let id: UUID

    /// 로그 레벨
    public let level: TraceLevel

    /// 로그 메시지 본문
    public let message: String

    /// 로그 카테고리 (예: "Network", "Auth", "UI")
    public let category: String

    /// scene/session 범위 식별자. UI 문맥이 없으면 nil
    public let contextID: TraceContextID?

    /// 추가 메타데이터
    public let metadata: [String: TraceMetadataValue]?

    /// 사용자 컨텍스트
    public let userContext: UserContext?

    /// 로그 발생 시간
    public let timestamp: Date

    /// 로그 호출 파일 (`#fileID` 형식의 `모듈/파일.swift`)
    ///
    /// `#file`을 쓰면 빌드 머신의 절대 경로가 담기고 벤더 콘솔로 그대로 전송된다.
    public let file: String

    /// 로그 호출 함수명
    public let function: String

    /// 로그 호출 라인 번호
    public let line: Int

    public init(
        id: UUID = UUID(),
        level: TraceLevel,
        message: String,
        category: String,
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        userContext: UserContext? = nil,
        timestamp: Date = Date(),
        file: String,
        function: String,
        line: Int
    ) {
        self.id = id
        self.level = level
        self.message = message
        self.category = category
        self.contextID = contextID
        self.metadata = metadata
        self.userContext = userContext
        self.timestamp = timestamp
        self.file = file
        self.function = function
        self.line = line
    }

    /// 파일명만 추출 (경로 제외)
    public var fileName: String {
        (file as NSString).lastPathComponent
    }

    /// 지정한 필드만 교체한 사본
    public func with(
        message newMessage: String? = nil,
        metadata newMetadata: [String: TraceMetadataValue]?? = nil,
        userContext newUserContext: UserContext?? = nil
    ) -> TraceMessage {
        TraceMessage(
            id: id,
            level: level,
            message: newMessage ?? message,
            category: category,
            contextID: contextID,
            metadata: newMetadata ?? metadata,
            userContext: newUserContext ?? userContext,
            timestamp: timestamp,
            file: file,
            function: function,
            line: line
        )
    }

    /// 마스킹된 메시지로 새 TraceMessage 생성
    public func withSanitizedMessage(_ sanitizedMessage: String) -> TraceMessage {
        with(message: sanitizedMessage)
    }

    /// 사용자 컨텍스트가 추가된 새 TraceMessage 생성
    public func withUserContext(_ context: UserContext) -> TraceMessage {
        with(userContext: context)
    }
}

// MARK: - CustomStringConvertible

extension TraceMessage: CustomStringConvertible {
    public var description: String {
        "[\(level.name)] [\(category)] \(message) (\(fileName):\(line))"
    }
}
