# Pastetron

An open source clipboard manager for macOS. It lives in the menu bar and keeps a searchable history of what you copy.

**Status:** early development. v0.1.0, the first version, is in progress: it records text, rich text and links, and shows them in a side panel or window. See [PLAN.md](PLAN.md) for the full requirements and version order.

## Planned features

These arrive in stages, from v0.1.0 to v0.6.0. [PLAN.md](PLAN.md) lists what each version adds.

- Local history of copied text, rich text, links and images, without duplicates
- Search, and a global shortcut to open the history
- A side panel or a standalone window, whichever you prefer
- Pasting straight into the app you were using
- Optional iCloud sync, which keeps the same history on all your Macs

### Privacy

Clipboard history is sensitive, so the defaults are cautious:

- History is kept locally for 24 hours unless you choose to keep it longer.
- iCloud sync is off until you turn it on.
- Items that apps mark as concealed or transient, as password managers can do, are never recorded.
- You can choose apps to ignore. The built-in macOS password apps are ignored from the start.

## Requirements

- macOS 27

## Build it yourself

### Build requirements

- macOS 27
- Xcode 27

### App signature

The project is set up with the maintainer's signing team, so choose one of these two ways to sign your own build. Both put the app in `build/Build/Products/Release/Pastetron.app`.

#### Signed locally

No Apple Developer account needed:

```sh
make build-local
```

Two planned features will be limited in a locally signed build:

- iCloud sync will not work, because it needs a developer team.
- Pasting into other apps may need its Accessibility permission granted again after each rebuild.

#### Signed with your own team

Create a file named `Local.xcconfig` next to `Signing.xcconfig`, with your own team ID and bundle ID:

```text
DEVELOPMENT_TEAM = YOURTEAMID
APP_BUNDLE_IDENTIFIER = com.example.Pastetron
```

Then build:

```sh
make build
```

Git ignores `Local.xcconfig`, and Xcode uses its values too.

### Other commands

- `make test` runs the tests, signed locally.
- `make clean` deletes the `build` folder.

## Project layout

- `Pastetron/`: the app (SwiftUI, Swift 6)
- `PastetronTests/`: unit tests (Swift Testing)

Both folders are synchronized with the Xcode project, so files added on disk join the matching target automatically.

## Contributing

Pastetron is built around my own preferences for what a clipboard manager should do. Input is welcome, whether as suggestions, ideas, thoughts or pull requests.

## License

Pastetron is available under the [MIT License](LICENSE).

The license does not cover the Pastetron name or icon. If you distribute a modified version, give it your own name and icon.
