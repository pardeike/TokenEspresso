# Changelog

## 1.1.0

- Accept lower readings inside a window when the provider gave an allowance back and kept its reset date. Three readings that never fall over at least nine minutes prove it.
- Keep the readings from before the return. The history chart shows the drop, and the forecast still knows the whole window.

## 1.0.0

- Add provider-independent usage models, JSONL history storage and continuity checks.
- Add display and verified reporting policies with shared forecast calculations.
- Add optional Codex and Claude authentication and usage clients.
- Add optional SwiftUI prediction cards and history charts for macOS and iOS.
- Add the quota-forecast command for cumulative series.
- Preserve the established history format and verify numerical results against pre-extraction fixtures.
