# Speak to Orac

You speak to Orac through a voice assistant in Home Assistant. [The help of the app](../packaging/app/DOCS.md#voice) says how to connect it. With Docker, [the first step is different](docker.md#voice).

- So far, only Home Assistant's app on an iPhone has been tested.
- Orac speaks English, and only an English `yes` counts. You can speak to it in another language, but this has not been tested.
- What you say goes to Anthropic as text, and [costs a little](../packaging/app/DOCS.md#what-it-costs).

## On an iPhone

1. Open Home Assistant's app, push the three dots at the top right, and then `Assist`. The first time, allow it to use the microphone.
2. Look at the circle at the bottom left. It has the first letter of your assistant. If it has another letter, push it, and choose your assistant.
3. Push the microphone at the bottom right, and speak at once. Name the room too, eg "Turn on the lights in the kitchen", because Orac does not know where a phone is. If you see `No text recognized`, push the microphone again. The next time, `Assist` listens as soon as you open it.

When Orac asks a question, the app listens by itself, and you only answer.

## With a voice device

Give the device an area in Home Assistant. "Turn the lights off" then means the lights of that room. The device starts to listen when it hears its wake word, eg "Okay Nabu".

While you speak and while it answers, Orac mutes the TV or the speaker in that room. "Turn it up." and "Mute the TV." still work then. Orac does not mute a TV or a player that cannot report its mute, eg a Roku. It also does not mute a speaker that comes only from Music Assistant.

If a film wakes the device by mistake, the TV is silent for some seconds. If the device does not react any more, this takes up to three minutes.

If the voice device speaks through a speaker in the room, eg over a cable, write `without: Mute` into [the file of the speaker](files.md#a-device-device). Otherwise, you do not hear the answers.

If you say the wake word again before Orac has answered, Orac forgets what you said first. If that was for an alarm, a timer, or the shopping list, the next answer says what Orac has not done. It also says this if you wanted to turn off something that gets hot. Some devices do not listen after the second wake word. Say it once more, and then your new sentence.

If Home Assistant answers in place of Orac, eg "Sorry, I couldn't understand that", the device uses another assistant. Open `Settings`, `Devices & services`, `Devices`, and then the voice device. Choose yours under `Assistant`.

## What you can say

Use your own words, eg:

- "Turn on the lights in the kitchen."
- "Turn it up."
- "Turn off the living room."
- "Add milk to the shopping list."
- "What time is it?"

Orac does most commands at once, and says so in one short line, eg "Reading Lamp on." After "Louder." or "Pause.", it says nothing. You do not have to say "Orac" first.

"Turn off the living room." turns off its TV and its players. The lamps and the plugs there stay on. In a room with no TV and no player that can go off, the lamps go off.

If Orac does not know the answer to a question, it asks "Would you like me to search for an answer?" Say `yes`, and it searches the web. It searches at once if you begin with "Search for" or "Look up". To hear the answer again, say "What did you say?" right after it.

## When Orac asks first

Orac asks aloud before these go off:

- a device that must stay on, eg a freezer, or a plug if you have not said yet what it controls
- a device with the answer `Something else`, if you did not say its name, eg in "Turn everything off"
- a whole room, if you are in another one, or if you use Home Assistant's app on a phone
- a whole room through an activity, eg `Good Night`, even if it is your own room

Say `yes`, and it goes off. With any other answer, or with none, it stays on.

If Orac does not know your room, it also asks before it turns on something that more than one room has. It asks too if your words can mean two things. In "Wake me at seven and turn on the heater.", the heater can be for now or for seven.

Orac asks more often after it has read out your shopping list, the title of a film, or the name of a timer. It then asks before it turns something on or changes an alarm. It does not ask if you clearly say what you want, eg "Snooze." An answer from the web can contain an offer, eg "Shall I turn on the heater?" A `yes` to that does nothing. [SECURITY.md](../SECURITY.md#hidden-instructions-for-claude) explains why.

## Timers

Say eg "Set a pasta timer for eight minutes.", "How long is left?", "Give the pasta two more minutes.", or "Stop the timer." You can set a timer only by voice, for 24 hours at most. When Home Assistant restarts, all timers are gone.

- A voice device rings at the end. Say "Stop" to end the ring.
- A phone does not ring. It gets a message from Home Assistant's app, eg "Pasta finished". Allow notifications for that app in the settings of the phone. The message can go through the internet.

Timers have not been tested with a real phone or voice device yet.

## Alarms

An alarm needs a voice device, which rings at that time. Say or write eg "Wake me at seven.", "Wake me at half past six every weekday, but not tomorrow.", or "No alarm on Friday." Orac answers eg "Alarm set for seven tomorrow morning." If you hear no answer, ask "What alarms are set?"

**For a flight or an exam, set an alarm on your phone too.** Orac's alarms have not been tested with a real voice device yet.

- The room: an alarm rings on the voice device that hears you. If you sleep in another room, name it, eg "Wake me at seven in the bedroom."
- The day: between midnight and four, "tomorrow" is the morning that comes. "Midnight on Friday" is in the night from Friday to Saturday.
- To change an alarm, name the days, eg "Change my alarm to nine at the weekend." The other days stay as they are. If the alarm repeats and you name no day, Orac asks.
- To end the ring, say "Stop".
- To sleep longer, say the wake word, which ends the ring. Say it once more, and then "Snooze.", "Ten more minutes.", or "Make it half past seven." This changes only that morning. If you say nothing, the alarm does not ring again.

An alarm does not say any words, even after "Remind me at six to feed the cat."

An alarm stays when Home Assistant restarts, and it does not need the internet. But at its time, Orac, Home Assistant, and the voice device have to run. If one of them does not, the alarm rings when all are back, up to an hour late. After that hour, it does not ring. Orac then tells you why, before its next answer in that room.

If the sound of the voice device is off, Orac turns it on for the ring, and it stays on. Orac does not change a low volume.

If you change the time zone in Home Assistant, restart Orac. With Docker, first change `TZ` in `compose.yaml`, and then run `docker compose up --detach orac`.

## Get your answer sooner

You can leave this out. So far, this has been tested only with made-up voices. The answer on a phone came half a second sooner in a quiet room, and some seconds sooner beside a TV.

1. In Home Assistant, open `Settings` and `Voice assistants`, and then your assistant.
2. Choose `Orac` under `Speech-to-text`, and push `Update`.

Orac then hears when you have finished. It gives the sound to the `Speech-to-text` that this assistant had before. A silence of about one second ends your sentence. After half a sentence, or after a list of things, Orac waits longer. The setting `Finished speaking detection` of a voice device has no effect then.

- If Orac often ends your command too early, choose the old `Speech-to-text` again.
- If `Orac` is not in the list, or hears nothing, `Log` on the page of the app says why. With Docker, run `docker compose logs orac`.
- If you want this for two assistants in the same language, first give both the same `Speech-to-text`, and then `Orac`.

## What stays in your home

With Whisper, the sound of your voice stays in your home. With `Home Assistant Link`, it goes to the servers of that service. It never goes to Anthropic. If you choose `Orac` under `Speech-to-text`, Orac gets the sound too. It keeps the sound only in its memory, and forgets it when the command is over.

The words of each command go to Anthropic, with the room of the device. If a film wakes the device by mistake, the next words of the film go there too. [Privacy](../PRIVACY.md) says what else goes there, and how long it stays.

Home Assistant keeps some of this too:

- The words of each command are in the log of Whisper, sometimes for months. No setting of Whisper stops this. An administrator can read them under `Settings`, `Apps`, `Whisper`, and `Log`.
- The sound of each answer stays in Home Assistant. Each night, Orac lets it delete what was not played for 90 days. You can change this number under `Configuration` on the page of the app. To delete all the sound at once, open `Settings`, `Tools`, and `Actions`, choose `Clear TTS cache`, and push `Perform action`.

A backup contains neither the words nor the sound. With Docker, [the log of Whisper](docker.md#voice) and [the number of days](docker.md#settings) are in other places.
