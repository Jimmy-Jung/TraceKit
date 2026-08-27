// ScreenTracking+UIKit.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-26.

#if canImport(UIKit)

    import TraceKit
    import UIKit

    // MARK: - 화면 보고 페이로드

    /// 화면 1건의 고정 필드
    ///
    /// `Task` 안으로 넘길 값을 하나로 묶어 ``ScreenTracker`` 캡처를 피한다.
    private struct ScreenReport: Sendable {
        let name: String
        let screenClass: String?
        let isSensitive: Bool
        let properties: [String: TraceMetadataValue]

        func send(contextID: TraceContextID) async {
            await TraceKit.trackScreen(
                name,
                contextID: contextID,
                screenClass: screenClass,
                isSensitive: isSensitive,
                properties: properties
            )
        }
    }

    // MARK: - 화면 보고 상태 기계

    /// 화면 1개의 보고 규칙을 담는 상태 기계
    ///
    /// SwiftUI `trackScreen(_:contextID:)` modifier와 **같은 규칙**을 UIKit에서 재현한다.
    ///
    /// | 규칙 | 이유 |
    /// |---|---|
    /// | `contextID`가 nil이면 보고 보류 | scene 해석 전에 보내면 화면이 두 번 집계된다 |
    /// | 한 번 보이는 동안 1회만 보고 | contextID가 늦게 주입돼도 중복 전송하지 않는다 |
    /// | 다시 보이면 다시 보고 | push 후 pop 복귀도 화면 진입이다 |
    /// | `contextID`가 실제로 바뀌면 다시 보고 | scene이 교체된 것이므로 새 여정이다 |
    ///
    /// 보통 직접 만들지 않는다 —
    /// ``UIKit/UIViewController/trackScreen(_:contextID:screenClass:isSensitive:properties:)``가 설치한다.
    @MainActor
    public final class ScreenTracker {
        private let report: ScreenReport

        /// 직전에 띄운 보고 Task
        ///
        /// 보고는 `Task`로 나가므로 호출 직후에는 아직 전송되지 않았다.
        /// 다음 보고를 이 Task에 이어 붙여 **전송 순서를 화면 전환 순서와 일치**시키고,
        /// 테스트는 이 값을 await해서 전송 완료를 결정적으로 기다린다.
        private(set) var pendingReport: Task<Void, Never>?

        private var contextID: TraceContextID?
        private var isVisible = false
        private var appearanceGeneration = 0
        private var reportedGeneration: Int?

        init(
            name: String,
            contextID: TraceContextID?,
            screenClass: String?,
            isSensitive: Bool,
            properties: [String: TraceMetadataValue]
        ) {
            report = ScreenReport(
                name: name,
                screenClass: screenClass,
                isSensitive: isSensitive,
                properties: properties
            )
            self.contextID = contextID
        }

        /// scene 식별자가 뒤늦게 주입되거나 교체될 때 호출한다. 같은 값이면 아무 일도 하지 않는다.
        public func update(contextID: TraceContextID?) {
            guard self.contextID != contextID else { return }
            self.contextID = contextID
            // scene이 바뀌면 같은 appearance라도 새 여정이므로 보고 이력을 비운다.
            reportedGeneration = nil
            reportIfNeeded()
        }

        /// 화면이 보이기 시작했음을 알린다.
        ///
        /// ``ScreenTrackingProbe``가 자동 호출한다.
        /// `shouldAutomaticallyForwardAppearanceMethods`를 끈 커스텀 컨테이너에서만 직접 부른다.
        public func viewDidAppear() {
            isVisible = true
            appearanceGeneration += 1
            reportIfNeeded()
        }

        /// 화면이 사라졌음을 알린다.
        public func viewDidDisappear() {
            isVisible = false
        }

        private func reportIfNeeded() {
            guard isVisible,
                  let contextID,
                  reportedGeneration != appearanceGeneration
            else {
                return
            }

            reportedGeneration = appearanceGeneration
            let report = report
            let previous = pendingReport
            pendingReport = Task {
                await previous?.value
                await report.send(contextID: contextID)
            }
        }
    }

    // MARK: - appearance 프로브

    /// 호스트 VC의 appearance 콜백을 대신 받아 ``ScreenTracker``로 넘기는 자식 VC
    ///
    /// UIKit은 `shouldAutomaticallyForwardAppearanceMethods`가 `true`(기본값)인 컨테이너에서
    /// 자식 VC에 `viewDidAppear(_:)`·`viewDidDisappear(_:)`를 자동 전달한다.
    /// 이 성질을 이용해 호스트 VC의 override를 0개로 만든다 —
    /// SwiftUI 쪽 ``SceneProbeView``와 같은 전략이다.
    @MainActor
    final class ScreenTrackingProbe: UIViewController {
        let tracker: ScreenTracker

        init(tracker: ScreenTracker) {
            self.tracker = tracker
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func loadView() {
            let probeView = UIView(frame: .zero)
            probeView.isUserInteractionEnabled = false
            probeView.accessibilityElementsHidden = true
            view = probeView
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            tracker.viewDidAppear()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            tracker.viewDidDisappear()
        }
    }

    // MARK: - trackScreen 설치

    public extension UIViewController {
        /// 이 VC에 설치된 화면 트래커. 설치 전이면 nil이다.
        var screenTracker: ScreenTracker? {
            children.lazy.compactMap { ($0 as? ScreenTrackingProbe)?.tracker }.first
        }

        /// 화면 진입을 TraceKit 화면 채널로 보고한다. `viewDidLoad`에서 1회 호출한다.
        ///
        /// 호스트 VC에 `viewDidAppear`·`viewDidDisappear` override가 필요 없다.
        /// 같은 VC에서 다시 호출하면 프로브를 새로 만들지 않고 `contextID`만 갱신한다.
        ///
        /// `contextID`가 nil이면 scene 식별자가 주입될 때까지 보고를 보류한다 —
        /// SwiftUI modifier와 같은 규칙이다.
        ///
        /// ```swift
        /// override func viewDidLoad() {
        ///     super.viewDidLoad()
        ///     trackScreen(
        ///         "Cart",
        ///         contextID: model.contextID,
        ///         screenClass: "CartViewController"
        ///     )
        /// }
        /// ```
        ///
        /// - Parameters:
        ///   - name: 논리적 화면 이름 (예: `"Cart"`)
        ///   - contextID: scene 범위 식별자
        ///   - screenClass: GA `screen_class` 대응 값
        ///   - isSensitive: 민감 화면 힌트. 실제 view 마스킹 보장이 아니다
        ///   - properties: 추가 파라미터
        /// - Returns: 새로 설치되거나 이미 존재하던 트래커
        @discardableResult
        func trackScreen(
            _ name: String,
            contextID: TraceContextID?,
            screenClass: String? = nil,
            isSensitive: Bool = false,
            properties: [String: TraceMetadataValue] = [:]
        ) -> ScreenTracker {
            if let existing = screenTracker {
                existing.update(contextID: contextID)
                return existing
            }

            let tracker = ScreenTracker(
                name: name,
                contextID: contextID,
                screenClass: screenClass,
                isSensitive: isSensitive,
                properties: properties
            )
            let probe = ScreenTrackingProbe(tracker: tracker)

            addChild(probe)
            view.addSubview(probe.view)
            probe.didMove(toParent: self)

            return tracker
        }

        /// 자신과 하위 VC 전체의 트래커에 scene 식별자를 전파한다.
        ///
        /// SwiftUI `@Environment(\.traceContextID)`가 하던 일을 UIKit 트리에서 대신한다.
        /// `updateUIViewController(_:context:)`에서 루트 컨테이너에 1회 호출하면
        /// 화면마다 전파 코드를 쓰지 않아도 된다.
        func updateTrackedScreenContextID(_ contextID: TraceContextID?) {
            screenTracker?.update(contextID: contextID)

            for child in children {
                child.updateTrackedScreenContextID(contextID)
            }
            presentedViewController?.updateTrackedScreenContextID(contextID)
        }
    }

#endif
