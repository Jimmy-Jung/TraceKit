// DestinationPolicy.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 목적지·채널 단위 전달 정책
///
/// 벤더마다 과금 축이 다르므로 샘플링·레이트리밋을 전역이 아닌 목적지 단위로 겁니다(M-7).
///
/// | 과금 축 | 대상 | 정책 |
/// |---|---|---|
/// | 이벤트 수 | Sentry, Bugsnag | `sampleRate` 하향 + `rateLimit` |
/// | ingest GB | New Relic | `minimumLevel` 상향 + `sampleRate` |
/// | 무료 고정 | Crashlytics, 파일, 콘솔 | `sampleRate 1.0` |
public struct DestinationPolicy: Sendable, Equatable {
    /// 이 목적지가 받을 최소 레벨. nil이면 레벨 제한 없음
    public var minimumLevel: TraceLevel?

    /// 샘플링 비율 (0.0 ~ 1.0)
    ///
    /// - Note: 값을 clamp하지 않습니다. 원격 설정이 보낸 범위 밖 값을
    ///   ``isValid``로 **거부**해야 하므로 원본을 그대로 보존합니다(DoD 10).
    public var sampleRate: Double

    /// 단위 시간당 전달 상한. 크래시 루프 때 할당량 급소진을 막습니다.
    public var rateLimit: RateLimit?

    public init(
        minimumLevel: TraceLevel? = nil,
        sampleRate: Double = 1.0,
        rateLimit: RateLimit? = nil
    ) {
        self.minimumLevel = minimumLevel
        self.sampleRate = sampleRate
        self.rateLimit = rateLimit
    }

    /// 전량 전달 (무료 고정 과금 목적지용)
    public static let unrestricted = DestinationPolicy()

    /// 유효한 값인지 검사 — 원격 설정 검증용
    public var isValid: Bool {
        guard (0.0 ... 1.0).contains(sampleRate) else { return false }
        guard let rateLimit else { return true }
        return rateLimit.isValid
    }
}

// MARK: - RateLimit

/// 단위 시간당 전달 상한 (고정 윈도우 카운터)
///
/// 첫 전달 시각부터 `interval`이 지나면 카운터가 통째로 리셋됩니다.
/// 윈도우 경계에 걸치면 짧은 구간에 최대 `2 × maxCount`까지 통과할 수 있습니다 —
/// 크래시 루프 억제 목적에는 충분하나 정밀한 유량 제어가 아닙니다.
// ponytail: 고정 윈도우. 경계 버스트가 실측으로 문제 되면 토큰 버킷으로 교체.
public struct RateLimit: Sendable, Equatable {
    /// `interval` 동안 허용할 최대 건수
    public let maxCount: Int

    /// 기준 시간 (초)
    public let interval: TimeInterval

    public init(maxCount: Int, interval: TimeInterval) {
        self.maxCount = maxCount
        self.interval = interval
    }

    /// 유효한 값인지 검사 — 원격 설정 검증용
    public var isValid: Bool {
        maxCount > 0 && interval > 0
    }

    public static func perSecond(_ count: Int) -> RateLimit {
        RateLimit(maxCount: count, interval: 1)
    }

    public static func perMinute(_ count: Int) -> RateLimit {
        RateLimit(maxCount: count, interval: 60)
    }

    public static func perHour(_ count: Int) -> RateLimit {
        RateLimit(maxCount: count, interval: 3600)
    }
}

// MARK: - TraceLogBufferingPolicy

/// 로그 채널 전용 버퍼링 정책
///
/// 에러·이벤트·스팬은 정제 후 즉시 ordered delivery하고 벤더 SDK의 자체 batching에 맡깁니다.
/// TraceKit이 직접 I/O를 소유하는 파일 로그처럼 필요한 경우에만 bounded buffer를 씁니다(M-8).
///
/// - Note: 문서 §4.5 초안은 `flushEvery: Duration`이었으나 `Duration`은 iOS 16+입니다.
///   패키지 최소 배포 타깃이 iOS 15라 `TimeInterval`을 사용합니다.
public enum TraceLogBufferingPolicy: Sendable, Equatable {
    /// 버퍼 없이 즉시 전달
    case immediate

    /// 최대 `maxCount`건 또는 `flushEvery`초마다 전달
    case bounded(maxCount: Int, flushEvery: TimeInterval)

    /// 유효한 값인지 검사 — 원격 설정 검증용
    public var isValid: Bool {
        switch self {
        case .immediate:
            return true
        case let .bounded(maxCount, flushEvery):
            return maxCount > 0 && flushEvery >= 0
        }
    }
}
