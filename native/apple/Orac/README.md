# Orac for the iPhone, the iPad and the Mac

This app shows the pages of your Orac. So a new panel is in the app at the same moment as in a browser. The app adds what a web page cannot do. So far, that is this:

- It finds Orac at home by itself, also when your computer gets a new address.
- On an iPhone, you feel a small tick when you push a key.
- A key that you hold ends when your finger lifts, also when the page does not hear of it.
- No grey bar stands above the keyboard of the phone.
- When Orac is away, the app says so in one line. The page comes back by itself.
- You can speak to Claude. Push the microphone on any page: the chat opens, the app listens, and your words appear in the field. Only you send them, with the arrow.

The app is not in the App Store yet, and nobody has it on a real iPhone yet. You can build it for your own Mac and for a simulator.

## How it finds your house

1. Open the app. Your phone or your Mac asks if Orac may look on your home network. Allow it.
2. The app looks for Home Assistant, which announces itself there, and asks for Orac on the same computer.
3. Your rooms are there.

If no Orac answers, the app says what to do. If Orac and Home Assistant run on two computers, type the address of Orac.

**A second house,** eg one by the sea: open the app there. It does not find the first house, and shows the name of the new one. Push that. You can also type the address: hold the icon of the app, and push `Another address`. On a Mac, that is in the menu `File`. A house has its name from [its files](../../../docs/files.md#a-house-location). Without one, both are called `Home`, so give the second one a name.

From then on, the app opens the house that answers. For the other one, push the name of the house on the page `Rooms`. To take a house off the list, hold its name and push `Forget`.

## Build it

You need a Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen), which makes the Xcode project from `project.yml`.

```bash
brew install xcodegen
cd native/apple/Orac
xcodegen generate
open Orac.xcodeproj
```

In Xcode, choose `My Mac` or a simulator, and push Run. The app looks for an Orac at home. After three seconds with no answer, it also shows a field for an address. For the made-up house on the same Mac, type `localhost:4640`. Without a number, the app takes the port 4650, as an installed Orac has it.

A new file in `App` or in `Tests` is in the project after the next `xcodegen generate`.

## Run its tests

```bash
xcodebuild -project Orac.xcodeproj -scheme Orac -destination 'platform=macOS' test
```

The tests run on the Mac, with a made-up Orac inside the app. They open no window, and none of them uses the microphone or looks on your network. `mix precommit` does not run them, and GitHub does not run them either, because nothing of Orac runs on a Mac there.

So before you send in a change of the app, or of a file in the next table, run this one in the top folder of the repo:

```bash
test/apple.zsh
```

It runs the same tests, and looks at the code and at the app as TestFlight would get it. It takes about a minute.

## What the app and the pages share

`Tests/SameTests.swift` compares both sides. When one side changes, change the other one too.

| In the pages                              | In the app                                         |
| ----------------------------------------- | -------------------------------------------------- |
| `assets/js/messages.json`                 | `App/Words.swift`                                  |
| The two lines in `OracWeb.Screens.lost/1` | `App/Silence.swift`                                |
| The name of the tile in `OracWeb.LetIn`   | `App/Silence.swift`                                |
| The ports in `config/runtime.exs`         | `App/Address.swift`                                |
| The colours in `assets/css/app.css`       | `App/Colours.xcassets`                             |
| `priv/static/images/icon.svg`             | `App/AppIcon.icon`                                 |
| `priv/static/fonts`                       | Nothing to change. The build takes them from there |

`messages.json` has each word that a page and the app can say to each other. A word that one side does not know does nothing. So an old app works with a new Orac, and a new app with an old one. Never give a word another meaning. Take a new word.

## What the app never does

- It opens only the pages of the house. Every other link opens in the browser.
- It has no address of a house in it. It finds your house or asks for the address, and keeps the houses that you have opened.
- It sends no sound anywhere. The device itself writes down what it hears, with Apple's part for that. A device gets each language from Apple once.
- It never listens by itself. It stops when you send, type, leave the chat or leave the app, 15 seconds after your last word, and after a minute in any case.
- It sends nothing to Anthropic, the company that makes Claude, before you have said yes to that.
- To find your house and to show it, the app asks only two computers: the one with Home Assistant, and the one with your Orac. Orac has no https at home, so the app allows http.
