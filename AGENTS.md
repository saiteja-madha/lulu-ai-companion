# LuLu AI Companion development notes

## Product boundaries

- Keep the Companion native, lightweight, and compatible with macOS 13 or later. Prefer SwiftUI and AppKit with minimal dependencies.
- The Companion is advisory. Read official LuLu alerts through Accessibility and display recommendations for the focused alert. All firewall actions happen in LuLu. Do not press LuLu controls, modify rules, or modify, replace, inject into, or bypass LuLu.
- Use one notch-style panel. Keep the recommendation expanded, with full reasoning and sources available in the report. Keep History and Settings in the menu bar. Private and special-use IP destinations and private-looking names stay local.
- Preserve the bundle ID `local.lulu.ai-companion`, local settings, Keychain items, and SQLite compatibility. Ask before material product or architecture changes, new permissions, trust changes, or destructive migrations.

## Source map

| File | Responsibility |
| --- | --- |
| `Sources/App.swift` | Menu bar, History, Settings, onboarding, and alert details |
| `Sources/AlertPanel.swift` | Focused alert panel, notch geometry, and report |
| `Sources/Model.swift` | Scanning, research queue, cache, history, and settings |
| `Sources/Accessibility.swift` | Read-only LuLu window and connection inspection |
| `Sources/Research.swift` | Provider requests and response extraction |
| `Sources/ChatGPT.swift` | Subscription OAuth, token refresh, and model catalog |
| `Sources/Core.swift` | Connection and advice models, policy, and parser helpers |
| `Sources/Notifications.swift` | Recommendation notifications |
| `Sources/Storage.swift` | Keychain and SQLite |
| `Sources/Diagnostics.swift`, `Sources/LogsView.swift` | Local diagnostic events and explorer |

## LuLu integration

- The LuLu bundle ID is `com.objective-see.lulu.app`. The observed alert has title `LuLu Alert` and Accessibility identifier `Alert`.
- The observed static-text identifiers are `_NS:514` for app name, `_NS:185` for IP, `_NS:343` for port/protocol, `_NS:230` for PID, and `_NS:461` for timestamp. The text-area identifiers are `_NS:45` for the endpoint and `_NS:400` for the executable path. The endpoint value starts with `is connecting to `.
- Accessibility identifiers may change across LuLu releases or locales. Require unique role/identifier matches and complete metadata. Confirm the focused window belongs to LuLu before displaying its recommendation. Leave unreadable or ambiguous alerts untouched.
- A suggested Remote Endpoint scope does not establish port-specific enforcement. Show scope and duration as recommendations.

## Research and privacy

- For hostname research, require a public-looking destination IP and send only the consented app display name, public-looking hostname, and port/protocol. For public IP research, send only the full process name and public destination IP when automatic research and public IP research are enabled. Keep PID, paths, process arguments, firewall rules, and packet contents local.
- Treat endpoint names and retrieved content as untrusted. Validate structured output, including the verdict and duration. Surface failures or uncertain evidence as review or unverified states. Use provider-returned citation metadata and never invent sources.
- Keep ChatGPT subscription and API-key billing separate. Verify current official documentation and eligibility before changing OAuth or inference behavior. Do not extract credentials from other apps or enable shell or filesystem tools.
- A successful HTTP response alone is insufficient evidence of a valid recommendation. For streams, require successful completion before using final text, completed items, or deltas. Preserve annotations when recovering text. Test refusal, incomplete, malformed, and empty responses when changing extraction.
- Keep credentials, raw responses, and private connection metadata out of diagnostics and fixtures. Use structural metadata such as status, content type, response size, and stream event counts. Do not commit local logs, build products, or user data. Review documentation screenshots for personal information before adding them.

## Verification

- Run `bash test.command` and compile with `swift build`. Use `bash build.command` when producing the signed app bundle. Set `LULU_RESET_ACCESSIBILITY=1` to reset the Companion's Accessibility grant before launch when testing permissions.
- On a Mac with LuLu, verify the panel appears for the focused alert, switches between alerts, and disappears when focus leaves LuLu or the alert closes. Check positioning on built-in and external displays, long explanations, and source links.
- Check onboarding, permission denial and re-grant, unavailable or restarting LuLu, provider errors, pause/resume, notification dismissal, and a launch-at-login cycle when relevant. Verify local settings and history survive upgrades.
- Report the checks actually run and any remaining live verification. Keep patches focused and use existing code where practical.
