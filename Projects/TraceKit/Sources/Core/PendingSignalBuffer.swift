// PendingSignalBuffer.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// `buildAsShared()` 이전에 들어온 호출을 보관했다가 순서대로 재생하는 버퍼
///
/// 미초기화 상태에서 destination 0개짜리 인스턴스를 무음으로 만들어 로그를
/// 버리던 문제를 없앱니다(H-3). 앱 익스텐션·라이브러리 내부처럼 `isConfigured`
/// 게이트를 쓸 수 없는 소비자를 위한 코어 차원의 해법입니다.
///
/// 화면·사용자 컨텍스트는 **원본 호출**을 그대로 보관합니다.
/// `previousScreen` 계산 등 파생 값이 재생 시점 기준으로 정확해야 하기 때문입니다.
actor PendingSignalBuffer {
    /// 재생할 원본 호출
    enum Operation: Sendable {
        case log(TraceMessage)
        case error(TraceError)
        case event(name: String, contextID: TraceContextID?, properties: [String: TraceMetadataValue])
        case screenView(
            name: String,
            contextID: TraceContextID?,
            screenClass: String?,
            isSensitive: Bool,
            properties: [String: TraceMetadataValue]
        )
        case userContext(id: String?, attributes: [String: TraceMetadataValue])
        case diagnostic(TraceDiagnostic)
    }

    /// 무한 성장을 막는 상한. 초과분은 가장 오래된 항목부터 버린다.
    private let capacity: Int

    private var operations: [Operation] = []

    /// 상한 초과로 버린 건수
    private(set) var droppedCount = 0

    init(capacity: Int = 500) {
        self.capacity = max(capacity, 1)
    }

    func append(_ operation: Operation) {
        operations.append(operation)

        guard operations.count > capacity else { return }
        let overflow = operations.count - capacity
        operations.removeFirst(overflow)
        droppedCount += overflow
    }

    /// 보관 중인 호출을 순서대로 꺼내고 버퍼를 비운다.
    func drain() -> (operations: [Operation], droppedCount: Int) {
        let result = (operations, droppedCount)
        operations.removeAll()
        droppedCount = 0
        return result
    }

    /// 대기 중인 호출 수
    var count: Int { operations.count }
}
