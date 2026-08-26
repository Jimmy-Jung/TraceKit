# TraceKit Analytics Tracking

작성: JunyoungJung · 2026-08-25

이 프로젝트는 제품 계측의 단일 입력으로 `TraceKit`을 사용합니다. 기능 코드에서 Firebase, Sentry, Mixpanel SDK를 직접 호출하지 마세요. `TraceKitDemo/Sources/Infrastructure`의 adapter가 정제된 semantic signal을 각 벤더로 fan-out합니다.

## 추적 코드를 변경하기 전에

- 현재 플랫폼과 SDK를 확인합니다.
- CDP 사용 여부를 확인합니다. 현재 TraceKitDemo는 CDP를 사용하지 않습니다.
- EU/EEA/UK/CH 또는 California 사용자가 범위에 포함되는지 확인합니다. 포함되면 SDK 초기화 전에 consent gate가 필요합니다.
- 아래 tracking plan에 같은 의미의 이벤트가 있는지 먼저 확인합니다.
- Core `Projects/TraceKit`에 벤더 SDK 의존성을 추가하지 않습니다.

## Mixpanel 구성

| 항목 | 값 |
|---|---|
| Platform | iOS 17+, SwiftUI |
| SDK | `mixpanel-swift` |
| SDK version | 6.3.0 exact |
| Tracking method | client-side, TraceKit adapter |
| CDP | 없음 |
| Consent required | 현재 범위는 없음 |
| Project token | `Projects/TraceKitDemo/Resources/MixpanelConfig.plist` |
| 예시 설정 | `Projects/TraceKitDemo/Resources/Mixpanel.plist.example` |

실제 설정 파일은 Git ignore 대상입니다. Debug와 Release token을 분리하고 Release는 명시적으로 설정할 때까지 비워 둡니다.

## 초기화

Mixpanel은 다음 파일에서 앱 시작 시 한 번만 초기화합니다.

- `Projects/TraceKitDemo/Sources/Infrastructure/TraceKitSetup.swift`
- `Projects/TraceKitDemo/Sources/Infrastructure/MixpanelTraceDestination.swift`

규칙:

- `trackAutomaticEvents`는 `false`로 유지합니다.
- `useIPAddressForGeoLocation`은 `false`로 유지합니다.
- SDK 6.3.0은 위 값을 생성자에서 받지 않으므로 이전 실행 pending queue의 최초 flush까지 엄격히 `ip=0`으로 보장하지 않습니다. no-IP가 정책 요구사항이면 proxy 또는 생성자 옵션 지원 SDK를 검토합니다.
- 기능 화면에서 `import Mixpanel` 또는 `Mixpanel.mainInstance()`를 사용하지 않습니다.
- 분석과 사용자 컨텍스트 채널에 같은 adapter 인스턴스를 등록합니다.
- token이 없거나 예시 값이면 adapter를 등록하지 않습니다.
- Remote Config로 재활성화된 destination은 최신 정제 user context를 다음 이벤트보다 먼저 받아야 합니다.

## Identity

| 동작 | TraceKit 호출 | Mixpanel adapter 동작 | 위치 |
|---|---|---|---|
| Login/session restore | `TraceKit.setUser(id:attributes:)` | `identify`, 허용된 People property 설정 | `FeatureLabModel.swift`, 실제 제품의 auth 성공 지점 |
| Account switch | 다른 안정적 user ID로 `setUser` | `reset → identify`, 이전 attribute 제거 | `TraceKit.swift`, `MixpanelTraceDestination.swift` |
| Logout | `TraceKit.setUser(id: nil)` | `reset` | 모든 logout 경로 |

- 이메일을 user ID로 사용하지 않습니다.
- 사용자가 확정되기 전에 identify하지 않습니다.
- 익명 사용자에 People profile을 만들지 않습니다.
- 현재 People allowlist는 `plan`입니다. email, 이름, 전화번호를 추가하지 않습니다.
- 마스킹된 식별자를 Mixpanel user ID로 전달하지 않습니다.

## Tracking plan

이벤트와 property는 대소문자를 구분합니다. 새 이름은 `snake_case`, 고정 문자열, 한 이벤트 한 의미를 지킵니다. `$`와 `mp_` prefix를 custom 이름에 사용하지 않습니다.

| Event | Trigger | Key properties | Source |
|---|---|---|---|
| `feature_lab_action_tap` | Feature Lab Analytics Event 실행 | `element_id`, `element_type` | `FeatureLabModel.swift` |
| `Screen Viewed` | `TraceKit.trackScreen` | `Screen Name`, `Screen Class`, `Previous Screen` | `ScreenTracking+SwiftUI.swift`, `UIKitDemoModel.swift`, Mixpanel adapter |
| `checkout_completed` | 성공 시나리오 완료 | `amount`, `currency` | `IntegrationScenariosModel.swift` |
| `checkout_failed` | 결제 실패 시나리오 완료 | `reason` | `IntegrationScenariosModel.swift` |
| `checkout_cancelled` | 취소 시나리오 완료 | `reason` | `IntegrationScenariosModel.swift` |
| `uikit_input_submitted` | 비어 있지 않은 UIKit 입력 제출 | `character_count`, `element_type` | `UIKitDemoModel.swift` |
| `uikit_detail_tap` | UIKit 상세 화면 push 요청 | `destination`, `element_type` | `UIKitDemoModel.swift` |
| `uikit_alert_presented` | UIKit alert 표시 | `alert_id` | `UIKitDemoModel.swift` |
| `uikit_alert_action` | UIKit alert confirm/cancel | `alert_id`, `action` | `UIKitDemoModel.swift` |
| `uikit_error_generated` | typed error 데모 실행 | `error_kind` | `UIKitDemoModel.swift` |
| `uikit_crash_simulated` | 앱을 종료하지 않는 crash simulation 실행 | `terminates_app=false` | `UIKitDemoModel.swift` |
| `uikit_crash_requested` | arm과 최종 확인 뒤 실제 crash 요청 | `terminates_app=true` | `UIKitDemoModel.swift` |
| `uikit_timeline_tap` | UIKit 데모에서 Timeline 열기 | `element_type` | `UIKitDemoModel.swift` |

TraceKitDemo에는 실제 회원가입 저장 흐름이 없으므로 `sign_up_completed`를 보내지 않습니다. 제품에 추가할 때는 DB 사용자 생성 성공 후 identify와 profile 설정을 마친 다음 한 번만 전송합니다.

`uikit_crash_requested`는 프로세스 종료 직전 event라 업로드를 보장하지 않습니다. 실제 crash 성공 여부는 같은 빌드의 dSYM을 준비한 뒤 Crashlytics·Sentry issue에서 판정하고, 제품 분석에서는 `uikit_crash_simulated`를 결정적 재현 event로 사용합니다.

## 새 이벤트 추가

1. tracking plan과 Mixpanel Lexicon에서 같은 이벤트·property가 있는지 확인합니다.
2. 이벤트의 정확한 성공 조건, property 이름·타입, owner를 먼저 정합니다.
3. 이벤트 이름이나 property 이름을 runtime 값으로 만들지 않습니다.
4. 동작이 성공한 지점에서 `TraceKit.track`을 호출합니다.
5. 숫자는 문자열로 감싸지 않고, 적용되지 않는 property는 `null`, 빈 문자열, `N/A` 대신 생략합니다.
6. 이 파일과 `Projects/TraceKitDemo/README.md`의 tracking plan을 갱신합니다.
7. Timeline과 Mixpanel Live View에서 이름, 타입, identity를 확인합니다.

```swift
await TraceKit.track(
    "object_verb",
    contextID: contextID,
    properties: [
        "property_name": .string("stable_value"),
    ]
)
```

## 하지 말아야 할 것

- Core나 기능 화면에 Mixpanel SDK를 직접 연결하지 않습니다.
- 프로젝트 token, Service Account, API secret, DSN을 tracked 파일에 hardcode하지 않습니다.
- 자동 이벤트를 켜서 TraceKit 수동 이벤트와 중복시키지 않습니다.
- 이메일, 이름, 전화번호, 결제 상세 등 PII를 event property에 넣지 않습니다.
- 로그인마다 안정적인 내부 ID를 사용하고 모든 logout 경로에서 reset을 보장합니다.
- EU/California 등 consent가 필요한 범위가 생기면 현재의 무-gate 설정을 그대로 배포하지 않습니다.
- 한 이벤트를 client와 server 양쪽에서 중복 전송하지 않습니다.
