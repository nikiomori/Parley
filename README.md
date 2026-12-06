<p align="center">
  <img src="docs/media/icon.png" alt="" width="128">
</p>

<h1 align="center">Parley</h1>

<p align="center">
  <b>Translation that drops out of your Mac's notch.</b><br>
  Press ⌥Space, paste, press ⌘↩. Your Markdown comes back intact, translated by the model you pick:<br>
  Apple's on-device model, your ChatGPT plan, a cloud API, or a local server.
</p>

<p align="center">
  macOS 14+ · iPadOS 17.4+ · native Swift · no dependencies · no telemetry · MIT
</p>

<p align="center">
  <a href="#models">Models</a> · <a href="#build-and-run">Build</a> · <a href="#ipad">iPad</a> · <a href="#shortcuts">Shortcuts</a> · <a href="#privacy">Privacy</a>
</p>

![Parley's shelf open under the notch: French Markdown detected, English chosen as the target](docs/media/demo.gif)

<p align="center"><sub><a href="docs/media/demo.mp4">Watch as MP4</a>. Recorded before any key was added, so the right side asks for one.</sub></p>

- **Lives in the notch.** Hover the notch or press ⌥Space and a black shelf opens over the menu bar.
  Macs without a notch get a menu bar icon that drops the same shelf.
- **Or docks to the side.** One click turns the shelf into a column at the screen edge that stays
  put while you work.
- **The text picks the direction, not the label.** Detection runs on your Mac. If the label says
  English but you typed French, Parley translates from French and offers *Treat as English*.
- **Language lock.** Pick two languages. Text in the first goes to the second; everything else goes
  to the first.
- **Markdown in and out.** Input is styled as you type; the result is rendered. **Copy** gives rich text,
  **Copy Markdown** (⌘⇧C) gives the source.
- **Tables, box-drawn ones too.** Tables show as clean rows with hairlines between them. A table a terminal printed (┌─┬─┐ │ ├─┼─┤, or +---+) goes to the model
  as a Markdown table and comes back drawn as a box, its columns resized to the translated text.
- **Tell it what the text is.** Tag the text as code, a formal document, casual chat, or slang about
  gaming, tech or finance, and the model uses that register and vocabulary.
- **Files.** Open, or drop anywhere on the shelf (or onto the notch), text, Markdown, code, subtitles, Word, RTF, HTML or PDF. Save the
  translation next to the original as `report.fr.md`.
- **Room for long translations.** Once there's a translation, its card takes the larger share, and the
  shelf grows down toward the Dock while a long one comes in.
- **You trigger it.** Translation runs on the button (⌘↩). Turn on *paste to translate* to start it when
  you paste into an empty field.
- **Any model.** Pick a provider and model for the Fast and Quality buttons. If one fails, the other
  takes over, except that text meant for your Mac never goes to the cloud unasked: the shelf offers
  Quality instead. No key yet? The shelf offers Apple's on-device model instead.
- **Know what it costs.** Each translation shows its cost, or *free* when it ran on your Mac.
  Settings › Usage totals translations, tokens and estimated cost over the last 30 days. OpenRouter
  reports each request's cost; for other APIs, enter the model's price.

## Screenshots

| The label says English, the text is French | Docked to the side | Models |
| --- | --- | --- |
| <img src="docs/media/shelf-mismatch.png" alt="The source pill reads French, not English, with an offer to translate it as English anyway" width="520"> | <img src="docs/media/dock.png" alt="Parley docked as a tall black column" width="200"> | <img src="docs/media/settings-model.png" alt="Model settings: Apple Intelligence on device for Fast, ChatGPT plan for Quality, with Continue with ChatGPT" width="320"> |

## Models

| | Provider | What you need |
| --- | --- | --- |
| API key | OpenAI, Anthropic, Google Gemini, OpenRouter, Mistral, Groq, DeepSeek, xAI | A key from the provider. Settings › Model › Models › *Load from…* lists what your key can use. |
| ChatGPT plan | OpenAI | **Continue with ChatGPT** in Settings or the shelf. Uses your Plus or Pro plan through OpenAI's [Sign in with ChatGPT](https://developers.openai.com/siwc/quickstart). |
| On this Mac | Apple Intelligence | macOS 26 or later with Apple Intelligence on. Free, private, offline. The default Fast model when it's available, so Parley translates with no setup. |
| Local server | Ollama, LM Studio, any OpenAI-compatible URL | The server running, with a model pulled. |

**Why only ChatGPT among plans?** OpenAI is the only provider whose terms let another app use a
subscription, through its official Sign in with ChatGPT. Claude and Google plans are left out on
purpose; use their API keys instead. On the plan, Parley shows *Using ChatGPT plan* with a
**Manage usage** link, and when the limit is reached it says so and points to
[your usage settings](https://chatgpt.com/settings/usage) instead of retrying.

**Cheapest cloud start:** Google Gemini's free API tier, with a key from
[AI Studio](https://aistudio.google.com/apikey).

## Requirements

- macOS 14 Sonoma or later (Apple's on-device model needs macOS 26)
- For the iPad app: iPadOS 17.4 or later (Apple's on-device model needs iPadOS 26)
- Xcode 26 / Swift 6.2 to build
- One of the models above

## Build and run

```sh
swift run                 # run from the terminal while developing
swift test                # language lock, stream parsers, cancel and cut-off, Markdown renderer
scripts/build-app.sh      # build/Parley.app, ad-hoc signed

# Real translations against the providers you list
PARLEY_LIVE=apple,ollama=qwen3:4b swift test --filter liveProviders
```

Copy `build/Parley.app` to `/Applications` for *Open at login* to work. For a build others can
download, sign with your Developer ID and notarize it:

```sh
SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
```

## iPad

The same panel as a full-screen app. The two cards sit side by side in a wide window and stack in a
narrow one. Open the `Parley.swiftpm` folder in Xcode, pick your team under Signing & Capabilities,
choose your iPad and run.

What differs from the Mac:

- No notch, no global shortcuts and no **Replace**: iPadOS doesn't let an app read or change the
  selection in another one. With a keyboard attached, ⌘ ↩, ⌥ ⌘ ↩, ⌘ ⇧ C and Esc work as on the Mac.
- Ollama and LM Studio run on a Mac, so the iPad reaches them through **Custom** with the Mac's
  address, such as `http://your-mac.local:11434/v1`. Start Ollama with `OLLAMA_HOST=0.0.0.0` so it
  answers on your network.
- Sign in with ChatGPT opens as a sheet over Parley instead of in Safari.
- The app icon is a placeholder, and `parley://` links are Mac only.

## Shortcuts

| Action | Keys |
| --- | --- |
| Open or close Parley | ⌥ Space |
| Translate the selection in any app | ⌥ ⇧ T |
| Translate | ⌘ ↩ |
| Translate with the Quality model | ⌥ ⌘ ↩ |
| Stop, or close the shelf | Esc |
| Copy translation as Markdown | ⌘ ⇧ C |

⌥ ⇧ T and **Replace** read and write the selection in other apps, so macOS asks for Accessibility
access the first time. Apps that don't expose their selection to Accessibility, such as Chrome and
Electron apps, get a ⌘C or ⌘V pressed for them, and the clipboard is put back afterwards. Ad-hoc
builds may need access granted again after each rebuild. If another app already holds a shortcut
(Alfred and the ChatGPT app both use ⌥ Space), Settings › Shortcuts marks it.

## Links for Shortcuts, Raycast and Alfred

| Link | Does |
| --- | --- |
| `parley://open?text=Bonjour` | Opens the panel with that text |
| `parley://open?from=en` | Sets the source label (`auto` for detection) |
| `parley://open?dock=1` | Docks to the side (`0` returns to the notch) |
| `parley://settings?tab=model` | Opens Settings, optionally on a tab (`general`, `languages`, `model`, `shortcuts`, `usage`) |

Links never start a translation, so a web page can't spend your OpenRouter credits.

## Privacy

Language detection runs on your Mac with Apple's NaturalLanguage framework. The only network request
is the translation itself: your text and the system prompt go to the provider you chose, and with
Apple's model or a local server they don't leave your Mac at all. Keys live in your login Keychain.
There is no analytics and no telemetry.

## How it's built

Swift Package Manager, AppKit windows around one SwiftUI view, no third-party dependencies. The iPad app
is the same view in a SwiftUI window: `Parley.swiftpm` is a second manifest over the same `Sources`,
because Xcode builds a package as an app only from a `.swiftpm` folder.

| File | Job |
| --- | --- |
| `AppDelegate.swift` | Notch shelf, side dock, status item, hotkeys, Settings window |
| `System.swift` | The panel, notch hover strip, Carbon hotkeys, Accessibility selection |
| `iPadApp.swift` | The iPad app: the panel in a window, wide or stacked, Settings on a sheet |
| `TranslatorView.swift` | The black panel UI shared by shelf and dock |
| `TextViews.swift` | Markdown editor (paste hook, Esc) and rendered output |
| `Markdown.swift` | Live input styling, Foundation-based rendering, clipboard |
| `TextTable.swift` | Box-drawn tables to Markdown for the model, and back to boxes |
| `TranslationController.swift` | State, Fast/Quality routes, fallback, streaming, cancel, reading files |
| `Providers.swift` | Every provider: endpoint, key link, suggested models, setup notes |
| `Engines.swift` | Chat Completions, Anthropic Messages, Apple Foundation Models |
| `Usage.swift` | Token usage from every stream format, pricing, the 30-day log |
| `ChatGPTAccount.swift` | Sign in with ChatGPT (PKCE, loopback redirect, refresh, sign-out) and plan-usage streaming with OpenAI's limit errors |
| `Language.swift` | Detection and the language lock rule |
| `SettingsView.swift`, `Prefs.swift`, `Keychain.swift` | Settings and storage |

## Contributing

Issues and pull requests are welcome. Keep changes small, run `swift test` before you open a pull
request, and add a test to `Tests/ParleyTests` when you change the language rule, the stream parser or
the Markdown renderer.

## License

[MIT](LICENSE)
