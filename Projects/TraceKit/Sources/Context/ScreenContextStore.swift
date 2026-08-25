// ScreenContextStore.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// scene/session 범위로 격리된 화면 컨텍스트 저장소
///
/// 전역 `currentScreen`/`previousScreen`은 iPad multi-window에서 서로 다른 scene의
/// 상태를 섞으므로 금지합니다(R-6). scene A가 `Cart → Checkout`으로 이동하는 동안
/// scene B가 `Search`에 진입해도 scene A의 에러에는 `Checkout`만 첨부됩니다.
///
/// UI 문맥이 없는 백그라운드 작업은 `contextID: nil`을 전달하며,
/// 이 경우 화면을 임의로 추론하지 않습니다.
actor ScreenContextStore {
    private var currentScreens: [TraceContextID: String] = [:]

    /// 해당 scene의 현재 화면. contextID가 nil이면 화면을 추론하지 않는다.
    func currentScreen(for contextID: TraceContextID?) -> String? {
        guard let contextID else { return nil }
        return currentScreens[contextID]
    }

    /// 해당 scene의 현재 화면을 갱신하고 직전 화면을 반환한다.
    @discardableResult
    func setCurrentScreen(_ name: String, for contextID: TraceContextID?) -> String? {
        guard let contextID else { return nil }
        let previous = currentScreens[contextID]
        currentScreens[contextID] = name
        return previous
    }

    /// scene 종료 시 정리
    func removeContext(_ contextID: TraceContextID) {
        currentScreens.removeValue(forKey: contextID)
    }

    /// 추적 중인 scene 수
    var trackedContextCount: Int { currentScreens.count }
}
