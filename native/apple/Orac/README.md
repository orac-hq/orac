# Orac for the iPhone, the iPad and the Mac

This app shows the pages of your Orac. So a new panel is in the app at the same moment as in a browser. The app adds what a web page cannot do. So far, that is this:

- It finds Orac at home by itself, also when your computer gets a new address.
- Keys of your house stand on the Lock Screen, in the Control Center and on the Home Screen.
- You can ask Siri for the same things. Apple's new one, Siri AI, needs a shortcut for each of them. One more shortcut can take whole sentences.
- On an iPhone and an iPad, it shows your cameras, when an administrator has trusted that phone or tablet.
- On an iPhone, you feel a small tick when you push a key.
- A key that you hold ends when your finger lifts, also when the page does not hear of it.
- No grey bar stands above the keyboard of the phone.
- When Orac is away, the app says so in one line. The page comes back by itself.
- You can speak to Orac, when it has a key for Claude. Push the microphone on any page: the chat opens, the app listens, and your words appear in the field. Only you send them, with the arrow.
- On a Mac, the keys of a room are also in the menu bar.

The app is not in the App Store yet. You can build it for your own Mac and for a simulator.

## How it finds your house

1. Open the app. Your phone or your Mac asks if Orac may look on your home network. Allow it.
2. The app looks for Home Assistant, which announces itself there, and asks for Orac on the same computer.
3. Your rooms are there.

If no Orac answers, the app says what to do. If Orac and Home Assistant run on two computers, type the address of Orac.

**A second house,** eg one by the sea: open the app there. It does not find the first house, and shows the name of the new one. Push that. You can also type the address: hold the icon of the app, and push `Another address`. On a Mac, that is in the menu `File`. A house has its name from [its files](../../../docs/files.md#a-house-location). Without one, both are called `Home`, so give the second one a name.

From then on, the app opens the house that answers. For the other one, push the name of the house on the page `Rooms`. When you install Orac anew, that is a new house for the app, so push its name once. To take a house off the list, hold its name and push `Forget`. Then the app keeps nothing of it, eg no order of its rooms. A key of it on the Lock Screen stays there empty, until you take it away.

## Keys outside the app

On an iPhone and an iPad, a key of your house can stand outside the app, eg `Watch TV`, a lamp, all the lights of a room, or the `Off` of a room. Open the app at home once, so that it knows your house.

- **On the Lock Screen of an iPhone:** hold the Lock Screen, push `Customise`, and choose the Lock Screen. At the bottom, push the minus on one of the two keys, and then the plus.
- **In the Control Center:** swipe down from the top right corner. Push the plus at the top, and then `Add a Control`.
- **On the Home Screen:** hold an empty place. At the top left, push `Edit` (on an iPad, the picture there), and then `Add Widget`. This widget has four keys. To choose them, hold it and push `Edit Widget`.

In each place, type `Orac` to find the keys. On the Lock Screen and in the Control Center, push `Key`, then `Choose`, and take the key that you want.

You can push a key on the locked phone. If Orac has to ask first, eg before it turns a freezer off, the app opens with the question. When you are not at home, a key that you push shows that the house does not answer.

On the Lock Screen and in the Control Center, a key is yellow while its thing is on. The phone asks Orac for that only after a push outside the app, also one by Siri, and when you leave the app. So a key can show an old state, eg after somebody has pushed the switch on the wall. The yellow key of a device or a group never turns it on. Each other key does what the same key does in the app, also the yellow one of an activity. So one push on the key turns the lights off, also when it does not know yet that they are on.

## Cameras

On an iPhone and an iPad, the page `Devices` of a room also has its cameras. Push one: the phone looks at your face, or it asks for your finger or your code. Then the picture comes, with no sound. [The help of Orac](../../../packaging/app/DOCS.md#cameras) says how a camera comes into Orac, and how an administrator trusts your phone.

The picture ends when you go back, when you open another app, and when the phone locks. A Mac shows only the name of a camera, because nobody can trust a Mac yet.

## Siri

On an iPhone and an iPad, you can ask Siri for what these keys do. Open the app at home once, so that Siri knows the names of your house.

**Apple's new Siri, called Siri AI, does not take these sentences yet.** It [understands only the kinds of actions that Apple has listed](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview), and none of them turns on a lamp or a TV. Apple [plans to open it to all apps in 2027](https://developer.apple.com/news/?id=gdk2umrf). Until then, make [a shortcut of your own](#a-shortcut-of-your-own). Nobody has tried the sentences with the older Siri yet.

| You say, eg                       | What it does                                                        |
| --------------------------------- | ------------------------------------------------------------------- |
| "Watch TV with Orac"              | It starts this activity                                             |
| "Turn on Reading Lamp with Orac"  | It turns on a lamp, a plug or a group                               |
| "Ask Orac to turn off the lights" | It turns off a lamp, a plug or a group                              |
| "Turn off Living Room with Orac"  | It does what the `Off` of the room does. The lamps stay as they are |

- The sentences are only in English.
- Each sentence needs the word "Orac". Without it, Siri does not ask this app.
- When several rooms have the same name for a thing, Siri asks for the room. You can also say it at once, eg "Turn off Kitchen Lights with Orac" or "Watch TV in Living Room with Orac".
- Siri asks first in the same cases as Orac's own voice: before a room goes off, before the `Off` of a thing whose file has the line `ask`, eg a freezer, and before the `Off` of a plug while its file does not say what is in it.
- After a change of a name in your files, open the app once more. Then Siri knows the new one.
- In a big home, Siri does not know each lamp, because an app can give it only so many names. It knows the rooms and the groups first.
- Siri works only at home, as the app does.
- Siri can do this on the locked phone too, as a key on the Lock Screen does. If you do not want that, turn off `Allow Siri When Locked` in the settings of Siri.

Siri is Apple's, and it is not a part of this app. The page `Siri` in the Settings of your phone says what goes to Apple: the sound of what you say, only its words, or neither. Your phone can also send names from your apps there, so that Siri understands you better. And Apple [may take such names out of apps](https://developer.apple.com/documentation/appintents/app-shortcuts) to train its models, with nothing that says whose they are. It does not say if the names from your home are among them. If you do not want Siri to use them, open `Excluded Apps` on the same page, and add Orac. This list is there since iOS 27.2. No other part of the app needs Siri.

### A shortcut of your own

Siri AI takes a shortcut by the name that you give to it, and that sentence needs no "Orac". We have tried this on an iPhone, with an activity. These are the steps on iOS 27. On iOS 26, the first two are different: push the plus at the top right, and then `Search Actions`. Write "Orac", and push `Start`.

1. Open Apple's app `Shortcuts`, and push `New Shortcut`, or the round plus at the bottom. If neither is there, push `All Shortcuts` first.
2. Push `Edit` at the top right, and then `Search`. Write "Orac", and push `Start`.
3. Push the blue word `Activity`, and choose eg `Watch TV`. If several rooms have it, take the one with your room in its name, eg `Watch TV in Living Room`.
4. Push `Start` at the top, and then `Rename`. Write a name that nothing else at home has, eg "Film night", and push the key with the check mark.
5. Push the play key at the bottom right. The TV comes on. Then push `Done`.
6. Say "Hey Siri, film night."

Each activity needs a shortcut of its own. For a lamp, a plug or a group, take `Turn On` or `Turn Off` in step 2, and for a whole room, take `Turn Off`. The blue word in step 3 is `Name` then. With `Turn Off`, Siri asks first in the same cases as above.

### A shortcut for whole sentences

One shortcut can take whole sentences to Orac's chat. For that, Orac needs a key for Claude, and the app needs your yes to it: open the app, push the microphone, and speak to Orac once.

Then make a shortcut as above, with three differences. In step 2, push `Ask Orac`. Leave out step 3, so that Siri asks you for the sentence each time. And in step 4, write eg "Ask the house".

Say "Hey Siri, ask the house." Siri asks "What do you want to ask?", and you say eg "Turn on the lamp in the kitchen, and put milk on the shopping list." Then Siri says what Orac answers. We have tried this on an iPhone, by voice, with a question and with an order. [Privacy](../../../PRIVACY.md#who-else-gets-something) says what Siri gets.

- Name the room. Orac does not know in which one you are. Without a room, it asks before it turns on something that more than one room has.
- Siri asks first in the same cases as above, and in some more: before Orac turns on something that gets hot, before it takes away or moves an alarm, and before a search of the web that you have not asked for.
- Orac sets no timer this way. Ask Siri itself for one.
- "And the lamp too" works for ten minutes after your last sentence. Say "Hey Siri, ask the house" before it, as each time.
- An answer can take up to 25 seconds, eg after a search of the web. When Siri says "That took too long", some of it may be done already.
- This can work on the locked phone too. Then each person who asks your phone can hear your shopping list and your alarms. To stop that, turn off `Allow Siri When Locked` in the settings of Siri.

On a Mac, Apple has no sentences for an app. So make a shortcut there too, with the same four actions.

## On a Mac

Push Orac's icon in the menu bar. A small panel shows the keys of one room: its activities, its `Off`, its lights and its plugs. To take another room, push the name of the room. If Orac has to ask first, eg before it turns a freezer off, the window opens with the question.

The icon stays in the menu bar when you close the window. `Quit Orac` ends both. To have Orac there each time that you start your Mac, hold its icon in the Dock, and push `Options` and then `Open at Login`.

The keyboard works as in a browser on a computer. On every page, Tab goes from one key to the next one, a light line shows the place, and Enter then pushes that key. On the page `Files`, all else belongs to the text. On a page with a field or with ticks, eg `Trusted phones`, Escape goes back, and the rest belongs to the page. On the other pages, the keyboard also does this:

| Key on the keyboard | What it does                                                                                                                        |
| ------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| The arrows          | They push the arrows of a remote. On a page with tiles, they move from one tile to the next one. In the chat, up and down scroll it |
| Enter               | It pushes `OK` on a remote. On a page with tiles, it pushes the one that has the ring. In the chat, it sends your words             |
| Escape              | It pushes `Back` on a remote. It is the no to a question, and it ends the writing in a field. Else, it goes back                    |

## Build it

You need a Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen), which makes the Xcode project from `project.yml`.

```bash
brew install xcodegen
cd native/apple/Orac
xcodegen generate
open Orac.xcodeproj
```

In Xcode, choose `My Mac` or a simulator, and push Run. The app looks for an Orac at home. After three seconds with no answer, it also shows a field for an address. For the made-up house on the same Mac, type `localhost:4640`. Without a number, the app takes the port 4650, as an installed Orac has it.

`App` has the app, `Keys` has the keys outside it, and `Shared` has what both need. Xcode finds a new file in these folders by itself. After a change of `project.yml`, also one that comes with a `git pull`, run `xcodegen generate` again.

## Run its tests

```bash
xcodebuild -project Orac.xcodeproj -scheme Orac -destination 'platform=macOS' test
```

The tests run on the Mac, with a made-up Orac inside the app. They open no window, and none of them uses the microphone or looks on your network. Several classes run at the same time, each in a process of its own. So a test uses nothing that another one can change, eg a fixed port. `mix precommit` does not run them, and GitHub does not run them either, because nothing of Orac runs on a Mac there.

So before you send in a change of the app, or of a file in the next table, run this one in the top folder of the repo:

```bash
test/apple.zsh
```

It runs the same tests, and looks at the code and at the app as TestFlight would get it. It takes about a minute.

## What the app and the pages share

`Tests/SameTests.swift` compares both sides. When one side changes, change the other one too.

| In the pages                                            | In the app                                         |
| ------------------------------------------------------- | -------------------------------------------------- |
| `assets/js/messages.json`                               | `App/Words.swift`                                  |
| The name in `priv/static/app.webmanifest`               | `project.yml`                                      |
| The two lines in `OracWeb.Screens.lost/1`               | `App/Silence.swift`                                |
| The times before them in `assets/css/app.css`           | `App/Pages.swift`                                  |
| The name of the tile in `OracWeb.LetIn`                 | `App/Silence.swift`                                |
| The types in `OracWeb.AppKeys` and in `priv/types`      | `Shared/Key.swift`                                 |
| The states in `Orac.House.Tile` and `Orac.House.Device` | `Shared/Key.swift`                                 |
| The words on a tile in `OracWeb.Parts`                  | `Shared/Key.swift`                                 |
| `ASK_WAITS` in `assets/js/hands.js`                     | `Shared/Push.swift`                                |
| `@answers_within` in `OracWeb.AppController`            | `Shared/Door.swift`                                |
| "Orac could not answer that." in `Orac.Chat.Words`      | `App/Siri.swift`                                   |
| The name of the app in `OracWeb.AppCameras`             | `App/Pages.swift`                                  |
| The ports in `config/runtime.exs`                       | `Shared/Address.swift`                             |
| The addresses at home in `OracWeb.AtHome`               | `Shared/Address.swift`                             |
| The link in `OracWeb.TrustLink`                         | `App/TrustLink.swift`                              |
| `test/support/trust.json`                               | `App/PhoneKey.swift`                               |
| The colours in `assets/css/app.css`                     | `Shared/Colours.xcassets`                          |
| The size of the text in `assets/css/app.css`            | `App/CameraPlan.swift`                             |
| The way back in `OracWeb.Screens`                       | `App/CameraPlan.swift`                             |
| The signs in `OracWeb.Parts`                            | `App/Signs.xcassets`                               |
| `priv/static/images/icon.svg`                           | `App/AppIcon.icon`                                 |
| `priv/static/fonts`                                     | Nothing to change. The build takes them from there |

`messages.json` has each word that a page and the app can say to each other. A word that one side does not know does nothing. So an old app works with a new Orac, and a new app with an old one. Never give a word another meaning. Take a new word.

## What the app never does

- It opens only the pages of the house. Every other link opens in the browser.
- It does not take another Orac for yours by mistake. In another network, another Orac can have the same address. So the app asks which house answers, right before it opens a page or sends something, eg a push. A computer that pretends to be your Orac can still deceive the app, because Orac has no https at home. What the pages of one house keep, eg the order of its rooms, goes to no other house.
- It has no address of a house in it. It finds your house or asks for the address, and keeps the houses that you have opened.
- It sends no sound anywhere. The device itself writes down what it hears, with Apple's part for that. A device gets each language from Apple once. In some kinds of English, eg British and Australian, it also learns how the name Orac sounds. It does that by itself, and nothing comes from outside for it. Siri is no part of the app: see above.
- It keeps no picture of a camera. It shows one only while its page is in front, and gives it to no TV and to no small window over another app.
- It never listens by itself, but only right after you push something. It stops when you send, type, leave the chat or leave the app, 15 seconds after your last word, and after a minute in any case.
- It sends nothing to Anthropic, the company that makes Claude, before you have said yes to that. You take the yes back with the switch `Send what I say to Claude`. On an iPhone and an iPad, it is in the Settings, under `Apps` and `Orac`. On a Mac, it is in the menu `Orac`.
- To find your house and to show it, the app asks only two computers: the one with Home Assistant, and the one with your Orac. Only the picture of a camera can come straight from a service of its maker. Orac has no https at home, so the app allows http.

[One page](../../../PRIVACY.md) says all that leaves your home, and who gets it. It is also [on Orac's own site](https://builtwithorac.dev/privacy), and `Privacy` in the app leads there. On an iPhone and an iPad, it is at the end of the list of your houses. On a Mac, it is in the menu `Help`.
