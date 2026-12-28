# Speak to Orac

You speak to Orac through a voice assistant in Home Assistant. [The help of the app](../packaging/app/DOCS.md#voice) says how you connect it, and [the page for Docker](docker.md#voice) says what is different there. Know these four things first:

- **It is new.** We have tried it with Home Assistant's app on an iPhone. It should also work on Android and with a voice device, but nobody has tried that yet.
- **Orac's own words are in English,** also its questions, and only an English `yes` counts. You can speak to it in another language, but nobody has tried that yet.
- **Orac asks aloud** before a freezer, a plug that you have not named, or another room goes off. [The list](#when-orac-asks-first) is below.
- **Your words go to Anthropic,** and the sound of your voice never does. [The last part](#what-stays-in-your-home) says what stays where. What you say costs a little at Anthropic, and [the help](../packaging/app/DOCS.md#claude) says how much, and how you set a limit.

## On an iPhone

1. Open Home Assistant's app, push the three dots at the top right, and then `Assist`. It listens at once. The first time, the iPhone asks if the app may use the microphone. Allow it.
2. Look at the circle at the bottom left. It has the first letter of your assistant. If it has another letter, push it, and choose yours.
3. Push the microphone at the bottom right, and speak at once. Say the room too, eg "Turn on the lights in the kitchen", because Orac does not know where a phone is. Without a room, Orac asks you before it turns on something that more than one room has. If you see `No text recognized`, push the microphone again.

When Orac asks a question, the app listens by itself, and you only answer.

## With a voice device

A voice device begins to listen when it hears its wake word, eg "Okay Nabu". Give it an area in Home Assistant. "Turn the lights off" then means the lights of that room.

While you speak and while it answers, Orac mutes the TV or the speaker in that room, so that the device understands you. "Turn it up." and "Mute the TV." still work then. What does not say if it is muted stays as it is, eg a Roku. So does a speaker that comes only from Music Assistant.

The sound comes back after the answer. If a film wakes the device by mistake, the TV is silent for some seconds too: 17 in our tests, or 9 with [`Orac` under `Speech-to-text`](#get-your-answer-sooner). If the device hangs, it takes up to three minutes.

**Does the voice device speak through that speaker,** eg over a cable? Then write `without: Mute` into [the file of the speaker](files.md#a-device-device). Otherwise you do not hear the answers. The speaker has no key `Mute` then.

If you say the wake word again before Orac has answered, it forgets what you said first. When that was for an alarm, a timer or the shopping list, its next answer says what Orac has not done. The same is true for the Off of something that gets hot, eg a heater. Some devices, eg the Voice Preview Edition, do not listen after that wake word. So say it once more, and then your new sentence.

If Home Assistant answers in place of Orac, eg "Sorry, I couldn't understand that", the device has another assistant. Open `Settings`, `Devices & services`, `Devices` and then the voice device, and choose yours under `Assistant`.

## What you can say

Say what you want in your own words. You do not have to say "Orac" first. If you do, Home Assistant can show another word for it, eg "Alright" or "Iraq", because its speech-to-text does not know the name. Orac understands you all the same.

Orac does most commands at once, and says so in one short line, eg "Reading Lamp on." or "Added milk to the list." After `louder` or `pause`, it says nothing. A question, eg "What time is it?", gets an answer of one or two sentences. You can say a command and a question in one sentence.

When you turn a room off, eg with "Turn off the living room.", its TV and its players go off. The lamps and the plugs there stay as they are, also the one of a freezer. In a room with no TV and no player that can go off, the lamps go off.

If Orac does not know the answer, it asks "Would you like me to search for an answer?" With a `yes`, it searches the web, and it says where the answer is from. If you say "Search for …" or "Look up …", it begins at once. To hear the answer again, say "What did you say?" right after it.

Orac does not do what a web page offers. If you hear an offer in such an answer, eg "Shall I turn on the heater?", a `yes` turns nothing on. And when you want something with a time from the answer, eg a timer, say that time. After Orac has read you your shopping list, the title of a film, or the name that somebody else has given a timer, it also asks before it turns something on, and before it changes an alarm. After the list or a title, it asks before it changes a timer too. It asks nothing when your words say plainly what you want, eg "Snooze." or "Stop the pasta timer." Some words can mean two things, and then it asks. In "Wake me at seven and turn on the heater.", the heater can be for seven. In "Tom, heater on.", Tom can be a person.

## When Orac asks first

Orac asks aloud before these go off:

- a device that must stay on, eg a freezer, or a plug with no answer yet
- a device with the answer `Something else`, if you have not named it, eg after "Turn everything off"
- a whole room, if you are in another one, or if you use Home Assistant's app on a phone
- a whole room through an activity, eg `Good Night`, even if it is your own room

Say `yes`, and it goes off. With any other answer, or with none, it stays on.

## Timers

Orac sets timers only by voice. Say eg "Set a timer for ten minutes.", "Set a pasta timer for eight minutes.", "How long is left?", "Give the pasta two more minutes." or "Stop the timer." Orac answers eg "Timer set for ten minutes." A timer can last 24 hours at most. When Home Assistant starts again, all timers are gone.

- **At the end, a voice device rings.** Say "Stop", and it is quiet.
- **A phone does not ring.** It gets a message from Home Assistant's app, eg "Pasta finished" or "Ten minutes finished", so let that app show messages, in the settings of the phone. That message can go through the internet.

Timers are new too, and nobody has tried one with a real phone or voice device yet.

## Alarms

With a voice device, Orac also sets alarms, and the device rings at that time. Say or write it in your own words, eg "Wake me at seven.", "Wake me at half past six every weekday, but not tomorrow.", "No alarm on Friday." or "What alarms are set?" Orac answers eg "Alarm set for seven tomorrow morning." If you hear no answer, ask "What alarms are set?" Between midnight and four, "tomorrow" is the morning that comes. When you also say something for today, eg "Seven today, and eight tomorrow.", it is the day after. Orac names the day then, eg "Alarm set for eight on Thursday morning." Midnight is the end of its day, so "midnight on Friday" is in the night from Friday to Saturday.

An alarm rings on the voice device that hears you. If you sleep in another room, name that one, eg "Wake me at seven in the bedroom." With voice devices in several rooms, Orac also says in which one it rings, or it asks you. "Stop" ends the ring, as for a timer. An alarm says no words, also not for "Remind me at six to feed the cat."

A change counts only for the days that you name. After "Change my alarm to nine at the weekend.", the other days stay as they are. After "From Monday on, wake me at eight.", the days before Monday stay as they are. If you name no day for an alarm that repeats, Orac asks eg "The alarm for seven in the morning: only tomorrow, or each weekday?" With voice devices in several rooms, it also asks before it changes an alarm in another room that you have not named. Without a clear answer, nothing changes. With only one voice device, everybody at home can change its alarms from each room.

**Do you want to sleep a little longer?** The wake word ends the ring, but the device does not listen then. So say the wake word once more, and then "Snooze." or "Ten more minutes." Right after a ring, "Not yet." or "I'm so tired." work too, and so does a new time, eg "Make it half past seven." or "I don't have to be up until eight." That time is only for the same day, so an alarm that repeats stays as it is. Orac answers eg "It rings again in nine minutes." or "Alarm set for half past seven this morning." With no such answer, it does not ring again.

**An alarm rings without the internet too,** and with Whisper, "Snooze." also works then. An alarm stays when Home Assistant starts again. But at its time, Orac, Home Assistant and the voice device have to run. If one of them is away then, the alarm rings as soon as all are back, up to an hour late. Until then, you can still cancel it. After that hour, it does not ring any more. Orac then tells you why, once, before its next answer in that room. While the voice device there is still away, you hear it in any room.

**For a flight or an exam, set the alarm of your phone too.** When the sound of the voice device is off, Orac turns it on for the ring, and it stays on. A low volume stays as it is. When you change the time zone in Home Assistant, restart Orac. With Docker, write the new one behind `TZ` in `compose.yaml` first, and then run `docker compose up --detach orac`. Alarms are new, and nobody has tried one with a real voice device yet.

## Get your answer sooner

In Home Assistant, open `Settings` and `Voice assistants`, and there your assistant. Choose `Orac` under `Speech-to-text`, and push `Update`. Orac then hears when you have finished. In our tests with made-up voices, the answer for a phone came half a second sooner in a quiet room, and some seconds sooner beside a TV. Nobody has tried it with a real voice yet, and you can leave it out.

Orac finds no words itself. So it gives the sound to the `Speech-to-text` that this assistant had before.

A silence of about a second then ends your sentence. After half a sentence, and when you name several things, Orac waits longer. After "Turn off everything downstairs." you have two and a half seconds to say what has to stay on, eg "except the freezer". The setting `Finished speaking detection` of a voice device does nothing then.

- **Orac often cuts you off:** choose the one from before again.
- **`Orac` is not in that list, or hears nothing after that:** `Log` on the page of the app says why. With Docker, `docker compose logs orac` does.
- **You want this for two assistants in the same language:** give both the same `Speech-to-text` first, and then `Orac`.

## What stays in your home

With Whisper, the sound of your voice stays in your home. With `Home Assistant Link`, it goes to the servers of that service. It never goes to Anthropic. If you have chosen `Orac` under `Speech-to-text`, Orac gets the sound of each command too. It keeps it only in its memory, and forgets it when the command is over.

The words of each command go to Anthropic as a message in the chat does, with the room of the device. If a film wakes the device by mistake, the next words of the film go there too. [Privacy](../PRIVACY.md) says what else goes there, and how long it stays.

Your Home Assistant keeps some of this too:

- **The words of each command** are in the log of Whisper, and no setting of Whisper leaves them out. An administrator can read them under `Settings`, `Apps`, `Whisper` and `Log`. The oldest ones go when the log of the whole system is full, and that can take months.
- **The sound of each answer** stays in Home Assistant. Each night, Orac lets it delete what nobody has heard for 90 days. Under `Configuration` on the page of the app, you can change that number. It does not count for the words in the log. To delete all the sound at once, open `Settings`, `Tools` and `Actions`, choose the action `Clear TTS cache`, and push `Perform action`.

A backup has neither the words nor the sound. [With Docker](docker.md#voice), the log of Whisper and the number of days are in other places.
