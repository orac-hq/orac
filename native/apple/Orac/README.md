# Orac for the iPhone, the iPad, and the Mac

The app shows the same pages as a browser, and it adds what a web page cannot do:

- It finds Orac at home by itself, even if the computer with Orac gets a new address.
- It puts buttons on the Lock Screen, in the Control Center, and on the Home Screen. On a Mac, they are in the menu bar.
- You can ask Siri to do what these buttons do. Apple's new Siri AI needs [a shortcut](#a-shortcut-of-your-own) for this.
- You can speak to Orac, if it has a key for Claude. Push the microphone at the top right, and speak. Your words appear in the chat, and you send them with the arrow.
- On an iPhone or an iPad that an administrator has trusted, it shows your cameras.
- On an iPhone, you feel a small tick when you push a button.

For a Mac with Apple silicon and macOS 26 or newer, [download the app](https://github.com/orac-hq/orac/releases/latest/download/Orac.app.zip). Unpack the file, and move `Orac` to the folder `Applications`. The app does not update itself, so do the same again for a new version.

For an iPhone and an iPad, the app is not in the App Store yet. You can also [build it](#build-it) for your own Mac and for a simulator.

## How it finds your house

Open the app at home, and allow it to look on your home network. The app finds Home Assistant, and asks for Orac on the same computer. Then your rooms appear.

If Orac and Home Assistant run on two computers, type the address of Orac. If no Orac answers, the app says what to do.

For a second house, open the app there, and push the name of the new house. You can also type its address: hold the icon of the app, and push `Another address`. On a Mac, this is in the menu `File`. Give each house a name in [its file](../../../docs/files.md#a-house-location), because without one both are called `Home`.

The app then opens the house that answers. To open another one, push the arrow beside the name of the open house, at the top left of the page `Rooms`. Then choose from the list of your houses. If you install Orac again, it is a new house for the app, so choose it there once.

To remove a house from this list, hold its name, and push `Forget`. The app then deletes all that it has kept of this house, eg the order of its rooms. A button of this house on the Lock Screen stays there empty until you remove it.

## Buttons outside the app

On an iPhone and an iPad, you can put buttons of your house outside the app. A button can be for an activity, or for the `Off` of a room. It can also be for a lamp, a plug, or a group, eg all the lights of a room. Open the app at home once, so that it knows your house.

- For the Lock Screen of an iPhone, hold the Lock Screen, push `Customise`, and choose the Lock Screen. At the bottom, push the minus on one of the two buttons, and then the plus.
- For the Control Center, swipe down from the top right corner. Push the plus at the top, and then `Add a Control`.
- For the Home Screen, hold an empty place. At the top left, push `Edit` (on an iPad, the picture there), and then `Add Widget`. The widget has four buttons. To choose them, hold the widget, and push `Edit Widget`.

In each place, type `Orac` to find the buttons. On the Lock Screen and in the Control Center, push `Button`, then `Choose`, and choose a button. In version 0.1.0 of the app, it is `Key`.

You can push a button on the locked phone. If Orac has to ask first, eg before it turns a freezer off, the app opens with the question. If you are not at home, the button shows that the house does not answer.

On the Lock Screen and in the Control Center, a button is yellow while its device is on. The phone asks Orac for this only after a push outside the app, after a command through Siri, and when you leave the app. So a button can show an old state, eg after somebody has used the switch on the wall. If the button of a device or a group is yellow, a push can only turn it off. Every other button does the same as in the app. So if the lights are on and their button is not yellow yet, one push turns them off.

## Cameras

On an iPhone and an iPad, the page `Devices` of a room also has its cameras. Push one, and use Face ID, Touch ID, or your passcode. The picture has no sound. [See a camera in Orac](../../../docs/cameras.md) says how to add a camera, and how to trust your phone.

The picture closes when you go back, open another app, or lock the phone. A Mac shows only the name of a camera, because Orac cannot trust a Mac yet.

## Siri

On an iPhone and an iPad, you can ask Siri to do what the buttons outside the app do. Open the app at home once, so that Siri knows the names in your house.

Apple's new Siri, called Siri AI, does not take the sentences in this table yet. It [understands only the kinds of actions that Apple has listed](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview), and none of them turns on a lamp or a TV. Apple [plans to open it to all apps in 2027](https://developer.apple.com/news/?id=gdk2umrf). Until then, make [a shortcut of your own](#a-shortcut-of-your-own). The sentences have not been tested with the older Siri yet.

| Say, eg                           | What it does                                                          |
| --------------------------------- | --------------------------------------------------------------------- |
| "Watch TV with Orac"              | It starts this activity                                               |
| "Turn on Reading Lamp with Orac"  | It turns on a lamp, a plug, or a group                                |
| "Ask Orac to turn off the lights" | It turns off a lamp, a plug, or a group                               |
| "Turn off Living Room with Orac"  | It does the same as the `Off` of the room. The lamps stay as they are |

- The sentences are only in English, and each one needs the word "Orac".
- If several rooms have the same name for a device, Siri asks for the room. You can also say the room, eg "Turn off Kitchen Lights with Orac" or "Watch TV in Living Room with Orac".
- Siri asks before it turns off a whole room, or a device with the line `ask: Off` in its file, eg a freezer. It also asks before it turns off a plug whose file does not say what is in it.
- If you change a name in your files, open the app once. Then Siri knows the new name.
- In a big home, Siri does not know each lamp, because an app can give it only a limited number of names. It knows the rooms and the groups first.
- Siri controls Orac only at home.
- Siri can do this on the locked phone too. If you do not want that, turn off `Allow Siri When Locked` in the settings of Siri.

Siri belongs to Apple, and it is not a part of this app. The page `Siri` in the Settings of your phone says what goes to Apple: the sound of what you say, only its words, or neither. Your phone can also send names from your apps there, so that Siri understands you better. Apple [may take such names from apps](https://developer.apple.com/documentation/appintents/app-shortcuts) to train its models, without anything that says whose they are. It does not say if the names from your home are among them. If you do not want Siri to use them, open `Excluded Apps` on the same page, and add Orac. This list needs iOS 27.2 or newer. The app works without Siri too.

### A shortcut of your own

Siri AI starts a shortcut by the name that you give it, without the word "Orac". This has been tested on an iPhone, with an activity. These are the steps on iOS 27:

1. Open Apple's app `Shortcuts`, and push `New Shortcut`, or the round plus at the bottom. If neither is there, push `All Shortcuts` first.
2. Push `Edit` at the top right, and then `Search`. Write "Orac", and push `Start`.
3. Push the blue word `Activity`, and choose eg `Watch TV`. If several rooms have it, choose the one with the name of your room, eg `Watch TV in Living Room`.
4. Push `Start` at the top, and then `Rename`. Write a name that nothing else at home has, eg "Film night", and push the button with the check mark.
5. To test it, push the play button at the bottom right. The TV comes on. Then push `Done`.
6. Say "Hey Siri, film night."

On iOS 26, the first two steps are different: push the plus at the top right, and then `Search Actions`. Write "Orac", and push `Start`.

Make a shortcut for each activity. For a lamp, a plug, or a group, choose `Turn On` or `Turn Off` in step 2. For a whole room, choose `Turn Off`. The blue word in step 3 is then `Name`. With `Turn Off`, Siri asks first in the same cases as above.

### A shortcut for whole sentences

One shortcut can take whole sentences to Orac's chat. For this, Orac needs a key for Claude, and the app needs your permission. To give it, open the app, push the microphone, and speak to Orac once.

Then make a shortcut as above, with three differences. In step 2, push `Ask Orac`. Leave out step 3, so that Siri asks you for the sentence each time. In step 4, write a name such as "Ask the house".

Say "Hey Siri, ask the house." Siri asks "What do you want to ask?" Say eg "Turn on the lamp in the kitchen, and put milk on the shopping list." Siri then says Orac's answer. This has been tested on an iPhone, by voice. [Privacy](../../../PRIVACY.md#siri-when-you-give-it-a-whole-sentence-for-orac) says what Siri gets.

- Name the room, because Orac does not know where you are. Without a room, it asks before it turns on something that more than one room has.
- Siri asks first in the same cases as above. It also asks before Orac turns on a device that gets hot, removes or moves an alarm, or searches the web without your request.
- Orac sets no timer this way. Ask Siri itself for one.
- For ten minutes, you can say a sentence that belongs to the last one, eg "And the lamp too". Say "Hey Siri, ask the house" before each sentence.
- An answer can take up to 25 seconds, eg after a search of the web. If Siri says "That took too long", a part of what you asked can be done already.
- This can work on the locked phone too, as above. Then each person who asks your phone can hear your shopping list and your alarms.

On a Mac, Siri takes no sentences from an app. Make a shortcut there too, with `Start`, `Turn On`, `Turn Off`, or `Ask Orac`.

## On a Mac

Push Orac's icon in the menu bar. A small panel shows the buttons of one room: its activities, its `Off`, its lights, and its plugs. For another room, push the name of the open room. If Orac has to ask first, the window opens with the question.

The icon stays in the menu bar when you close the window. `Quit Orac` closes both. To open Orac each time that you start your Mac, hold its icon in the Dock, and push `Options`, and then `Open at Login`.

On every page, Tab goes from one button to the next, and Enter pushes that button. On the page `Files`, all other keys belong to the text. On the pages `Trusted phones` and `Which ones are lamps?`, only the row `Escape` of this table counts. On the other pages, the keyboard also does this:

| Key        | What it does                                                                                                                                                   |
| ---------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| The arrows | On a remote, they push its arrows. On a page with tiles, they move to the next tile. In the chat, up and down scroll it                                        |
| Enter      | Without Tab before it, it pushes `OK` on a remote. On a page with tiles, it pushes the tile with the ring. In the chat, it sends your words                    |
| Escape     | On a remote, it pushes `Back`. It says no to a question. In a field, it first ends the writing, and the next push goes back. On every other page, it goes back |

## Build it

You need a Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). XcodeGen makes the Xcode project from `project.yml`.

```bash
brew install xcodegen
cd native/apple/Orac
xcodegen generate
open Orac.xcodeproj
```

In Xcode, choose `My Mac` or a simulator, and push Run. The app looks for an Orac at home. After three seconds without an answer, it also shows a field for an address. For the made-up house on the same Mac, type `localhost:4640`. Without a port in the address, the app uses 4650, the port of an installed Orac. With a public name, eg `orac.example.org`, it also tries https.

`App` has the app, `Keys` has the buttons outside it, and `Shared` has what both need. Xcode finds new files in these folders by itself. If `project.yml` has changed, eg after a `git pull`, run `xcodegen generate` again.

## Run its tests

```bash
xcodebuild -project Orac.xcodeproj -scheme Orac -destination 'platform=macOS' test
```

The tests run on the Mac, with a made-up Orac inside the app. They open no window, do not use the microphone, and do not look on your network. Several classes run at the same time, each in its own process. So write no test that uses something that another test can change, eg a fixed port.

`mix precommit` and GitHub do not run these tests. So run this before you send a change of the app, or of a file in the next table. Start it in the top folder of the repo:

```bash
test/apple.zsh
```

It runs the same tests, and checks the code and the app as TestFlight would get it. It takes about a minute.

## What the app and the pages share

`Tests/SameTests.swift` compares both sides. If you change one side, change the other one too.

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

`messages.json` has each message that a page and the app can send to each other. Each side ignores a message that it does not know. So an old app works with a new Orac, and a new app works with an old one. Never give a message another meaning. Use a new message.

## What the app never does

- It opens only the pages of the house. Every other link opens in the browser.
- It does not take another Orac for yours by mistake. In another network, another Orac can have the same address. So the app asks which house answers, right before it opens a page or sends something, eg a push. Orac has no https at home, so the app allows http. So a computer that pretends to be your Orac can still deceive the app. What the pages of one house keep, eg the order of its rooms, goes to no other house.
- It comes with no address of a house. It keeps only the houses that you have opened.
- It sends no sound anywhere. The device itself turns what it hears into text, with Apple's software. It gets each language from Apple once. In some kinds of English, eg British and Australian, it also learns how the name Orac sounds. Nothing comes from outside for this. Siri can send sound to Apple, as above.
- It keeps no picture of a camera. It shows the picture only while its page is in front, and gives it to no TV and to no small window over another app.
- It listens only right after you push something. It stops when you send, type, leave the chat, or leave the app. It also stops 15 seconds after your last word, and after one minute in any case.
- It sends nothing to Anthropic, the company that makes Claude, before you have given your permission. To take it back, turn off `Send what I say to Claude`. On an iPhone and an iPad, this switch is in the Settings, under `Apps` and `Orac`. On a Mac, it is in the menu `Orac`.
- To find your house and to show it, the app asks only two computers: the one with Home Assistant, and the one with your Orac. There is one exception: the picture of a camera can come directly from a service of the maker of the camera.

[Privacy](../../../PRIVACY.md) says all that leaves your home, and who gets it. It is also [on Orac's own site](https://builtwithorac.dev/privacy), and `Privacy` in the app opens it. On an iPhone and an iPad, this is at the end of the list of your houses. On a Mac, it is in the menu `Help`.
