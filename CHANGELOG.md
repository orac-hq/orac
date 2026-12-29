# Changelog

## [0.1.3] - 2026-12-29

- Orac never tells Claude the name of a room or a thing that you have hidden with `show: no`. Before, it could, eg when a hidden player did not take a key.
- When you speak to Orac on your phone, it asks before it turns on something that more than one room has, eg "Watch TV in Living Room?" Say the room, and it asks nothing. Before, it could start a TV in a room that you did not mean.
- "I want to watch normal TV" also works when the TV is on already. Before, nothing happened then.
- After "Watch the Samsung TV", the page shows the remote of that TV, also while an Apple TV is on in the room.
- "Turn the TV off" gets "Samsung TV off." when that TV is off already. Before, it was "No answer from Samsung TV."
- Orac does not ask you before a push that cannot go out, eg when nothing in the room answers. You hear at once what does not answer.
- When Orac has done nothing of what you asked for, it says "Orac could not do that.", and then "Try again" is enough.
- When no answer comes after a search of the web, Orac still knows what else it did for that message, eg that milk is on your shopping list. So "Take it off again" works.
- After "Stop the alarm." and "Cancel all alarms.", words like "Make it quiet here." bring no alarm back.
- Orac also takes an alarm away for "Kill the alarm for seven, and wake me at nine", and for other words like these.
- A page comes back as soon as Orac is there again, eg after an update. In Firefox, that could take up to a minute before. On an iPad with iPadOS 15, the page of an error now comes back by itself too.
- While you hold an arrow of a remote, it goes on for ten seconds. Before, it was four, and a long list needed a second push.
- When you ask for a new timer through Siri, Orac says at once that Siri itself can set one. Before, it was "This device cannot take a timer."
- Through Siri, Orac sometimes said "Orac could not answer that." although it had the answer. Now you hear the answer.
- When a line in the file of an activity has a typo, the page `Files` says only that. It asks for no other change any more.
- Before you delete the file of a room, Orac says that it makes a new one, when it does.
- A TV from Sony or Philips with Android inside is in its room only once, also when Home Assistant has it through both `Android TV Remote` and the integration of its maker.

## [0.1.2] - 2026-12-28

- When you say "Pause the Apple TV", Orac pauses it. Before, it could turn off the whole room, or start the activity again.
- A TV has an activity of its own, eg `Watch Samsung TV`, beside an Apple TV or another player too, when Home Assistant can turn the TV on. A Samsung or an LG TV needs an automation for that, and the help of the app has the steps.
- When a new device has only the name of its room, the card says what it is, eg `Speaker`.
- A room with nothing in it says "Garage has no devices yet."
- `Reconnecting…` comes only when the connection is away for more than a moment.
- On a phone, a name like `Samsung TV` stands on one line again at the top of its page.
- Orac talks to Home Assistant through a new version of a package, because the old one had a security hole.

## [0.1.1] - 2026-12-28

- One push on the name of a room opens the list of your rooms, so you can go straight from one room to another. The arrow before the name goes back.
- On an upright iPad, a tile that is on shows its whole name, eg `Watch Apple TV`.

## [0.1.0] - 2026-12-28

The first version. Orac is one remote control for the whole house, on a phone, a tablet and a computer:

- One push on an activity, eg `Watch TV`, turns on everything that it needs. Orac runs TVs, players and speakers, also those behind a Harmony Hub.
- Apple TV, Roku and what is behind a Harmony Hub have a whole remote. Android TV, Google TV, Fire TV, Xbox, a TV with Roku inside, and TVs from LG, Panasonic, Philips, Samsung and Sony have one too, but nobody has tried it at a real device yet. The same is true for an old Apple TV, from the first to the third one. It takes no On, no Off and no volume.
- Every other TV and player has On, Off and the volume. A speaker has its volume and Mute, and a receiver has On and Off too. Each of them also has Play, Pause and Skip, as far as it takes them. Nobody has tried a receiver or these three keys at a real device yet.
- The lights and the plugs of each room are there too. With one line in its file, a freezer goes off only after a question, and an electric blanket goes off by itself after a time.
- A new light, plug, TV, player or speaker comes into Orac by itself. Orac asks an administrator where it is, and what is in a plug or behind a switch.
- An administrator of Home Assistant changes a name, a key or a panel on the page `Files`, and makes a group or an activity there.
- An activity can also turn lamps, plugs and groups on or off, and it can turn whole rooms off. One for the whole house, eg `Good Night`, stands on the page `Rooms`.
- Each phone and tablet can have the rooms in an order of its own, and hide some of them. A long push on the name of a room brings a list of them.
- Orac does what you write or say, and it answers questions, eg about the weather. For what it does not know, it searches the web. It also uses the shopping list of Home Assistant. It sets timers by voice, and alarms that ring on a voice device. The AI behind it is Claude, from Anthropic. For that, you need a key of your own. The part for the voice is new. It works with Home Assistant's app on an iPhone. With a voice device, the TV in that room is silent while you speak, but nobody has tried Orac with such a device yet. If you also choose Orac as the speech-to-text of your voice assistant, it hears by itself when you have finished, and its answer comes sooner. Nobody has tried a timer or an alarm at a real device yet.
- The app for the iPhone and the iPad shows the cameras of your Home Assistant, on a phone that an administrator has trusted, and after a look at your face. We have tried it with only one kind of camera so far.

Orac runs no heating, no blinds and no fans yet.
