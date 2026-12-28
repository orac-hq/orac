# Changelog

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
