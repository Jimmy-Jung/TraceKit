// TraceFilterSnapshot.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 정적 API가 actor hop 없이 읽는 레벨·카테고리 필터 스냅샷
///
/// 정적 로그 API는 이 스냅샷으로 **`@autoclosure` 평가 전에** 조기 필터합니다(H-4).
/// 로그가 꺼져 있으면 비싼 문자열 보간이 아예 실행되지 않습니다.
///
/// - Note: `nonisolated(unsafe)`는 Swift 5.10 도입 문법이라 5.9 툴체인 지원(§4.7)을
///   깨뜨립니다. 대신 `NSLock`으로 보호한 참조 타입을 사용합니다.
final class TraceFilterSnapshot: @unchecked Sendable {
    static let shared = TraceFilterSnapshot()

    private let lock = NSLock()
    private var minimumLevel: TraceLevel = .verbose
    private var enabledCategories: Set<String>?

    init() {}

    /// 조기 필터 판정 — 메시지 생성 전에 호출한다.
    func allows(level: TraceLevel, category: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard level >= minimumLevel else { return false }
        guard let enabledCategories else { return true }
        return enabledCategories.contains(category)
    }

    /// 런타임 설정이 바뀔 때 갱신한다.
    func update(minimumLevel: TraceLevel, enabledCategories: Set<String>?) {
        lock.lock()
        defer { lock.unlock() }

        self.minimumLevel = minimumLevel
        self.enabledCategories = enabledCategories
    }

    /// 현재 최소 레벨
    var currentMinimumLevel: TraceLevel {
        lock.lock()
        defer { lock.unlock() }
        return minimumLevel
    }

    /// 초기 상태로 되돌린다 — 테스트 격리용
    func reset() {
        update(minimumLevel: .verbose, enabledCategories: nil)
    }
}
