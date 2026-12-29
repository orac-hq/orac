# Changelog

## [0.1.4] - unreleased

- When you speak to Orac, it no longer says that an alarm rings again when none is set.
- After you cancel all alarms, "Leave me alone" lets no alarm in another room ring again.
- When Home Assistant cannot turn on a TV, Orac says so, eg "Home Assistant cannot turn on Samsung TV." Before, it said that the TV or its room was not answering.
- `Settings` has the page `Info`, with the version of Orac and its commit.
- What you push on a page is now called a button in each message.
- The help and all guides are shorter, and their words are simpler.

## [0.1.3] - 2026-12-29

- Orac never tells Claude the name of a room or a thing that you have hidden with `show: no`. Before, it could, eg when a button of a hidden player did not work.
- When you speak to Orac on your phone, it asks before it turns on something that more than one room has, eg "Watch TV in Living Room?" Say the room, and it asks nothing. Before, it could start a TV in a room that you did not mean.
- "I want to watch normal TV" also works when the TV is on already. Before, nothing happened then.
- After "Watch the Samsung TV", the page shows the remote of that TV, even while an Apple TV is on in the room.
- "Turn the TV off" gets "Samsung TV off." when that TV is off already. Before, it was "No answer from Samsung TV."
- When Orac cannot send a push, eg because nothing in the room answers, it does not ask you first. It says at once what does not answer.
- When Orac has done nothing of what you asked for, it says "Orac could not do that.", and then "Try again" is enough.
- When no answer comes after a search of the web, Orac still knows what else it did for that message, eg that milk is on your shopping list. So "Take it off again" works.
- After "Stop the alarm." and "Cancel all alarms.", words like "Make it quiet here." bring no alarm back.
- Orac also takes an alarm away for "Kill the alarm for seven, and wake me at nine", and for other words like these.
- A page comes back as soon as Orac is there again, eg after an update. Before, that could take up to a minute in Firefox. On an iPad with iPadOS 15, Orac now also comes back by itself after an error.
- While you hold an arrow of a remote, it goes on for ten seconds. Before, it was four, and a long list needed a second push.
- When you ask for a new timer through Siri, Orac says at once that Siri itself can set one. Before, it was "This device cannot take a timer."
- Through Siri, Orac sometimes said "Orac could not answer that." although it had the answer. Now you hear the answer.
- When a line in the file of an activity has a typo, the page `Files` says only that. It asks for no other change any more.
- Before you delete the file of a room, Orac tells you if it will make a new one.
- A TV from Sony or Philips with Android inside is in its room only once. This is also so when Home Assistant has it twice, through `Android TV Remote` and through the integration of its maker.

## [0.1.2] - 2026-12-28

- When you say "Pause the Apple TV", Orac pauses it. Before, it could turn off the whole room, or start the activity again.
- In a room with an Apple TV or another player, a TV now has its own activity too, eg `Watch Samsung TV`. For this, Home Assistant must be able to turn the TV on. A Samsung or an LG TV needs an automation for that. Orac's help in Home Assistant has the steps.
- When a new device has only the name of its room, the card says what it is, eg `Speaker`.
- A room with nothing in it says "Garage has no devices yet."
- `Reconnecting…` comes only when the connection is lost for more than a moment.
- On a phone, a name like `Samsung TV` stands on one line again at the top of its page.
- Orac talks to Home Assistant through a new version of a package, because the old one had a security problem.

## [0.1.1] - 2026-12-28

- One push on the name of a room opens the list of your rooms, so you can go straight from one room to another. The arrow before the name goes back.
- On an upright iPad, a tile that is on shows its whole name, eg `Watch Apple TV`.

## [0.1.0] - 2026-12-28

The first version. Orac is one remote control for the whole house, on a phone, a tablet, and a computer:

- One push on an activity, eg `Watch TV`, turns on everything that it needs. Orac controls TVs, players, and speakers, including those on a Harmony Hub.
- Apple TV, Roku, and the devices on a Harmony Hub have a full remote. Android TV, Google TV, Fire TV, Xbox, a TV with Roku inside, and TVs from LG, Panasonic, Philips, Samsung, and Sony have one too, but nobody has tried it with a real device yet. The same is true for an old Apple TV, from the first to the third one. It has no On, Off, or volume.
- Every other TV and player has On, Off, and the volume. A speaker has its volume and Mute, and a receiver has On and Off too. Each of them also has Play, Pause, and Skip, if it takes them. Nobody has tried a receiver or these three buttons with a real device yet.
- The lights and the plugs of each room are there too. With one line in its file, a freezer goes off only after a question, and an electric blanket goes off by itself after a time.
- A new light, plug, TV, player, or speaker comes into Orac by itself. Orac asks an administrator where it is, and what is in a plug or behind a switch.
- An administrator of Home Assistant changes a name, a button, or a panel on the page `Files`, and makes a group or an activity there.
- An activity can also turn lamps, plugs, and groups on or off, and it can turn whole rooms off. One for the whole house, eg `Good Night`, stands on the page `Rooms`.
- Each phone and tablet can have the rooms in an order of its own, and hide some of them. A long push on the name of a room brings a list of them.
- Orac does what you write, and it answers questions, eg about the weather. For what it does not know, it searches the web. It also uses the shopping list of Home Assistant. The AI behind it is Claude, from Anthropic. For that, you need a key of your own.
- You can also speak to Orac, with Home Assistant's app on an iPhone. Orac sets timers by voice, and alarms that ring on a voice device. While you speak to a voice device, the TV in that room is silent. If you also choose Orac as the speech-to-text of your voice assistant, it hears by itself when you have finished, and its answer comes sooner. Nobody has tried a voice device, a timer, or an alarm yet.
- The app for the iPhone and the iPad shows the cameras of your Home Assistant, after an administrator has trusted the phone. Each time, the phone asks for Face ID, Touch ID, or its passcode. So far, only one kind of camera has been tested.

Orac does not control heating, blinds, or fans yet.
