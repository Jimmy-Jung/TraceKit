// TraceContextID.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// scene/session 범위 식별자
///
/// 화면 컨텍스트(current/previous screen)를 이 범위 안에서만 유지합니다.
/// iPad multi-window에서 서로 다른 scene의 화면 상태가 섞이는 문제(R-6)를 막습니다.
///
/// ## 생성 예시
/// ```swift
/// // UIKit
/// TraceContextID(windowScene.session.persistentIdentifier)
/// // 백그라운드 작업처럼 UI 문맥이 없으면 nil을 전달한다
/// ```
public struct TraceContextID: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

extension TraceContextID: CustomStringConvertible {
    public var description: String { rawValue }
}
