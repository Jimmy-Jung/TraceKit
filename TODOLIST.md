# TraceKit 안정화 TodoList

- 작성자: JunyoungJung
- 작성일: 2026-08-25
- 작업 브랜치: `feature/tracekit-stabilization`
- 기준 커밋: `a8c4498`

## 작업 원칙

- 각 항목은 재현 테스트를 먼저 추가한 뒤 최소 구현으로 수정한다.
- 항목별 focused test와 전체 `swift test`를 통과시킨 후 독립 커밋한다.
- 동시성 변경은 Thread Sanitizer, 플랫폼 변경은 iOS Simulator 빌드로 추가 검증한다.
- 기존 미추적 `.serena/`는 작업과 커밋에서 제외한다.

## Todo

- [x] 자동 flush 간격을 초 단위 nanoseconds로 정확히 변환하고 양수 interval 회귀 테스트를 추가한다.
- [x] sanitizer가 message, metadata, UserContext 전체를 정제하고 활성화 설정이 실제 sanitizer 주입과 일치하도록 한다.
- [x] `CrashTracePreserver.persistSync()`의 lock과 mmap pointer 수명을 안전하게 만들고 TSan race를 제거한다.
- [x] custom signal handler가 기존 handler와 crash semantics를 훼손하지 않도록 정리한다.
- [x] `sampleRate`, `bufferSize`, `flushInterval`을 builder/runtime configuration의 실제 실행 정책에 연결한다.
- [x] 파일 크기 rotation과 retention 자동 정리가 실제로 동작하도록 수정한다.
- [x] crash marker가 있는 비정상 종료만 복구하고 정상 종료 데이터는 crash로 오인하지 않도록 한다.
- [x] buffer handler 설치 전 로그 유실과 metadata/Launch Argument 중복 key fatal error를 제거한다.
- [x] `isDestinationEnabled(.oslog)`가 canonical `-enableOSLog` 표기를 인식하도록 한다.
- [x] Demo 시작과 Crash 탭의 복구 호출 경쟁을 제거하고 1회 복구 결과를 화면에 전달한다.
- [x] README와 Documents의 설치 URL, 버전, 공개 API, 제품·플랫폼 설명을 현재 코드와 일치시킨다.

## 최종 검증

- [ ] `swift test --enable-code-coverage`
- [ ] `swift test --sanitize=thread`
- [ ] `swift build -c release`
- [ ] iOS Simulator `xcodebuild`
- [ ] `git status`와 커밋별 변경 범위 확인
