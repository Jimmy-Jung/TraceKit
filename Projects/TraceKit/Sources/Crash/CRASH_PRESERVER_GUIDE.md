# CrashTracePreserver 가이드

> 최종 업데이트: 2026-08-25
> 작성자: JunyoungJung

`CrashTracePreserver`는 최근 로그의 JSON 스냅샷과 fatal signal marker를 분리해 관리합니다.

## 구성

- `RingBuffer<TraceMessage>`: 최근 `preserveCount`개 로그 유지
- `crash_logs.json`: 정상 실행 중 갱신되는 복구용 로그 스냅샷
- `crash_logs.mmap`: `CRASH\n` marker 저장
- `TraceKitSignalHandler`: fatal signal에서 marker를 기록하는 내부 C target

## 설정

```swift
let preserver = CrashTracePreserver(preserveCount: 50)

_ = await TraceKitBuilder()
    .addOSLog()
    .withCrashPreserver(preserver)
    .buildAsShared()

await preserver.installSignalHandlers()
```

`installSignalHandlers()`는 `SIGABRT`, `SIGSEGV`, `SIGBUS`, `SIGFPE`, `SIGILL`, `SIGTRAP` handler를 설치합니다. 설치가 끝난 뒤 이전 handler를 보존합니다.

## 기록 흐름

1. `record(_:)`가 ring buffer에 로그를 추가합니다.
2. 미복구 crash marker가 없으면 현재 ring buffer를 `crash_logs.json`에 atomic write합니다.
3. fatal signal이 발생하면 C handler가 사전에 연 marker file descriptor에 `pwrite`와 `fsync`로 `CRASH\n`을 기록합니다.
4. 기존 handler가 있으면 호출하고 원 signal을 다시 발생시켜 native 종료 의미를 보존합니다.

`persistSync()`는 테스트나 일반 실행 흐름에서 같은 marker를 mmap으로 기록합니다. signal handler는 Swift 객체, Actor, `NSLock` 또는 Foundation API에 접근하지 않습니다.

## 복구

```swift
if let logs = try await preserver.recover() {
    await uploadCrashLogs(logs)
}
```

`recover()`는 marker가 있을 때만 JSON 스냅샷을 읽습니다. 첫 복구 시 marker를 지우고 JSON 파일을 제거하므로 같은 크래시는 한 번만 반환됩니다.

```swift
let first = try await preserver.recover()   // 이전 크래시 로그 또는 nil
let second = try await preserver.recover()  // nil
```

복구 결과를 여러 화면에서 사용해야 하면 앱 시작 지점에서 한 번 복구한 뒤 메모리에 보관해 전달합니다. 각 화면에서 `recover()`를 반복 호출하지 않습니다.

## 직접 제어

```swift
await preserver.record(message)
try await preserver.persist()

let hasMarker = preserver.hasCrashData()
preserver.clearMmapData()

try await preserver.clear()
await preserver.cleanup()
```

- `persist()`: 현재 ring buffer를 JSON으로 저장
- `hasCrashData()`: marker 존재 여부 확인
- `clearMmapData()`: marker만 제거
- `clear()`: JSON, ring buffer, marker 제거
- `cleanup()`: mmap과 file descriptor 해제

## 파일 위치

기본 위치는 앱 cache directory입니다.

```text
Library/Caches/crash_logs.json
Library/Caches/crash_logs.mmap
```

테스트에서는 `storageURL`을 주입해 각 테스트의 파일을 격리합니다.

## 제약

- signal handler는 JSON을 만들지 않습니다. 로그 스냅샷은 정상 실행 중 미리 저장됩니다.
- 강제 종료, watchdog, 전원 손실처럼 fatal signal handler가 실행되지 않는 종료는 marker가 남지 않을 수 있습니다.
- signal handler 설치 후 다른 라이브러리가 같은 signal handler를 교체하면 설치 순서에 따라 chaining 결과가 달라질 수 있습니다.
- crash 로그에 민감정보가 남지 않도록 TraceKit sanitizer를 활성화해야 합니다.
