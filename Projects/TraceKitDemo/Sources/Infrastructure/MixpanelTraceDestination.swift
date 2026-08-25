// MixpanelTraceDestination.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Mixpanel
import TraceKit

protocol MixpanelClient: Sendable {
    func currentUserID() async -> String?
    func track(event: String, properties: [String: TraceMetadataValue]) async
    func identify(distinctID: String) async
    func setUserProperties(_ properties: [String: TraceMetadataValue]) async
    func unsetUserProperties(_ keys: Set<String>) async
    func reset() async
}

actor MixpanelSDKClient: MixpanelClient {
    func currentUserID() -> String? {
        Mixpanel.mainInstance().userId
    }

    func track(event: String, properties: [String: TraceMetadataValue]) {
        Mixpanel.mainInstance().track(event: event, properties: Self.mixpanelProperties(from: properties))
    }

    func identify(distinctID: String) {
        Mixpanel.mainInstance().identify(distinctId: distinctID)
    }

    func setUserProperties(_ properties: [String: TraceMetadataValue]) {
        guard !properties.isEmpty else { return }
        Mixpanel.mainInstance().people.set(properties: Self.mixpanelProperties(from: properties))
    }

    func unsetUserProperties(_ keys: Set<String>) {
        guard !keys.isEmpty else { return }
        Mixpanel.mainInstance().people.unset(properties: keys.sorted())
    }

    func reset() {
        Mixpanel.mainInstance().reset()
    }

    nonisolated static func mixpanelProperties(
        from properties: [String: TraceMetadataValue]
    ) -> Properties {
        properties.reduce(into: Properties()) { result, element in
            guard let value = mixpanelValue(from: element.value) else {
                fputs("⚠️ [Mixpanel] 유효하지 않은 프로퍼티 '\(element.key)'를 전송하지 않습니다\n", stderr)
                return
            }
            result[element.key] = value
        }
    }

    private nonisolated static func mixpanelValue(from value: TraceMetadataValue) -> MixpanelType? {
        switch value {
        case let .string(value): return value
        case let .int(value): return value
        case let .double(value): return value.isFinite ? value : nil
        case let .bool(value): return value
        case let .array(values):
            var result: [MixpanelType] = []
            for value in values {
                guard let value = mixpanelValue(from: value) else { return nil }
                result.append(value)
            }
            return result
        case let .dictionary(values):
            var result: [String: MixpanelType] = [:]
            for (key, value) in values {
                guard let value = mixpanelValue(from: value) else { return nil }
                result[key] = value
            }
            return result
        case .null: return NSNull()
        }
    }
}

/// Mixpanel 제품 분석 레퍼런스 어댑터
///
/// 지원 채널은 분석(이벤트·화면)과 사용자 컨텍스트뿐이다. 화면은 Mixpanel 관례인
/// `Screen Viewed` 이벤트와 `Screen Name` 프로퍼티로 매핑한다.
actor MixpanelTraceDestination:
    TraceAnalyticsDestination,
    TraceUserContextDestination
{
    nonisolated let identifier = "mixpanel.analytics"

    private let client: any MixpanelClient
    private let allowedUserPropertyKeys: Set<String>
    private var identifiedUserID: String?
    private var didRestoreIdentity = false

    init(
        client: any MixpanelClient = MixpanelSDKClient(),
        allowedUserPropertyKeys: Set<String> = []
    ) {
        self.client = client
        self.allowedUserPropertyKeys = allowedUserPropertyKeys
    }

    func track(_ event: TraceEvent) async {
        if !didRestoreIdentity {
            await synchronizeIdentity(with: nil)
        }
        await client.track(event: event.name, properties: event.properties)
    }

    func track(_ screen: TraceScreenView) async {
        if !didRestoreIdentity {
            await synchronizeIdentity(with: nil)
        }

        var properties = screen.properties
        properties["Screen Name"] = .string(screen.name)
        if let screenClass = screen.screenClass {
            properties["Screen Class"] = .string(screenClass)
        }
        if let previousScreen = screen.previousScreen {
            properties["Previous Screen"] = .string(previousScreen)
        }

        await client.track(event: "Screen Viewed", properties: properties)
    }

    func setUserContext(_ context: UserContext?) async {
        let candidateUserID = context?.userId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let userID = candidateUserID.flatMap { isUsableUserID($0) ? $0 : nil }
        await synchronizeIdentity(with: userID)
        guard userID != nil else { return }

        let attributes = (context?.customAttributes ?? [:]).filter {
            allowedUserPropertyKeys.contains($0.key)
        }
        let currentKeys = Set(attributes.keys)
        let staleKeys = allowedUserPropertyKeys.subtracting(currentKeys)
        if !staleKeys.isEmpty {
            await client.unsetUserProperties(staleKeys)
        }
        if !attributes.isEmpty {
            await client.setUserProperties(attributes)
        }
    }

    private func synchronizeIdentity(with userID: String?) async {
        if !didRestoreIdentity {
            identifiedUserID = await client.currentUserID()
            didRestoreIdentity = true
        }

        guard let userID else {
            if identifiedUserID != nil {
                await client.reset()
                identifiedUserID = nil
            }
            return
        }

        if let identifiedUserID, identifiedUserID != userID {
            await client.reset()
            self.identifiedUserID = nil
        }

        if identifiedUserID != userID {
            await client.identify(distinctID: userID)
            identifiedUserID = userID
        }
    }

    private func isUsableUserID(_ userID: String) -> Bool {
        guard !userID.isEmpty else { return false }
        return userID.range(
            of: #"\[[A-Z0-9_]+_REDACTED\]"#,
            options: .regularExpression
        ) == nil
    }
}
