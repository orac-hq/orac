# Orac

## Start

1. Push `Install`, and then `Start`. Orac puts itself into the sidebar.
2. Open Orac there. It needs no other login. Everybody who has a login in Home Assistant can use it.
3. Does Orac say "Bedroom is not set up yet." or "Orac is not set up yet."? Then your things have no area in Home Assistant, or they are plugs and switches that need one more line. The next two parts say what to do.
4. Does a plug or a switch open a door, a gate or a garage in your home? Write `show: no` into its file now, as the part `The files of your house` says. Else one push on Orac's page can open it.

Orac is new. [Its page on GitHub](https://github.com/builtwith-orac/orac) says what it can do so far.

## Your rooms

Your areas in Home Assistant are the rooms in Orac, with their lights, plugs, TVs, players and speakers. A thing with no area is not in Orac. A new Home Assistant has areas such as `Bedroom`, and nothing is in them yet.

On a computer, you can give an area to many things at once:

1. In Home Assistant, open `Settings`, `Devices & services`, and then `Devices`.
2. Push the key with the small list, `Enter selection mode`, and choose what is in one room.
3. Push `Move to area`, and choose the room. With `Add area`, you make a new one.

Orac shows them a few seconds later.

## The files of your house

Each light, plug, switch, TV, player and speaker in your rooms has a small text file, and Orac writes it. In two cases, you change that file:

- **For a plug or a switch,** because Orac does not know what it turns on. Write `type: light` for a lamp, also for a lamp behind a wall switch. Write `type: switch` for something that needs no care. With `type: heater`, for something that gets hot, Orac turns it off after 2 hours. Leave the file of a freezer as it is.
- **For something else than what you see.** With the line `name: Big TV`, a TV gets that name. [This page](https://github.com/builtwith-orac/orac/blob/main/docs/files.md) has every line that a file can have.

This is how you change a file:

1. Open Orac in the sidebar as an administrator of Home Assistant. Push `Rooms`, then the cog, and then `Files`.
2. Push the thing. You see the text of its file.
3. Change the text, and push `Save`. It counts at once. If a line is wrong, the page says which one, and why. Often, `Fix it` writes the right line for you.

With no `type`, Orac is careful, because a switch can open a gate, and a plug can hold a freezer. Most of them are then only on the page `Files`, as a darker tile. Nobody can turn them on or off, and Claude cannot either. That is so with Shelly, TP-Link, Tasmota, Z-Wave and most of Zigbee. Some plugs are an outlet for Home Assistant, eg those with Matter. They are on the other pages too, and Orac asks before it turns one off.

**Do you have a Harmony Hub?** Orac writes no file for what is behind it. [This page](https://github.com/builtwith-orac/orac/blob/main/docs/harmony-hub.md) shows how you write them. Four short files give you a whole remote.

While a file has a mistake, the cog has a red mark.

You can also choose which keys a thing has on its page, and in which row. [This page](https://github.com/builtwith-orac/orac/blob/main/docs/first-device.md) does it with one lamp, step by step.

One push can also turn several things on or off, eg all lamps for a film. On the page `Files`, push the name of their room, and then `New group`. Give the group a name, take out what you do not want, and push `Save`. For things in several rooms, push `Home` in place of the room. [This page](https://github.com/builtwith-orac/orac/blob/main/docs/files.md#several-things-with-one-push) says more.

## Phones and tablets

In the sidebar, each person has signed in to Home Assistant. Orac also has a page with no login, for the phones and the tablets at home. That page is closed until you open it:

1. Open Orac in the sidebar as an administrator of Home Assistant. Push `Rooms`, and then the cog.
2. Turn on `Let phones and tablets in`. Orac starts again, so its page is away for a few seconds.
3. The address now stands below that switch, eg `http://homeassistant.local:4650`. Open it on the phone. If the phone does not find that name, take the number of Home Assistant in its place, eg `http://192.168.77.5:4650`. You find the number under `Settings`, `System` and `Network`.
4. Make an icon for Orac on the phone. On an iPhone or an iPad, choose `Share` in Safari, then `View More`, and then `Add to Home Screen`. Orac opens like an app from there. In Chrome on Android, open the menu, and choose `Install and create shortcut`, and then `Create shortcut`.

Orac's page needs iOS or iPadOS 16.4, Chrome 111 or Firefox 128, or a later version. On a phone or a tablet with Android 7 or later, an up-to-date Chrome is new enough. An older iPhone or iPad with version 15 may work too, but nobody has tried one.

Everybody on your home network can then use Orac, also a guest. They can also write to Orac, and you pay Anthropic for that. Nobody can change your files there. **Never open this port to the internet.** Turn the switch off again, and the page is closed.

Each phone and tablet can hide rooms, and have the others in an order of its own. Push `Rooms` there, and then the cog.

If you can open Home Assistant away from home, you find Orac in its sidebar there too.

On a computer, the keyboard works too. On a remote, the arrows, Enter (`OK`), Escape (`Back`), the space bar (play or pause) and the numbers push the same keys as on the page. `M` is Mute.

## Claude

Push the microphone at the top right, and write what you want, eg `turn the TV off`. Or ask a question, eg `do I need an umbrella today`. On a phone, you can also say it, with the microphone on its keyboard. Orac does it with Claude, the AI from Anthropic. For that you need a key of your own and some credit at Anthropic. Without them, everything else works.

1. Buy some credit on [Anthropic's page `Billing`](https://platform.claude.com/spending/billing), with `Buy credits`. The first time, you make an account there. The plans Claude Max, Ultra and Team [include some credit each month](https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans).
2. Make the key as [Anthropic's page](https://platform.claude.com/docs/en/get-api-key) says. Under `Expires`, choose `Never`, or a day on which you will make a new key. Under `Scope`, choose a workspace, because Orac cannot use a key for the whole `Organization`.
3. In Home Assistant, open `Configuration` on the page of this app. Put the key into `Key for Claude`, and push `Save`. Home Assistant then asks if you want to restart Orac. Orac does not need that.

Orac knows the time and the date. For the weather, it takes the forecast of your Home Assistant. With none there, open `Settings` and `Devices & services`, push `Add integration`, and choose a weather service, eg `Meteorologisk institutt (Met.no)`. Orac does not search the web yet, so it has no news and no opening hours.

Each message goes to Anthropic, with the names of your rooms and devices, with what is on, and with what plays or is paused. The time, the date, your time zone and your country go with it. When you ask what is playing in a room, the title and the app go there too. When you ask about the weather, the forecast goes there too, without the name of your town. Anthropic says that it [deletes each message within 30 days](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data), with a few exceptions. It also says that it [trains no model with them](https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training) by default.

Claude can be wrong. For health, law and money, ask somebody who knows. And somebody has to be there when Orac turns on something that gets hot, eg a fan heater on a plug. With the line `ask: On` in its file, Orac [asks first](https://github.com/builtwith-orac/orac/blob/main/docs/files.md#a-thing-that-gets-hot).

Everybody who can open Orac can write to it, also a child, because Orac checks no age. The key is yours, so you pay for each message, and you answer for it under [Anthropic's rules](https://www.anthropic.com/legal/aup).

In our tests, a message cost 0.3 to 5 US cents, and a sentence by voice less than 0.2 cents. Two limits hold the cost down:

- **For one day, in Orac:** `Limit for Claude` is in US dollars, for the whole house. It is 2 at first, and with 0, Claude is off. At the limit, the chat says "Orac has done enough for today. All buttons still work." The next day begins at midnight. An answer that has begun goes on to its end, so a day can cost some cents more.
- **For one month, at Anthropic:** set [a limit there](https://platform.claude.com/spending/spend-limits) too. Orac counts with the prices that it knows, and nothing tells it when Anthropic changes them.

## Voice

You can also speak to Orac, through a voice assistant in Home Assistant. You speak into Home Assistant's app on a phone, or into a voice device, eg the Home Assistant Voice Preview Edition. If you have no voice assistant yet, make one with `Whisper` and `Piper`, as [Home Assistant's page](https://www.home-assistant.io/voice_control/voice_remote_local_assistant/) says. These two use up to 1.5 GB of memory together. The voice also needs your key for Claude, as above. This part is new. It works with that app on an iPhone. Nobody has tried it with Android or with a voice device yet.

1. In Home Assistant, open `Settings` and `Devices & services`. On the card `Orac`, push `Add`, and then `Submit`. If that card is not there, restart Home Assistant once.
2. Open `Settings` and `Voice assistants`, and there your assistant. Under `Conversation agent`, choose `Orac`. Under `Speech-to-text`, take one that writes down every sentence, eg `faster-whisper`, which is Whisper, or `Home Assistant Link`. `speech-to-phrase` knows only its own phrases. Under `Text-to-speech`, take eg `piper`.
3. Turn `Prefer handling commands locally` off, and push `Update`. If it is on, Home Assistant does some commands without Orac. Then nobody asks before a freezer goes off.

This is how you speak to it on an iPhone:

1. Open Home Assistant's app, push the three dots at the top right, and then `Assist`. It listens at once. The first time, the iPhone asks if the app may use the microphone. Allow it.
2. Look at the circle at the bottom left. It has the first letter of your assistant. If it has another letter, push it, and choose yours.
3. Push the microphone at the bottom right, and speak at once. Say the room too, eg "Turn on the lights in the kitchen". If you see `No text recognized`, push the microphone again.

When Orac asks a question, the app listens by itself, and you only answer.

Orac does most commands at once, and says so in one short line, eg "Reading Lamp on." After `louder` or `pause`, it says nothing. A question, eg "What time is it?", gets an answer of one or two sentences. You can say a command and a question in one sentence.

Orac asks aloud before these go off:

- a thing that must stay on, eg a freezer, or a plug whose file has no `type` yet
- a whole room, if you are in another one
- each whole room, if you speak to Home Assistant's app on a phone

Say `yes`, and it goes off. With `no`, with other words or with no answer, it stays on.

Orac's own words are in English, also these questions. You can speak to it in another language, but nobody has tried that yet, and only an English `yes` counts.

"Turn off the kitchen" is for the TV and the players there. The lamps and the plugs there stay as they are, also the one of a freezer.

Give your voice device an area in Home Assistant. "Turn the lights off" then means the lights of that room. Orac does not know where a phone is, so say the room there too.

Orac gets only the words, and never the sound. With `Home Assistant Link`, the sound goes to the servers of that service. Each command goes to Anthropic as a message in the chat does, with the room of the device. If a film wakes the device by mistake, the next words of the film go there too.

Your Home Assistant keeps some of this too. The log of Whisper has the words of each command, and no setting of Whisper leaves them out. An administrator can read them under `Settings`, `Apps`, `Whisper` and `Log`. The oldest ones go when the log of the whole system is full, and that can take months. Home Assistant also keeps each answer of Orac as a sound file. To delete these files, open `Settings`, `Tools` and `Actions`, choose the action `Clear TTS cache`, and push `Perform action`. None of it is in a backup.

Under `Configuration`, `Claude for the voice` is `haiku` or `sonnet`. Both did nearly every command of our tests, and `sonnet` costs about 15 times as much. The limit for one day counts the chat and the voice.

## What you type on a TV

When you type a text on a TV with Orac, Home Assistant keeps that text for 10 days, also a password. An administrator can read it under `Settings`, `Tools` and `Action history`, and a backup can have it too. So the remote says above the field: "Home Assistant keeps this text, also a password." Four lines in the settings of Home Assistant stop that:

1. Open the page `Files`, as above. The lines are at its end. Push `Copy`.
2. Put them at the end of the file `configuration.yaml` of Home Assistant, as [its own page](https://www.home-assistant.io/docs/configuration/) says. If that file has a part `recorder:` already, put only the lines into it that it does not have.
3. Restart Home Assistant. The lines count only from then on.
4. Push `Done` on the page `Files`. Orac cannot see the lines by itself. The next time that somebody opens the remote, the sentence is gone.

From then on, Home Assistant writes down no action at all. So `Action history` gets nothing new. The page `Activity` still says that a lamp came on, but no longer which action did that.

A text from before goes after 10 days. To take it out at once, open `Settings`, `Tools` and `Actions` after the restart, and choose `Purge Recorder database`. Turn on `Apply filter` and `Repack`, and push `Perform action`. An old backup can still have the text.

## Updates and backups

Home Assistant says when there is a new version. Turn on `Create backup before updating` first. With that backup, you can go back to the old version: open `Settings`, `System` and `Backups`, and push `Show all backups`. Choose the one of Orac, and push `Restore`.

A backup has your key for Claude in it. So keep a backup that you download as safe as a password.

## Take Orac away

1. If you use the voice, open `Settings` and `Voice assistants`, and there your assistant. Under `Conversation agent`, choose `Home Assistant` again, and push `Update`.
2. On the page of this app, push `Uninstall`. The files of your house stay, unless you also turn on `Also delete the app's configuration folder (if used)`.
3. Delete your key for Claude on [platform.claude.com](https://platform.claude.com/keys/api-keys). An old backup can still have it.

## Help

If Orac does not start, `Log` on the page of this app says why.

If a TV does not go on from Orac, turn it on by hand for now: the rest of its remote works. The TV may need one more step first, eg a setting on the TV itself. Home Assistant's page on your TV has that step, eg the one for [Samsung](https://www.home-assistant.io/integrations/samsungtv/#turn-on-action) or for [LG](https://www.home-assistant.io/integrations/webostv/#turning-on-the-tv-from-home-assistant).

If a key of your TV or your player does nothing, look for its type in [this table](https://github.com/builtwith-orac/orac/blob/main/docs/files.md#the-types). Nobody has tried some of them at a real device yet. Please tell us which keys work, on [GitHub](https://github.com/builtwith-orac/orac/issues/new?template=keys.yml).

If something else does not work, the log can say more:

1. On the page of this app, open `Configuration`, and push `Show unused optional configuration options`.
2. Turn on `Detailed log`, and push `Save`. Then Home Assistant asks for a restart of Orac: push `Restart`.
3. Do again what did not work. Then open `Log` on the page of this app, and copy the lines.
4. Turn `Detailed log` off again in the same way, because it writes down each push in your home.

Open an issue on [GitHub](https://github.com/builtwith-orac/orac/issues/new?template=mistake.yml), and add the lines. They never have your key for Claude, or what you typed or said, eg a password. But they name your rooms and devices, and all that you pushed, eg the numbers of a PIN for the TV. They also have the name of your weather forecast, and that can be your street or your town. Everybody can read an issue, so take out what you want to keep to yourself.

Report a security problem in private, as [SECURITY.md](https://github.com/builtwith-orac/orac/blob/main/SECURITY.md) says.

Orac is under the [MIT licence](https://github.com/builtwith-orac/orac/blob/main/LICENSE).
