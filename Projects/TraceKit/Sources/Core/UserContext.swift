// UserContext.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 앱 실행 환경
public enum Environment: String, Codable, Sendable {
    case debug
    case release
    case production
}

/// 사용자 컨텍스트 정보
///
/// 변경 시점에만 user-context 채널로 1회 동기화됩니다.
/// 로그 1건마다 벤더 SDK에 재설정하지 않습니다(M-3).
public struct UserContext: Codable, Sendable, Equatable {
    /// 로그인한 사용자 ID
    public var userId: String?

    /// 현재 세션 ID
    public var sessionId: String?

    /// 디바이스 고유 ID
    public let deviceId: String

    /// 앱 버전
    public let appVersion: String

    /// 앱 빌드 번호
    public let buildNumber: String

    /// OS 버전
    public let osVersion: String

    /// 디바이스 모델
    public let deviceModel: String

    /// 실행 환경
    public let environment: Environment

    /// 커스텀 속성
    public var customAttributes: [String: TraceMetadataValue]

    public init(
        userId: String? = nil,
        sessionId: String? = nil,
        deviceId: String,
        appVersion: String,
        buildNumber: String,
        osVersion: String,
        deviceModel: String,
        environment: Environment,
        customAttributes: [String: TraceMetadataValue] = [:]
    ) {
        self.userId = userId
        self.sessionId = sessionId
        self.deviceId = deviceId
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.osVersion = osVersion
        self.deviceModel = deviceModel
        self.environment = environment
        self.customAttributes = customAttributes
    }

    /// 벤더 SDK 전달용 Dictionary 변환
    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "deviceId": deviceId,
            "appVersion": appVersion,
            "buildNumber": buildNumber,
            "osVersion": osVersion,
            "deviceModel": deviceModel,
            "environment": environment.rawValue,
        ]

        if let userId {
            dict["userId"] = userId
        }

        if let sessionId {
            dict["sessionId"] = sessionId
        }

        for (key, value) in customAttributes {
            dict[key] = value.anyValue
        }

        return dict
    }
}

// MARK: - Fallback

public extension UserContext {
    /// 컨텍스트 제공자가 없을 때 사용자 정보만 담는 최소 컨텍스트
    ///
    /// 디바이스·앱 정보는 `"unknown"`으로 채웁니다.
    /// 실제 값이 필요하면 ``DefaultUserContextProvider``를 빌더에 주입하세요.
    static func minimal(
        userId: String? = nil,
        sessionId: String? = nil,
        environment: Environment = .debug,
        customAttributes: [String: TraceMetadataValue] = [:]
    ) -> UserContext {
        UserContext(
            userId: userId,
            sessionId: sessionId,
            deviceId: "unknown",
            appVersion: "unknown",
            buildNumber: "unknown",
            osVersion: "unknown",
            deviceModel: "unknown",
            environment: environment,
            customAttributes: customAttributes
        )
    }
}
