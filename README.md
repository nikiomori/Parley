# Parley

A native macOS translator that grows out of the notch. Select or paste text, press ⌘↩, and get a
Markdown-faithful translation streamed from any model on [OpenRouter](https://openrouter.ai).

![Parley's shelf open under the notch: French Markdown detected, English chosen as the target](docs/media/demo.gif)

<sub>[Watch as MP4](docs/media/demo.mp4). Recorded before an OpenRouter key was added, so the right side asks for one.</sub>

- **Lives in the notch.** Hover the notch or press ⌥Space and a black shelf opens over the menu bar.
  Macs without a notch get a menu bar icon that drops the same shelf.
- **Or docks to the side.** One click turns the shelf into a column at the screen edge that stays
  put while you work.
- **The text picks the direction, not the label.** Detection runs on your Mac. If the field says
  English but you typed French, Parley translates it anyway and offers *Keep English*.
- **Language lock.** Pick two languages. Text in the first goes to the second; everything else goes
  to the first.
- **Markdown in and out.** Input is styled as you type; the result is rendered. Copy gives rich text,
  Markdown gives the source.
- **You trigger it.** Translation runs on the button (⌘↩). Optional *paste to translate* starts it when
  you paste into the empty field.
- **Your key, your model.** Bring an OpenRouter key (stored in Keychain) and choose a Fast and a
  Quality model. If one fails, OpenRouter falls back to the other.

## Screenshots

| The label says English, the text is French | Docked to the side | Settings |
| --- | --- | --- |
| <img src="docs/media/shelf-mismatch.png" alt="The source pill reads French, not English, with a note offering Keep English" width="520"> | <img src="docs/media/dock.png" alt="Parley docked as a tall black column" width="200"> | <img src="docs/media/settings.png" alt="Settings: paste to translate, open on notch hover, open at login" width="320"> |

## Requirements

- macOS 14 Sonoma or later
- Xcode 26 / Swift 6.2 to build
- An OpenRouter API key: <https://openrouter.ai/keys>

## Build and run

```sh
swift run                 # run from the terminal while developing
swift test                # language lock, stream parser and Markdown renderer
scripts/build-app.sh      # build/Parley.app, ad-hoc signed
```

Copy `build/Parley.app` to `/Applications` for *Open at login* to work. For a build others can
download, sign with your Developer ID (`SIGN_IDENTITY="Developer ID Application: …"`) and notarize it.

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
access the first time. Ad-hoc builds may need it granted again after each rebuild.

## Links for Shortcuts, Raycast and Alfred

| Link | Does |
| --- | --- |
| `parley://open?text=Bonjour` | Opens the panel with that text |
| `parley://open?from=en` | Sets the source label (`auto` for detection) |
| `parley://open?dock=1` | Docks to the side (`0` returns to the notch) |
| `parley://settings` | Opens Settings |

Links never start a translation, so a web page can't spend your OpenRouter credits.

## Privacy

Language detection runs on your Mac with Apple's NaturalLanguage framework. The only network request
is the translation itself: your text and the system prompt go to OpenRouter and the model you chose.
The key lives in your login Keychain. There is no analytics and no telemetry.

## How it's built

Swift Package Manager, AppKit windows around one SwiftUI view, no third-party dependencies.

| File | Job |
| --- | --- |
| `AppDelegate.swift` | Notch shelf, side dock, status item, hotkeys, Settings window |
| `System.swift` | The panel, notch hover strip, Carbon hotkeys, Accessibility selection |
| `TranslatorView.swift` | The black panel UI shared by shelf and dock |
| `TextViews.swift` | Markdown editor (paste hook, Esc) and rendered output |
| `Markdown.swift` | Live input styling, Foundation-based rendering, clipboard |
| `TranslationController.swift` | State, model choice, streaming, cancel |
| `OpenRouter.swift` | Request, server-sent events parser, error mapping |
| `Language.swift` | Detection and the language lock rule |
| `SettingsView.swift`, `Prefs.swift`, `Keychain.swift` | Settings and storage |

## Contributing

Issues and pull requests are welcome. Keep changes small, run `swift test` before you open a pull
request, and add a test to `Tests/ParleyTests` when you change the language rule, the stream parser or
the Markdown renderer.

## License

[MIT](LICENSE)
