// ScreenTracking+SwiftUI.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import SwiftUI
import TraceKit

#if canImport(UIKit)
    import UIKit
#endif

// MARK: - traceContextID 환경 값

/// scene/session 범위 식별자를 뷰 트리로 전파하는 커스텀 환경 값
///
/// `@Environment(\.traceContextID)`는 SwiftUI 내장 값이 아니라 이 레퍼런스가 정의한다.
/// SwiftUI 뷰는 `UIWindowScene`에 직접 접근할 수 없으므로 루트에서 UIKit 브리지로
/// scene 식별자를 1회 획득해 하위로 내려보낸다 — 매 뷰에 contextID를 파라미터로
/// 넘기는 보일러플레이트를 없애는 것이 목적이다.
///
/// - Note: Swift 5.9 호환 유지 규칙(§4.7)에 따라 `@Entry` 매크로(Xcode 16+) 대신
///   `EnvironmentKey` 방식을 쓴다.
private struct TraceContextIDKey: EnvironmentKey {
    /// 주입 전 첫 프레임과 Xcode 프리뷰에서는 nil이다.
    static let defaultValue: TraceContextID? = nil
}

public extension EnvironmentValues {
    var traceContextID: TraceContextID? {
        get { self[TraceContextIDKey.self] }
        set { self[TraceContextIDKey.self] = newValue }
    }
}

// MARK: - scene 식별자 브리지

#if canImport(UIKit)

    /// `didMoveToWindow` 시점에 소속 `UIWindowScene`을 알려주는 프로브 뷰
    final class SceneProbeView: UIView {
        private let onResolve: (UIWindowScene) -> Void

        init(onResolve: @escaping (UIWindowScene) -> Void) {
            self.onResolve = onResolve
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            onResolve(scene)
        }
    }

    private struct WindowSceneReader: UIViewRepresentable {
        let onResolve: (UIWindowScene) -> Void

        func makeUIView(context _: Context) -> SceneProbeView {
            SceneProbeView(onResolve: onResolve)
        }

        func updateUIView(_: SceneProbeView, context _: Context) {}
    }

#endif

/// 루트에 한 번 감싸면 하위 전 뷰가 `@Environment(\.traceContextID)`로 scene ID를 읽는다.
///
/// `WindowGroup`이 scene마다 뷰 트리를 새로 만들므로 scene별로 다른
/// `persistentIdentifier`가 주입된다 — iPad multi-window 격리가 성립하는 지점이다(R-6).
///
/// ```swift
/// WindowGroup {
///     TraceContextScope {
///         RootView()
///     }
/// }
/// ```
public struct TraceContextScope<Content: View>: View {
    @State private var contextID: TraceContextID?

    private let content: () -> Content

    public init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    public var body: some View {
        content()
            .environment(\.traceContextID, contextID)
        #if canImport(UIKit)
            .background(
                WindowSceneReader { scene in
                    let resolved = TraceContextID(scene.session.persistentIdentifier)
                    guard contextID != resolved else { return }
                    contextID = resolved
                }
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            )
        #endif
    }
}

// MARK: - scene 수명주기 배선

#if canImport(UIKit)

    /// scene 종료 시 화면 컨텍스트 저장소를 정리하는 배선 (리뷰 M4)
    ///
    /// 배선하지 않으면 iPad multi-window·Stage Manager 장기 사용에서
    /// 컨텍스트 저장소가 무한 성장한다. 앱 초기화에서 1회 호출한다.
    public enum TraceScreenContextLifecycle {
        @MainActor private static var observer: NSObjectProtocol?

        /// `UIScene.didDisconnectNotification` 구독을 시작한다. 중복 호출은 무시된다.
        @MainActor
        public static func startObservingSceneDisconnects() {
            guard observer == nil else { return }

            observer = NotificationCenter.default.addObserver(
                forName: UIScene.didDisconnectNotification,
                object: nil,
                queue: .main
            ) { notification in
                guard let scene = notification.object as? UIScene else { return }
                let contextID = TraceContextID(scene.session.persistentIdentifier)
                Task { await TraceKit.removeScreenContext(for: contextID) }
            }
        }

        /// 구독을 해제한다.
        @MainActor
        public static func stopObserving() {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
            }
            observer = nil
        }
    }

#endif

// MARK: - trackScreen modifier

private struct TrackScreenModifier: ViewModifier {
    let name: String
    let contextID: TraceContextID?
    let screenClass: String?
    let isSensitive: Bool
    let properties: [String: TraceMetadataValue]

    func body(content: Content) -> some View {
        content.task(id: contextID?.rawValue) {
            // TraceContextScope가 첫 프레임 이후 UIWindowScene을 해석하므로
            // nil 상태에서는 보고하지 않아 동일 화면이 두 번 집계되는 것을 막는다.
            guard let contextID else { return }

            await TraceKit.trackScreen(
                name,
                contextID: contextID,
                screenClass: screenClass,
                isSensitive: isSensitive,
                properties: properties
            )
        }
    }
}

public extension View {
    /// 화면 진입을 TraceKit 화면 채널로 보고한다.
    ///
    /// `contextID`가 nil이면 scene 식별자가 주입될 때까지 보고를 보류한다.
    ///
    /// - Parameters:
    ///   - name: 논리적 화면 이름 (예: `"Cart"`)
    ///   - contextID: scene 범위 식별자. 보통 `@Environment(\.traceContextID)` 값
    ///   - screenClass: GA `screen_class` 대응 값
    ///   - isSensitive: 민감 화면 힌트. 실제 view 마스킹 보장이 아니다
    ///   - properties: 추가 파라미터
    func trackScreen(
        _ name: String,
        contextID: TraceContextID?,
        screenClass: String? = nil,
        isSensitive: Bool = false,
        properties: [String: TraceMetadataValue] = [:]
    ) -> some View {
        modifier(TrackScreenModifier(
            name: name,
            contextID: contextID,
            screenClass: screenClass,
            isSensitive: isSensitive,
            properties: properties
        ))
    }
}

// MARK: - 이벤트 명명 규약 헬퍼

/// 인터랙션 이벤트 명명 규약을 타입으로 강제한다.
///
/// 버튼·탭은 어떤 벤더도 예약 시멘틱으로 취급하지 않으므로 별도 타입 없이
/// `TraceEvent` + 명명 규약으로 일관성을 지킨다(ADAPTER_GUIDE.md §4).
///
/// | 항목 | 규칙 |
/// |---|---|
/// | 이벤트 이름 | `snake_case`, `<대상>_<동작>` |
/// | 공통 파라미터 | `screen`(자동 주입) · `element_id` · `element_type` |
public struct AnalyticsEvent: Sendable {
    /// UI 요소 종류
    public enum ElementType: String, Sendable {
        case button
        case cell
        case link
        case toggle
        case tab
    }

    public let name: String
    public let properties: [String: TraceMetadataValue]

    private init(name: String, properties: [String: TraceMetadataValue]) {
        self.name = name
        self.properties = properties
    }

    /// 탭 이벤트 — `<elementID>_tap`
    public static func tap(
        elementID: String,
        elementType: ElementType = .button,
        extra: [String: TraceMetadataValue] = [:]
    ) -> AnalyticsEvent {
        var properties = extra
        properties["element_id"] = .string(elementID)
        properties["element_type"] = .string(elementType.rawValue)
        // "screen"은 코어가 같은 contextID의 현재 화면으로 자동 주입한다.
        return AnalyticsEvent(name: "\(elementID)_tap", properties: properties)
    }

    /// 비즈니스 이벤트 — 이름을 직접 지정한다.
    public static func custom(
        _ name: String,
        properties: [String: TraceMetadataValue] = [:]
    ) -> AnalyticsEvent {
        AnalyticsEvent(name: name, properties: properties)
    }

    /// 규약을 지킨 이름으로 전송한다.
    public func send(contextID: TraceContextID?) async {
        await TraceKit.track(name, contextID: contextID, properties: properties)
    }
}
