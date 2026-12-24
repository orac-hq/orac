# Orac for the iPhone, the iPad and the Mac

This app shows the pages of your Orac. So a new panel is in the app at the same moment as in a browser. The app adds what a web page cannot do. So far, that is this:

- On an iPhone, you feel a small tick when you push a key.
- A key that you hold ends when your finger lifts, also when the page does not hear of it.
- No grey bar stands above the keyboard of the phone.
- When Orac is away, the app says so in one line. The page comes back by itself.
- You can speak to Claude. Push the microphone on any page: the chat opens, the app listens, and your words appear in the field. Only you send them, with the arrow.

The app is not in the App Store yet, and the project cannot put it on a real iPhone yet. You can build it for your own Mac and for a simulator.

## Build it

You need a Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen), which makes the Xcode project from `project.yml`.

```bash
brew install xcodegen
cd native/apple/Orac
xcodegen generate
open Orac.xcodeproj
```

In Xcode, choose `My Mac` or a simulator, and push Run. The app asks for the address of Orac. For the made-up house on the same Mac, type `localhost:4640`. Without a number, the app takes the port 4650, as an installed Orac has it.

A new file in `App` or in `Tests` is in the project after the next `xcodegen generate`.

## Run its tests

```bash
xcodebuild -project Orac.xcodeproj -scheme Orac -destination 'platform=macOS' test
```

The tests run on the Mac, with a made-up Orac inside the app. They open no window, and none of them uses the microphone. `mix precommit` does not run them. GitHub runs them after each change of the app, and of a file in the next table. So run them before you send in such a change.

## What the app and the pages share

`Tests/SameTests.swift` compares both sides. When one side changes, change the other one too.

| In the pages                              | In the app                                         |
| ----------------------------------------- | -------------------------------------------------- |
| `assets/js/messages.json`                 | `App/Words.swift`                                  |
| The two lines in `OracWeb.Screens.lost/1` | `App/Silence.swift`                                |
| The colours in `assets/css/app.css`       | `App/Colours.xcassets`                             |
| `priv/static/images/icon.svg`             | `App/AppIcon.icon`                                 |
| `priv/static/fonts`                       | Nothing to change. The build takes them from there |

`messages.json` has each word that a page and the app can say to each other. A word that one side does not know does nothing. So an old app works with a new Orac, and a new app with an old one. Never give a word another meaning. Take a new word.

## What the app never does

- It opens only the pages of the house. Every other link opens in the browser.
- It has no address of a house in it. It asks for one, and keeps the one that answered last.
- It sends no sound anywhere. The device itself writes down what it hears, with Apple's part for that. A device gets each language from Apple once.
- It never listens by itself. It stops when you send, type, leave the chat or leave the app, 15 seconds after your last word, and after a minute in any case.
- It sends nothing to Anthropic, the company that makes Claude, before you have said yes to that.
- It asks nobody but your Orac. Orac has no https at home, so the app allows http, and only for its pages.
