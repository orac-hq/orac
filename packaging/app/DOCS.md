# Orac

## Start

1. Push `Install`, and then `Start`. Orac puts itself into the sidebar.
2. Open Orac there, as an administrator of Home Assistant. The person who set up Home Assistant is one. Orac needs no other login, and everybody who has one in Home Assistant can use it.
3. Does Orac say "20 devices are not set up yet.", or has its page `Rooms` a last row `Not set up yet`? Push `Set them up`, or that row. Orac then asks where each device is, and what is in a plug or behind a switch. The next two parts say more.
4. Does a plug or a switch open a door, a gate or a garage in your home? Do not push its tile before you have given the answer `It opens a door or a gate`. Some plugs work before the answer, so one push could open the gate.

Orac is new. [Its page on GitHub](https://github.com/builtwith-orac/orac) says what it can do so far.

## Your rooms

Your areas in Home Assistant are the rooms in Orac, with their lights, plugs, TVs, players and speakers. A player is what plays on a TV, eg an Apple TV, a Roku or a Chromecast. It brings an activity, eg `Watch Apple TV`, and one push on that turns on the TV of the room too. In a room with no player, the TV brings one, eg `Watch TV`.

In a new Home Assistant, most things have no area yet. Orac lists them at the end of the page `Rooms`, below `Not set up yet`. Only an administrator of Home Assistant sees that, in the sidebar.

1. Push `Not set up yet`. Orac asks about one thing after the other, eg `Where is Bedroom Display?`
2. Push its room. Home Assistant gets that area too. With `New room`, you make a new one, eg `Outside` for the lamps in the garden.
3. Push `Hide it` for a thing that you do not want in Orac. It is then only on the page `Files`.

The arrow beside the question leaves a thing for later. A push beside the card ends the questions, and `Not set up yet` brings back the rest. Was a room wrong? Give the thing another area in Home Assistant, and Orac follows.

A room with nothing to push says "Garage is not set up yet.", eg when it has only a gate.

Do you have very many things with no area? On a computer, Home Assistant gives an area to many at once:

1. In Home Assistant, open `Settings`, `Devices & services`, and then `Devices`.
2. Push the key with the small list, `Enter selection mode`, and choose what is in one room.
3. Push `Move to area`, and choose the room. With `Add area`, you make a new one.

Orac shows them a few seconds later.

## Your plugs and switches

What is a light in Home Assistant is one in Orac too. But Orac does not know what a plug or a switch turns on. So after the rooms, it asks that. If you have several, the first question is `Which ones are lamps?` A name such as `Hall Light` has its tick already. Look at each tick, and push `Save`, also when none of them is a lamp.

Then Orac asks about each of the others, eg `What is Fan?`

- **`A lamp`:** it goes on and off with the lights of its room.
- **`It gets hot`,** eg a fan heater or a coffee machine: Orac turns it off after 2 hours.
- **`It stays on`,** eg a freezer: Orac asks before it turns it off.
- **`It opens a door or a gate`:** it is only on the page `Files`, and Claude does not see it.
- **`Something else`,** eg a fan: one push turns it on or off.

Before the answer, a switch does nothing. Its tile says `What is it?`, and a push on it brings the question. Some plugs are an outlet for Home Assistant, eg those with Matter. They work before the answer, and Orac asks before it turns one off.

## The files of your house

Each light, plug, switch, TV, player and speaker in your rooms has a small text file, and Orac writes it. Your answers are in there too. You change a file when you want something else than what you see. With the line `name: Big TV`, a TV gets that name. [This page](https://github.com/builtwith-orac/orac/blob/main/docs/files.md) has every line that a file can have.

This is how you change a file:

1. Open Orac in the sidebar as an administrator of Home Assistant. Push `Rooms`, then the cog at the top right, and then `Files`.
2. Push the thing. That switches nothing here: you see the text of its file.
3. Change the text, and push `Save`. It counts at once. If a line is wrong, the page says which one, and why. Often, `Fix it` writes the right line for you.

**Was an answer wrong?** Change it in the file of that thing. Write `type: light` for a lamp, `type: heater` for what gets hot, or `type: switch` for anything else. With the line `ask: Off`, Orac asks before it turns the thing off. With `ask: no`, it goes off with no question, also by voice. To bring back what you have hidden, push its darker tile on the page `Files`, and then `Delete`. Orac then asks about it again.

**Do you have a Harmony Hub?** Orac writes no file for what is behind it. [This page](https://github.com/builtwith-orac/orac/blob/main/docs/harmony-hub.md) shows how you write them. Four short files give you a whole remote.

While a file has a mistake, the cog has a red mark.

You can also choose which keys a thing has on its page, and in which row. [This page](https://github.com/builtwith-orac/orac/blob/main/docs/first-device.md) does it with one lamp, step by step.

One push can also turn several things on or off, eg all lamps for a film. On the page `Files`, push the name of their room, and then `New group`. Give the group a name, take out what you do not want, and push `Save`. For things in several rooms, push `Home` in place of the room. [This page](https://github.com/builtwith-orac/orac/blob/main/docs/files.md#several-things-with-one-push) says more.

## Phones and tablets

In the sidebar, each person has signed in to Home Assistant. Orac also has a page with no login, for the phones and the tablets at home. That page is closed until you open it:

1. Open Orac in the sidebar as an administrator of Home Assistant. Push `Rooms`, and then the cog at the top right.
2. Turn on `Let phones and tablets in`. Orac starts again, so its page is away for a few seconds.
3. The address now stands below that switch, eg `http://homeassistant.local:4650`. Open it on the phone. If the phone does not find that name, take the number of Home Assistant in its place, eg `http://192.168.77.5:4650`. You find the number under `Settings`, `System` and `Network`.
4. Make an icon for Orac on the phone. On an iPhone or an iPad, choose `Share` in Safari, then `View More`, and then `Add to Home Screen`. Orac opens like an app from there. In Chrome on Android, open the menu, and choose `Install and create shortcut`, and then `Create shortcut`.

Orac's page needs iOS or iPadOS 16.4, Chrome 111 or Firefox 128, or a later version. On a phone or a tablet with Android 7 or later, an up-to-date Chrome is new enough. An older iPhone or iPad with version 15 may work too, but nobody has tried one.

Everybody on your home network can then use Orac, also a guest. They can also write to Orac, eg to read or change the shopping list and the alarms, and you pay Anthropic for that. Nobody can change your files there. **Never open this port to the internet.** Turn the switch off again, and the page is closed.

Each phone and tablet can hide rooms, and have the others in an order of its own. Push `Rooms` there, and then the cog.

If you can open Home Assistant away from home, you find Orac in its sidebar there too.

On a computer, the keyboard works too. On a remote, the arrows, Enter (`OK`), Escape (`Back`), the space bar (play or pause) and the numbers push the same keys as on the page. `M` is Mute. With `Tab`, you go from key to key on every page, and a light line shows the place. Enter then pushes that key. In Safari, hold `Option` too.

## Claude

Orac does what you write, eg `turn the TV off`, and it answers questions, eg `do I need an umbrella today`. It does that with Claude, the AI from Anthropic. For that you need a key of your own and some credit at Anthropic. Without them, everything else works.

1. Buy some credit on [Anthropic's page `Billing`](https://platform.claude.com/spending/billing), with `Buy credits`. The first time, you make an account there. The plans Claude Max, Ultra and Team [include some credit each month](https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans).
2. Make the key as [Anthropic's page](https://platform.claude.com/docs/en/get-api-key) says. Under `Expires`, choose `Never`, or a day on which you will make a new key. Under `Scope`, choose a workspace: every account has one. Orac cannot use a key for the whole `Organization`.
3. In Home Assistant, open `Configuration` on the page of this app. Put the key into `Key for Claude`, and push `Save`. Home Assistant then asks if you want to restart Orac. Push `Cancel`, because Orac has the key already.
4. Open Orac again. A microphone now stands at the top right. Push it, and write what you want. On a phone, you can also say it, with the microphone on its keyboard.

Orac knows the time and the date. For the weather, it takes the forecast of your Home Assistant. With none there, open `Settings` and `Devices & services`, push `Add integration`, and choose a weather service, eg `Meteorologisk institutt (Met.no)`.

For news, opening hours and much else, Orac searches the web. The pages that it used stand below the answer. Orac does not know your town, so it asks for it when it needs it, eg for the nearest pharmacy. The question for the search then has it too.

Orac also uses the shopping list of Home Assistant, which is on its page `To-do lists`. Write eg `put milk and 6 eggs on the shopping list`, `take the bread off the list` or `what is on the shopping list`. Orac uses no other list. Is yours not there? Open `Settings` and `Devices & services`, push `Add integration`, and choose `Shopping list`.

What you write or say goes to Anthropic as text, with the names of your rooms and devices, and with what is on. The sound of your voice never goes there. Orac writes none of it into a file, and it forgets a chat one hour after its last use. [Privacy](https://github.com/builtwith-orac/orac/blob/main/PRIVACY.md) says what else goes there, when, how long it stays, and how you stop that.

A web page can hold a hidden order for Claude, or an offer to you, eg "Shall I turn on the heater?" So after a search, Orac asks you before it pushes anything for you, and before it changes the shopping list or an alarm. Later in the same chat, an order in your own words works at once, eg "Turn on the reading lamp". After "Yes, turn it on", or after an order that is not in English, Orac asks.

The title of a film and your shopping list are words of other people too. So after Claude has read one of them, Orac asks you before something goes on, gets warmer or moves, before an activity starts, and before an alarm changes. An order in your own words works at once there too. For the volume, a pause and an Off, nothing changes. The round arrow at the top right begins a new chat, and there all works as before. Your own pushes work as always.

Claude can be wrong, and so can a web page. For health, law and money, ask somebody who knows. And somebody has to be there when Orac turns on something that gets hot, eg a fan heater on a plug. With the line `ask: On` in its file, Orac [asks first](https://github.com/builtwith-orac/orac/blob/main/docs/files.md#a-thing-that-gets-hot).

Everybody who can open Orac can write to it and search the web with it, also a child, because Orac checks no age. The same is true for everybody who can speak to it. The key is yours, so you pay for each message, and you answer for it under [Anthropic's rules](https://www.anthropic.com/legal/aup).

In our tests, a message cost 0.3 to 5 US cents, and one with a search 6 to 18 cents. By voice, a sentence cost less than 0.2 cents, and one with a search 4 to 9 cents. Two limits hold the cost down:

- **For one day, in Orac:** `Limit for Claude` is in US dollars, for the whole house. It is 2 at first, and with 0, Claude is off. At the limit, the chat says "Orac has done enough for today. All buttons still work." The next day begins at midnight. An answer that has begun goes on to its end, so a day can cost some cents more.
- **For one month, at Anthropic:** set [a limit there](https://platform.claude.com/spending/spend-limits) too. Orac counts with the prices that it knows, and nothing tells it when Anthropic changes them.

## Voice

You can also speak to Orac, through a voice assistant in Home Assistant. You speak into Home Assistant's app on a phone, or into a voice device, eg the Home Assistant Voice Preview Edition. If you have no voice assistant yet, make one with `Whisper` and `Piper`, as [Home Assistant's page](https://www.home-assistant.io/voice_control/voice_remote_local_assistant/) says. These two use up to 1.5 GB of memory together. To see how much of yours is in use, open `Settings`, `System` and `Hardware`. The voice also needs your key for Claude, as above. This part is new. We have tried it with that app on an iPhone. It should also work on Android and with a voice device, but nobody has tried that yet.

1. In Home Assistant, open `Settings` and `Devices & services`. On the card `Orac`, push `Add`, and then `Submit`. If that card is not there, restart Home Assistant once: open `Settings`, push the three dots at the top right, and then `Restart Home Assistant`.
2. Open `Settings` and `Voice assistants`, and there your assistant. Under `Conversation agent`, choose `Orac`. Under `Speech-to-text`, take one that writes down every sentence, eg `faster-whisper`, which is Whisper, or `Home Assistant Link`. `speech-to-phrase` knows only its own phrases. Under `Text-to-speech`, take eg `piper`.
3. Turn `Prefer handling commands locally` off, and push `Update`. If it is on, Home Assistant does some commands without Orac. Then nobody asks before a freezer goes off.
4. Do you want your answer sooner? Open your assistant once more, choose `Orac` under `Speech-to-text`, and push `Update`. Orac then hears when you have finished. It finds no words itself, so it gives the sound to the one that this assistant had before. This step is new, and nobody has tried it with a real voice yet. You can leave it out.

With step 4, a silence of about a second ends your sentence. After half a sentence, and when you name several things, Orac waits longer. After "Turn off everything downstairs." you have two and a half seconds to say what has to stay on, eg "except the freezer". The setting `Finished speaking detection` of a voice device does nothing then. If Orac often cuts you off, choose the one from before again. If `Orac` is not in that list, or hears nothing after that, `Log` on the page of this app says why. Do you want step 4 for two assistants in the same language? Give both the same `Speech-to-text` first, and then `Orac`.

This is how you speak to it on an iPhone:

1. Open Home Assistant's app, push the three dots at the top right, and then `Assist`. It listens at once. The first time, the iPhone asks if the app may use the microphone. Allow it.
2. Look at the circle at the bottom left. It has the first letter of your assistant. If it has another letter, push it, and choose yours.
3. Push the microphone at the bottom right, and speak at once. Say the room too, eg "Turn on the lights in the kitchen". If you see `No text recognized`, push the microphone again.

When Orac asks a question, the app listens by itself, and you only answer. A voice device begins to listen when it hears its wake word, eg "Okay Nabu".

Orac does most commands at once, and says so in one short line, eg "Reading Lamp on." or "Added milk to the list." After `louder` or `pause`, it says nothing. A question, eg "What time is it?", gets an answer of one or two sentences. You can say a command and a question in one sentence.

If Orac does not know the answer, it asks "Would you like me to search for an answer?" With a `yes`, it searches the web, and it says where the answer is from. If you say "Search for …" or "Look up …", it begins at once. To hear the answer again, say "What did you say?" right after it.

Orac does not do what a web page offers. If you hear an offer in such an answer, eg "Shall I turn on the heater?", a `yes` turns nothing on. And when you want something with a time from the answer, eg a timer, say that time. After Orac has read you your shopping list or the title of a film, it also asks before it turns something on that you have not ordered in your own words.

Orac also sets timers, and only by voice. Say eg "Set a timer for ten minutes.", "Set a pasta timer for eight minutes.", "How long is left?", "Give the pasta two more minutes." or "Stop the timer." At the end, a voice device rings. Say "Stop", and it is quiet. A phone does not ring. It gets a message from Home Assistant's app, eg "Pasta finished" or "Ten minutes finished", so let that app show messages. That message can go through the internet. A timer can last 24 hours at most. When Home Assistant starts again, all timers are gone. Timers are new too, and nobody has tried one with a real phone or voice device yet.

With a voice device, Orac also sets alarms, and the device rings at that time. Say or write it in your own words, eg "Wake me at seven.", "Wake me at half past six every weekday, but not tomorrow.", "No alarm on Friday." or "What alarms are set?" Orac answers eg "Alarm set for seven tomorrow morning." An alarm rings on the voice device that hears you. If you sleep in another room, name that one, eg "Wake me at seven in the bedroom." With voice devices in several rooms, Orac also says in which one it rings, or it asks you. "Stop" ends the ring, as for a timer. An alarm says no words, also not for "Remind me at six to feed the cat."

A change counts only for the days that you name. After "Change my alarm to nine at the weekend.", the other days stay as they are. After "From Monday on, wake me at eight.", the days before Monday stay as they are. If you name no day for an alarm that repeats, Orac asks "Only tomorrow, or each weekday?" It also asks before it changes an alarm in another room that you have not named. Without a clear answer, nothing changes.

Do you want to sleep a little longer? The wake word ends the ring, but the device does not listen then. So say the wake word once more, and then "Snooze." or "Ten more minutes." Orac answers eg "It rings again in nine minutes." With no such answer, it does not ring again.

An alarm rings without the internet too, and with Whisper, "Snooze." also works then. An alarm stays when Home Assistant starts again. But at its time, Orac, Home Assistant and the voice device have to run. If one of them is away then, the alarm rings as soon as all are back, up to an hour late. Until then, you can still cancel it. After that hour, it does not ring any more. Orac then tells you why, once, before its next answer in that room. With the volume of the device at 0, nobody hears the ring. So for a flight or an exam, set the alarm of your phone too. When you change the time zone in Home Assistant, restart Orac. Alarms are new, and nobody has tried one with a real voice device yet.

Orac asks aloud before these go off:

- a thing that must stay on, eg a freezer, or a plug of which nobody has said yet what it is
- a thing with the answer `Something else`, if you have not named it, eg after "Turn everything off"
- a whole room, if you are in another one
- each whole room, if you speak to Home Assistant's app on a phone
- an activity that turns a whole room off, also your own room, eg `Good Night`

Say `yes`, and it goes off. With `no`, with other words or with no answer, it stays on.

Orac's own words are in English, also these questions. You can speak to it in another language, but nobody has tried that yet, and only an English `yes` counts.

"Turn off the kitchen" is for the TV and the players there. The lamps and the plugs there stay as they are, also the one of a freezer.

Give your voice device an area in Home Assistant. "Turn the lights off" then means the lights of that room. Orac does not know where a phone is, so say the room there too.

With Whisper, the sound of your voice stays in your home. With `Home Assistant Link`, it goes to the servers of that service. It never goes to Anthropic. If you have chosen `Orac` under `Speech-to-text`, Orac gets the sound of each command too. It keeps it only in its memory, and forgets it when the command is over. The words of each command go to Anthropic as a message in the chat does, with the room of the device. If a film wakes the device by mistake, the next words of the film go there too.

Your Home Assistant keeps some of this too. The log of Whisper has the words of each command, and no setting of Whisper leaves them out. An administrator can read them under `Settings`, `Apps`, `Whisper` and `Log`. The oldest ones go when the log of the whole system is full, and that can take months. Home Assistant also keeps the sound of each answer. Each night, Orac lets it delete what nobody has heard for 90 days. Under `Configuration`, you can change that number. It does not count for the words in the log. To delete all the sound at once, open `Settings`, `Tools` and `Actions`, choose the action `Clear TTS cache`, and push `Perform action`. A backup has neither the words nor the sound.

Under `Configuration`, `Claude for the voice` is `haiku` at first, and you can choose `sonnet`. Both did nearly every command of our tests, and `sonnet` costs about 15 times as much. The limit for one day counts the chat and the voice.

## What you type on a TV

When you type a text on a TV with Orac, Home Assistant keeps that text for 10 days, also a password. An administrator can read it under `Settings`, `Tools` and `Action history`, and a backup can have it too. So the remote says above the field: "Home Assistant keeps this text, also a password." Four lines in the settings of Home Assistant stop that:

1. Open the page `Files`, as above. The lines are at its end. Push `Copy`.
2. Put them at the end of the file `configuration.yaml` of Home Assistant, as [its own page](https://www.home-assistant.io/docs/configuration/) says. If that file has a part `recorder:` already, put only the lines into it that it does not have.
3. Restart Home Assistant. The lines count only from then on.
4. Push `Done` on the page `Files`. Orac cannot see the lines by itself. The next time that somebody opens the remote, the sentence is gone.

From then on, Home Assistant writes down no action at all. So `Action history` gets nothing new. The page `Activity` still says that a lamp came on, but no longer which action did that.

A text from before goes after 10 days. To take it out at once, open `Settings`, `Tools` and `Actions` after the restart, and choose `Purge Recorder database`. Turn on `Apply filter` and `Repack`, and push `Perform action`. An old backup can still have the text.

## Updates and backups

Home Assistant says when there is a new version. Turn on `Create backup before updating` first. With that backup, you can go back to the old version: open `Settings`, `System` and `Backups`, and push `Show all backups`. Choose the one of Orac, and push `Restore`. Then ask Orac "What alarms are set?", because they are now those of the backup.

A backup has your key for Claude in it. So keep a backup that you download as safe as a password.

## Take Orac away

1. If you use the voice, open `Settings` and `Voice assistants`, and there your assistant. Under `Conversation agent`, choose `Home Assistant` again. If `Orac` is under `Speech-to-text` too, choose another one there. Then push `Update`.
2. On the page of this app, push `Uninstall`. Its card in `Devices & services` then goes by itself. The files of your house stay, unless you also turn on `Also delete the app's configuration folder (if used)`.
3. If you have used the voice, Home Assistant still has the sound of Orac's answers. Delete it with the action `Clear TTS cache`, as above.
4. Delete your key for Claude on [platform.claude.com](https://platform.claude.com/keys/api-keys). Then nobody can use it any more, also not from an old backup.

## Help

If Orac does not start, `Log` on the page of this app says why.

If Orac says that something is not answering, eg "Roku is not answering.", Home Assistant does not reach it. Mostly it is back after some seconds, and its keys are dim until then. If it stays away, look at its power and its network first. Then open `Settings`, `Devices & services` and its integration in Home Assistant, and choose `Reload` in the menu with the three dots.

If a TV does not go on from Orac, turn it on by hand for now: the rest of its remote works. The TV may need one more step first, eg a setting on the TV itself. Home Assistant's page on your TV has that step, eg the one for [Samsung](https://www.home-assistant.io/integrations/samsungtv/#turn-on-action) or for [LG](https://www.home-assistant.io/integrations/webostv/#turning-on-the-tv-from-home-assistant).

If a key of your TV or your player does nothing, look for its type in [this table](https://github.com/builtwith-orac/orac/blob/main/docs/files.md#the-types). Nobody has tried some of them at a real device yet. Please tell us which keys work, on [GitHub](https://github.com/builtwith-orac/orac/issues/new?template=keys.yml).

If something else does not work, the log can say more:

1. On the page of this app, open `Configuration`, and push `Show unused optional configuration options`.
2. Turn on `Detailed log`, and push `Save`. Then Home Assistant asks for a restart of Orac: push `Restart`.
3. Do again what did not work. Then open `Log` on the page of this app, and copy the lines.
4. Turn `Detailed log` off again in the same way, because it writes down each push in your home.

If Orac ends your spoken commands too early or too late, turn on `Measure spoken commands` there in its place. The text below it says how it works.

Open an issue on [GitHub](https://github.com/builtwith-orac/orac/issues/new?template=mistake.yml), and add the lines. They never have your key for Claude, or what you typed or said, eg a password. But they name your rooms and devices, and all that you pushed, eg the numbers of a PIN for the TV. They also have the name of your weather forecast, and that can be your street or your town. Everybody can read an issue, so take out what you want to keep to yourself.

Report a security problem in private, as [SECURITY.md](https://github.com/builtwith-orac/orac/blob/main/SECURITY.md) says.

Orac is under the [MIT licence](https://github.com/builtwith-orac/orac/blob/main/LICENSE).
