# The files of a house

Orac reads your house from small text files, one for each device and one for each activity. It writes the files of your devices itself, from what Home Assistant has. You change one when you want something else than what you see, eg another name. This page has every line, every word and every type that they can have. If you have never changed one, begin with [your first device](first-device.md).

You can change them on [Orac's page `Files`](#the-page-files), or with any text editor. What you save on that page counts at once. From an editor, Orac takes a new file or a changed one about 2 seconds after you save it. An open page follows by itself.

## What Orac does with them today

Orac reads all these files, and it says what is wrong in one. It runs the lights, the plugs and groups of these, the TVs, the players and the speakers, and the activities of each room and of the whole house. Its app also shows the cameras.

## The page `Files`

Push the cog on the page `Rooms`, and then `Files`. In the made-up house, everybody can do that. In your own house, only an administrator of Home Assistant can. With Home Assistant OS, use Orac's page in the sidebar. With Docker, open `/files` at Orac's address, and sign in there.

Each thing has a tile, by its room. Push it, change the text of its file, and push `Save`. A push on the name of a room opens the page of the room. If the room has a panel or a `.room` file of its own, that page has its text.

You see what the text makes, eg the remote of a TV. On a larger screen, it is beside the text. On a phone, it is below the text when the keyboard is away and there is room for it. You cannot push its keys. A message about a wrong line comes before you save, too.

- **A mistake** is at the top of the page. Push it, and its file opens at that line. The cog has a red mark until no file has a mistake any more.
- **`Fix it`** comes with a message when Orac knows the right line. It writes that line into the text, and you push `Save`.
- **A darker tile** is a thing that no other page shows. Open it, and push `Show it` and then `Save`. If it has no `Show it`, look at the page of its room: a whole room can be hidden too. If that page has none either, a line is wrong or missing, or Orac does not use the thing yet, eg a blind.
- **`Delete`** takes the file away. If the thing has an area in Home Assistant, Orac then makes a new file, and you can start again.
- **`Where is Reading Lamp?`** is at the end of the page when the file and Home Assistant have that lamp in two rooms. Push the right room, and both have it there.

You can also make a new file there. It starts with a text that works, so you change only what you want:

- **A group:** push the name of a room, and then `New group`. For things in several rooms, push the name of the house, eg `Home`.
- **An activity:** push the name of a room, and then `New activity`. For [the whole house](#an-activity-for-the-whole-house), push the name of the house.
- **A panel:** push a thing or the name of a room, and then `Change the panel`. For a device, Orac asks if you mean `This one`, or eg `Every light`. The panel of every light is a file with a tile of its own, below `Types` at the end of the page.
- **A camera:** push `New camera` below the name of its room. The text and the name are there already. If the camera has no area in Home Assistant, push the name of the room first, and then `New camera`.

A group, an activity and a camera need a name, and the name of the file comes from that. Orac writes the file when you push `Save`. A key is there only when there is something for it, eg `New activity` in a room with a TV or a player. Every other new file goes into the folder, eg a type of your own.

## Where they are

With nothing set, Orac runs the made-up house. Its files are in [`priv/made-up-house`](../priv/made-up-house), and they are a good start. Change one while Orac runs, and look at the page.

For your own house, the log names the folder at each start. Orac makes it with the first file that it writes. On a Mac, Finder hides a part of the path. So copy the path, push `Command`, `Shift` and `G` in Finder, and paste it there. To take another folder, start Orac with `ORAC_CONFIG=<folder>`.

- **In Home Assistant OS,** its app `Samba share` lets your computer open the folder. It is the one in `app_configs` whose name ends in `_orac`.
- **With Docker,** it is the folder `orac/config`, in the folder with the configuration of Home Assistant. The log calls it `/data/config`.

This page calls that folder `config`. The files of your house are in its folder `home`.

## The folders

```text
config/                       what Orac reads
  home/                       one house
    home.location             the name of the house
    home.orac                 the top of the page Rooms, and the order of the rooms
    activities/               the activities for the whole house
      good-night.activity
    anywhere/                 what belongs to the house and to no one room
      blankets.device         a group of things in several rooms
    living-room/              a room
      living-room.room        when the area has another name, or the room is empty
      living-room.orac        the panel of the room
      lamp.device             a device
      lamp.orac               a panel of its own
      activities/             the activities of this room
        watch-tv.activity
        watch-tv.orac         a panel of its own
  meta/                       what belongs to no house
    types/                    types of your own, and their panels
```

A lamp needs only its `.device` file.

Orac keeps three names of folders for itself. No room can be called `activities` or `anywhere`, and no house can be called `meta`. A file in the wrong folder does not count, and a message says where it goes.

The path of a file is its id, eg `home/living-room/lamp`. The folders `activities` and `anywhere` are not a part of it, so the id of `home/anywhere/blankets.device` is `home/blankets`. A line can name a thing with these two folders or without them. Capitals and spaces make no difference.

## What Orac writes itself

Orac writes a file for each light, plug, switch, TV, player and speaker that has an area in Home Assistant. For one with no area, it first asks an administrator where it is. This is the file of a lamp:

```yaml
type: light
entity: light.living_room_lamp
```

- **The folder** is the one of its area, eg `living-room`. Each area gets a folder, also one with nothing in it.
- **The name** is the one in Home Assistant, without the room in front. So `Living Room Lamp` gets the file `lamp.device`, and a second one gets `lamp-2.device`. `Living Room Lights` keeps all of its name, because each room has a group `Lights` from Orac.
- **The type** comes from Home Assistant too, eg `apple-tv`. For a plug or a switch, Orac asks an administrator, and writes [the answer](#a-plug-or-a-switch) into the file. For all plugs of one make, [a type of your own](#all-plugs-of-one-make) can say it, and then nobody is asked.
- **What you hide** with the answer `Hide it` has its file in the folder `anywhere`, with the line `show: no`. Push `Delete` on the page of that file, and Orac asks about the thing again.

A scene and a script get no file. Neither does a thing that is hidden or disabled in Home Assistant.

These get none either, but you can write one:

- a switch that is only a setting of another device, eg `Do not disturb` of an Echo
- a switch of a program, eg of AdGuard Home, or `Permit join` of Zigbee2MQTT
- the speaker of a voice device, eg of a Home Assistant Voice Preview Edition, because `louder` is for your TV or your other speakers
- a PlayStation, because Home Assistant can send it no key
- a service with no area, eg one that plays music
- [a camera](#a-camera)

A Harmony Hub gets none either. You write the files of its devices and of its activities yourself, with the lines `hub` and `hub name`. [A house with a Harmony Hub](harmony-hub.md) shows how.

Orac writes only when it has a Home Assistant. Without one, eg in the made-up house, the files stay as they are.

Orac follows each later change in Home Assistant, and these rules hold:

- **Your files stay yours.** Orac changes and deletes only files that it wrote, and that nobody has changed since. It can move a file of yours, as the next rule says.
- **A thing with another area moves.** Its file and its `.orac` file go to the new room. A file that you have put into some other room stays there, and the page `Files` asks which room is right.
- **A file that you delete comes back,** as long as the thing has its area. To hide the thing, write `show: no` into its file.
- **An area with another name keeps its folder.** Orac writes the new name into the file of the room, eg `area: Studio`.

Orac deletes a file that it wrote, and that nobody has changed, in these cases only:

- You remove, hide or disable the thing in Home Assistant.
- You remove its area there. The `.room` file of that room goes too.
- You name the thing in a file of your own in the same room, eg in one file for all bulbs of a chandelier.
- You give the area another folder, with a `.room` file of your own in it. The old `.room` file then goes.
- Home Assistant has the thing twice, and the one that can do more has a file too. The file stays when you have hidden that one, or when a line of yours needs it.

A thing that is only missing for a while keeps its file.

Orac waits until you are ready: after your last change in the folder, 10 seconds pass before it does something by itself. While it cannot read one of your files, it writes nothing. If it may not write into the folder, your house works all the same.

## How a line looks

- A line is a word, a colon, a space and a value: `type: light`.
- Some words have lines of their own below them. These start further in.
- A list has a dash and a space before each value.
- A line that starts with `#` is a note.
- Every value is text, also `on`, `Off` and `2`.

All of this is YAML, so other programs can read it too. A panel (`.orac`) is the one kind of file that is not YAML.

## A device: `.device`

<!-- from the code: lines of a device -->

| Line        | What you write                       | What it says                                                                                                                          |
| ----------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------- |
| `type`      | a word or a name                     | What the thing is for a person.                                                                                                       |
| `entity`    | an entity ID, or several with commas | The thing in Home Assistant. A chandelier with five bulbs names all five, with commas.                                                |
| `hub`       | the entity ID of a hub               | The hub that reaches the thing. Beside an `entity`, the hub gets On, Off and Power, and each other key only if the first way fails.   |
| `hub name`  | a word or a name                     | The hub's name for the thing.                                                                                                         |
| `name`      | a word or a name                     | Another name than the one in Home Assistant.                                                                                          |
| `rename`    | lines below it, eg `HDMI 1: TV Box`  | The name that a person uses for a key or an input. The old name still works in the files.                                             |
| `without`   | one word, or several with commas     | What to leave out.                                                                                                                    |
| `keys`      | lines below it, eg `HDMI 1: TV Box`  | Keys to add: first the word on the page, then the command that the device knows. Beside a `hub`, it is a command of the hub.          |
| `inputs`    | lines below it, eg `HDMI 1: TV Box`  | Inputs to add, in the same way.                                                                                                       |
| `sound`     | a word or a name                     | The device that its sound comes from. The volume keys go there, and they ask first when its own file says so.                         |
| `input`     | a word or a name                     | For a player: the input of the TV that it is plugged into.                                                                            |
| `ask`       | one word, or several with commas     | The keys that ask first, for a hand, for Claude and for a voice, eg `Off` for a freezer. With `no`, a plug goes off with no question. |
| `all`       | a word or a name                     | For a group: everything of one type.                                                                                                  |
| `devices`   | one word, or several with commas     | For a group: its devices by name.                                                                                                     |
| `off after` | a number with `minutes` or `hours`   | How long the thing may stay on, eg `2 hours` or `90 minutes`.                                                                         |
| `show`      | `yes` or `no`                        | With `no`, the thing is only on the page Files, and Claude does not see it.                                                           |
| `seen by`   | a word or a name                     | For a TV that is hard to wake: the speaker that shows if the TV is on.                                                                |
| `wakes by`  | a word or a name                     | The key that wakes the thing, if its On does not. For a TV with `seen by`, it is the last way to turn it on.                          |

<!-- end -->

A device needs `type` and `entity`, or `type`, `hub` and `hub name`. A plug or a switch can go without `type` until somebody has said [what it is](#a-plug-or-a-switch). A group needs `all` or `devices`.

`config/home/tv-room/samsung-tv.device`:

```yaml
type: tv
hub: remote.living_room
hub name: Living Room TV
sound: sonos
seen by: sonos
wakes by: Power
rename:
  HDMI 1: TV Box
  HDMI 2: Apple TV
  HDMI 3: Steam
without: HDMI 4, Record
keys:
  Prime Video: Amazon
inputs:
  Record Player: Aux
```

### A plug or a switch

Only a person knows what a plug or a switch turns on. So Orac asks an administrator, and writes the answer into the file:

| Answer                      | What stands in the file       | What it means                                               |
| --------------------------- | ----------------------------- | ----------------------------------------------------------- |
| `A lamp`                    | `type: light`                 | It goes on and off with the lights of its room.             |
| `It gets hot`               | `type: heater`                | It goes off by itself after 2 hours.                        |
| `It stays on`               | `type: switch` and `ask: Off` | Orac asks before it goes off.                               |
| `It opens a door or a gate` | `show: no`                    | It is only on the page `Files`, and Claude does not see it. |
| `Something else`            | `type: switch`                | One push turns it on or off.                                |

Before the answer, its file has no `type`. Then a switch does nothing, because it can open a door or a gate, and its tile says `What is it?`. What Home Assistant calls an outlet works at once, and Orac asks before its Off, because it can be a freezer. To see what Home Assistant calls it, open the settings of the plug there, and look at `Show as`.

You can also write these lines yourself, and Orac then asks nothing.

### A thing that must stay on

Orac asks before it turns off a plug whose file has no `type`. If the file of your freezer has one, write `ask: Off` too. Then a push does not turn it off at once, and neither does a message in the chat. A card asks `Turn off Freezer?` first, and a voice assistant asks it aloud. The freezer stays on until somebody says yes. With no answer, the card goes after one minute. To see it, push `Freezer` on the page `Devices` of the kitchen in the made-up house.

A push on a group with the freezer in it leaves the freezer alone. The question comes only when a push does something, so nobody has to answer for a freezer that is off already.

`ask` can also name another key, eg `ask: On` for a kettle, or `ask: Record` for a TV box. The card then says `Turn on Kettle?` or `TV Box: Record?`. With `ask: On, Off`, both ask. With `ask: On`, a light asks before `Brighter` and each colour too, when that key turns it on. The card comes for these two as well:

- **The `Off` of a room,** when it turns off a thing with `ask: Off`.
- **An activity,** when one of its steps is such a key. Orac does not see the steps that are in a hub, so it does not ask for those.

In the chat, Orac also asks before each key that can turn a TV, a player or a speaker off, and that needs no line. By voice, such a key goes out at once. A key of your own is such a key when its command has the word `power`, `off`, `standby`, `sleep` or `suspend` in it. A light, a plug with a `type` and a group go off at once, unless their file has `ask: Off`.

By voice, a thing with `type: switch` goes off at once only when you name it, eg "Turn the router off". After "Turn everything off", Orac turns the lamps off first. Then it asks for all such things together, eg "Turn off Aquarium and Router in Loft?" The same counts for a group with one of them in it. If a thing needs no question, eg a fan, write `ask: no` into its file.

### A thing that gets hot

Write `off after: 90 minutes` for an electric blanket, or `off after: 1 hour` for a fan heater. Orac turns it off when it has been on for so long, whoever turned it on. Its tile on the page `Devices` says until when it is on. With no such line, a thing with `type: blanket` or `type: heater` goes off after 2 hours. In the file of a group, the line counts for each thing in it, apart from one that asks before it goes off. With two times, the shorter one counts.

- Only an off ends the time. It goes on while the plug is away from the Wi-Fi, and while Home Assistant or Orac starts again.
- If somebody turns the thing off and on again while Orac does not hear it, the thing goes off too early.
- Orac sends one Off. If the thing stays on, its tile shows that. Orac tries again only after the plug, Home Assistant or Orac itself was away.
- Orac cannot turn anything off while it does not run, or while Home Assistant does not answer. It does so as soon as both are back.

So do not leave a heater alone because it has this line. It helps when you forget one. It protects nobody. And read the manual of a heater first: it can forbid a timer or a smart plug.

Somebody has to be there when a message or a voice turns on such a thing, because Claude can be wrong. With `ask: On`, Orac asks first each time, eg `Turn on Fan Heater?`. A group then never turns the thing on, but its Off turns it off. Without that line, a group turns the thing on too.

### Several things with one push

A group turns several things on or off with one push. On the page `Files`, push the name of their room, and then `New group`. The text names the lamps and the plugs of the room, but nothing that asks before it goes on or off, eg a freezer, and nothing that goes off after a time, eg a blanket. Give the group a name, and take out what you do not want. A group with the name `Evening Lights` is then the file `config/home/living-room/evening-lights.device`:

```yaml
type: group
devices: reading-lamp, christmas-tree
```

`devices` has the name of each file, without `.device`. The group stands with the devices of the living room, and its name is `Evening Lights`, as in the name of its own file. For another one, write `name`. While one of its things is on, a push turns all of them off. If not, it turns all of them on. A thing with `ask: Off` stays on, and one with `ask: On` does not come on. In the same way, a lamp with `ask: Red` keeps its colour when the group turns red.

With `all: light` in place of `devices`, a group has each light of its room, also one that comes later. You need no such file for a room, because Orac makes that group by itself. Its name is `Lights`.

For things in several rooms, push the name of the house in place of the room. That group is in the folder `anywhere`, beside the rooms, and it names the folder of each thing too. This one is `config/home/anywhere/downstairs-lights.device`:

```yaml
type: group
devices: living-room/ceiling, kitchen/worktop
```

It stands at the top of the page `Rooms`. If your house has the file `home.orac`, the group can be on no page at first. Its page says so then: push `Show it` there, and then `Save`.

### A camera

The file of a camera has its entity ID, which begins with `camera.` in Home Assistant. To find it, sign in there as an administrator, open `Settings`, `Tools` and `States`, and write `camera.` into `Filter entities`.

`config/home/porch/front-door.device`:

```yaml
type: camera
entity: camera.front_door
```

Only Orac's app shows the picture, and only on a phone that this house trusts. In a browser, the tile of the camera says `Only in the iPhone app`, and nobody can push it. Claude, Siri and a voice device do not know that it is there.

One camera can have several entities in Home Assistant, eg one for a sharp picture and one for a small one. Write a file only for the one that you want to see. After `New camera`, the text names one of them, usually the sharp one, and the others stand below it behind a `#`. To see another one, write that one into the line `entity`. One that is disabled in Home Assistant does not stand there.

Orac writes no such file by itself. So when you delete it, the camera is no longer in Orac.

## An activity: `.activity`

<!-- from the code: lines of an activity -->

| Line         | What you write                 | What it says                                                                                                                                                                          |
| ------------ | ------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `name`       | a word or a name               | Its name on the page.                                                                                                                                                                 |
| `hub`        | the entity ID of a hub         | The hub that knows the steps of this activity.                                                                                                                                        |
| `hub name`   | a word or a name               | The hub's name for the activity.                                                                                                                                                      |
| `remote`     | a word or a name               | The device that gets the keys of the remote.                                                                                                                                          |
| `input`      | a word or a name               | With a hub: the input of the TV that this activity needs. It counts before the `input` of the player. Orac sends it to a TV that missed the hub, if the file of the TV has `seen by`. |
| `start`      | a list below it, eg `- tv: On` | The steps that start it, in their order. Each is a device and a key of it. A light, a plug and a group have `On` and `Off`, and a room has `Off`.                                     |
| `stop`       | a list below it, eg `- tv: On` | The steps that end it, in the same way, but with no room there.                                                                                                                       |
| `before off` | a word or a name               | The key that goes out some seconds before the hub turns this activity off.                                                                                                            |

<!-- end -->

With a hub, the hub knows the steps, and the `Off` of the room is the one of the hub. So the file needs `start` and `stop` only for what the hub does not reach, eg [a lamp](#lamps-plugs-and-rooms-in-an-activity). In such a room, an activity with no hub has no `stop`.

`config/home/tv-room/activities/watch-apple-tv.activity`:

```yaml
name: Movies
hub: remote.living_room
hub name: Watch Apple TV
remote: apple-tv
before off: Home
```

With no hub, the steps are in the file. `New activity` on the page `Files` starts with the ones for the TV and the first player of that room. A step is a device, by the name of its file, and a key of it. No step can change the volume of a speaker.

`config/home/kitchen/activities/watch-apple-tv.activity`:

```yaml
remote: apple-tv
start:
  - apple-tv: On
  - samsung-tv: On
  - samsung-tv: HDMI
stop:
  - samsung-tv: Off
  - apple-tv: Off
```

With no line `name` and no `hub name`, an activity has the name of its file, eg `Film Night` for `film-night.activity`. Its volume keys follow the line `sound` of the TV, also while a player has the other keys.

A player with an entity of its own and no line `hub` needs no file for this, because Orac makes the activity by itself. A TV brings one too, eg `Watch TV`, in a room with no player and no hub. Beside a player, it does so when Orac has arrows and OK for the TV, and Home Assistant can turn it on. [The help of the app](../packaging/app/DOCS.md#help) says which TVs need an automation for that. A Philips TV brings none beside a player. A file with the same name takes the place of such an activity, eg `watch-apple-tv.activity` for the player in `apple-tv.device`.

For a push that goes straight to live TV, write an activity yourself. Push `New activity`, give it the name `Watch TV`, and write this. `samsung-tv` is the name of the TV's file here. An LG TV has the key `TV` too. Beside a player, Orac then makes none of its own for this TV.

```yaml
remote: samsung-tv
start:
  - samsung-tv: On
  - samsung-tv: TV
```

For music, `remote` can also name a speaker of Home Assistant, eg `remote: sonos`. The page `Remote` then has its volume, Play, Pause, Stop and Skip. With no hub, such an activity also needs a step that turns on a TV, a player or a receiver, eg `- tv: On`.

With a receiver, the volume keys belong to it. Write `sound: receiver` into the file of the TV, with the name of its file. If the TV does not turn the receiver on and off by itself, an activity can do that:

```yaml
remote: samsung-tv
start:
  - receiver: On
  - samsung-tv: On
  - samsung-tv: TV
stop:
  - samsung-tv: Off
  - receiver: Off
```

Some receivers wake only when a line in their own settings allows it. Home Assistant names `Auto-Standby` for [Marantz](https://www.home-assistant.io/integrations/denonavr/) and `Network Standby` for [Onkyo](https://www.home-assistant.io/integrations/onkyo/).

Orac also makes the `Off` of the room, when a TV, a player or the receiver of an activity there can go off. A Roku box is awake while it has power, so a room with only a Roku has no `Off`.

### Lamps, plugs and rooms in an activity

An activity can also turn a light, a plug or a group on or off. In the made-up house, `Breakfast` turns on a lamp and the coffee machine too. With a line `remote`, and with only such steps below `start`, Orac starts the player and its TV by itself.

`config/home/kitchen/activities/breakfast.activity`:

```yaml
# Orac knows how to start the Apple TV and its TV. So only the rest stands here.
remote: apple-tv
start:
  - worktop: On
  - coffee-machine: On
```

The `Off` of the room leaves both on. To turn them off too, write `stop`, and below it `- worktop: Off` and `- coffee-machine: Off`.

For a thing in another room, write the folder of that room too, eg `- living-room/reading-lamp: Off`. If two steps are for the same lamp, the last one counts. So with `- living-room/lights: Off` and then `- living-room/reading-lamp: On`, only that lamp is on.

A room can go off too, eg `- kitchen: Off` below `start`. That does the same as the `Off` of the kitchen, so it is for the TV and the players there. The plugs stay as they are. The lights need one more step: `- kitchen/lights: Off`. A room with no `Off` needs only that one.

With a hub, write such a step for what the hub does not reach, eg a lamp. The hub does the rest.

### An activity for the whole house

On the page `Files`, push the name of the house, and then `New activity`. The text turns off each room and its lights, so take out what you do not want. The made-up house has this one.

`config/home/activities/good-night.activity`:

```yaml
# The Off of a room is for what plays there, so its lights have a line of their own.
start:
  - living-room: Off
  - living-room/lights: Off
  - kitchen: Off
  - kitchen/lights: Off
  - kitchen/coffee-machine: Off
  - outside-lights: Off
```

Its tile stands at the top of the page `Rooms`, and one push does all of it. If your house has the file `home.orac`, the tile can be on no page at first. The page of the activity says so then: push `Show it` there, and then `Save`.

Your push goes out at once. Orac asks first only when one of its steps asks by itself, eg the `Off` of a freezer. In the chat and by voice, Orac asks before each activity that turns a whole room off, eg `Turn off Living Room and Kitchen?`.

These steps start no TV, no player and no speaker. In such an activity, the rest goes on if a thing does not answer, and the tile has a tick while everything is as the steps say.

## A room: `.room`

<!-- from the code: lines of a room -->

| Line   | What you write   | What it says                                                                                 |
| ------ | ---------------- | -------------------------------------------------------------------------------------------- |
| `area` | a word or a name | The area in Home Assistant, if the folder has another name.                                  |
| `name` | a word or a name | Another name than the one in Home Assistant.                                                 |
| `show` | `yes` or `no`    | With `no`, the room and its things are only on the page Files, and Claude does not see them. |

<!-- end -->

For one phone or tablet only, you need no file. Push the cog on the page `Rooms` there. Turn a room off to hide it, or drag it by its three lines to another place. Claude still sees each room.

## A house: `.location`

<!-- from the code: lines of a house -->

| Line   | What you write   | What it says           |
| ------ | ---------------- | ---------------------- |
| `name` | a word or a name | The name of the house. |

<!-- end -->

`config/home/home.location`:

```yaml
name: Our House
```

## A panel: `.orac`

A panel says what stands on a page, and in which row. A device, a type, an activity, a room and the house can each have one. Without a file, Orac takes a standard one, and `Change the panel` on the page `Files` starts with that.

A line is a row, and a comma puts two things beside each other. On the page of a device, a first row with only keys stands beside the name, if a block comes below it. Each word is one that a person sees, or the name of a file. If both fit, the name of the file counts. So `Lights` is always the tile for all lights of the room, also when a lamp has that name.

- **A key** goes by the word on it, eg `On` or `HDMI 1`.
- **A block** is several keys that belong together, eg `Remote`.
- **In the panel of a room**, a device or an activity goes by its name, eg `Reading Lamp`. The first line is the row of the room on the page `Rooms`. There, what goes on and off stands beside the name of the room, eg a plug, and `Lights` is always the last of these. The row has only what this line names, so write `Lights` too if you want it there. The other lines are the page `Devices` of the room, which also has the devices of the first line. It begins with the lights, then comes each group with its things, and then the rest in the order of the lines. What does not answer comes last. The remote of the room has the activities of all lines.
- **In `home.orac`**, the first line has what is for the whole house, eg an activity or a group. Below it, the names of the rooms give their order, as in [the one of the made-up house](../priv/made-up-house/home/home.orac). Write the name that you see on the page, or the name of the folder. The other rooms come after them, by name. A room with nothing in it always comes last. A phone or tablet on which somebody has dragged the rooms keeps its own order, until they stand as in this file again.
- **`...`** is everything that no line names. Without it, the panel of a room shows only what it names, and a new device is on no page. The log names each such device, and its tile on the page `Files` is darker. In `home.orac`, `...` is for the activities and the groups, because the rooms are there in any case. If the first line names one of them and there is no `...`, the others are on no page.
- **`[PlayStation](HDMI 2)`** gives a key or a device a word of your own.
- **A word that Orac does not know** is a dim key in its place. What the device does not have is not there, eg `Colours` for a lamp with no colours.
- **A line that starts with `#`** is a note here too.

These are the blocks:

<!-- from the code: blocks of a panel -->

`Remote`, `Volume`, `Brightness`, `Speed`, `Temperature`, `Position`, `Colours`, `Inputs`

<!-- end -->

`config/home/tv-room/samsung-tv.orac`:

```text
# Samsung TV
On, Off, HDMI 1, [PlayStation](HDMI 2)
Remote
```

`config/home/tv-room/tv-room.orac`:

```text
Watch TV, Watch Apple TV, Off, Lights
Christmas Tree
...
```

## The types

A type says what a kind of device can do. These come with Orac. Each name opens the file of the type, with its keys and their commands.

<!-- from the code: types -->

| Type                                                    | What it is                                                                           | Builds on | Can do                                            | Integration                                                                                                                                                                                    |
| ------------------------------------------------------- | ------------------------------------------------------------------------------------ | --------- | ------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`camera`](../priv/types/camera.device)                 | A camera whose picture only Orac's app shows, on a phone that the house trusts.      |           | picture                                           |                                                                                                                                                                                                |
| [`group`](../priv/types/group.device)                   | Several things that one push turns on or off.                                        |           | power, brightness, warmth, colour, volume, mute   |                                                                                                                                                                                                |
| [`harmony`](../priv/types/harmony.device)               | A Harmony Hub.                                                                       |           | power, keys, channels, inputs, volume, mute       | `harmony`                                                                                                                                                                                      |
| [`light`](../priv/types/light.device)                   | A lamp, also one in a smart plug.                                                    |           | power, brightness, warmth, colour                 |                                                                                                                                                                                                |
| [`player`](../priv/types/player.device)                 | Something that plays on a TV, eg an Apple TV or a Roku.                              |           | power, keys, play, volume                         |                                                                                                                                                                                                |
| [`android-box`](../priv/types/android-box.device)       | A box or a stick with Android TV or Google TV on it (not tried yet).                 | `player`  | power, keys, play, volume                         |                                                                                                                                                                                                |
| [`apple-tv`](../priv/types/apple-tv.device)             | An Apple TV.                                                                         | `player`  | power, keys, play, volume                         | `apple_tv`                                                                                                                                                                                     |
| [`fire-tv`](../priv/types/fire-tv.device)               | A Fire TV (not tried yet).                                                           | `player`  | power, keys, play, volume                         | `androidtv`                                                                                                                                                                                    |
| [`old-apple-tv`](../priv/types/old-apple-tv.device)     | An old Apple TV, from the first to the third one (not tried yet).                    | `player`  | keys, play                                        |                                                                                                                                                                                                |
| [`roku`](../priv/types/roku.device)                     | A Roku box or stick.                                                                 | `player`  | keys, play                                        | `roku`                                                                                                                                                                                         |
| [`tv-box`](../priv/types/tv-box.device)                 | A box with channels, eg from a cable company.                                        | `player`  | power, keys, play, volume, channels               |                                                                                                                                                                                                |
| [`xbox`](../priv/types/xbox.device)                     | An Xbox (not tried yet).                                                             | `player`  | power, keys, play                                 | `xbox`                                                                                                                                                                                         |
| [`speaker`](../priv/types/speaker.device)               | A speaker or a soundbar.                                                             |           | play, volume, mute                                | `spotify`, `fully_kiosk`, `heos`, `mpd`, `volumio`, `roon`, `devialet`                                                                                                                         |
| [`receiver`](../priv/types/receiver.device)             | A receiver, a radio or another thing for sound that goes on and off (not tried yet). | `speaker` | play, volume, mute, power                         | `denonavr`, `onkyo`, `yamaha`, `yamaha_musiccast`, `frontier_silicon`, `soundtouch`, `songpal`, `squeezebox`, `lg_soundbar`, `openhome`, `cambridge_audio`, `pioneer`, `anthemav`, `arcam_fmj` |
| [`switch`](../priv/types/switch.device)                 | A smart plug or a switch with something in it that needs no care.                    |           | power                                             |                                                                                                                                                                                                |
| [`heater`](../priv/types/heater.device)                 | Something that gets hot, in a smart plug.                                            | `switch`  | power                                             |                                                                                                                                                                                                |
| [`blanket`](../priv/types/blanket.device)               | An electric blanket.                                                                 | `heater`  | power                                             |                                                                                                                                                                                                |
| [`tv`](../priv/types/tv.device)                         | A TV of any make.                                                                    |           | power, keys, channels, inputs, play, volume, mute |                                                                                                                                                                                                |
| [`android-tv`](../priv/types/android-tv.device)         | A TV with Android TV or Google TV inside (not tried yet).                            | `tv`      | power, keys, channels, inputs, play, volume, mute | `androidtv_remote`                                                                                                                                                                             |
| [`lg-tv`](../priv/types/lg-tv.device)                   | An LG TV with webOS (not tried yet).                                                 | `tv`      | power, keys, channels, inputs, play, volume, mute | `webostv`                                                                                                                                                                                      |
| [`old-samsung-tv`](../priv/types/old-samsung-tv.device) | An old Samsung TV, eg one from 2011.                                                 | `tv`      | power, keys, channels, inputs, play, volume, mute |                                                                                                                                                                                                |
| [`panasonic-tv`](../priv/types/panasonic-tv.device)     | A Panasonic TV (not tried yet).                                                      | `tv`      | power, keys, channels, inputs, play, volume, mute | `panasonic_viera`                                                                                                                                                                              |
| [`philips-tv`](../priv/types/philips-tv.device)         | A Philips TV (not tried yet).                                                        | `tv`      | power, keys, channels, inputs, play, volume, mute | `philips_js`                                                                                                                                                                                   |
| [`roku-tv`](../priv/types/roku-tv.device)               | A TV with Roku inside (not tried yet).                                               | `tv`      | power, keys, channels, inputs, play, volume, mute | `roku`                                                                                                                                                                                         |
| [`samsung-tv`](../priv/types/samsung-tv.device)         | A Samsung TV (not tried yet).                                                        | `tv`      | power, keys, channels, inputs, play, volume, mute | `samsungtv`                                                                                                                                                                                    |
| [`sony-tv`](../priv/types/sony-tv.device)               | A Sony TV (not tried yet).                                                           | `tv`      | power, keys, channels, inputs, play, volume, mute | `braviatv`                                                                                                                                                                                     |

<!-- end -->

The last column has the integration of Home Assistant whose devices get this type by themselves. A HomePod and a Google display get the type `speaker`, and an Apple TV of the first three generations gets the type `old-apple-tv`. A type of your own that has the same one after `fits` comes first. A file that is there keeps its type. So if a new version of Orac brings a type for your TV, write that type into its file.

**Not tried yet** means that nobody has pushed these keys at a real device. Their names come from Home Assistant and from the makers. What a key does also depends on the model, and on the app that is open. If you have such a device, push each key once, and tell us in [an issue](https://github.com/orac-hq/orac/issues/new?template=keys.yml) which ones work. [CONTRIBUTING.md](../CONTRIBUTING.md#add-a-type-for-your-tv-or-your-player) says how you put a key right.

**A box or a stick with Android TV or Google TV** is a TV too for Home Assistant. Orac knows the ones from Google and from NVIDIA, and writes `type: android-box` for them. For another one, eg from Xiaomi, it writes `type: android-tv`, and the room then has two TVs. Write `type: android-box` in its place. Then one push, eg on `Watch Mi Box`, turns on the box and the real TV.

**Through `Android TV Remote`, most TVs ignore the keys `HDMI 1` to `HDMI 4`.** People report that of TVs from Sony, TCL and Philips. Push each key once. If nothing happens, write `without: HDMI 1, HDMI 2, HDMI 3, HDMI 4` into the file of the TV, and take the line `input` out of the file of your player. Many players switch the TV by themselves when they wake. That is HDMI-CEC, a setting of the TV and of the player. A Sony TV takes these keys through its own integration, `Sony Bravia TV`.

**Home Assistant can turn on a Samsung or an LG TV only with an automation of yours.** [The help of the app](../packaging/app/DOCS.md#help) has the steps.

**An LG TV takes an input only by the name that the TV itself shows for it.** That can be `HDMI 1`, or the name of the box in that socket. Orac tries `HDMI 1` to `HDMI 4`, and `Live TV` for `TV`. If your TV shows another name, write it into the file of the TV, eg when the first socket has the name `Apple TV`:

```yaml
inputs:
  HDMI 1: Apple TV
```

When the TV has been on once, Orac knows its names. If one in your files is not among them, a message says which ones there are. On live TV, its Skip keys change the channel.

**A TV or a speaker can be in Home Assistant twice,** eg through `Android TV Remote` and `Google Cast`, or through `Sonos` and `Music Assistant`. Orac writes one file for the two when they are in one area and it sees that they are the same, eg by the model or the name. That file is for the one that can do more. For a TV of Sony or Philips, that is the one of its maker. Two cases need your help:

- **The room still has it twice.** Write `show: no` into the file of the one that can do less.
- **Something is missing,** because Orac takes it for another thing. Give one of the two a new name in Home Assistant. If that does not help, put a file for the missing one into the folder.

A TV, a player or a box behind a hub has every key that its type can have, apart from `HDMI` and `Play or pause`. One that Home Assistant reaches has only the keys in the file of its type, and as a rule On, Off and the volume. So a `samsung-tv` has one key `HDMI`, and none for each socket. A `tv` has no arrows and no inputs. To add them, write the commands of its integration below `keys` and `inputs`, as in the file of `samsung-tv`.

**A device with no remote in Home Assistant,** eg a Chromecast or a Sonos, also has Play, Pause, Stop and Skip. No file needs a line for that. A key is dim while the device does not take it, eg Pause while nothing plays, and a key that it never takes is not there. If you write commands below `keys`, write Play, Pause, Stop, Skip back and Skip forward there too, because Orac then takes them only from your file. A Chromecast has its volume, and no Mute yet.

## A type of your own: a `.device` file in `meta/types/`

A type names nothing of a house, so people can share it. One with the name of a type of Orac counts before that one.

<!-- from the code: lines of a type -->

| Line            | What you write                      | What it says                                                                                                                          |
| --------------- | ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `type`          | a word or a name                    | The type that this one builds on.                                                                                                     |
| `rename`        | lines below it, eg `HDMI 1: TV Box` | The name that a person uses for a key or an input. The old name still works in the files.                                             |
| `without`       | one word, or several with commas    | What to leave out.                                                                                                                    |
| `keys`          | lines below it, eg `HDMI 1: TV Box` | Keys to add: first the word on the page, then the command that the device knows. Beside a `hub`, it is a command of the hub.          |
| `inputs`        | lines below it, eg `HDMI 1: TV Box` | Inputs to add, in the same way.                                                                                                       |
| `ask`           | one word, or several with commas    | The keys that ask first, for a hand, for Claude and for a voice, eg `Off` for a freezer. With `no`, a plug goes off with no question. |
| `off after`     | a number with `minutes` or `hours`  | How long the thing may stay on, eg `2 hours` or `90 minutes`.                                                                         |
| `wakes by`      | a word or a name                    | The key that wakes the thing, if its On does not. For a TV with `seen by`, it is the last way to turn it on.                          |
| `fits`          | one word, or several with commas    | The integrations of Home Assistant whose devices get this type by themselves.                                                         |
| `can`           | one word, or several with commas    | What such a thing can do. Beside `type`, it adds to what that type can do.                                                            |
| `connect first` | `yes` or `no`                       | With `yes`, a push first lets Home Assistant connect to the thing. It takes no key before that.                                       |
| `more wakes`    | a number from 0 to 9                | How many more times a push wakes the thing when it sleeps on, eg `3`.                                                                 |
| `keys at once`  | `yes` or `no`                       | With `yes`, a key does not wait until the thing is done with the one before it.                                                       |
| `hold`          | a number with `seconds`             | How long a hub holds each key, eg `0.2 seconds`.                                                                                      |

<!-- end -->

A type has `type` when it builds on another one. It has `can` when it builds on none, or when it can do more than that one. These words can stand after `can`:

<!-- from the code: words after can -->

| Word          | Its keys                                                                                                                                            | Its block     |
| ------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- | ------------- |
| `brightness`  | Brighter, Power, Darker                                                                                                                             | `Brightness`  |
| `channels`    | Guide, List, Channel up, Channel down, Last channel, Record, Red, Green, Yellow, Blue, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9                                 |               |
| `colour`      | Red, Orange, Yellow, Green, Blue, Purple                                                                                                            | `Colours`     |
| `inputs`      | Input, TV, HDMI, HDMI 1, HDMI 2, HDMI 3, HDMI 4, AV 1, AV 2, Component                                                                              | `Inputs`      |
| `keys`        | Up, Down, Left, Right, OK, Back, Home, Menu, Info, Exit, Play, Pause, Play or pause, Stop, Rewind, Fast forward, Skip back, Skip forward, Subtitles | `Remote`      |
| `mute`        | Mute                                                                                                                                                |               |
| `picture`     |                                                                                                                                                     |               |
| `play`        | Play, Pause, Play or pause, Stop, Skip back, Skip forward                                                                                           |               |
| `position`    | Up, Stop, Down                                                                                                                                      | `Position`    |
| `power`       | On, Off, Power, Sleep                                                                                                                               |               |
| `speed`       | Faster, Power, Slower                                                                                                                               | `Speed`       |
| `temperature` | Warmer, Cooler                                                                                                                                      | `Temperature` |
| `volume`      | Volume up, Volume down                                                                                                                              | `Volume`      |
| `warmth`      | Warm, White, Cold                                                                                                                                   | `Colours`     |

<!-- end -->

Take these words for the keys of your type. Then a key stands in its place on the page, and a step of an activity can name it. A key with any other word works too, and it comes after them. `picture` is for a camera, and that has no keys. Orac does not use a blind, a fan or a heating yet, so a type for one does nothing, also with `position`, `speed` or `temperature`.

### All plugs of one make

If each of your plugs from TP-Link has a lamp in it, make this type. The file is `config/meta/types/lamp-plug.device`:

```yaml
type: light
fits: tplink
```

Each new plug from TP-Link then gets `type: lamp-plug`, and it is a lamp for Orac. The files that are there already stay as they are. The word for `fits` is the last part of the address of the integration's page, eg `home-assistant.io/integrations/tplink`.

## When a line is wrong

On the page `Files`, a wrong line is red, and a message says what is wrong. It can also be about another file, if your text breaks a line there. The log has the same messages, with the file and the line. These are two:

```text
kitchen/roku.device, line 1: put a space after the colon, like this: type: roku
kitchen/samsung-tv.device, line 2: Home Assistant has no media_player.kitchn_tv. Is it media_player.kitchen_tv?
```

Orac leaves out a wrong line, and the rest of the file works. The whole thing waits only when it needs the line:

- **A device:** `type`, `entity`, `hub`, `hub name`, `ask` and `off after`. A group needs `devices` or `all`.
- **An activity:** `hub` and `hub name`. It also needs one of `hub`, `start` and `remote`.
- **A type:** `type`, `can`, `ask` and `off after`. It also waits when a line names something of a house, eg `entity`.

A device waits too when Home Assistant does not have its entity. It comes into its room as soon as Home Assistant has it.
