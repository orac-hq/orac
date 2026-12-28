# How Orac is made

Read this page before you change the code. It says how the parts hang together, and what each change must keep. The text at the top of each module says the rest.

## The idea

Home Assistant knows the devices, and it switches them. Orac is what a person touches, writes to and talks to. It draws a page for each room, and it tells Home Assistant what to switch. When a person uses their own words, Orac asks Claude which buttons they mean.

Orac is one program in Elixir, with Phoenix LiveView for its pages. It has no database.

```mermaid
flowchart TB
  screens["A page, in a browser or in the app<br/>OracWeb.HouseLive"]
  keys["A key on the Lock Screen, or Siri<br/>OracWeb.AppController"]
  device["A voice device or a phone,<br/>through Home Assistant"]
  voice["Orac.Voice"]
  chat["Orac.Chat"]
  claude["Orac.Claude"]
  files["Orac.Files"]
  house["Orac.House"]
  link["Orac.HomeAssistant"]
  ha["Home Assistant"]
  api["Claude, at Anthropic"]
  screens --> house
  screens --> chat
  keys --> house
  keys --> voice
  device --> voice --> chat
  chat --> house
  chat --> claude --> api
  files --> house
  house --> link --> ha
```

## The parts

Most parts have one module that the others call. Its text is the contract: what you can ask for, and what comes back.

| Part                                   | The module to read first                                                                                                              | What it does                                                                                           |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| The rooms                              | [`Orac.House`](../lib/orac/house.ex)                                                                                                  | Says what is in each room and what is on, and does what a person pushes                                |
| The link                               | [`Orac.HomeAssistant`](../lib/orac/home_assistant.ex)                                                                                 | Hears from Home Assistant what changes, and brings it each action                                      |
| The files of a house                   | [`Orac.Files`](../lib/orac/files.ex)                                                                                                  | Reads the text files, and finds each mistake with its line                                             |
| The page `Files`                       | [`Orac.Editor`](../lib/orac/editor.ex)                                                                                                | Checks a file while a person types, and saves it                                                       |
| New devices                            | [`Orac.SetUp`](../lib/orac/set_up.ex)                                                                                                 | Has the things of which a person has to say more, eg their room                                        |
| The chat                               | [`Orac.Chat`](../lib/orac/chat.ex)                                                                                                    | Has each talk between a person and Claude                                                              |
| Claude                                 | [`Orac.Claude`](../lib/orac/claude.ex)                                                                                                | Asks Claude, and brings the answer while it comes                                                      |
| The voice                              | [`Orac.Voice`](../lib/orac/voice.ex)                                                                                                  | Takes a sentence from Home Assistant or from Siri, and gives it the answer                             |
| Alarms                                 | [`Orac.Alarms`](../lib/orac/alarms.ex)                                                                                                | Keeps the alarms, and lets them ring on a voice device                                                 |
| Timers, the shopping list, the weather | [`Orac.Timers`](../lib/orac/timers.ex), [`Orac.ShoppingList`](../lib/orac/shopping_list.ex), [`Orac.Weather`](../lib/orac/weather.ex) | Ask Home Assistant, which has all three                                                                |
| Cameras                                | [`Orac.Cameras`](../lib/orac/cameras.ex), [`Orac.Phones`](../lib/orac/phones.ex)                                                      | Let a camera and a phone that the house trusts find each other. The picture does not come through Orac |
| The web side                           | [`OracWeb.Doors`](../lib/orac_web/doors.ex), [`OracWeb.Router`](../lib/orac_web/router.ex)                                            | Has the two doors, at home and in the sidebar, and says which address leads to which page              |
| The native app                         | [its README](../native/apple/Orac/README.md)                                                                                          | Shows the same pages, and adds what a page cannot do                                                   |

[`Orac.Application`](../lib/orac/application.ex) starts all of this, and says in which order. Each open page, each chat and each sentence of the voice is a process of its own. So one that fails stops nothing else.

## One push, from the finger to the lamp

1. A person pushes a tile. The page calls `Orac.House.push/2`. It does not know what the push does.
2. `Orac.House.Server` asks `Orac.House.State` what follows. That module only works it out, and it sends nothing. So a test can try each case with no process and no device.
3. Each action goes past the list in `Orac.HomeAssistant.Allowed`, and then to Home Assistant.
4. The tile shows that it is changing until the answer of the house comes.
5. Then each open page gets the same rooms. So all screens in the house show the same.

A key on the Lock Screen, Siri and Claude all go through `Orac.House` too. None of them has a way of its own.

## One sentence, from the words to the lamp

1. The words come from the page of the chat, from Siri through the app, or from Home Assistant when a person speaks to a voice assistant there.
2. `Orac.Chat.Server` sends them to Claude, with the names in the house and what is on. Most words that Claude reads are in `Orac.Chat.Prompt`.
3. Claude answers with a text, and with calls, eg to push a tile. `Orac.Chat.Call` compares each call with the rooms. One that names nothing real goes back to Claude.
4. `Orac.Chat.Call.asks?/2` says if the person has to say yes first, eg before a room goes off.
5. Then the push goes to `Orac.House`. For an alarm, a timer and the shopping list, there are modules of their own.
6. The page shows what became of it. By voice, `Orac.Chat.Aloud` says it.

## What each change must keep

**Home Assistant says what is on.** Orac follows it. Two programs that each have an answer of their own come to disagree, and then a tile says "on" beside a dark lamp. Some devices do not report all that they do, eg a TV behind a Harmony Hub. Only for these, `Orac.House.State` works it out, and its text has each rule with its reason.

**One list says what Orac can do in a house.** Nobody signs in to push a tile, and Claude pushes the same tiles. So `Orac.HomeAssistant.Allowed` has no lock, no door, no garage, no gate, no valve and no burglar alarm. It has no scene and no script either, because one of them can do all of that. Only a few questions go past this list, and none of them can change something in the house. No file of a house can add to it. If your change needs one more action there, open an issue first.

**Orac decides, and Claude only asks.** Claude sends nothing to Home Assistant. When something needs a yes, Orac holds it back, whatever Claude says. Claude can also read the words of a stranger, eg on a web page, and these can hold an order. After that, Orac asks more often before it does something. `Orac.Chat.Order` finds out what the person has ordered in their own words. A search itself goes to a Claude that has no buttons (`Orac.Chat.Search`).

**Claude gets words, and no sound.** Home Assistant makes a text of what a person says, and in the app their device does that. Orac can listen for the end of a command (`Orac.Voice.Ear`), and it forgets the sound when the command is over. [PRIVACY.md](../PRIVACY.md) says what leaves the home. A change that sends one more thing out has to say so there.

**A house is a folder of small text files.** A person can read them, change one, and copy all of them. The pages, the voice and Claude all use what stands there. A mistake costs one line, or one thing at most. In the file of a type, it can cost each thing of that type. The rest of the house works. By itself, Orac changes only a file that it has written and that nobody has changed since. It also moves a file to another room when its thing gets another area in Home Assistant.

**An alarm is on the disk before anybody hears "Alarm set".** A person trusts it with their morning. So in doubt, it rings.

**At home, nobody signs in.** There, `OracWeb.AtHome` keeps out each web site from outside. In the sidebar, `OracWeb.FromHomeAssistant` lets in only what comes through Home Assistant. Only an administrator of Home Assistant can change the files, say what a new device is, and trust a phone. And only a trusted phone gets the picture of a camera.

**The log has no secret, and no word of a person.** That is so for what they write to Claude, for what they say, and for each text that they send to a TV. `Orac.CrashReports` and `Orac.SecretFreeFormatter` help, but they cannot know what a new line of yours has in it.

**The app shows the pages.** Put a new screen into the page. Then each browser has it too, and nobody waits for an update from Apple. Only what a page cannot do is in Swift, eg a key on the Lock Screen, Siri, and the picture of a camera.

## What Orac keeps

Orac keeps the files of the house, and a few small files of its own. The small ones are in the folder that `ORAC_DATA` names in [`config/runtime.exs`](../config/runtime.exs).

| File                   | What is in it                                                                             | Its module                  |
| ---------------------- | ----------------------------------------------------------------------------------------- | --------------------------- |
| `files.json`           | Which files of the house Orac has written itself, and in which room each thing was        | `Orac.Files.Memory`         |
| `on_since.json`        | Since when each light and each plug is on, and since when Orac has muted a speaker        | `Orac.House.Since`          |
| `alarms.json`          | The alarms                                                                                | `Orac.Alarms.Server`        |
| `phones.json`          | The trusted phones, with no secret                                                        | `Orac.Phones.Server`        |
| `claude_spending.json` | What Claude has cost today                                                                | `Orac.Claude.Spending`      |
| `speech_to_text.json`  | Which speech-to-text finds the words                                                      | `Orac.Voice.SpeechToText`   |
| `voice_days`           | For how many days a sound of the voice stays, for a program of your own that deletes more | `Orac.Voice.OldSounds`      |
| `home_assistant`       | Orac's login at Home Assistant, eg with Docker                                            | `Orac.HomeAssistant.SignIn` |
| `signing_key`          | The key that signs the cookies                                                            | `OracWeb.SigningKey`        |
| `signed_out`           | A folder with the sign-ins that have ended                                                | `OracWeb.SignedOut`         |
| `moved_in`             | Nothing. The file says that Orac has put itself into the sidebar once                     | `Orac.HomeAssistant.App`    |
| `texts_not_kept`       | Nothing. The file says that Home Assistant keeps no text that a person types on a TV      | `Orac.KeptTexts`            |

A chat is in no file. It ends one hour after its last use, and after ten minutes when it came by voice.

## The made-up house

With nothing set, `Orac.HomeAssistant.StandIn` plays Home Assistant and all its devices, and `Orac.Claude.StandIn` plays Claude. So you can build and test nearly everything with no device, no key and no internet.

When a real device does something that the stand-in does not do, teach the stand-in first. Then a test can show it.
