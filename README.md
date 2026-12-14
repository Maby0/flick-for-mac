# Flick for Mac

A ⌘Tab replacement for macOS that knows who is waiting on you.

- **Every window is its own row.** A second Chrome window, a call window and web apps
  such as LinkedIn or Gmail each get a row, in most recently used order.
- **One key per app.** With the list open, press an app's letter to jump straight to it.
- **Suggestions beside the list.** "Reply to Alex" or "Open LinkedIn: 2 new", worked
  out from unread chats and tab titles by simple rules.
- **Go to.** ⌥Space opens a box: type a few letters to jump to a WhatsApp chat, an app
  or a web app.

Flick runs entirely on your Mac. It contains no AI model, calls no AI service and makes
no network requests of any kind.

## Install

Requires macOS 14 or later.

### Download

Get `Flick-<version>.zip` from the [latest release](https://github.com/Maby0/flick-for-mac/releases/latest),
unzip it and move `Flick.app` to Applications. The download is for Apple silicon Macs.

### Build from source

```sh
git clone https://github.com/Maby0/flick-for-mac.git
cd flick-for-mac
scripts/bundle.sh --open
```

This needs the Xcode command line tools (`xcode-select --install`). The app is built
into `build/Flick.app`.

### First launch

Flick is not notarised by Apple, so a downloaded copy is blocked the first time you
open it. Open System Settings, go to Privacy & Security, and choose "Open Anyway".

## Permissions

| Permission | Needed | What it is for |
| --- | --- | --- |
| Accessibility | Yes | Window titles and Dock badges, and switching to a particular window |
| Automation: Google Chrome | Optional | Reading the titles of your web-app tabs and switching to them |
| Full Disk Access | Optional | Reading WhatsApp chats for Go to and suggestions, and a one-off import of your app history |

Each one is listed with its current state in Settings, under Permissions.

## Keys

| Key | Action |
| --- | --- |
| ⌘Tab | Open the list. A quick tap switches straight to the top row |
| Tab, j / k, ↓ / ↑ | Move down / up |
| Release ⌘, or Return | Switch to the selected row |
| An app's letter | Jump to that app. The same letter again steps through its windows |
| ⇧ + letter | Give the highlighted app that letter |
| 1 to 5 | Run that suggestion |
| ⌥1 to ⌥5 | Clear that suggestion until something new arrives |
| → | Into the suggestions pane |
| Esc | Close |
| ⌥Space | Go to |

## Where things live

- Settings: `~/.config/flick/config.json` (edited from the Settings window)
- Data: `~/Library/Application Support/Flick/` (the switch log, a debug log)

Nothing in either place leaves your Mac.

## Development

- `swift test` runs the tests for the core logic.
- `Sources/FlickCore` is plain Foundation and also builds on Linux.
- `Sources/FlickMac` and `Sources/Flick` are the macOS app.

## Licence

MIT. See [LICENSE](LICENSE).
