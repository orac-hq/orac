# How Orac is made

Read this page before you change the code. It says how the parts work together, and what each change must keep. The text at the top of each module says the rest.

## The idea

Home Assistant knows the devices and controls them. Orac draws a page for each room, and tells Home Assistant what to switch. If a person uses their own words, Orac asks Claude which buttons they mean.

Orac is one program in Elixir, with Phoenix LiveView for its pages. It has no database.

```mermaid
flowchart TB
  screens["A page, in a browser or in the app<br/>OracWeb.HouseLive"]
  keys["A button on the Lock Screen, or Siri<br/>OracWeb.AppController"]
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

Most parts have one module that the others call. Its text says what you can ask for, and what comes back.

| Part                                   | The module to read first                                                                                                              | What it does                                                                                |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| The rooms                              | [`Orac.House`](../lib/orac/house.ex)                                                                                                  | Says what is in each room and what is on, and does what a person pushes                     |
| The connection                         | [`Orac.HomeAssistant`](../lib/orac/home_assistant.ex)                                                                                 | Hears from Home Assistant what changes, and sends it each action                            |
| The files of a house                   | [`Orac.Files`](../lib/orac/files.ex)                                                                                                  | Reads the text files, and finds each mistake with its line                                  |
| The page `Files`                       | [`Orac.Editor`](../lib/orac/editor.ex)                                                                                                | Checks a file while a person types, and saves it                                            |
| New devices                            | [`Orac.SetUp`](../lib/orac/set_up.ex)                                                                                                 | Has the devices that need an answer from a person, eg their room                            |
| The chat                               | [`Orac.Chat`](../lib/orac/chat.ex)                                                                                                    | Has each conversation between a person and Claude                                           |
| Claude                                 | [`Orac.Claude`](../lib/orac/claude.ex)                                                                                                | Asks Claude, and passes on the answer while it comes in                                     |
| The voice                              | [`Orac.Voice`](../lib/orac/voice.ex)                                                                                                  | Takes a sentence from Home Assistant or from Siri, and gives back the answer                |
| Alarms                                 | [`Orac.Alarms`](../lib/orac/alarms.ex)                                                                                                | Keeps the alarms, and rings them on a voice device                                          |
| Timers, the shopping list, the weather | [`Orac.Timers`](../lib/orac/timers.ex), [`Orac.ShoppingList`](../lib/orac/shopping_list.ex), [`Orac.Weather`](../lib/orac/weather.ex) | Ask Home Assistant, which has all three                                                     |
| Cameras                                | [`Orac.Cameras`](../lib/orac/cameras.ex), [`Orac.Phones`](../lib/orac/phones.ex)                                                      | Connect a camera with a phone that the house trusts. The picture does not come through Orac |
| The web side                           | [`OracWeb.Doors`](../lib/orac_web/doors.ex), [`OracWeb.Router`](../lib/orac_web/router.ex)                                            | Has the two ways in, at home and in the sidebar, and says which address leads to which page |
| The native app                         | [its README](../native/apple/Orac/README.md)                                                                                          | Shows the same pages, and adds what a page cannot do                                        |

[`Orac.Application`](../lib/orac/application.ex) starts all of this, and says in which order. Each open page, each chat, and each sentence of the voice is its own process. If one fails, the others go on.

## What happens after a push

1. A person pushes a tile. The page calls `Orac.House.push/2`. It does not know what the push does.
2. `Orac.House.Server` asks `Orac.House.State` what has to happen. That module only calculates it, and sends nothing. So a test can try each case without a process or a device.
3. Orac compares each action with the list in `Orac.HomeAssistant.Allowed`. Only an action on this list goes to Home Assistant.
4. The tile shows that it is changing until Home Assistant answers.
5. Then each open page gets the same rooms.

A button on the Lock Screen, Siri, and Claude use `Orac.House` too, and have no other way.

## What happens after a sentence

1. The words come from the page of the chat, from Siri through the app, or from a voice assistant in Home Assistant.
2. `Orac.Chat.Server` sends them to Claude, with the names in the house and what is on. Most instructions for Claude are in `Orac.Chat.Prompt`.
3. Claude answers with text and with calls, eg to push a tile. `Orac.Chat.Call` compares each call with the rooms. A call that names nothing real goes back to Claude.
4. `Orac.Chat.Call.asks?/2` says if the person has to say yes first, eg before a room goes off.
5. Then the push goes to `Orac.House`. Alarms, timers, and the shopping list have their own modules.
6. The page shows the result. By voice, `Orac.Chat.Aloud` says it.

## What each change must keep

### Home Assistant says what is on

If two programs both keep the state, they can disagree, and then a tile says "on" for a lamp that is off. Some devices do not report all that they do, eg a TV on a Harmony Hub. Only for these, `Orac.House.State` calculates the state. Its text has each rule with its reason.

### One list says what Orac can do in a house

Nobody signs in to push a tile, and Claude pushes the same tiles. So `Orac.HomeAssistant.Allowed` has no lock, door, garage, gate, valve, or burglar alarm. It has no scene and no script either, because a scene or a script can control all of these. A few questions to Home Assistant are not on this list, and none of them can change something in the house. No file of a house can add to the list. If your change needs one more action there, open an issue first.

### Orac decides, and Claude only asks

Claude sends nothing to Home Assistant. If something needs a yes, Orac waits for it, whatever Claude says.

Claude can also read the words of a stranger, eg on a web page, and these can contain a hidden instruction. After that, Orac asks the person more often before it does something. `Orac.Chat.Order` finds out what the person has ordered in their own words. A search of the web is a request of its own, and gives Claude no buttons (`Orac.Chat.Search`).

### Claude gets text, and no sound

Home Assistant makes text from what a person says. In the app, the device does that. Orac can listen for the end of a command (`Orac.Voice.Ear`), and it forgets the sound when the command is over. [PRIVACY.md](../PRIVACY.md) says what leaves the home. If a change sends one more thing out, PRIVACY.md has to say so.

### A house is a folder of small text files

A person can read and change each file, and copy the whole folder. The pages, the voice, and Claude all use what is in them. Orac leaves out a wrong line, or its device. A wrong line in the file of a type can stop each device of that type. The rest of the house works.

By itself, Orac changes only a file that it has written, and that nobody has changed since. It also moves a file to another room if its device gets another area in Home Assistant.

### An alarm is on the disk before anybody hears "Alarm set"

If Orac is not sure whether an alarm has to ring, the alarm rings.

### At home, nobody signs in

At home, `OracWeb.AtHome` refuses what another web site sends. In the sidebar, `OracWeb.FromHomeAssistant` lets in only what comes through Home Assistant. Only an administrator of Home Assistant can change the files, say what a new device is, and trust a phone. Only a trusted phone gets the picture of a camera.

### The log has no secret, and no words of a person

This is so for what a person writes to Claude, for what they say, and for each text that they send to a TV. `Orac.CrashReports` and `Orac.SecretFreeFormatter` help, but they cannot know what is in a line that you add to the log. Check each new line yourself.

### The app shows the pages

Put a new screen into the page. Then every browser has it too, and nobody waits for an update from Apple. Only what a page cannot do is in Swift, eg a button on the Lock Screen, Siri, and the picture of a camera.

## What Orac keeps

Orac keeps the files of the house, and a few small files of its own. The small ones are in the folder that `ORAC_DATA` names in [`config/runtime.exs`](../config/runtime.exs).

| File                   | What is in it                                                                         | Its module                  |
| ---------------------- | ------------------------------------------------------------------------------------- | --------------------------- |
| `files.json`           | Which files of the house Orac has written itself, and in which room each device was   | `Orac.Files.Memory`         |
| `on_since.json`        | Since when each light and each plug is on, and since when Orac has muted a speaker    | `Orac.House.Since`          |
| `alarms.json`          | The alarms                                                                            | `Orac.Alarms.Server`        |
| `phones.json`          | The trusted phones, without a secret                                                  | `Orac.Phones.Server`        |
| `claude_spending.json` | What Claude has cost today                                                            | `Orac.Claude.Spending`      |
| `speech_to_text.json`  | Which speech-to-text Orac uses                                                        | `Orac.Voice.SpeechToText`   |
| `voice_days`           | How many days the sound of an answer stays. A program of your own can read this       | `Orac.Voice.OldSounds`      |
| `home_assistant`       | Orac's login at Home Assistant, eg with Docker                                        | `Orac.HomeAssistant.SignIn` |
| `signing_key`          | The key that signs the cookies                                                        | `OracWeb.SigningKey`        |
| `signed_out`           | A folder with the sign-ins that have ended                                            | `OracWeb.SignedOut`         |
| `moved_in`             | Nothing. The file shows that Orac has put itself into the sidebar once                | `Orac.HomeAssistant.App`    |
| `texts_not_kept`       | Nothing. The file shows that Home Assistant keeps no text that a person types on a TV | `Orac.KeptTexts`            |

A chat is in no file. It ends one hour after its last use. A chat by voice ends after ten minutes.

## The made-up house

Without any settings, `Orac.HomeAssistant.StandIn` plays Home Assistant and all its devices, and `Orac.Claude.StandIn` plays Claude. So you can build and test nearly everything without a device, a key, or the internet.

If a real device does something that the stand-in does not do, add it to the stand-in first. Then a test can show it.
