# Changelog

## 1.1.1

- Bring back the chart option `projectionColorByLimit` from 1.0.1, which was missing in 1.1.0. Use this version instead of 1.1.0.

## 1.1.0

- Accept lower readings inside a window when the provider gave an allowance back and kept its reset date. Three readings that never fall over at least nine minutes prove it.
- Keep the readings from before the return. The history chart shows the drop, and the forecast still knows the whole window.
- Claude requests now throw `ClaudeHTTPFailure` when the server answers with an HTTP error. It names the step, the status code and the retry date. If you catch `ClaudeOAuthError.httpStatus`, catch the new error as well.

## 1.0.1

- Add `projectionColorByLimit` to `UsageHistoryChart`. It draws the whole forecast line red above 100 percent and green otherwise.

## 1.0.0

- Add provider-independent usage models, JSONL history storage and continuity checks.
- Add display and verified reporting policies with shared forecast calculations.
- Add optional Codex and Claude authentication and usage clients.
- Add optional SwiftUI prediction cards and history charts for macOS and iOS.
- Add the quota-forecast command for cumulative series.
- Preserve the established history format and verify numerical results against pre-extraction fixtures.
