# TraceKit 아키텍처 결정 기록 (ADR)

작성자: JunyoungJung · 작성일: 2026-08-25 · 기준 문서: [TraceKit_Architecture_Review.md](./TraceKit_Architecture_Review.md)

로드맵 Phase 1의 산출물이다. To-Be 설계의 계약을 문장으로 고정하고, 각 계약을
**어느 테스트가 붙잡고 있는지** 1:1로 명시한다. 계약이 깨지면 해당 테스트가 실패해야 한다.

상태 표기: ✅ 구현 완료 · ⏳ 미착수

---

## ADR-001. 채널별 프로토콜 분리 (fat protocol 폐기)

**상태**: ✅ · **해결**: C-1, M-5, R-3 · **DoD**: 1

### 결정

`TraceDestination`은 `identifier`만 요구하는 마커로 축소하고, 지원 채널은 별도 프로토콜
채택으로 표현한다: `TraceLogDestination` / `TraceErrorDestination` /
`TraceAnalyticsDestination` / `TracePerformanceDestination` /
`TraceUserContextDestination` / `TraceDiagnosticDestination`.

- 선택 메서드·capability 플래그·기본 no-op을 **두지 않는다**. 런타임 capability 불일치가
  구조적으로 사라진다.
- `: Actor` 제약을 요구하지 않는다. 어댑터는 actor·값 타입·`@MainActor` 클래스 중 무엇이든
  될 수 있고 `identifier`는 actor hop 없이 읽힌다.

### 대안과 기각 사유

| 대안 | 기각 사유 |
|---|---|
| fat protocol + `supportsX` capability 플래그 | 미지원 채널 등록이 런타임까지 살아남는다 |
| 기본 no-op 확장 | 어댑터가 채널을 "지원하는 척"할 수 있어 무음 유실이 생긴다 |

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| 에러는 에러 채널 목적지에만 도달 | `TraceRouterTests.routesErrorsOnlyToErrorDestinations` |
| 이벤트·화면은 분석 채널로 | `TraceRouterTests.routesEventsAndScreensToAnalytics` |
| 채널만 conform해도 컴파일·동작 | `TraceTestSupport`의 단일 채널 스파이 6종 |

---

## ADR-002. 스팬은 lifecycle로 전달한다

**상태**: ✅ · **해결**: C-3, R-1 · **DoD**: 5

### 결정

완료된 스팬 하나를 사후 전달하지 않고 `spanStarted` / `spanEnded`를 그대로 보낸다.

계약:

1. 샘플링은 **시작에서 한 번만** 결정한다. 시작을 전달한 목적지에만 종료가 간다.
2. 스팬 도중 런타임 설정이 목적지를 비활성화해도 **종료는 도달한다** — 열린 native handle
   정리를 보장하기 위함.
3. 알 수 없는 ID의 종료·중복 종료는 조용히 무시한다.
4. `monotonic*Nanoseconds`는 경과 시간 계산 전용이다. wall-clock이 필요하면
   `TraceSpanStarted.startedAt`(`Date`)을 쓴다. uptime 값을 epoch로 변환하지 않는다.
5. 코어가 종료 시 남기는 `"▶ [name] completed in X.XXms"` 로그는 **로컬 가시성 전용**이며
   어댑터의 파싱 대상이 아니다.

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| 성공/throw/취소 상태 전달 | `SpanLifecycleTests.successPathDeliversStartAndEnd` 외 2건 |
| duration이 monotonic 실측과 일치 | `SpanLifecycleTests.durationMatchesMonotonicClock` |
| 샘플링 탈락 시 start·end 모두 없음 | `SpanLifecycleTests.sampledOutSpanDeliversNothing` |
| start 받은 목적지에만 end | `SpanLifecycleTests.endGoesOnlyToDestinationsThatReceivedStart` |
| 비활성화돼도 end 도달 | `SpanLifecycleTests.endReachesDestinationDisabledMidSpan` |
| 미상 ID 종료 무시 | `SpanLifecycleTests.unknownSpanEndIsIgnored` |
| breadcrumb에 구조화 메타데이터 | `SpanLifecycleTests.spanEmitsStructuredBreadcrumbLog` |

---

## ADR-003. destination identifier 단위 ordered delivery

**상태**: ✅ · **해결**: M-4, R-4 · **DoD**: 7

### 결정

lane의 key는 채널이 아니라 **destination identifier**다. 같은 어댑터가 log·error·
performance·user-context로 각각 등록돼도 하나의 lane에서 순서가 이어진다.

- 기본 Router는 `TaskGroup`을 만들지 않는다. 병렬화는 Instruments/signpost로 병목이
  확인된 뒤 opt-in으로 추가하며, 그 경우에도 destination 내부 FIFO는 깨지 않는다.
- lane은 "직전 작업 완료를 기다리는 Task 체인"이고, 체인 연결이 router actor 안에서
  **동기적으로** 일어나므로 등록 순서 = 실행 순서다.

### 함정 (실측)

lane을 별도 actor로 두고 `Task { await lane.enqueue(work) }`로 넣으면 **FIFO가 깨진다** —
두 `Task`의 실행 순서가 보장되지 않기 때문이다. 체인 연결은 반드시 router actor 안에서
동기적으로 해야 한다.

런타임 버퍼링 전환도 순서를 깰 수 있다(2026-08-25 리뷰 H4): bounded→immediate 전환 시
잔류 버퍼를 먼저 flush하지 않으면 새 메시지가 먼저 나가 FIFO가 역전되고, 잔류분은
`flushAll` 전까지 좌초된다. `apply()`가 전환 전 flush + 전체 타이머 재구성을 수행한다.
회귀: `TraceRouterTests.bufferingSwitchFlushesStrandedMessagesInOrder` / `bufferingSwitchCancelsStaleTimers`.

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| 여러 채널이 한 lane에서 순서 유지 | `TraceRouterTests.preservesOrderAcrossChannelsOfSameIdentifier` |
| 같은 채널 연속 전달 순서 유지 | `TraceRouterTests.preservesOrderWithinSingleChannel` |
| user context → screen → error 인과 | `TraceKitIntegrationTests.preservesCausalOrderPerDestination` |
| identifier 충돌은 빌드 단계 거부 | `TraceKitBuilderTests.rejectsDuplicateChannelRegistration` |

---

## ADR-004. privacy policy(불변)와 runtime configuration(가변) 분리

**상태**: ✅ · **해결**: M-1, R-5 · **DoD**: 8, 10

### 결정

| | `TracePrivacyPolicy` | `TraceRuntimeConfiguration` |
|---|---|---|
| 수명 | 빌더 고정, 프로세스 수명 동안 불변 | 원격으로 갱신 가능 |
| 내용 | sanitizer, metadata allowlist, user identifier·persistence 허용, error 타입 allowlist | minimumLevel, 카테고리 필터, 목적지별 정책, 활성 목적지, 로그 버퍼링 |
| 목적 | 수집 범위가 넓어지는 사고 방지 | 운영 값 일원화 |

- 원격 값은 신뢰하지 않는다. `sampleRate`는 `0...1`, rate limit count·interval은 양수,
  정책·enable 목록의 destination ID는 등록된 identifier의 부분집합이어야 한다. 실패하면
  **적용하지 않고** 마지막 정상 설정을 유지하며 민감 값 없이 사유만 로컬 진단으로 남긴다.
- 단 **disable 목록의 미등록 ID는 거부하지 않고 걸러낸다**(2026-08-25 리뷰 H1) —
  없는 것을 끄는 지시는 무해하며, 제거된 어댑터의 stale 플래그 하나가 `-logLevel` 등
  나머지 설정 전체를 유실시키면 안 된다.
  회귀: `TraceRuntimeConfigurationTests.staleDisableFlagDoesNotVoidRestOfConfig`.
- 정제 경계는 로그 문자열만이 아니라 `TraceError`·`TraceEvent`·`TraceScreenView`·
  `UserContext`·`TraceDiagnostic`·크래시 스냅샷 전체에 적용한다.
- opaque `Error`의 내부 payload는 코어가 일반적으로 안전하게 재작성할 수 없으므로,
  허용 error 타입을 앱이 명시하거나 미등록 타입을 안전 envelope로 대체/드롭한다.
  **"Error 타입 보존"은 privacy policy가 허용한 타입에 한한다.**

### 문서 대비 편차

allowlist 계열(`allowedMetadataKeys`, `allowedErrorTypeNames`, `enabledDestinationIDs`)은
`Set<String>`이 아니라 **Optional**이다. `nil` = "허용 목록 미지정 = 필터링 없음",
빈 `Set` = "전부 차단"으로 두 의미를 구분한다. 비지정을 전량 차단으로 읽으면 기본 구성이
데이터를 무음으로 버린다.

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| metadata allowlist 적용 | `TracePrivacyBoundaryTests.dropsMetadataKeysOutsideAllowlist` |
| 사용자 식별자 정책 | `TracePrivacyBoundaryTests.removesUserIdentifierWhenDisallowed` |
| error 타입 보존/대체/드롭 | `TracePrivacyBoundaryTests` 3건 |
| 전 시멘틱 payload 정제 | `TracePrivacyBoundaryTests.sanitizesEverySemanticPayload` |
| 민감 값이 목적지·디스크 양쪽에 없음 | `TraceKitIntegrationTests.sensitiveValuesReachNeitherDestinationNorDisk` |
| 원격 값 검증·거부 | `TraceRuntimeConfigurationTests` 6건 |
| 거부 시 마지막 정상 설정 유지 | `TraceKitBuilderTests.rejectsConfigurationReferencingUnknownDestination` |

---

## ADR-005. 제어 평면은 현재값 우선 `AsyncStream`

**상태**: ✅ · **해결**: M-2, R-7 · **DoD**: 10

### 결정

`TraceConfigProvider.configurations() async -> AsyncStream<TraceRuntimeConfiguration>`.

1. 구독마다 새 스트림을 만든다.
2. 현재 snapshot을 첫 element로 방출한다.
3. snapshot 캡처와 observer 등록을 **같은 isolation 구간**에서 끝낸다.
4. `.bufferingNewest(1)` — configuration은 누적 이벤트가 아니라 상태 snapshot이므로
   중간 값은 합쳐져도 되지만 첫 관찰값은 항상 그 시점의 최신 상태여야 한다.
5. `continuation.onTermination`에서 observer를 해제한다.

`currentConfiguration()` 조회 뒤 `observeChanges()`를 붙이는 2단계 API는 그 사이의 갱신을
놓치므로 채택하지 않는다.

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| 첫 값이 현재 snapshot | `TraceConfigProviderTests.firstElementIsCurrentSnapshot` |
| snapshot↔observer 사이 race 없음 | `TraceConfigProviderTests.doesNotMissUpdatesBetweenSnapshotAndObserver` |
| 구독마다 독립 스트림 | `TraceConfigProviderTests.createsIndependentStreamPerSubscription` |
| 취소 시 observer 해제 | `TraceConfigProviderTests.releasesObserverWhenConsumerCancels` |

---

## ADR-006. 화면 컨텍스트는 scene/session 범위로 격리

**상태**: ✅ · **해결**: R-6 · **DoD**: 7, 14

### 결정

전역 `currentScreen`/`previousScreen`을 금지하고 `TraceContextID` 범위로 격리한다.
UI 문맥이 없는 백그라운드 작업은 `contextID: nil`을 명시하며, **호출부가 알 수 없는 화면을
임의 추론하지 않는다**.

- `previousScreen`은 같은 `contextID` 안에서만 계산한다.
- 같은 `contextID`의 현재 화면이 이후 이벤트·에러에 `screen` 키로 자동 주입된다.
  호출부가 직접 넣은 `screen` 값이 있으면 그것을 우선한다.
- `isSensitive`는 분석 payload 힌트일 뿐 **화면 마스킹 보장이 아니다**.
  UXCam/PostHog/Sentry의 view occlusion은 UI 계층을 아는 클라이언트 adapter 책임이다.

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| 같은 scene 안 previousScreen 연결 | `ScreenContextTests.linksPreviousScreenWithinSameContext` |
| multi-window 격리 | `ScreenContextTests.isolatesScreenStateAcrossScenes` |
| 이벤트에 screen 자동 주입 | `ScreenContextTests.injectsCurrentScreenIntoEvents` |
| contextID nil 시 추론 금지 | `ScreenContextTests.doesNotInferScreenWithoutContext` |
| 명시 값 우선 | `ScreenContextTests.doesNotOverrideExplicitScreenProperty` |

---

## ADR-007. MetricKit은 destination이 아니라 입력 source

**상태**: ✅ (레퍼런스 구현) · **해결**: §3.4, R-2 · **DoD**: 6

### 결정

MetricKit은 데이터를 내보내는 목적지가 아니라 OS 진단 payload를 **수신**하는 입력 source다.
`MetricKitDiagnosticSource`가 payload를 `TraceDiagnostic`으로 정규화하고 privacy boundary를
거쳐 진단 채널로 보낸다.

- iOS 15 배포 타깃에서는 `MXMetricManagerSubscriber` 경로를 기본 계약으로 유지한다.
  더 새로운 API는 availability gate 안에서만 쓰고 기존 경로를 fallback으로 남긴다.
- subscribe/unsubscribe 소유권을 앱 수명주기에서 명확히 하고, 동일 payload 중복 처리를
  막는 키를 갖는다.
- 벤더 SDK가 같은 MetricKit payload를 자동 수집한다면 **진단 destination 등록을 생략**해
  이중 보고를 막는다.
- `callStackTree` 원본은 기본으로 싣지 않는다 — 심볼·경로에 사용자 데이터가 섞일 수 있다.

---

## ADR-008. 하위 호환은 비목표 — 레거시 표면 일괄 제거

**상태**: ✅ · **해결**: H-3, H-4, M-6, M-9

### 결정

사용자가 단일이므로 deprecation 사이클 없이 한 번에 제거한다.

| 제거 대상 | 대체 |
|---|---|
| `TraceKit.async` 프로퍼티 | 정적 async API `await TraceKit.info(...)` |
| 정적 fire-and-forget 오버로드 12종 | 호출부 `Task { await ... }` |
| `AnyCodable` (`Any` + `@unchecked Sendable`) | `TraceMetadataValue` |
| variadic `(String, Any)...` 오버로드 | `[String: TraceMetadataValue]` 딕셔너리 리터럴 |
| `registerSignalHandlers(Unsafe)` | `installSignalHandlers()` |
| lazy 기본 shared 인스턴스 | pending 버퍼 + build 시점 replay |
| `TraceKitConfiguration`·`SamplingPolicy`·`TraceBufferPolicy`·`TraceBuffer`·`TraceSampler`·`PerformanceTracer`·`TraceSpan` | `TraceRuntimeConfiguration`·`DestinationPolicy`·`TraceLogBufferingPolicy`·Router·스팬 lifecycle |

추가 계약:

- **조기 필터**: 정적 API는 `TraceFilterSnapshot`(NSLock 보호)으로 `@autoclosure` 평가
  **전에** 레벨·카테고리를 판정한다. `nonisolated(unsafe)`는 Swift 5.10 문법이라
  5.9 지원(ADR-009)을 깨뜨리므로 쓰지 않는다.
- **pending replay**: `buildAsShared()` 이전 호출은 상한 있는 버퍼에 쌓였다가 원래 순서로
  재생된다. 상한 초과분은 가장 오래된 것부터 버리고 버린 건수를 경고로 남긴다.
- **빌더는 값 타입**이다. `@unchecked Sendable` 클래스를 쓰지 않는다.

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| 레벨 미달 시 메시지 미평가 | `TraceKitIntegrationTests.doesNotEvaluateMessageBelowMinimumLevel` |
| 카테고리 탈락 시 미평가 | `TraceKitIntegrationTests.doesNotEvaluateMessageOutsideEnabledCategories` |
| 정적 API 조기 필터 | `SharedInstanceContractTests` → `staticAPISkipsMessageEvaluation` |
| pending replay 순서 | `SharedInstanceContractTests` → `replaysPendingOperationsInOrder` |
| 전 시멘틱 replay | `TraceKitStaticAPITests.replaysEverySemanticOperation` |
| 버퍼 상한 | `TraceKitStaticAPITests.pendingBufferDropsOldestBeyondCapacity` |
| 빌더 값 의미론 | `TraceKitBuilderTests.builderIsValueType` |

---

## ADR-009. 단일 tools 5.9 매니페스트

**상태**: ✅ (매니페스트) / ⏳ (실제 5.9 툴체인 CI) · **해결**: §4.7, R-8 · **DoD**: 12

### 결정

`swift-tools-version: 5.9` 단일 매니페스트 + `swiftLanguageVersions: [.v5]`.
중복 매니페스트는 타깃·제외 파일·설정 드리프트를 만들므로 필요가 증명되기 전에는 만들지 않는다.

- Swift 6 전용 문법(`nonisolated(unsafe)`, typed throws)을 코어에서 쓰지 않는다.
  기존 위반 1건(`JSONTraceFormatter`의 `ISO8601DateFormatter`)은 값 타입
  `Date.ISO8601FormatStyle`로 교체했다.
- Swift 5 모드에서는 strict concurrency가 경고로만 노출되므로 CI가 경고를 에러로 승격한다:
  `swift test -Xswiftc -warnings-as-errors` (현재 통과 — 232 tests / 26 suites)
- **"Swift 6 툴체인에서 Swift 5 mode로 빌드 성공"을 Swift 6 mode 지원으로 표현하지 않는다.**

### 남은 작업

현재 검증은 Apple Swift 6.3.3 컴파일러에서 얻은 결과다. 실제 Swift 5.9(Xcode 15 계열)
toolchain runner를 CI에 별도 축으로 추가해야 DoD 12를 충족한다.

**제약 (2026-08-25 리뷰)**: 테스트가 Swift Testing(`import Testing`)을 쓰므로
5.9 호환은 **라이브러리 타깃에만** 성립한다. `Testing` 모듈은 Xcode 16+ 툴체인
전용이라 Xcode 15 레인에서 `swift test`는 불가 — 5.9 CI 축은 `swift build`(제품
빌드 검증)만 수행하고, 전체 테스트는 Xcode 16+ 축이 담당한다.

---

## ADR-010. 벤더 어댑터는 SPM 제품으로 배포하지 않는다

**상태**: ✅ (레퍼런스 카탈로그) · **해결**: C-4, C-5 · **DoD**: 2, 11

### 결정

코어는 외부 의존성 0을 영구 유지하고(`dependencies: []`), 어댑터는 클라이언트가 자신의
Infrastructure 계층에서 소유한다. 데모 앱이 복사 가능한 레퍼런스를 제공한다.

벤더 SDK 버전 추적과 breaking change 대응이 코어 릴리스 사이클을 오염시키지 않게 하려는
의도적 트레이드오프다. GlitchTip의 "DSN만 교체" 수준의 교체 비용은 포기한다.

레퍼런스 카탈로그: `Projects/TraceKitDemo/Sources/Infrastructure/`
규약 문서: [`ADAPTER_GUIDE.md`](../Projects/TraceKitDemo/Sources/Infrastructure/ADAPTER_GUIDE.md)

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| 호출부 0줄 수정 벤더 교체 | `TraceKitIntegrationTests.swapsErrorSlotWithoutTouchingCallSites` |
| 코어 외부 의존성 0 | `Package.swift`의 `dependencies: []` (CI grep) |

---

## ADR-011. 로그 채널만 buffering한다

**상태**: ✅ · **해결**: M-7, M-8 · **DoD**: 9

### 결정

전역 `[TraceMessage]` 버퍼에 에러·이벤트·스팬을 넣지 않는다. 이들은 정제 후 즉시
ordered delivery하고 벤더 SDK의 자체 batching에 맡긴다. TraceKit이 직접 I/O를 소유하는
파일 로그처럼 필요한 경우에만 목적지별 bounded buffer를 쓴다.

샘플링·레이트리밋도 전역이 아니라 **목적지 단위**로 건다 — 벤더마다 과금 축이 다르기 때문이다.

### 문서 대비 편차

`TraceLogBufferingPolicy.bounded(maxCount:flushEvery:)`의 `flushEvery`는 문서 초안의
`Duration`이 아니라 `TimeInterval`이다. `Duration`은 iOS 16+이고 패키지 최소 배포 타깃은
iOS 15다.

### 테스트 명세

| 계약 | 테스트 |
|---|---|
| 목적지별 minimumLevel | `TraceRouterTests.appliesPerDestinationMinimumLevel` |
| 목적지별 sampleRate | `TraceRouterTests.appliesPerDestinationSampling`, `samplingUsesInjectedRandomProvider` |
| 레이트리밋 윈도우 | `TraceRouterTests.appliesRateLimitPerWindow` |
| bounded 버퍼 임계치 | `TraceRouterTests.boundedBufferFlushesAtThreshold` |
| 비로그 채널 미버퍼링 | `TraceRouterTests.nonLogChannelsAreNeverBuffered` |

---

## ADR-012. 성능 최적화는 측정 이후에만

**상태**: ⏳ (의도적 미착수) · **관련**: M-4, M-10 · **로드맵**: Phase 9

### 결정

CrashPreserver의 로그 1건당 전체 링버퍼 JSON 인코딩(M-10)과 destination 병렬화(M-4)는
**"구현하면 빨라질 것"이라는 추측으로 착수하지 않는다.** 동일 signpost 구간의
before/after 측정값이 있을 때만 디바운스·증분 저장·bounded mailbox를 선택 적용한다.

현재 상태는 의도적 선택이다: CrashPreserver의 즉시 스냅샷은 크래시 복구 신뢰성을 위한
것이고, 직렬 전달은 문맥 순서 보장을 위한 것이다. 둘 다 정확성 쪽에 무게를 둔 결정이며
성능 근거 없이 뒤집지 않는다.
