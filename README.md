# LuLu AI Companion

A macOS companion for Objective-See LuLu. It reads the focused LuLu alert and shows an AI recommendation in a notch-style panel. You make firewall decisions in LuLu.

## Getting started

Requires macOS 13 or later, LuLu, and the Xcode Command Line Tools.

1. Quit any running copy of the Companion and run `bash build.command` from this folder. The script builds, signs, and opens the app.
2. Follow onboarding to grant Accessibility and configure an AI provider. Notifications are optional.
3. Enable automatic research if you want to send eligible connection details to your chosen provider. Focus a LuLu alert to see its research status or recommendation.

The build script clears the Companion's Accessibility entry before launch. Re-enable it in **System Settings → Privacy & Security → Accessibility** after rebuilding. The app is signed ad hoc by default. To use an existing signing identity, set `LULU_SIGNING_IDENTITY` when running the script.

## Providers

Choose OpenAI, Gemini, Anthropic, or OpenRouter with an API key, or try the **ChatGPT subscription** preview. For ChatGPT, select **Continue with ChatGPT**, finish sign-in in your browser, and choose an available model. Subscription access and API-key billing are separate.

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
- The menu bar opens **History** and **Settings**. History records AI recommendations. A recommendation notification opens the corresponding alert details.
- Pause monitoring in Settings to stop starting new research requests. When the LuLu alert closes, its panel and notification are cleared.

## Privacy and local data

Automatic research is off by default. When enabled, research sends the app display name, public-looking hostname, and port/protocol to the selected provider. IP-only and private-looking destinations are excluded. Source links are provider-reported. A recommendation without supporting sources may require review.

Credentials are stored in Keychain. The local SQLite store retains up to 1,000 history entries and caches recommendations for 24 hours. Each app session allows up to 40 research requests.

## Troubleshooting

Open **Settings → Diagnostics → Open Logs Explorer** to investigate sign-in, provider, or response parsing issues. The explorer retains the latest 500 diagnostic events locally. Review copied diagnostics before sharing them.

**Known issue:** The notch description can show a raw Markdown citation and repeat the same source as a clickable link in the footer. Example: an EA background-service alert displayed both a raw `[help.ea.com](https://…)` citation and the footer link.

## Development

Run `bash test.command` for policy, parser, and history compatibility checks. Use `swift build` to compile the Swift package. See [development notes](AGENTS.md) for integration checks.
