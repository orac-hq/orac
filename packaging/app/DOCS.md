# Orac

## Start

1. Push `Install`, and then `Start`.
2. Open Orac in the sidebar, as an administrator of Home Assistant. The person who set up Home Assistant is one.
3. If Orac says "20 devices are not set up yet.", push `Set them up`. Orac then asks where a device is, if it has no area, and what your plugs and switches control.
4. If a plug or a switch opens a door, a gate, or a garage, choose `It opens a door or a gate`. **Do not push its tile before that.** Some plugs work before you answer, so one push could open the gate.

Everybody with a login in Home Assistant can use Orac in the sidebar. [Orac's page on GitHub](https://github.com/orac-hq/orac) lists the devices that work.

## Your rooms

Your areas in Home Assistant are the rooms in Orac. To open another room, push the name of the open room at the top left.

A player, eg an Apple TV or a Roku, has an activity such as `Watch Apple TV`. One push on it also turns on the TV of the room. A TV can have its own activity, eg `Watch Samsung TV`. In a room with a player, it has one only if Home Assistant can turn the TV on. The part `Help` at the end says which TVs need an automation for that.

Devices with no area are at the end of the page `Rooms`, under `Not set up yet`. Only an administrator sees this, in the sidebar.

1. Push `Not set up yet`. Orac asks about one device after the other, eg `Where is Bedroom Display?`
2. Push the room, or make a new one with `New room`. Home Assistant gets this area too.
3. If you do not want the device in Orac, push `Hide it`.

To skip a device, push the arrow beside the question. If you chose the wrong room, change the area of the device in Home Assistant.

If many devices have no area, this is faster in Home Assistant, on a computer. Open `Settings`, `Devices & services`, and `Devices`. Push the button with the small list, `Enter selection mode`, choose the devices, and push `Move to area`.

## Your plugs and switches

Orac does not know what a plug or a switch controls, so it asks. If you have several, it first asks `Which ones are lamps?` Some have a tick already, because of their names. Check the ticks, and push `Save`, even if none of them is a lamp.

Then Orac asks about each of the others, eg `What is Fan?`

- `A lamp`: it goes on and off with the lights of its room.
- `It gets hot`, eg a fan heater: Orac turns it off after 2 hours. This fails if Orac or Home Assistant is not running, or if the plug is not connected, so never leave the device alone.
- `It stays on`, eg a freezer: Orac asks before it turns it off.
- `It opens a door or a gate`: Orac shows it only on the page `Files`, and Claude does not see it.
- `Something else`, eg a fan: one push turns it on or off.

A switch does nothing in Orac before you answer. Some plugs, eg those with Matter, work before you answer. Orac asks before it turns one of these off.

## The files of your house

Orac writes a small text file for each device in your rooms. To change a device, change its file. For example, the line `name: Big TV` gives a TV that name. [The files of a house](https://github.com/orac-hq/orac/blob/main/docs/files.md) explains every line.

1. Open Orac in the sidebar, as an administrator of Home Assistant. Push `Rooms`, then the cog at the top right, and then `Files`.
2. Push the device. You see the text of its file. This push does not switch the device.
3. Change the text, and push `Save`. The change works at once. If a line is wrong, the page says which one, and why. Often, `Fix it` corrects it.

While a file has a mistake, the cog has a red mark.

To change your answer for a plug or a switch, change the line `type` in its file, or add one of the other lines:

- `type: light` for a lamp, `type: heater` for a device that gets hot, or `type: switch` for anything else
- `show: no` if the device opens a door or a gate
- `ask: Off` if Orac has to ask before it turns the device off
- `ask: no` if the device can go off without a question, also by voice

To bring back a device that you have hidden, push its dark tile on the page `Files`, and then `Delete`. Orac then asks about it again.

These pages show more:

- [Your first device](https://github.com/orac-hq/orac/blob/main/docs/first-device.md): change the buttons on the page of a device.
- [Several things with one push](https://github.com/orac-hq/orac/blob/main/docs/files.md#several-things-with-one-push): make a group, eg of all lamps for a film.
- [Orac and your Harmony Hub](https://github.com/orac-hq/orac/blob/main/docs/harmony-hub.md): write the files for the devices on the hub. Orac does not write these.

## Phones and tablets

Orac has a page with no login for the phones and tablets at home. It is closed until you open it:

1. Open Orac in the sidebar, as an administrator of Home Assistant. Push `Rooms`, and then the cog at the top right.
2. Turn on `Let phones and tablets in`. Orac starts again, which takes a few seconds.
3. The address is below that switch, eg `http://homeassistant.local:4650`. Open it on the phone. If the phone does not find it, use the number of Home Assistant, eg `http://192.168.77.5:4650`. You find the number under `Settings`, `System`, and `Network`.
4. Add an icon to the phone. On an iPhone or an iPad, push `Share` in Safari, then `View More`, and then `Add to Home Screen`. In Chrome on Android, open the menu, choose `Install and create shortcut`, and then `Create shortcut`.

Everybody on your home network can use this page, including guests. They can also read and change the shopping list and the alarms, and use Claude at your cost. They cannot change your files. **Never open this port to the internet.** To close the page, turn the switch off again.

The page needs iOS or iPadOS 16.4, Chrome 111, Firefox 128, or a later version.

Each phone and tablet can hide rooms, and can have its own order of rooms. Push `Rooms` there, and then the cog.

If you can open Home Assistant away from home, Orac is in its sidebar there too.

On a computer, you can use a remote with the keyboard: the arrows, Enter (`OK`), Escape (`Back`), the space bar (play or pause), `M` (Mute), and the numbers above the letters.

## Cameras

Only [Orac's app for the iPhone and the iPad](https://github.com/orac-hq/orac/blob/main/native/apple/Orac/README.md) shows the picture of a camera. The app is not in the App Store yet. In a browser, and in the app on a Mac, everybody at home sees only the name of the camera. So far, only one kind of camera has been tested.

1. Add the camera to Home Assistant, and give it the area of its room. Check that its picture comes there.
2. Open the page `Files`, as above. Push `New camera` below the name of the room, and then `Save`. You can change the name of the camera before you save.
3. Trust your phone, as the next part says. A camera does not open on any other phone.
4. In the app, open `Devices` in the room of the camera, and push the camera. The phone asks for Face ID, Touch ID, or your passcode. Then the picture comes.

Orac records nothing, and there is no sound. The picture ends when you go back, when you open another app, and when the phone locks.

If no picture comes, the app says why:

- `Not answering.` The camera or Home Assistant does not answer. Check the camera in Home Assistant.
- `No picture.` The camera has answered, but no picture reaches this phone. The cause can be a guest network, or the privacy mode of the camera.
- `This iPhone is not trusted.` An administrator has not trusted it yet, or has removed it.

If the picture is not sharp, open the page of the camera in Home Assistant. Look among its disabled entities, and turn on `Enabled` for the sharp one. Then write its entity ID into the line `entity` of the camera's file in Orac.

## Trust a phone

You need this only for a camera.

1. Let phones and tablets in, as the part `Phones and tablets` says.
2. Open Orac in the sidebar, as an administrator of Home Assistant, best on a computer. Push `Rooms`, then the cog at the top right, and then `Trusted phones`. This row is there only if Orac has a camera.
3. Write a name for the phone, eg "Anna's iPhone", and push `Trust a phone`. Orac shows a QR code, which works once, for ten minutes.
4. Scan the code with the camera of the phone, and push the link. Orac's app opens. Push `Trust`. If the phone asks whether Orac may use Face ID, say yes.

If you do this on the phone itself, push `This phone` or `This tablet` in place of scanning the code.

If the phone says `No usable data found` when you scan, it does not have Orac's app, or the app is too old.

If a phone is lost or has a new owner, push `Remove` beside its name, and then `Yes, remove it`. The phone then cannot open a camera any more.

## Claude

Orac uses Claude, the AI from Anthropic, to answer questions and to do what you write. You need your own key and some credit at Anthropic. Without them, everything else works.

1. Buy credit on [Anthropic's page `Billing`](https://platform.claude.com/spending/billing), with `Buy credits`. The first time, you make an account there. The plans Claude Max, Ultra, and Team [include some credit each month](https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans).
2. Make a key, as [Anthropic's page](https://platform.claude.com/docs/en/get-api-key) says. Under `Expires`, choose `Never`, or the day on which you will make a new key. Under `Scope`, choose a workspace. A key for the whole `Organization` does not work in Orac.
3. In Home Assistant, open `Configuration` on the page of this app. Put the key into `Key for Claude`, and push `Save`. If Home Assistant asks to restart Orac, push `Cancel`, because Orac has the key already.
4. Open Orac again. Push the microphone at the top right, and write what you want, eg `turn the TV off`. On a phone, you can also speak, with the microphone on its keyboard.

Orac can also help with these:

- Weather: Orac uses the forecast of your Home Assistant. If there is none, open `Settings` and `Devices & services`, push `Add integration`, and choose a weather service, eg `Meteorologisk institutt (Met.no)`.
- News, opening hours, and other facts: Orac searches the web, and shows the pages that it used. It does not know your town, so it asks when it needs it.
- The shopping list of Home Assistant: write eg `put milk and 6 eggs on the shopping list`. If you have no list yet, open `Settings` and `Devices & services`, push `Add integration`, and choose `Shopping list`.

Claude and web pages can be wrong. For health, law, and money, ask an expert.

### When Orac asks first

A web page, the title of a film, the shopping list, or the name of a timer can contain a hidden instruction for Claude. After Claude has read one of them, Orac can ask you before it turns something on, starts an activity, or changes an alarm. After a web search, it asks before each push, and before it changes the shopping list. The round arrow at the top right starts a new chat, without these questions. [SECURITY.md](https://github.com/orac-hq/orac/blob/main/SECURITY.md) has the details.

If a device gets hot, eg a fan heater on a plug, somebody has to be there when Orac turns it on. With the line `ask: On` in its file, Orac [asks first](https://github.com/orac-hq/orac/blob/main/docs/files.md#a-thing-that-gets-hot).

### What goes to Anthropic

What you write or say goes to Anthropic as text, with the names of your rooms and devices, and with what is on. The sound of your voice never goes there. [Privacy](https://github.com/orac-hq/orac/blob/main/PRIVACY.md) lists everything that goes there, and how you stop it.

### What it costs

In tests, a written message cost 0.3 to 5 US cents, or 6 to 18 cents with a web search. A spoken one cost less than 0.2 cents, or 4 to 9 cents with a search. There are two limits:

- For one day, set `Limit for Claude` under `Configuration`, in US dollars. It is 2 at first, for the whole house. 0 turns Claude off. Orac finishes an answer that has begun, so a day can cost some cents more.
- For one month, set [a limit at Anthropic](https://platform.claude.com/spending/spend-limits) too, because Orac does not know when Anthropic changes its prices.

Everybody who can open Orac or speak to it can use Claude, including children. Orac does not check their age. You pay for each message, and you are responsible for it under [Anthropic's rules](https://www.anthropic.com/legal/aup).

## Voice

You can also speak to Orac through a voice assistant in Home Assistant. You use Home Assistant's app on a phone, or a voice device, eg the Home Assistant Voice Preview Edition. You need your key for Claude for this too. Orac speaks English. So far, only Home Assistant's app on an iPhone has been tested.

If you have no voice assistant yet, make one with `Whisper` and `Piper`, as [Home Assistant's page](https://www.home-assistant.io/voice_control/voice_remote_local_assistant/) says. Together, they use up to 1.5 GB of memory. To see how much of yours is in use, open `Settings`, `System`, and `Hardware`.

1. In Home Assistant, open `Settings` and `Devices & services`. On the card `Orac`, push `Add`, and then `Submit`. If the card is not there, restart Home Assistant once: open `Settings`, push the three dots at the top right, and then `Restart Home Assistant`.
2. Open `Settings` and `Voice assistants`, and then your assistant. Under `Conversation agent`, choose `Orac`.
3. Under `Speech-to-text`, choose `faster-whisper` or `Home Assistant Link`. With `faster-whisper`, which is Whisper, the sound of your voice stays in your home. With `Home Assistant Link`, it goes to the servers of that service. Do not choose `speech-to-phrase`, because it knows only its own sentences.
4. Under `Text-to-speech`, choose eg `piper`.
5. Turn `Prefer handling commands locally` off, and push `Update`. If it is on, Home Assistant does some commands without Orac, eg it turns a freezer off with no question.

[Speak to Orac](https://github.com/orac-hq/orac/blob/main/docs/voice.md) lists what you can say, eg for a timer or an alarm, and when Orac asks before it turns something off.

## What you type on a TV

When you type on a TV with Orac, Home Assistant keeps the text, even if it is a password. The text stays there for 10 days, or for the time that you have set with [`purge_keep_days`](https://www.home-assistant.io/integrations/recorder/). An administrator can read it under `Settings`, `Tools`, and `Action history`, and a backup can contain it. Four lines in the settings of Home Assistant stop that:

1. Open the page `Files`, as above. The lines are at its end. Push `Copy`.
2. Put them at the end of the file `configuration.yaml` of Home Assistant, as [its own page](https://www.home-assistant.io/docs/configuration/) says. If that file has `recorder:` already, add only the lines that are missing.
3. Restart Home Assistant. The lines work only from then on.
4. Push `Done` on the page `Files`, because Orac cannot see the lines. The remote then stops showing the sentence "Home Assistant keeps this text, also a password."

Home Assistant then records no actions at all, so `Action history` gets nothing new. The page `Activity` still says that a lamp came on, but not which action did it.

Home Assistant deletes older texts after the 10 days, or after the time that you have set. To delete them at once, first restart Home Assistant with the four lines. Then open `Settings`, `Tools`, and `Actions`, and choose `Purge Recorder database`. Turn on `Apply filter` and `Repack`, and push `Perform action`. An old backup can still contain them.

## Updates and backups

Home Assistant says when there is a new version. Turn on `Create backup before updating` first. To go back to the old version, open `Settings`, `System`, and `Backups`, and push `Show all backups`. Choose the backup of Orac, and push `Restore`.

Your alarms and your trusted phones are then those of the backup. Ask Orac "What alarms are set?", and look at the list of trusted phones. A phone that you had removed can be there again.

A backup contains your key for Claude. If you download one, keep it as safe as a password.

## Take Orac away

1. If you use the voice, open `Settings` and `Voice assistants`, and then your assistant. Under `Conversation agent`, choose `Home Assistant`. If `Orac` is under `Speech-to-text` too, choose another one there. Then push `Update`.
2. On the page of this app, open `Info`, push the three dots beside `Controls`, and then `Uninstall`. The files of your house stay, unless you turn on `Also delete the app's configuration folder (if used)`. Push `Uninstall` again.
3. If you have used the voice, Home Assistant still has the sound of Orac's answers. Open `Settings`, `Tools`, and `Actions`, choose `Clear TTS cache`, and push `Perform action`.
4. Delete your key for Claude on [platform.claude.com](https://platform.claude.com/keys/api-keys). The key in an old backup then does not work any more.

## Help

If Orac does not start, `Log` on the page of this app says why.

If Orac says that a device is not answering, eg "Roku is not answering.", Home Assistant does not reach it. Most devices are back after a few seconds. If not, check the power and the network of the device. Then open `Settings`, `Devices & services`, and its integration in Home Assistant, and choose `Reload` in the menu with the three dots.

If Orac does not turn a TV on, turn it on by hand for now. The rest of its remote works. Home Assistant can turn on a Samsung or an LG TV only with an automation, and a Philips TV can need one too. The automation starts with `Device is requested to turn on`, and it wakes the TV, eg with `Send magic packet`. Home Assistant has the steps for [Samsung](https://www.home-assistant.io/integrations/samsungtv/#automation-turning-on-the-tv-with-wake-on-lan), [LG](https://www.home-assistant.io/integrations/webostv/#turning-on-the-tv-from-home-assistant), and [Philips](https://www.home-assistant.io/integrations/philips_js/#turn-on-device). Another TV may need a setting on the TV itself. Home Assistant's page on that TV has this step.

If a button of your TV or your player does nothing, look up its type in [this table](https://github.com/orac-hq/orac/blob/main/docs/files.md#the-types). Some types have not been tested yet. Please report which buttons work, on [GitHub](https://github.com/orac-hq/orac/issues/new?template=keys.yml).

To report another problem:

1. On the page of this app, open `Configuration`, and push `Show unused optional configuration options`.
2. Turn on `Detailed log`, and push `Save`. If Home Assistant asks to restart Orac, push `Restart`.
3. Do again what did not work. Then open `Log` on the page of this app, and copy the lines.
4. Turn `Detailed log` off again in the same way, because it records each push in your home.
5. Open an issue on [GitHub](https://github.com/orac-hq/orac/issues/new?template=mistake.yml), and add the lines.

Everybody can read an issue, so take out what you want to keep to yourself. The lines contain the names of your rooms and devices, and each button that you pushed, eg the numbers of a PIN for the TV. They also contain the name of your weather forecast, which can be your street or your town. They never contain your key for Claude, or what you typed or said.

If you have chosen `Orac` under `Speech-to-text`, and it ends your commands too early or too late, use `Measure spoken commands` in place of `Detailed log`. The text below it explains how it works.

Report a security problem in private, as [SECURITY.md](https://github.com/orac-hq/orac/blob/main/SECURITY.md#report-a-problem-in-private) says.

Orac is free, under the [MIT licence](https://github.com/orac-hq/orac/blob/main/LICENSE).
