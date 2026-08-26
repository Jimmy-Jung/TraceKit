// UIKitDemoViewController.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-26.

import SwiftUI
import TraceKit
import UIKit

struct UIKitDemoView: UIViewControllerRepresentable {
    @SwiftUI.Environment(\.traceContextID) private var contextID: TraceContextID?

    let onShowTimeline: () -> Void

    init(onShowTimeline: @escaping () -> Void) {
        self.onShowTimeline = onShowTimeline
    }

    func makeUIViewController(context _: Context) -> UINavigationController {
        let model = UIKitDemoModel(contextID: contextID)
        let rootViewController = UIKitDemoViewController(
            model: model,
            onShowTimeline: onShowTimeline
        )
        let navigationController = UINavigationController(
            rootViewController: rootViewController
        )
        navigationController.navigationBar.prefersLargeTitles = true
        return navigationController
    }

    func updateUIViewController(
        _ navigationController: UINavigationController,
        context _: Context
    ) {
        guard let rootViewController = navigationController.viewControllers.first
            as? UIKitDemoViewController
        else {
            return
        }
        rootViewController.update(
            contextID: contextID,
            onShowTimeline: onShowTimeline
        )
        (navigationController.topViewController as? UIKitDemoDetailViewController)?
            .contextDidUpdate()
    }
}

@MainActor
final class UIKitDemoViewController: UIViewController, UITextFieldDelegate {
    let realCrashButton: UIButton

    private let model: UIKitDemoModel
    private var onShowTimeline: () -> Void
    private var isVisible = false
    private var appearanceGeneration = 0
    private var recordedAppearanceGeneration: Int?

    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let contentStack = UIStackView()
    private let inputField = UITextField()
    private let submitButton = UIButton(type: .system)
    private let simulationButton = UIButton(type: .system)
    private let crashArmSwitch = UISwitch()
    private let statusLabel = UILabel()

    init(
        model: UIKitDemoModel,
        onShowTimeline: @escaping () -> Void
    ) {
        self.model = model
        self.onShowTimeline = onShowTimeline
        realCrashButton = UIButton(type: .system)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureNavigation()
        configureHierarchy()
        configureConstraints()
        updateInputState()
        updateCrashState()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        appearanceGeneration += 1
        recordCurrentAppearanceIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isVisible = false
    }

    func update(
        contextID: TraceContextID?,
        onShowTimeline: @escaping () -> Void
    ) {
        model.update(contextID: contextID)
        self.onShowTimeline = onShowTimeline
        recordCurrentAppearanceIfNeeded()
    }

    func requestTimeline() async {
        await model.recordTimelineRequest()
        onShowTimeline()
    }

    private func configureNavigation() {
        title = "UIKit 데모"
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "타임라인",
            primaryAction: UIAction { [weak self] _ in
                Task { await self?.requestTimeline() }
            }
        )
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "uikit-demo-timeline"
    }

    private func configureHierarchy() {
        view.backgroundColor = .systemGroupedBackground
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive

        contentStack.axis = .vertical
        contentStack.spacing = 16

        let headerLabel = makeLabel(
            "UIKit 상호작용을 TraceKit Timeline과 외부 콘솔에서 비교합니다.",
            style: .preferredFont(forTextStyle: .body),
            color: .secondaryLabel
        )

        configureInputControls()
        let inputSection = makeSection(
            title: "사용자 입력",
            description: "입력 원문은 보내지 않고 글자 수만 기록합니다.",
            controls: [inputField, submitButton]
        )

        let navigationButton = makeButton(
            title: "UIKit 상세 화면 Push",
            systemImage: "arrow.right.circle",
            identifier: "uikit-demo-navigation"
        ) { [weak self] in
            self?.showDetail()
        }
        let navigationSection = makeSection(
            title: "Navigation",
            description: "UINavigationController 화면 여정과 Previous Screen을 기록합니다.",
            controls: [navigationButton]
        )

        let alertButton = makeButton(
            title: "UIAlertController 표시",
            systemImage: "exclamationmark.bubble",
            identifier: "uikit-demo-alert"
        ) { [weak self] in
            self?.showDemoAlert()
        }
        let alertSection = makeSection(
            title: "Alert",
            description: "표시와 confirm/cancel 응답을 각각 제품 이벤트로 기록합니다.",
            controls: [alertButton]
        )

        let errorButton = makeButton(
            title: "Typed Error 생성",
            systemImage: "exclamationmark.triangle",
            identifier: "uikit-demo-error"
        ) { [weak self] in
            self?.generateError()
        }
        let errorSection = makeSection(
            title: "Error",
            description: "직전 breadcrumb 뒤에 non-fatal typed error를 기록합니다.",
            controls: [errorButton]
        )

        configureCrashControls()
        let armRow = makeArmRow()
        let crashSection = makeSection(
            title: "Crash",
            description: "안전한 simulation과 앱을 종료하는 실제 crash를 분리합니다.",
            controls: [simulationButton, armRow, realCrashButton]
        )

        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 0
        statusLabel.text = "동작을 실행한 뒤 우측 상단 타임라인에서 signal을 확인하세요."
        statusLabel.accessibilityIdentifier = "uikit-demo-status"

        [headerLabel, inputSection, navigationSection, alertSection, errorSection, crashSection, statusLabel]
            .forEach(contentStack.addArrangedSubview)

        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
        contentView.addSubview(contentStack)
    }

    private func configureConstraints() {
        view.keyboardLayoutGuide.followsUndockedKeyboard = true

        for item in [scrollView, contentView, contentStack] {
            item.translatesAutoresizingMaskIntoConstraints = false
        }

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

            contentView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            contentStack.leadingAnchor.constraint(equalTo: contentView.readableContentGuide.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: contentView.readableContentGuide.trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            contentStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -24),
        ])
    }

    private func configureInputControls() {
        inputField.borderStyle = .roundedRect
        inputField.placeholder = "민감정보가 아닌 테스트 문구"
        inputField.clearButtonMode = .whileEditing
        inputField.returnKeyType = .done
        inputField.autocorrectionType = .no
        inputField.delegate = self
        inputField.accessibilityIdentifier = "uikit-demo-input"
        inputField.addAction(
            UIAction { [weak self] _ in self?.updateInputState() },
            for: .editingChanged
        )

        applyButtonConfiguration(
            submitButton,
            title: "입력 제출",
            systemImage: "text.cursor",
            style: .filled
        )
        submitButton.accessibilityIdentifier = "uikit-demo-submit"
        submitButton.addAction(
            UIAction { [weak self] _ in self?.submitInput() },
            for: .touchUpInside
        )
    }

    private func configureCrashControls() {
        applyButtonConfiguration(
            simulationButton,
            title: "안전한 Crash Simulation",
            systemImage: "waveform.path.ecg",
            style: .tinted
        )
        simulationButton.accessibilityIdentifier = "uikit-demo-crash-simulation"
        simulationButton.addAction(
            UIAction { [weak self] _ in self?.simulateCrash() },
            for: .touchUpInside
        )

        crashArmSwitch.accessibilityIdentifier = "uikit-demo-crash-arm"
        crashArmSwitch.accessibilityLabel = "실제 crash 잠금 해제"
        crashArmSwitch.accessibilityHint = "켜면 실제 fatalError 실행 버튼이 활성화됩니다."
        crashArmSwitch.addAction(
            UIAction { [weak self] _ in self?.toggleCrashArm() },
            for: .valueChanged
        )

        applyButtonConfiguration(
            realCrashButton,
            title: "실제 fatalError 실행",
            systemImage: "bolt.trianglebadge.exclamationmark",
            style: .destructive
        )
        realCrashButton.accessibilityIdentifier = "uikit-demo-real-crash"
        realCrashButton.addAction(
            UIAction { [weak self] _ in self?.confirmRealCrash() },
            for: .touchUpInside
        )
    }

    private func makeArmRow() -> UIView {
        let label = makeLabel(
            "실제 crash 잠금 해제",
            style: .preferredFont(forTextStyle: .body),
            color: .label
        )
        let row = UIStackView(arrangedSubviews: [label, crashArmSwitch])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        return row
    }

    private func makeSection(
        title: String,
        description: String,
        controls: [UIView]
    ) -> UIView {
        let container = UIView()
        container.backgroundColor = .secondarySystemGroupedBackground
        container.layer.cornerRadius = 14
        container.directionalLayoutMargins = .init(top: 16, leading: 16, bottom: 16, trailing: 16)

        let titleLabel = makeLabel(
            title,
            style: .preferredFont(forTextStyle: .headline),
            color: .label
        )
        let descriptionLabel = makeLabel(
            description,
            style: .preferredFont(forTextStyle: .subheadline),
            color: .secondaryLabel
        )
        let stack = UIStackView(arrangedSubviews: [titleLabel, descriptionLabel] + controls)
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        for control in controls {
            if control is UIButton || control is UITextField {
                control.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            }
        }

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.layoutMarginsGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.layoutMarginsGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.layoutMarginsGuide.bottomAnchor),
        ])
        return container
    }

    private func makeButton(
        title: String,
        systemImage: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> UIButton {
        let button = UIButton(type: .system)
        applyButtonConfiguration(
            button,
            title: title,
            systemImage: systemImage,
            style: .tinted
        )
        button.accessibilityIdentifier = identifier
        button.addAction(
            UIAction { _ in action() },
            for: .touchUpInside
        )
        return button
    }

    private func makeLabel(
        _ text: String,
        style: UIFont,
        color: UIColor
    ) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = style
        label.textColor = color
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func applyButtonConfiguration(
        _ button: UIButton,
        title: String,
        systemImage: String,
        style: ButtonStyle
    ) {
        var configuration: UIButton.Configuration
        switch style {
        case .filled:
            configuration = .filled()
        case .tinted:
            configuration = .tinted()
        case .destructive:
            configuration = .filled()
            configuration.baseBackgroundColor = .systemRed
            configuration.baseForegroundColor = .white
        }
        configuration.title = title
        configuration.image = UIImage(systemName: systemImage)
        configuration.imagePadding = 8
        configuration.cornerStyle = .medium
        button.configuration = configuration
    }

    private func updateInputState() {
        let trimmedInput = inputField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        submitButton.isEnabled = !trimmedInput.isEmpty
    }

    private func updateCrashState() {
        realCrashButton.isEnabled = model.isCrashArmed
    }

    private func recordCurrentAppearanceIfNeeded() {
        guard isVisible,
              model.hasContextID,
              recordedAppearanceGeneration != appearanceGeneration
        else {
            return
        }
        recordedAppearanceGeneration = appearanceGeneration
        Task { await model.recordScreen(.root) }
    }

    private func submitInput() {
        let input = inputField.text ?? ""
        inputField.resignFirstResponder()
        Task { [weak self] in
            guard let self else { return }
            let result = await model.submitInput(input)
            switch result {
            case .accepted:
                updateStatus("입력 원문 없이 \(input.trimmingCharacters(in: .whitespacesAndNewlines).count)자 metadata를 기록했습니다.")
                inputField.text = ""
                updateInputState()
            case .empty:
                updateStatus("테스트 문구를 입력하세요. 빈 입력은 기록하지 않습니다.")
            }
        }
    }

    private func showDetail() {
        Task { [weak self] in
            guard let self else { return }
            await model.recordDetailNavigation()
            let detailViewController = UIKitDemoDetailViewController(model: model)
            navigationController?.pushViewController(detailViewController, animated: true)
        }
    }

    private func showDemoAlert() {
        Task { [weak self] in
            guard let self else { return }
            await model.recordAlertPresented()

            let alert = UIAlertController(
                title: "UIKit Alert",
                message: "선택한 action은 Timeline과 제품 분석 event로 기록됩니다.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "취소", style: .cancel) { [weak self] _ in
                Task { await self?.model.recordAlertAction(.cancel) }
            })
            alert.addAction(UIAlertAction(title: "확인", style: .default) { [weak self] _ in
                guard let self else { return }
                updateStatus("Alert confirm action을 기록했습니다.")
                Task { await self.model.recordAlertAction(.confirm) }
            })
            present(alert, animated: true)
        }
    }

    private func generateError() {
        Task { [weak self] in
            guard let self else { return }
            await model.generateError()
            updateStatus("Typed error를 기록했습니다. Timeline과 monitoring issue를 확인하세요.")
        }
    }

    private func simulateCrash() {
        simulationButton.isEnabled = false
        Task { [weak self] in
            guard let self else { return }
            await model.simulateCrash()
            updateStatus("앱 종료 없이 crash marker와 non-fatal error를 기록했습니다.")
            simulationButton.isEnabled = true
        }
    }

    private func toggleCrashArm() {
        model.setCrashArmed(crashArmSwitch.isOn)
        updateCrashState()
        updateStatus(crashArmSwitch.isOn
            ? "실제 crash가 잠금 해제됐습니다. 실행 버튼에서 한 번 더 확인합니다."
            : "실제 crash 잠금이 다시 설정됐습니다.")
    }

    private func confirmRealCrash() {
        guard model.isCrashArmed else { return }

        let alert = UIAlertController(
            title: "실제 fatalError를 실행할까요?",
            message: "앱이 즉시 종료됩니다. 동일 빌드의 dSYM 업로드를 먼저 확인하세요.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "취소", style: .cancel) { [weak self] _ in
            guard let self else { return }
            model.setCrashArmed(false)
            crashArmSwitch.setOn(false, animated: true)
            updateCrashState()
            updateStatus("실제 crash 실행을 취소하고 다시 잠갔습니다.")
        })
        alert.addAction(UIAlertAction(title: "Crash 실행", style: .destructive) { [weak self] _ in
            guard let self else { return }
            crashArmSwitch.setOn(false, animated: false)
            realCrashButton.isEnabled = false
            Task { _ = await self.model.requestRealCrash() }
        })
        present(alert, animated: true)
    }

    func textFieldShouldReturn(_: UITextField) -> Bool {
        submitInput()
        return true
    }

    func textField(
        _ textField: UITextField,
        shouldChangeCharactersIn range: NSRange,
        replacementString string: String
    ) -> Bool {
        guard let text = textField.text,
              let swiftRange = Range(range, in: text)
        else {
            return false
        }
        return text.replacingCharacters(in: swiftRange, with: string).count <= 80
    }

    private func updateStatus(_ message: String) {
        statusLabel.text = message
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}

@MainActor
final class UIKitDemoDetailViewController: UIViewController {
    private let model: UIKitDemoModel
    private var isVisible = false
    private var appearanceGeneration = 0
    private var recordedAppearanceGeneration: Int?

    init(model: UIKitDemoModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "UIKit 상세"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemBackground

        let titleLabel = UILabel()
        titleLabel.text = "UINavigationController 상세 화면"
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0

        let descriptionLabel = UILabel()
        descriptionLabel.text = "이 화면 진입은 UIKitDemoDetail screen으로 기록되며 뒤로 가면 UIKitDemo가 Previous Screen을 이어받습니다."
        descriptionLabel.font = .preferredFont(forTextStyle: .body)
        descriptionLabel.textColor = .secondaryLabel
        descriptionLabel.adjustsFontForContentSizeCategory = true
        descriptionLabel.numberOfLines = 0

        let backButton = UIButton(type: .system)
        var configuration = UIButton.Configuration.filled()
        configuration.title = "UIKit Pop으로 돌아가기"
        configuration.image = UIImage(systemName: "arrow.left")
        configuration.imagePadding = 8
        backButton.configuration = configuration
        backButton.accessibilityIdentifier = "uikit-demo-detail-back"
        backButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        backButton.addAction(UIAction { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        }, for: .touchUpInside)

        let scrollView = UIScrollView()
        let contentView = UIView()
        let stack = UIStackView(arrangedSubviews: [titleLabel, descriptionLabel, backButton])
        stack.axis = .vertical
        stack.spacing = 20
        for item in [scrollView, contentView, stack] {
            item.translatesAutoresizingMaskIntoConstraints = false
        }
        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            contentView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            stack.leadingAnchor.constraint(equalTo: contentView.readableContentGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.readableContentGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 32),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -32),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        appearanceGeneration += 1
        recordCurrentAppearanceIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isVisible = false
    }

    func contextDidUpdate() {
        recordCurrentAppearanceIfNeeded()
    }

    private func recordCurrentAppearanceIfNeeded() {
        guard isVisible,
              model.hasContextID,
              recordedAppearanceGeneration != appearanceGeneration
        else {
            return
        }
        recordedAppearanceGeneration = appearanceGeneration
        Task { await model.recordScreen(.detail) }
    }
}

private enum ButtonStyle {
    case filled
    case tinted
    case destructive
}
