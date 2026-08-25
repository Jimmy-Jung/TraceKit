// InMemoryTraceDestination.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import TraceKit

/// 데모 앱 로그 뷰어용 인메모리 목적지
///
/// 지원 채널: 로그. 레벨 필터는 `DestinationPolicy`가 담당한다.
actor InMemoryTraceDestination: TraceLogDestination {
    nonisolated let identifier = "in-memory"

    private let stream: TraceStream

    init(stream: TraceStream) {
        self.stream = stream
    }

    func log(_ message: TraceMessage) async {
        await MainActor.run {
            stream.append(message)
        }
    }

    /// 메모리 저장이라 별도 flush가 없다.
    func flush() async {}
}
