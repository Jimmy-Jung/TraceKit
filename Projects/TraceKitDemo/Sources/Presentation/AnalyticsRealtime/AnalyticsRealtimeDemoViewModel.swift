// AnalyticsRealtimeDemoViewModel.swift
// TraceKitDemo
//
// Created by jimmy on 2026-01-22.

import Foundation
import TraceKit

/// Analytics Realtime 데모의 이벤트 전송 이력
struct AnalyticsEventRecord: Identifiable {
    let id = UUID()
    let timestamp: Date
    let eventName: String
    let level: TraceLevel
    let category: String
    let message: String
    
    var timeString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: timestamp)
    }
}

/// Analytics Realtime Demo ViewModel
///
/// Firebase Analytics Realtime에서 즉시 확인 가능한 이벤트를 전송합니다.
/// trace_error, trace_fatal 이벤트를 실시간으로 생성하여
/// Firebase Console에서 1~2초 내 확인할 수 있습니다.
@MainActor
final class AnalyticsRealtimeDemoViewModel: ObservableObject {
    @Published var eventHistory: [AnalyticsEventRecord] = []
    @Published var userId: String = ""
    @Published var userPlan: String = ""
    @Published var isApplyingContext: Bool = false
    @Published var lastAppliedUserId: String?
    @Published var lastAppliedPlan: String?
    
    /// 네트워크 에러 시나리오 전송
    func sendNetworkError() {
        let message = "API timeout after 30 seconds"
        
        TraceLog.error(
            message,
            category: "Network",
            metadata: [
                "endpoint": .string("/api/v1/users/profile"),
                "method": .string("GET"),
                "timeout": .double(30.0),
                "retryCount": .int(3),
            ]
        )
        
        addEventToHistory(
            eventName: "trace_error",
            level: .error,
            category: "Network",
            message: message
        )
    }
    
    /// 결제 실패 시나리오 전송
    func sendPaymentFailure() {
        let message = "Payment gateway connection failed"
        
        TraceLog.error(
            message,
            category: "Payment",
            metadata: [
                "orderId": .string("ORD-2026-001234"),
                "amount": .int(59800),
                "paymentMethod": .string("card"),
                "errorCode": .string("GATEWAY_TIMEOUT"),
            ]
        )
        
        addEventToHistory(
            eventName: "trace_error",
            level: .error,
            category: "Payment",
            message: message
        )
    }
    
    /// 크래시 발생 시나리오 전송
    func sendFatalCrash() {
        let message = "Database connection lost"
        
        TraceLog.fatal(
            message,
            category: "Database",
            metadata: [
                "connectionPool": .string("main"),
                "activeConnections": .int(0),
                "lastHeartbeat": .double(Date().timeIntervalSince1970 - 120),
            ]
        )
        
        addEventToHistory(
            eventName: "trace_fatal",
            level: .fatal,
            category: "Database",
            message: message
        )
    }
    
    /// 사용자 로그아웃 에러 시나리오 전송
    func sendLogoutError() {
        let message = "Token invalidation failed"
        
        TraceLog.error(
            message,
            category: "Auth",
            metadata: [
                "tokenType": .string("refresh_token"),
                "reason": .string("server_unreachable"),
                "willRetry": .bool(true),
            ]
        )
        
        addEventToHistory(
            eventName: "trace_error",
            level: .error,
            category: "Auth",
            message: message
        )
    }
    
    /// User Context 적용
    func applyUserContext() async {
        guard !userId.isEmpty || !userPlan.isEmpty else {
            return
        }
        
        isApplyingContext = true
        defer { isApplyingContext = false }
        
        // 사용자 컨텍스트는 전용 시멘틱 채널로 변경 시점에만 1회 동기화한다 (M-3).
        // 로그마다 provider를 갈아끼우던 방식은 제거됐다.
        var attributes: [String: TraceMetadataValue] = [:]
        if !userPlan.isEmpty {
            attributes["plan"] = .string(userPlan)
            lastAppliedPlan = userPlan
        }

        let resolvedUserId = userId.isEmpty ? nil : userId
        if let resolvedUserId {
            lastAppliedUserId = resolvedUserId
        }
        await TraceKit.setUser(id: resolvedUserId, attributes: attributes)

        // 설정 확인용 로그
        TraceLog.info(
            "User Context updated",
            category: "Analytics",
            metadata: [
                "userId": .string(userId),
                "plan": .string(userPlan),
            ]
        )
    }
    
    /// 이벤트 히스토리에 추가
    private func addEventToHistory(
        eventName: String,
        level: TraceLevel,
        category: String,
        message: String
    ) {
        let record = AnalyticsEventRecord(
            timestamp: Date(),
            eventName: eventName,
            level: level,
            category: category,
            message: message
        )
        
        eventHistory.insert(record, at: 0)
        
        // 최대 20개까지만 유지
        if eventHistory.count > 20 {
            eventHistory = Array(eventHistory.prefix(20))
        }
    }
    
    /// 히스토리 초기화
    func clearHistory() {
        eventHistory.removeAll()
    }
}
