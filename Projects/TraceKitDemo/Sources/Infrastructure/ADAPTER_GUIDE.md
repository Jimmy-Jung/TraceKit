# TraceKit 어댑터 작성 가이드

작성자: JunyoungJung · 작성일: 2026-08-25

이 디렉터리는 **레퍼런스 구현 카탈로그**다. 클라이언트는 필요한 파일을 자기 앱의
`Infrastructure/`로 복사해 소유한다. 벤더 SDK 버전 추적과 breaking change 대응은
각 클라이언트 책임이며, TraceKit 코어는 외부 의존성 0을 영구 유지한다(DIP).

관련 문서: [TraceKit_Architecture_Review.md](../../../../Documents/TraceKit_Architecture_Review.md) §4.7

---

## 1. 채널 ↔ 벤더 API 매핑

어댑터는 **실제로 지원하는 채널 protocol만** 채택한다. 기본 no-op은 두지 않는다(ISP).
지원하지 않는 채널에 등록하면 컴파일 에러가 난다.

| 채널 protocol | 메서드 | Firebase | Sentry | Datadog | Mixpanel |
|---|---|---|---|---|---|
| `TraceLogDestination` | `log` / `flush` | `Crashlytics.log` | `SentrySDK.addBreadcrumb` | `Logger.log` | — |
| `TraceErrorDestination` | `record(TraceError)` | `Crashlytics.record(error:)` | `SentrySDK.capture(error:)` | `RUMMonitor.addError` | — |
| `TraceAnalyticsDestination` | `track(TraceEvent)` | `Analytics.logEvent` | — | `RUMMonitor.addAction` | `Mixpanel.track` |
| `TraceAnalyticsDestination` | `track(TraceScreenView)` | `AnalyticsEventScreenView` (예약) | — | `startView`/`stopView` | `"Screen Viewed"` (관례) |
| `TracePerformanceDestination` | `spanStarted` / `spanEnded` | `Performance.startTrace` / `trace.stop()` | `startTransaction` / `finish` | `startResourceLoading` | — |
| `TraceUserContextDestination` | `setUserContext` | `setUserID` + `setCustomValue` | `SentrySDK.setUser` | `setUserInfo` | `identify` |
| `TraceDiagnosticDestination` | `record(TraceDiagnostic)` | (MetricKit 자동 수집과 중복 주의) | `capture(event:)` | `addError` | — |

## 2. 절대 하지 말 것

### 2-1. 로그 문자열을 역파싱하지 않는다

```swift
// ❌ 금지 — 로그 포맷이 바뀌면 무음으로 파손된다 (C-3)
guard message.message.contains("completed in") else { return }
let name = extractSpanName(from: message.message)
```

성능 데이터는 `spanStarted`/`spanEnded` 구조체로만 온다. 코어가 스팬 종료 시
`"▶ [name] completed in X.XXms"` breadcrumb 로그를 함께 남기지만 이는 **로컬 가시성 전용**이며
파싱 대상이 아니다.

### 2-2. Error를 재합성하지 않는다

```swift
// ❌ 금지 — domain+code가 고정되어 모든 에러가 1~2개 이슈로 뭉개진다 (C-1)
let error = NSError(domain: "com.myapp", code: 1000, userInfo: [...])
crashlytics.record(error: error)

// ✅ 원본 동적 타입을 그대로 넘긴다
crashlytics.record(error: traceError.error)
```

`TraceError.error`는 privacy policy가 허용한 경우 원본 타입 그대로 도착한다.
허용 목록 밖 타입은 코어가 `TraceRedactedError`로 대체하거나 드롭한 뒤 넘긴다 —
어댑터는 추가 판단을 하지 않는다.

> ⚠️ **privacy 경계는 `metadata`만 정제한다.** 통과한 error의 내부 payload
> (`NSError.userInfo`, `localizedDescription`)는 마스킹 없이 벤더로 나간다.
> Error payload에 PII를 담지 말 것. `allowedErrorTypeNames`는 타입 이름만
> 판정하며 payload 내용은 검사하지 않는다.

### 2-3. 사용자 컨텍스트를 로그마다 재설정하지 않는다

```swift
// ❌ 금지 — 로그 1건마다 SDK 호출 (M-3)
func log(_ message: TraceMessage) async {
    updateUserContext(message.userContext)
}

// ✅ user-context 채널에서 변경 시점에만 1회
func setUserContext(_ context: UserContext?) async { ... }
```

### 2-4. `sendUnsentReports()`를 남용하지 않는다

수동 업로드 강제는 배터리·네트워크를 소모하고 벤더의 배치 정책을 깨뜨린다.
디버그 확인이 필요하면 `#if DEBUG` 안에서 **명시적 사용자 액션**에만 건다.

### 2-5. 자동 계측과 수동 계측을 섞지 않는다

어떤 도구도 자동/수동 이벤트를 dedupe하지 않는다. 중복 = 과금 2배 + 리포트 정의 분열.
TraceKit 채택 시 자동 화면 수집을 끄고 `trackScreen()` 단일 소스로 수집한다.

```xml
<!-- Info.plist — GA 화면 자동 보고만 비활성화 -->
<key>FirebaseAutomaticScreenReportingEnabled</key>
<false/>
```

- ❌ `FIREBASE_ANALYTICS_COLLECTION_ENABLED`는 끄지 말 것 — `first_open`·`session_start`까지
  죽어 세션·리텐션 리포트의 기반이 사라진다. TraceKit이 대체하지 않는 영역이다.
- Datadog RUM은 `uiKitViewsPredicate`/`swiftUIViewsPredicate`를 켜지 않고
  `TraceScreenView` → `startView`/`stopView` 수동 매핑으로 단일화한다.

## 3. 스팬 native handle 수명주기

```swift
private var traces: [UUID: Trace] = [:]

func spanStarted(_ span: TraceSpanStarted) async {
    traces[span.id] = Performance.startTrace(name: sanitize(span.name))
}

func spanEnded(_ span: TraceSpanEnded) async {
    guard let trace = traces.removeValue(forKey: span.id) else { return }  // 중복·미상 종료 방어
    trace.stop()
}
```

계약:

1. 샘플링은 코어가 **시작에서 한 번만** 결정한다. 시작을 받은 목적지에만 종료가 온다.
2. 스팬 도중 목적지가 비활성화돼도 **종료는 도달한다** — 열린 handle 정리를 보장하기 위함.
3. 알 수 없는 ID의 종료·중복 종료는 조용히 무시한다(테스트로 검증할 것).
4. 앱이 백그라운드로 가거나 종료될 때 남은 handle 정리 정책을 정하고 문서화한다.
   레퍼런스 배선: `TraceKitSetup`이 `UIApplication.willTerminateNotification`에서
   `cancelOpenTraces()`를 호출한다. 어댑터를 복사하면 이 배선도 함께 가져갈 것 —
   cleanup 메서드만 있고 호출처가 없으면 없는 것과 같다.
5. `monotonic*Nanoseconds`는 **경과 시간 계산 전용**이다. wall-clock이 필요하면
   `TraceSpanStarted.startedAt`(`Date`)을 쓴다.

## 4. 이벤트 명명 규약

| 항목 | 규칙 | 예 |
|---|---|---|
| 이벤트 이름 | `snake_case`, `<대상>_<동작>` | `checkout_button_tap` |
| 공통 파라미터 | `screen`(코어가 자동 주입) · `element_id` · `element_type` | `"element_id": .string("btn_checkout")` |
| 벤더 제약 | GA 이름 40자·파라미터 25개 등 — **어댑터가 절단 + 경고** | `sanitizeEventName` 참고 |
| 금지 접두사 | `firebase_`, `ga_`, `$`, `[Amplitude]` | 어댑터가 검증 후 거부 |

## 4-b. Sentry 슬롯 활성 (데모)

1. sentry.io → 프로젝트 생성 → Client Keys에서 **DSN 발급**
2. `Resources/Sentry.plist.example`을 `Sentry.plist`로 복사하고 DSN 기입
3. 끝 — 파일이 있으면 `TraceKitSetup`이 자동으로 초기화·등록한다.
   파일이 없으면 슬롯 비활성 (GoogleService-Info와 같은 게이트 패턴).
   `Sentry.plist`는 gitignore 대상.

자동 계측(`enableAutoPerformanceTracing` 등)은 초기화에서 꺼 둔다 —
TraceKit 수동 계측과의 이중 집계 방지 (§2-5).

## 4-c. Mixpanel 슬롯 활성 (데모)

1. Mixpanel Project Settings에서 **Project Token** 확인
2. `Resources/Mixpanel.plist.example`을 `MixpanelConfig.plist`로 복사하고 `DebugToken` 기입
   (`ReleaseToken`은 배포 프로젝트를 분리해 명시적으로 활성화할 때만 기입)
3. `tuist generate --no-open` 재실행 — 파일이 있으면 `TraceKitSetup`이 분석·사용자 컨텍스트 채널에 자동 등록한다.
   파일이 없거나 예시 Token이면 슬롯은 비활성화된다. `MixpanelConfig.plist`는 gitignore 대상이다.

SDK의 자동 이벤트는 끄고 `TraceKit.track`/`trackScreen`을 단일 수집원으로 사용한다.
IP 기반 City·Region·Country 추론도 초기화 직후 비활성화한다. 다만 6.3.0은 생성자 옵션을
제공하지 않아 이전 실행의 pending queue가 생성 시점에 먼저 flush되는 경우까지 `ip=0`을
보장하지는 않는다. 엄격한 no-IP 정책은 `ip=0`을 강제하는 proxy 또는 생성자 옵션을 지원하는
SDK를 사용해야 한다.
People 프로퍼티는 데모가 실제 사용하는 `plan`만 허용한다. 배포 전 Xcode aggregate privacy report와
App Store Connect Privacy Nutrition Label에 User ID·Device ID·Product Interaction 수집을 반영한다.

## 5. 등록 예시

```swift
let crashlytics = FirebaseCrashlyticsTraceDestination()   // Log + Error + UserContext

await TraceKitBuilder()
    .withPrivacyPolicy(privacy)
    .withConfigProvider(FirebaseRemoteConfigProvider(manager: manager))
    .addLogDestination(ConsoleTraceDestination())
    .addErrorDestination(crashlytics, policy: .init(minimumLevel: .warning))
    .addUserContextDestination(crashlytics)
    .addAnalyticsDestination(FirebaseAnalyticsTraceDestination())
    .addPerformanceDestination(
        FirebasePerformanceTraceDestination(),
        policy: .init(sampleRate: 0.3)
    )
    .buildAsShared()
```

같은 `identifier`를 여러 채널에 등록하는 것은 **정상**이다 — 하나의 ordered lane을
공유한다는 뜻이다. 같은 채널에 같은 identifier를 두 번 등록하면 빌드 단계에서 거부된다.

> ⚠️ **identifier는 전역 고유해야 한다.** 서로 다른 어댑터 인스턴스에 같은
> identifier를 주면 빌더가 같은 어댑터로 간주해 무음 병합한다 — 빌더는 인스턴스
> 동일성을 검증할 수 없다(값 타입 어댑터 허용). 벤더 제품 단위로
> `"vendor.product"` 형식을 지킬 것.

## 6. 어댑터 테스트 체크리스트 (DoD 11)

- [ ] 벤더 SDK를 mock/spy로 감싸 호출 인자를 검증한다
- [ ] 에러 채널: 서로 다른 error 타입이 **서로 다른 인자**로 전달되는가
- [ ] 성능 채널: start/end가 1:1로 짝지어지고 handle이 남지 않는가
- [ ] 성능 채널: 미상 ID 종료·중복 종료가 크래시를 내지 않는가
- [ ] 분석 채널: 벤더 제약(이름 길이·파라미터 수)을 넘는 입력이 절단되고 경고가 남는가
- [ ] 분석 채널: 예약 접두사 이벤트가 거부되는가
- [ ] user-context 채널: 로그 N건에 대해 SDK 호출이 1회인가
- [ ] 어떤 경로에서도 로그 문자열을 파싱하지 않는가

## 7. 추상화 경계 — 교체 시 보존/소실

| 교체 시 보존 (TraceKit이 추상화) | 교체 시 소실/재평가 (벤더 고유) |
|---|---|
| 수동 로그 / breadcrumb | 자동 breadcrumb (VC 라이프사이클·터치 스위즐링) |
| Non-fatal 에러 기록 | View Hierarchy / 스크린샷 캡처 |
| 커스텀 이벤트 / 유저 프로퍼티 | Session Replay |
| 커스텀 스팬 / 성능 측정 | OOM·watchdog 감지 방식 |
| 유저 컨텍스트 (ID·속성) | 이슈 그루핑 UI·fingerprint 규칙·Suspect Commit |
| 런타임 설정 (ConfigProvider 경유) | 전 세션 캡처·온디맨드 로그 |

"교체 비용 0"이 아니다. 어댑터가 감쌀 수 있는 것은 **수동 API 표면**뿐이다.
