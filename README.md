# LuLu AI Companion

A macOS companion for Objective-See LuLu. It reads the focused LuLu alert and shows an AI recommendation in a notch-style panel. You make firewall decisions in LuLu.

This was built as a quick prototype to see whether AI recommendations could help with LuLu alerts. Feel free to try it using the steps below. Hopefully, LuLu adds something like this someday.

## Screenshots

<table>
<tr>
<th scope="col">Focused alert</th>
<th scope="col">Menu bar</th>
</tr>
<tr>
<td><a href="docs/screenshots/focused-alert.png"><img src="docs/screenshots/focused-alert.png" width="280" alt="Companion recommendation above the focused LuLu alert"></a></td>
<td><a href="docs/screenshots/menu-bar.png"><img src="docs/screenshots/menu-bar-preview.png" width="280" alt="macOS desktop with a magnified view of the open Companion menu"></a></td>
</tr>
<tr>
<th scope="col">History</th>
<th scope="col">Settings</th>
</tr>
<tr>
<td><a href="docs/screenshots/history.png"><img src="docs/screenshots/history.png" width="280" alt="History with an Allow recommendation selected"></a></td>
<td><a href="docs/screenshots/settings.png"><img src="docs/screenshots/settings.png" width="280" alt="Settings for the AI provider, research privacy, and monitoring"></a></td>
</tr>
</table>

## Getting started

Requires macOS 13 or later, LuLu, and the Xcode Command Line Tools.

1. Quit any running copy of the Companion and run `bash build.command` from this folder. The script builds, signs, and opens the app.
2. Follow onboarding to grant Accessibility and configure an AI provider. Notifications are optional.
3. Enable automatic research if you want to send eligible connection details to your chosen provider. Focus a LuLu alert to see its research status or recommendation.

To keep the Accessibility grant across code changes, use the same Apple Development signing identity for each build. Run `security find-identity -v -p codesigning` to find its hash, then build with `LULU_SIGNING_IDENTITY='<identity hash>' bash build.command`. To reuse the identity automatically, save its hash as the only line in the ignored `.lulu-signing-identity` file at the repository root. An explicit `LULU_SIGNING_IDENTITY` overrides that file. After switching from ad hoc signing, you may need to grant Accessibility once in **System Settings → Privacy & Security → Accessibility**. The default ad hoc signature can change when the code changes, so macOS may ask again.

Use `LULU_RESET_ACCESSIBILITY=1 bash build.command` when you want to clear the Companion's grant for permission testing.

## Providers

Choose OpenAI, Gemini, Anthropic, or OpenRouter with an API key, or try the **ChatGPT subscription** preview. For ChatGPT, select **Sign in with ChatGPT…**, finish sign-in in your browser, and choose an available model. Subscription access and API-key billing are separate.

If LuLu prompts for the Companion's own requests, review the destination for your selected provider:

| Provider | HTTPS hosts |
| --- | --- |
| OpenAI API | `api.openai.com` |
| ChatGPT subscription | `auth.openai.com`, `api.openai.com` |
| Gemini | `generativelanguage.googleapis.com` |
| Anthropic | `api.anthropic.com` |
| OpenRouter | `openrouter.ai` |

Model availability and web research vary by provider and account.

## Using the Companion

- The expanded notch follows the focused LuLu alert. It shows the destination, recommendation, reasoning, and any suggested scope and duration. **Full report** shows the complete reasoning and available sources.
- Open **History** or **Settings** from the shield icon in the menu bar. Search History by app or destination, or filter by **Allow**, **Review**, **Block**, or **Error**. Select an entry to see the report and sources.
- If research fails, use **Retry research** while the matching LuLu alert is still open and automatic research is enabled. A recommendation notification opens the corresponding alert details.
- A displayed **Manual regex** can be copied for a rule you create separately in LuLu. The suggested duration applies to the alert recommendation.
- Pause monitoring in Settings to stop starting new research requests. When the LuLu alert closes, its panel and notification are cleared.

## Privacy and local data

Automatic research is off by default. When enabled, research sends the app display name, public-looking hostname, and port/protocol to the selected provider. If Include public IP alerts is enabled (the default), IP-only alerts with a public destination send the full process name and destination IP to the selected provider. Private or special-use addresses and private-looking hostnames stay local. Alerts excluded from cloud research can show local IP and process signature information. Source links come from provider citation metadata. Without supporting sources, the Companion shows **Review**.

Credentials are stored in Keychain. The local SQLite store retains up to 1,000 history entries and caches recommendations for 24 hours. Each app session allows up to 40 research requests.

## Troubleshooting

Open **Settings → Maintenance → View Logs…** to investigate sign-in, provider, or response parsing issues. The explorer retains the latest 500 diagnostic events locally. Review copied diagnostics before sharing them.

**Known issue:** The notch description can show a raw Markdown citation and repeat the same source as a clickable link in the footer. Example: an EA background-service alert displayed both a raw `[help.ea.com](https://…)` citation and the footer link.

## Development

Run `bash test.command` for policy, parser, and history compatibility checks. Use `swift build` to compile the Swift package. See [development notes](AGENTS.md) for integration checks.
