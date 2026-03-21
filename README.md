# StubRecorder

A native Swift library for recording and playing back HTTP/HTTPS network traffic on Apple platforms. Designed as a local MITM proxy, it intercepts network calls and either records them to disk or replays previously recorded responses — making it ideal for deterministic XCUITest automation.

## Features

- **Record** live network traffic to JSON stub files
- **Playback** recorded stubs for fast, deterministic tests
- **Shared stubs** — reuse common responses across multiple test scenarios
- **Request matching** — exact, regex, contains, and ignore-order body/header matching
- **Response mutation** — transform stubs on the fly without editing files
- **Traffic monitoring** — inspect which requests were stubbed vs. live
- **HTTP and HTTPS** support via a local proxy
- **Per-call iteration control** — limit how many times a stub fires

---

## Requirements

- iOS 14+ / macOS 12+
- Swift 5.8+
- Xcode 14+

---

## Installation

Add the package via Swift Package Manager in Xcode (**File → Add Package Dependencies**) or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/engenious-inc/stub-recorder.git", from: "1.0.0")
]
```

Then add `StubRecorder` to your target's dependencies.

---

## SSL Certificate Setup

StubRecorder acts as a local HTTPS proxy. It requires a self-signed SSL certificate trusted by the device/simulator.

**Generate certificates** (run once, from the repo root):

```bash
./generate-certs.sh
```

This creates `rootCA.crt`, `rootCA.key`, `localhost.crt`, and `localhost.key.pem` in the current directory.

**Trust the certificate:**
- **Simulator**: Drag and drop `rootCA.crt` to the Simulator screen, then trust it in.
- **Device**: AirDrop `rootCA.crt` to the device, install it via **Settings → General → VPN & Device Management**, then enable it in **Settings → General → About → Certificate Trust Settings**.

Pass the certificate paths when initializing `StubRecorder`:

```swift
let cert = Bundle(for: type(of: self)).path(forResource: "localhost", ofType: "crt")!
let key  = Bundle(for: type(of: self)).path(forResource: "localhost.key", ofType: "pem")!
```

---

## Directory Structure

StubRecorder organizes stubs on disk as follows:

```
StubResources/                          ← recordModePath
├── <scenarioName>/
│   └── <host>/
│       ├── mappings.json               ← request/response index
│       └── responses/
│           ├── <uuid>                  ← raw response body
│           └── <uuid>.json            ← (with optionalFileExtension: ".json")
├── Shared/
│   └── <host>/
│       ├── mappings.json
│       └── responses/
└── SharedLocal/
    └── <host>/
        ├── mappings.json
        └── responses/
```

- **`<scenarioName>/`** — stubs specific to one test
- **`Shared/`** — stubs shared across all tests (read-only during recording)
- **`SharedLocal/`** — like `Shared/`, but for local-only stubs not committed to source control

During **playback**, files are read from the app bundle at `playbackModeRelativePath`.
During **recording**, files are written to `recordModePath` on disk.

---

## Usage

### Basic Setup in XCUITest

```swift
import XCTest
import StubRecorder

class MyUITests: XCTestCase {
    var stubRecorder: StubRecorder!

    let cert       = Bundle(for: MyUITests.self).path(forResource: "localhost", ofType: "crt")!
    let privateKey = Bundle(for: MyUITests.self).path(forResource: "localhost.key", ofType: "pem")!

    override func setUpWithError() throws {
        stubRecorder = try StubRecorder(
            recordModePath: "/path/to/project/StubResources",
            playbackModeRelativePath: "StubResources",
            sslCertPath: cert,
            sslPrivateKeyPath: privateKey,
            scenarioName: name,           // XCTest provides `name` automatically
            host: "127.0.0.1",
            port: .random,
            endpoint: "https://api.example.com",
            record: .off,                 // .on to record, .off to play back
            stubMutators: [],
            responseDelayMillis: 0,
            optionalFileExtension: ".json"
        )
        try stubRecorder.start()

        // Direct the app's network traffic through the proxy
        app.launchEnvironment["PROXY_HOST"] = stubRecorder.host
        app.launchEnvironment["PROXY_PORT"] = "\(stubRecorder.port)"
        app.launch()
    }

    override func tearDownWithError() throws {
        stubRecorder.stop()
    }
}
```

### Recording New Stubs

Set `record: .on` to capture live traffic:

```swift
stubRecorder = try StubRecorder(
    ...
    record: .on,
    ...
)
```

Run the test. Stub files are written to `recordModePath/<scenarioName>/<host>/`. Commit these files to source control, then switch back to `record: .off` for CI.

### Playback

Set `record: .off` (the default). The library matches incoming requests against the recorded `mappings.json` and returns the saved responses without hitting the network.

---

## Recording on a Real iOS Device

On the **iOS Simulator**, `recordModePath` points to a macOS filesystem path and stubs are written directly. On a **real device**, the app is sandboxed and cannot access the Mac filesystem. StubRecorder handles this automatically — no API changes needed.

When running on a real device with `record: .on`, stubs are saved to the **UI test runner's** `Documents/StubRecorder/` directory (StubRecorder runs inside the XCUITest runner process, not the app under test). After tests finish, use the pull script to transfer them to your Mac:

```bash
STUB_RECORDER_BUNDLE_ID=com.example.appUITests.xctrunner ./Scripts/pull-device-stubs.sh
```

> **Important:** Use the UI test runner's bundle ID (e.g. `com.example.appUITests.xctrunner`), not the app-under-test's bundle ID.

The script auto-discovers a connected device (or pass a UDID as an argument) and copies the recorded stubs to the `recordModePath` directory on your Mac. Requires Xcode 15+ (`xcrun devicectl`).

---

## Request Matching

StubRecorder matches requests by comparing the incoming request against each mapping entry. Matching is checked in this order: `scenarioName` stubs → `SharedLocal` stubs → `Shared` stubs.

### Matching Operators

These special prefixes can be used in stub mapping values (body or headers) to enable fuzzy matching:

| Operator | Example | Description |
|----------|---------|-------------|
| *(exact)* | `"hello"` | Exact string equality |
| `#AnyValue#` | `"#AnyValue#"` | Accepts any value for this key |
| `%REGEX=` | `"%REGEX=user_\\d+"` | Match using a regular expression |
| `%CONTAINS=` | `"%CONTAINS=foo,bar"` | Value must contain all comma-separated substrings |
| `%IGNORE_ORDER=` | `"%IGNORE_ORDER=a,b,c"` | Comma-separated values match regardless of order |

These operators work inside `mappings.json` for both `requestBody` and `requestHeaders` fields.

---

## Response Mutation

Implement `StubMappingsMutable` to transform stubs at runtime — useful for injecting dynamic tokens, modifying timestamps, or filtering sensitive data:

```swift
struct TokenMutator: StubMappingsMutable {
    let token: String

    func modify(stubMap: StubMappingsModel.Map) -> StubMappingsModel.Map {
        // Modify request matching criteria if needed
        return stubMap
    }

    func modify(responseHeaders: [String: String], responseData: Data) -> (headers: [String: String], data: Data) {
        var headers = responseHeaders
        headers["Authorization"] = "Bearer \(token)"
        return (headers, responseData)
    }
}

// Pass mutators when constructing StubRecorder:
stubRecorder = try StubRecorder(
    ...
    stubMutators: [TokenMutator(token: "test-token")],
    ...
)
```

---

## Traffic Monitoring

Inspect which requests were made during a test via `TrafficMonitor`:

```swift
// All requests (stubbed + live)
let all = stubRecorder.trafficMonitorStorage.allValues()

// Only stubbed requests
let stubbed = stubRecorder.trafficMonitorStorage.stubbedValues()

// Only requests that hit the real network
let live = stubRecorder.trafficMonitorStorage.nonStubbedValues()

// Look up a specific request by UUID
let record = stubRecorder.trafficMonitorStorage.get(uuid)
```

---

## Configuration Reference

| Parameter | Type | Description |
|-----------|------|-------------|
| `recordModePath` | `String` | Absolute path where stubs are written during recording |
| `playbackModeRelativePath` | `String` | Bundle-relative path where stubs are read during playback |
| `sslCertPath` | `String` | Path to the SSL certificate (`.crt`) |
| `sslPrivateKeyPath` | `String` | Path to the private key (`.pem`) |
| `scenarioName` | `String` | Test name — used as the stub folder name |
| `host` | `String` | Proxy host, typically `"127.0.0.1"` |
| `port` | `NetworkPort` | `.random` for an available port, or `.custom(Int)` |
| `endpoint` | `String` | The upstream URL the proxy forwards traffic to |
| `record` | `RecordOption` | `.on` to record, `.off` to play back |
| `stubMutators` | `[StubMappingsMutable]` | Response/request transformers applied at runtime |
| `logger` | `Logger` | swift-log `Logger` instance (defaults to stdout) |
| `responseDelayMillis` | `Int` | Default delay in ms added to stub responses (default: `0`) |
| `optionalFileExtension` | `String` | File extension for response bodies (e.g. `".json"`) |

### Environment Variables

| Variable | Values | Description |
|----------|--------|-------------|
| `NETWORK_STUB_DEBUG` | `1`, `true`, `on` | Enable verbose request/response logging |
| `OVERRIDE_STUB_DELAY_MILLIS` | integer | Override response delay for all stubs |
| `BUNDLE_PATH` | path string | Override the bundle path for stub file resolution |

---

## Logging

StubRecorder uses [swift-log](https://github.com/apple/swift-log). Two built-in loggers are provided:

```swift
// Writes to stdout with precise timestamps (default)
StubLogger.stream_logger

// Writes to os_log / Console.app
StubLogger.os_logger
```

Pass your own `Logger` instance to the initializer to integrate with your logging setup.

Set the `NETWORK_STUB_DEBUG` environment variable to `1` in your test scheme to enable detailed per-request matching logs.

---

## Project Structure

| File | Description |
|------|-------------|
| `NetworkStubRecorder.swift` | Main class — proxy lifecycle, request/response interception |
| `StubMappingsModel.swift` | Stub data model, JSON serialization, and request matching |
| `TrafficMonitor.swift` | Thread-safe in-memory record of all network activity |
| `StubResources.swift` | All filesystem path logic for record/playback directories |
| `StubStorage.swift` | Container pairing a `StubMappingsModel` with its file paths |
| `StubMappingsMutable.swift` | Protocol for implementing response/request mutators |
| `Extensions.swift` | String regex helpers, dictionary fuzzy comparison, JSON utilities |
| `GlobalVars.swift` | Shared `DispatchQueue` and environment variable accessors |
