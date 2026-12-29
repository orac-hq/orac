# The files of a house

Orac reads your house from small text files: one for each device, and one for each activity that you make yourself. It writes the files of most devices itself. Change a file if you want something else, eg another name.

To learn how to change a file, start with [Your first device](first-device.md).

You can change the files on [Orac's page `Files`](#the-page-files), or with a text editor. After a change with an editor, Orac reads the file about 2 seconds later.

## The page `Files`

Push the cog on the page `Rooms`, and then `Files`. Only an administrator of Home Assistant can open this page. With Home Assistant OS, use Orac in the sidebar. With Docker, open `/files` at Orac's address, and sign in. In the made-up house, everybody can open it.

To change a file, push the tile of the device, change the text, and push `Save`. The page also shows what the text makes, eg the remote of a TV. To see the panel or the `.room` file of a room, push the name of the room.

- Mistakes are at the top of the page. Push one, and its file opens at that line. The cog has a red mark until each mistake is corrected.
- `Fix it` writes the right line into the text, if Orac knows it. Then push `Save`.
- A darker tile is a device that no other page shows. Open it, push `Show it`, and then `Save`. If there is no `Show it`, its room can be hidden, a line can be wrong, or Orac cannot control the device yet, eg a blind.
- `Delete` deletes the file. If Orac [writes this file itself](#what-orac-writes-itself), it makes a new one while the device has an area. To hide a device, write `show: no` into its file.
- The file of a lamp can be in the folder of one room, while Home Assistant has the lamp in another room. The end of the page then asks `Where is Reading Lamp?` Push the right room.

To make a new file:

| New file    | What to push                                                                                                           |
| ----------- | ---------------------------------------------------------------------------------------------------------------------- |
| A group     | The name of a room, and then `New group`.                                                                              |
| An activity | The name of a room, and then `New activity`.                                                                           |
| A panel     | A device or the name of a room, and then `Change the panel`. For a device, choose `This one`, or eg `Every light`.     |
| A camera    | `New camera` below the name of its room. If the camera has no area in Home Assistant, push the name of the room first. |

For a group or an activity with several rooms, push the name of the house in place of the room, eg `Home`. The new file has a text that works. Change it, give it a name, and push `Save`.

Orac shows a button only where you can use it, eg `New activity` in a room with a TV or a player. The panel for every light has its own tile, below `Types` at the end of the page. Make any other new file in [the folder](#where-they-are), eg a type of your own.

## Where they are

For your own house, the log names the folder at each start. This page calls the folder `config`. The files of your house are in its folder `home`.

- With Home Assistant OS, the app `Samba share` lets your computer open the folder. It is in `app_configs`, and its name ends in `_orac`.
- With Docker, it is the folder `orac/config`, in the folder with the configuration of Home Assistant. The log calls it `/data/config`.
- On a Mac, Finder hides a part of the path. Push `Command`, `Shift`, and `G` in Finder, and paste the path from the log.
- To use another folder, start Orac with `ORAC_CONFIG=<folder>`.

For examples, see [the files of the made-up house](../priv/made-up-house).

## The folders

```text
config/                       the files that Orac reads
  home/                       one house
    home.location             the name of the house
    home.orac                 the top of the page Rooms, and the order of the rooms
    activities/               the activities for the whole house
      good-night.activity
    anywhere/                 what belongs to no single room
      blankets.device         a group of devices in several rooms
    living-room/              a room
      living-room.room        only if the area has another name, or the room is empty
      living-room.orac        the panel of the room
      lamp.device             a device
      lamp.orac               the panel of this device
      activities/             the activities of this room
        watch-tv.activity
        watch-tv.orac         the panel of this activity
  meta/                       what belongs to no house
    types/                    your own types, and their panels
```

Most devices need only a `.device` file. Orac ignores a file in the wrong folder, and a message says where it goes. No room can have the name `activities` or `anywhere`, and no house can have the name `meta`.

A file can name another one by its path, eg `living-room/lamp`. In this path, you can leave out the folders `activities` and `anywhere`. Capitals and spaces make no difference.

## What Orac writes itself

Orac writes a file for each light, plug, switch, TV, player, and speaker that has an area in Home Assistant. If a device has no area, Orac first asks an administrator where it is. This is the file of a lamp:

```yaml
type: light
entity: light.living_room_lamp
```

- Its folder has the name of the area, eg `living-room`.
- Its name is the one in Home Assistant, without the room. `Living Room Lamp` gets the file `lamp.device`, and a second one gets `lamp-2.device`.
- Its type comes from Home Assistant, eg `apple-tv`. For a plug or a switch, [an administrator says what it is](#a-plug-or-a-switch).
- If you answer `Hide it` when Orac asks where a device is, its file is in the folder `anywhere`, with the line `show: no`. If you delete this file, Orac asks about the device again.

Orac writes no file for these, but you can write one:

- a switch that is only a setting of another device, eg `Do not disturb` of an Echo
- a switch of a program, eg of AdGuard Home
- the speaker of a voice device
- a PlayStation, because Home Assistant can only show what runs on it
- a service with no area, eg one that plays music
- [a camera](#a-camera)
- a device on a Harmony Hub, as [Orac with a Harmony Hub](harmony-hub.md) shows

A scene, a script, and a device that is hidden or disabled in Home Assistant get no file either.

Orac follows later changes:

- It changes and deletes only files that it wrote, and that nobody has changed since.
- If you give a device another area, its file moves to the new room, even if you have changed the file. A file that you have moved to another room yourself stays there.
- If you give an area another name, its folder stays. Orac writes the new name into the file of the room, eg `area: Studio`.
- If you remove, hide, or disable a device in Home Assistant, or remove its area, Orac deletes the file.
- If a file of your own in the same room has the entity of a device, Orac deletes its own file for this device. This happens eg with one file for all bulbs of a chandelier.
- If a device is only away for some time, its file stays.

Orac writes nothing in the first 10 seconds after your last change in the folder, and nothing while it cannot read one of your files.

## How a line looks

- A line is a word, a colon, a space, and a value: `type: light`.
- Some words have their own lines below them. These lines start further in.
- A list has a dash and a space before each value.
- A line that starts with `#` is a note.
- Every value is text, also `on`, `Off`, and `2`. A message tells you if a value needs quotation marks.

This format is YAML. Only a panel (`.orac`) has another format.

## A device: `.device`

<!-- from the code: lines of a device -->

| Line        | What you write                       | What it says                                                                                                                                                                   |
| ----------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `type`      | a word or a name                     | The kind of device, eg `light` for a lamp in a smart plug.                                                                                                                     |
| `entity`    | an entity ID, or several with commas | The device in Home Assistant. For a chandelier with five bulbs, write all five, with commas.                                                                                   |
| `hub`       | the entity ID of a hub               | The hub that controls the device. With an `entity` too, On, Off, and Power go through the hub. Each other button goes to the entity, or through the hub if that does not work. |
| `hub name`  | a word or a name                     | The name of the device in the hub.                                                                                                                                             |
| `name`      | a word or a name                     | Another name than the one in Home Assistant.                                                                                                                                   |
| `rename`    | lines below it, each with a colon    | Your own name for a button or an input, eg `HDMI 1: TV Box`. The old name still works in the files.                                                                            |
| `without`   | one word, or several with commas     | Buttons, inputs, or blocks to leave out, eg `HDMI 4` or `Volume`.                                                                                                              |
| `keys`      | lines below it, each with a colon    | Buttons to add, eg `Prime Video: Amazon`. The word on the page comes first, and then the command that the device knows. With a `hub`, it is a command of the hub.              |
| `inputs`    | lines below it, each with a colon    | Inputs to add, in the same way, eg `Record Player: Aux`.                                                                                                                       |
| `sound`     | a word or a name                     | The device that plays its sound. The volume buttons control that device, and they ask first if its file says so.                                                               |
| `input`     | a word or a name                     | For a player: the input of the TV that it is connected to.                                                                                                                     |
| `ask`       | one word, or several with commas     | The buttons that ask first, on the page, in the chat, and by voice, eg `Off` for a freezer. With `no`, a plug goes off without a question.                                     |
| `all`       | a word or a name                     | For a group: every device of this type.                                                                                                                                        |
| `devices`   | one word, or several with commas     | For a group: the names of its devices.                                                                                                                                         |
| `off after` | a number with `minutes` or `hours`   | The device goes off after this time, eg `2 hours` or `90 minutes`.                                                                                                             |
| `show`      | `yes` or `no`                        | With `no`, the device is only on the page `Files`, and Claude does not see it.                                                                                                 |
| `seen by`   | a word or a name                     | For a TV that is hard to wake: the speaker that shows if the TV is on.                                                                                                         |
| `wakes by`  | a word or a name                     | The button that wakes the device, if On does not. For a TV with `seen by`, Orac tries it last.                                                                                 |

<!-- end -->

A device needs `type` and `entity`, or `type`, `hub`, and `hub name`. A group needs `all` or `devices`.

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

Orac does not know what a plug or a switch controls. So it asks an administrator, and writes the answer into the file:

| Answer                      | In the file                   | What it means                                               |
| --------------------------- | ----------------------------- | ----------------------------------------------------------- |
| `A lamp`                    | `type: light`                 | It goes on and off with the lights of its room.             |
| `It gets hot`               | `type: heater`                | It goes off by itself after 2 hours.                        |
| `It stays on`               | `type: switch` and `ask: Off` | Orac asks before it turns it off.                           |
| `It opens a door or a gate` | `show: no`                    | It is only on the page `Files`, and Claude does not see it. |
| `Something else`            | `type: switch`                | One push turns it on or off.                                |

You can also write these lines yourself. Orac then does not ask. For all plugs of one make, you can write [a type](#all-plugs-of-one-make).

Before the answer, the file has no `type`. A switch then does nothing, because it can open a door or a gate, and its tile says `What is it?`. If Home Assistant calls the device an outlet, it works at once. It can be a freezer, so Orac asks before it turns the device off. To see what Home Assistant calls it, open its settings there, and look at `Show as`.

### A thing that must stay on

With `ask: Off`, Orac asks before it turns the device off, eg `Turn off Freezer?` The page shows a card, and a voice assistant asks aloud. The device stays on until somebody says yes. With no answer, the card closes after one minute. To see the card, push `Freezer` on the page `Devices` of the kitchen in the made-up house.

- A push on a group leaves such a device on.
- If the `Off` of a room or a step of an activity would turn off such a device, Orac asks first. It does not ask for the steps in a hub, because it does not know them.
- `ask` can also name other buttons, eg `ask: On` for a kettle, or `ask: On, Off` for both. With `ask: On`, a light also asks before `Brighter` and each colour, if they turn it on.

Orac asks some questions without this line:

- Before it turns off a plug that has no `type` yet.
- In the chat, before it turns off a TV, a player, or a speaker. This includes a button of your own, if its command has the word `power`, `off`, `standby`, `sleep`, or `suspend` in it.
- By voice, before it turns off a device with `type: switch` if you did not say its name, eg after "Turn everything off".

If a device needs no question, eg a fan, write `ask: no` into its file.

### A thing that gets hot

With `off after: 90 minutes`, Orac turns the device off after this time, whoever turned it on. Its tile on the page `Devices` says until when it is on. Without this line, a device with `type: blanket` or `type: heater` goes off after 2 hours.

**Never leave a heater alone, even with this line.** The line helps if you forget the heater, but it can fail:

- Orac cannot turn the device off while Orac or Home Assistant is not running, or while the plug is away from the Wi-Fi. It does so when they are back.
- Orac sends one Off. If the device stays on, its tile shows this. Orac tries again only after the plug, Home Assistant, or Orac was away.

Read the manual of the heater first, because it can forbid a timer or a smart plug.

Somebody has to be there when you turn on such a device in the chat or by voice. Claude can be wrong. With `ask: On`, Orac asks each time first, eg `Turn on Fan Heater?` A group then does not turn the device on, but it turns it off.

In the file of a group, `off after` is for each device in it, except for one that asks before it goes off. If a device has two times, Orac uses the shorter one. If somebody turns the device off and on again, and Orac misses it, the device goes off too early.

### Several things with one push

A group turns several devices on or off with one push. On the page `Files`, push the name of the room, and then `New group`. Give the group a name, and remove the devices that you do not want.

`config/home/living-room/evening-lights.device`:

```yaml
type: group
devices: reading-lamp, christmas-tree
```

`devices` has the name of each file, without `.device`. The name of the group comes from its own file, here `Evening Lights`. For another name, write `name`.

If one device of the group is on, a push turns all of them off. If not, it turns all of them on. A device with `ask: Off` stays on, and a device with `ask: On` does not come on.

With `all: light` in place of `devices`, a group has each light of its room, also a new one. Orac makes such a group for each room, with the name `Lights`. It needs no file.

For devices in several rooms, push the name of the house in place of the room. The group is then in the folder `anywhere`, and `devices` also names the room of each device.

`config/home/anywhere/downstairs-lights.device`:

```yaml
type: group
devices: living-room/ceiling, kitchen/worktop
```

Its tile is at the top of the page `Rooms`. If it is missing there, push `Show it` on the page of the group, and then `Save`.

### A camera

The file of a camera has its entity ID, which begins with `camera.` in Home Assistant. `New camera` on the page `Files` writes the file for you. To find the entity ID yourself, sign in to Home Assistant as an administrator. Open `Settings`, `Tools`, and `States`, and write `camera.` into `Filter entities`.

`config/home/porch/front-door.device`:

```yaml
type: camera
entity: camera.front_door
```

Only Orac's app shows the picture, and only on [a phone that the house trusts](cameras.md#trust-your-phone). In a browser, the tile says `Only in the iPhone app`. Claude, Siri, and a voice device do not know that the camera is there.

A camera can have several entities in Home Assistant, eg one for a sharp picture and one for a small one. Write a file for only one of them. `New camera` writes the others into the file too, with a `#` in front. To see another one, write it into the line `entity`. An entity that is disabled in Home Assistant is not in this list.

If you delete this file, the camera is not in Orac any more.

## An activity: `.activity`

<!-- from the code: lines of an activity -->

| Line         | What you write                 | What it says                                                                                                                                                                                             |
| ------------ | ------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `name`       | a word or a name               | Its name on the page.                                                                                                                                                                                    |
| `hub`        | the entity ID of a hub         | The hub that knows the steps of this activity.                                                                                                                                                           |
| `hub name`   | a word or a name               | The name of the activity in the hub.                                                                                                                                                                     |
| `remote`     | a word or a name               | The device that the remote controls.                                                                                                                                                                     |
| `input`      | a word or a name               | With a hub: the input of the TV for this activity. Orac uses it in place of the `input` of the player. If the file of the TV has `seen by`, Orac sends it when the TV has missed the command of the hub. |
| `start`      | a list below it, eg `- tv: On` | The steps that start it, in order. Each step is the name of a device file and one of its buttons. A light, a plug, and a group have `On` and `Off`, and a room has `Off`.                                |
| `stop`       | a list below it, eg `- tv: On` | The steps that end it, in the same way. A room cannot be one of them.                                                                                                                                    |
| `before off` | a word or a name               | The button that Orac pushes some seconds before the hub turns this activity off.                                                                                                                         |

<!-- end -->

With a hub, write `start` and `stop` only for a device that the hub does not reach, eg [a lamp](#lamps-plugs-and-rooms-in-an-activity). In a room with a hub, the hub also does the `Off` of the room. So an activity without a hub has no `stop` there.

`config/home/tv-room/activities/watch-apple-tv.activity`:

```yaml
name: Movies
hub: remote.living_room
hub name: Watch Apple TV
remote: apple-tv
before off: Home
```

Without a hub, the steps are in the file. `New activity` on the page `Files` starts with the steps for the TV and the first player of the room. No step can change the volume of a speaker.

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

Without `name` and `hub name`, an activity has the name of its file, eg `Film Night` for `film-night.activity`. Its volume buttons control the device in the line `sound` of the TV.

Orac makes these activities itself, and they need no file:

- One for each player that has its own entity and no line `hub`, eg `Watch Apple TV`.
- One for a TV in a room with no player and no hub, eg `Watch TV`.
- One for a TV beside a player, if Orac has arrows and `OK` for the TV, and Home Assistant can turn it on. [The help of the app](../packaging/app/DOCS.md#help) says which TVs need an automation for that. A Philips TV has no such activity.

A file with the same name replaces such an activity, eg `watch-apple-tv.activity` for the player in `apple-tv.device`.

To make an activity for live TV, push `New activity`, give it the name `Watch TV`, and write this. `samsung-tv` is the name of the file of the TV. An LG TV has the button `TV` too.

```yaml
remote: samsung-tv
start:
  - samsung-tv: On
  - samsung-tv: TV
```

For music, `remote` can also name a speaker, eg `remote: sonos`. The page `Remote` then has its volume, Play, Pause, Stop, and Skip. Without a hub, such an activity also needs a step that turns on a TV, a player, or a receiver, eg `- tv: On`.

With a receiver, write `sound: receiver` into the file of the TV, with the name of the file of the receiver. If the TV does not turn the receiver on and off by itself, an activity can do that:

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

Some receivers wake only if their own settings allow it. Look for `Auto-Standby` on a [Marantz](https://www.home-assistant.io/integrations/denonavr/), and for `Network Standby` on an [Onkyo](https://www.home-assistant.io/integrations/onkyo/).

Orac also makes the `Off` of the room, if a TV, a player, or the receiver of an activity there can go off. A Roku box cannot, so a room with only a Roku has no `Off`.

### Lamps, plugs, and rooms in an activity

An activity can also turn a light, a plug, or a group on or off. If it has a line `remote`, and only such steps below `start`, Orac starts the player and its TV by itself. This one is in the made-up house.

`config/home/kitchen/activities/breakfast.activity`:

```yaml
# Orac turns on the Apple TV and its TV by itself, so this list has only the other devices.
remote: apple-tv
start:
  - worktop: On
  - coffee-machine: On
```

The `Off` of the room leaves both on. To turn them off too, write `stop`, and below it `- worktop: Off` and `- coffee-machine: Off`.

For a device in another room, write the folder of the room too, eg `- living-room/reading-lamp: Off`. If two steps are for the same lamp, the last one counts.

`- kitchen: Off` below `start` does the same as the `Off` of the kitchen, so it turns off the TV and the players there. The plugs stay as they are. For the lights, write `- kitchen/lights: Off` too. If the room has no `Off`, write only that one.

### An activity for the whole house

On the page `Files`, push the name of the house, and then `New activity`. The text turns off each room and its lights. Remove what you do not want. This one is in the made-up house.

`config/home/activities/good-night.activity`:

```yaml
# The Off of a room turns off the TV and the players there. So the lights have a line of their own.
start:
  - living-room: Off
  - living-room/lights: Off
  - kitchen: Off
  - kitchen/lights: Off
  - kitchen/coffee-machine: Off
  - outside-lights: Off
```

Its tile is at the top of the page `Rooms`. If it is missing there, push `Show it` on the page of the activity, and then `Save`.

One push does all steps. If one of them has to ask, eg the `Off` of a freezer, Orac asks first. In the chat and by voice, Orac asks before each activity that turns a whole room off.

If a device does not answer, the other steps go on. But if a step turns on a TV or a player that does not answer, Orac does none of the steps. The tile has a tick while everything is as the steps say.

## A room: `.room`

<!-- from the code: lines of a room -->

| Line   | What you write   | What it says                                                                                    |
| ------ | ---------------- | ----------------------------------------------------------------------------------------------- |
| `area` | a word or a name | The area in Home Assistant, if the folder has another name.                                     |
| `name` | a word or a name | Another name than the one in Home Assistant.                                                    |
| `show` | `yes` or `no`    | With `no`, the room and its devices are only on the page `Files`, and Claude does not see them. |

<!-- end -->

You need no file to hide a room on one phone or tablet only. Push the cog on the page `Rooms` there, and turn off the switch of the room. To move a room, drag it by its three lines. Claude still sees each room.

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

A panel says what is on a page, and in which row. A device, a type, an activity, a room, and the house can each have one. Without a file, Orac uses a standard panel, and `Change the panel` on the page `Files` starts with that.

Each line is a row, and a comma puts two things beside each other. Write one of these:

- the word on a button, eg `On` or `HDMI 1`
- a block of several buttons, eg `Remote`
- the name of a device or an activity, in the panel of a room
- `[PlayStation](HDMI 2)`, to give a button or a device a word of your own
- `...`, for everything that no line names

If Orac does not know a word, the panel has a dim button in its place. A button that the device does not have is not there, eg `Colours` for a lamp with no colours. A line that starts with `#` is a note.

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

In the panel of a room, the first line is the row of the room on the page `Rooms`. The row has only what this line names, so write `Lights` too if you want it there. The other lines are for the page `Devices` of the room. This page also has the devices of the first line. It starts with the lights, then the groups, and then the rest in the order of the lines. The remote of the room has the activities of all lines. If you leave out `...`, a new device is on no page.

`config/home/tv-room/tv-room.orac`:

```text
Watch TV, Watch Apple TV, Off, Lights
Christmas Tree
...
```

In `home.orac`, the first line has what is for the whole house, eg an activity or a group. Below it, the names of the rooms or of their folders give the order, as in [the file of the made-up house](../priv/made-up-house/home/home.orac). The other rooms come after them, by name, and a room with nothing in it is always last. Here, `...` is for the activities and the groups, because all rooms are there in any case. A phone or a tablet with an order of its own keeps it.

## The types

A type says what a kind of device can do. These come with Orac. Each name opens the file of the type, with its buttons and their commands.

<!-- from the code: types -->

| Type                                                    | What it is                                                                              | Builds on | Can do                                            | Integration                                                                                                                                                                                    |
| ------------------------------------------------------- | --------------------------------------------------------------------------------------- | --------- | ------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`camera`](../priv/types/camera.device)                 | A camera.                                                                               |           | picture                                           |                                                                                                                                                                                                |
| [`group`](../priv/types/group.device)                   | Several devices that one push turns on or off.                                          |           | power, brightness, warmth, colour, volume, mute   |                                                                                                                                                                                                |
| [`harmony`](../priv/types/harmony.device)               | A Harmony Hub.                                                                          |           | power, keys, channels, inputs, volume, mute       | `harmony`                                                                                                                                                                                      |
| [`light`](../priv/types/light.device)                   | A lamp, or a smart plug with a lamp in it.                                              |           | power, brightness, warmth, colour                 |                                                                                                                                                                                                |
| [`player`](../priv/types/player.device)                 | A device that plays on a TV, eg an Apple TV or a Roku.                                  |           | power, keys, play, volume                         |                                                                                                                                                                                                |
| [`android-box`](../priv/types/android-box.device)       | A box or a stick with Android TV or Google TV (not tested yet).                         | `player`  | power, keys, play, volume                         |                                                                                                                                                                                                |
| [`apple-tv`](../priv/types/apple-tv.device)             | An Apple TV.                                                                            | `player`  | power, keys, play, volume                         | `apple_tv`                                                                                                                                                                                     |
| [`fire-tv`](../priv/types/fire-tv.device)               | A Fire TV (not tested yet).                                                             | `player`  | power, keys, play, volume                         | `androidtv`                                                                                                                                                                                    |
| [`old-apple-tv`](../priv/types/old-apple-tv.device)     | An old Apple TV, from the first to the third generation (not tested yet).               | `player`  | keys, play                                        |                                                                                                                                                                                                |
| [`roku`](../priv/types/roku.device)                     | A Roku box or stick.                                                                    | `player`  | keys, play                                        | `roku`                                                                                                                                                                                         |
| [`tv-box`](../priv/types/tv-box.device)                 | A box with channels, eg from a cable company.                                           | `player`  | power, keys, play, volume, channels               |                                                                                                                                                                                                |
| [`xbox`](../priv/types/xbox.device)                     | An Xbox (not tested yet).                                                               | `player`  | power, keys, play                                 | `xbox`                                                                                                                                                                                         |
| [`speaker`](../priv/types/speaker.device)               | A speaker or a soundbar.                                                                |           | play, volume, mute                                | `spotify`, `fully_kiosk`, `heos`, `mpd`, `volumio`, `roon`, `devialet`                                                                                                                         |
| [`receiver`](../priv/types/receiver.device)             | A receiver, a radio, or another speaker that Orac can turn on and off (not tested yet). | `speaker` | play, volume, mute, power                         | `denonavr`, `onkyo`, `yamaha`, `yamaha_musiccast`, `frontier_silicon`, `soundtouch`, `songpal`, `squeezebox`, `lg_soundbar`, `openhome`, `cambridge_audio`, `pioneer`, `anthemav`, `arcam_fmj` |
| [`switch`](../priv/types/switch.device)                 | A smart plug or a switch with a device that needs no special care, eg a fan.            |           | power                                             |                                                                                                                                                                                                |
| [`heater`](../priv/types/heater.device)                 | A device that gets hot, in a smart plug.                                                | `switch`  | power                                             |                                                                                                                                                                                                |
| [`blanket`](../priv/types/blanket.device)               | An electric blanket.                                                                    | `heater`  | power                                             |                                                                                                                                                                                                |
| [`tv`](../priv/types/tv.device)                         | A TV of any make.                                                                       |           | power, keys, channels, inputs, play, volume, mute |                                                                                                                                                                                                |
| [`android-tv`](../priv/types/android-tv.device)         | A TV with Android TV or Google TV inside (not tested yet).                              | `tv`      | power, keys, channels, inputs, play, volume, mute | `androidtv_remote`                                                                                                                                                                             |
| [`lg-tv`](../priv/types/lg-tv.device)                   | An LG TV with webOS (not tested yet).                                                   | `tv`      | power, keys, channels, inputs, play, volume, mute | `webostv`                                                                                                                                                                                      |
| [`old-samsung-tv`](../priv/types/old-samsung-tv.device) | An old Samsung TV, eg one from 2011.                                                    | `tv`      | power, keys, channels, inputs, play, volume, mute |                                                                                                                                                                                                |
| [`panasonic-tv`](../priv/types/panasonic-tv.device)     | A Panasonic TV (not tested yet).                                                        | `tv`      | power, keys, channels, inputs, play, volume, mute | `panasonic_viera`                                                                                                                                                                              |
| [`philips-tv`](../priv/types/philips-tv.device)         | A Philips TV (not tested yet).                                                          | `tv`      | power, keys, channels, inputs, play, volume, mute | `philips_js`                                                                                                                                                                                   |
| [`roku-tv`](../priv/types/roku-tv.device)               | A TV with Roku inside (not tested yet).                                                 | `tv`      | power, keys, channels, inputs, play, volume, mute | `roku`                                                                                                                                                                                         |
| [`samsung-tv`](../priv/types/samsung-tv.device)         | A Samsung TV (not tested yet).                                                          | `tv`      | power, keys, channels, inputs, play, volume, mute | `samsungtv`                                                                                                                                                                                    |
| [`sony-tv`](../priv/types/sony-tv.device)               | A Sony TV (not tested yet).                                                             | `tv`      | power, keys, channels, inputs, play, volume, mute | `braviatv`                                                                                                                                                                                     |

<!-- end -->

The last column has the integrations of Home Assistant whose devices get this type. If a type of your own has the same integration after `fits`, new devices get your type. A HomePod and a Google display get the type `speaker`. An existing file keeps its type. If a new version of Orac brings a type for your TV, write that type into its file.

`(not tested yet)` means that these buttons have not been tested with a real device. Their names come from Home Assistant and from the makers. If you have such a device, push each button once, and [report which ones work](https://github.com/orac-hq/orac/issues/new?template=keys.yml). [CONTRIBUTING.md](../CONTRIBUTING.md#add-a-type-for-your-tv-or-your-player) says how to correct a button.

### Android TV and Google TV

For Home Assistant, a box or a stick with Android TV is a TV too. Orac knows the ones from Google and from NVIDIA. For another one, eg from Xiaomi, write `type: android-box` into its file. One push, eg on `Watch Mi Box`, then turns on the box and the real TV.

### The buttons `HDMI 1` to `HDMI 4`

Most TVs, eg from Sony, TCL, and Philips, ignore these buttons when they come through `Android TV Remote`. Push each button once. If nothing happens, write `without: HDMI 1, HDMI 2, HDMI 3, HDMI 4` into the file of the TV. Then remove the line `input` from the file of your player. Many players switch the TV to their own input when they wake. This works if HDMI-CEC is on in the TV and in the player. A Sony TV takes these buttons through its own integration, `Sony Bravia TV`.

### Samsung and LG TVs

Home Assistant can turn on these TVs only with an automation. Without one, Orac says eg "Home Assistant cannot turn on Samsung TV." [The help of the app](../packaging/app/DOCS.md#help) has the steps.

An LG TV takes an input only by the name that the TV itself shows. That can be `HDMI 1`, or the name of the box in that socket. If your TV shows another name than `HDMI 1`, write it into the file of the TV:

```yaml
inputs:
  HDMI 1: Apple TV
```

After the TV has been on once, a message says if a name is wrong, and which names there are.

### A device that is in Home Assistant twice

A TV or a speaker can be there twice, eg through `Sonos` and `Music Assistant`. Orac writes one file, for the one that can do more. If the room still has the device twice, write `show: no` into the file of the one that can do less. If a device is missing because Orac thinks that it is another one, give it a new name in Home Assistant. If that does not help, write a file for it yourself.

### More buttons for a device

A device on a hub has every button of its type, except `HDMI` and `Play or pause`. A device in Home Assistant has only the buttons in the file of its type, and usually On, Off, and the volume. So a TV in Home Assistant with `type: tv` has no arrows and no inputs. To add them, write the commands of its integration under `keys` and `inputs`, as in the file of `samsung-tv`.

A device with no remote in Home Assistant, eg a Chromecast or a Sonos, also has Play, Pause, Stop, and Skip. It needs no line for this. A button is dim while the device does not take it, eg Pause while nothing plays. If you add your own `keys`, Orac takes Play, Pause, Stop, Skip back, and Skip forward only from your file. So write them there too. A Chromecast has no Mute yet.

## A type of your own: a `.device` file in `meta/types/`

A type has no line that is only for one house, eg `entity`. So people can share it. If your type has the name of a type of Orac, Orac uses yours.

<!-- from the code: lines of a type -->

| Line            | What you write                     | What it says                                                                                                                                                      |
| --------------- | ---------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `type`          | a word or a name                   | The type that this one builds on.                                                                                                                                 |
| `rename`        | lines below it, each with a colon  | Your own name for a button or an input, eg `HDMI 1: TV Box`. The old name still works in the files.                                                               |
| `without`       | one word, or several with commas   | Buttons, inputs, or blocks to leave out, eg `HDMI 4` or `Volume`.                                                                                                 |
| `keys`          | lines below it, each with a colon  | Buttons to add, eg `Prime Video: Amazon`. The word on the page comes first, and then the command that the device knows. With a `hub`, it is a command of the hub. |
| `inputs`        | lines below it, each with a colon  | Inputs to add, in the same way, eg `Record Player: Aux`.                                                                                                          |
| `ask`           | one word, or several with commas   | The buttons that ask first, on the page, in the chat, and by voice, eg `Off` for a freezer. With `no`, a plug goes off without a question.                        |
| `off after`     | a number with `minutes` or `hours` | The device goes off after this time, eg `2 hours` or `90 minutes`.                                                                                                |
| `wakes by`      | a word or a name                   | The button that wakes the device, if On does not. For a TV with `seen by`, Orac tries it last.                                                                    |
| `fits`          | one word, or several with commas   | New devices of these integrations of Home Assistant get this type.                                                                                                |
| `can`           | one word, or several with commas   | What such a device can do. With `type` too, it adds to what that type can do.                                                                                     |
| `connect first` | `yes` or `no`                      | With `yes`, Home Assistant connects to the device before the first command. The device takes none before that.                                                    |
| `more wakes`    | a number from 0 to 9               | How many more times Orac tries to wake the device if it stays asleep, eg `3`.                                                                                     |
| `keys at once`  | `yes` or `no`                      | With `yes`, a button does not wait until the device has finished with the one before it.                                                                          |
| `hold`          | a number with `seconds`            | How long a hub holds each button, eg `0.2 seconds`.                                                                                                               |

<!-- end -->

A type needs `type`, `can`, or both. These words can stand after `can`:

<!-- from the code: words after can -->

| Word          | Its buttons                                                                                                                                         | Its block     |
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

Use these words for the buttons of your type. Each button then has its usual place on the page, and an activity can use it. A button with another word works too, and it comes after them. `picture` is for a camera, which has no buttons. Orac does not control blinds, heating, or the speed of a fan yet, so `position`, `temperature`, and `speed` do nothing.

### All plugs of one make

If each of your plugs from TP-Link has a lamp in it, make this type. The file is `config/meta/types/lamp-plug.device`:

```yaml
type: light
fits: tplink
```

Each new plug from TP-Link then gets `type: lamp-plug`, and it is a lamp in Orac. Existing files stay as they are. The word for `fits` is the last part of the address of the integration's page, eg `home-assistant.io/integrations/tplink`.

## When a line is wrong

On the page `Files`, a wrong line is red, and a message says what is wrong. The log has the same messages, with the file and the line, eg:

```text
kitchen/roku.device, line 1: put a space after the colon, like this: type: roku
kitchen/samsung-tv.device, line 2: Home Assistant has no media_player.kitchn_tv. Is it media_player.kitchen_tv?
```

Orac leaves out a wrong line, and the rest of the file works. But the whole file does nothing if one of these lines is wrong:

- In a device: `type`, `entity`, `hub`, `hub name`, `ask`, or `off after`.
- In an activity: `hub` or `hub name`. It also needs one of `hub`, `start`, and `remote`.
- In a type: `type`, `can`, `ask`, or `off after`. A line that is only for one house is wrong there too.

If Home Assistant does not have the entity of a device, the device is not in its room. It is there as soon as Home Assistant has the entity.
