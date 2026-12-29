# Orac with a Harmony Hub

Orac can start the activities of your Harmony Hub, and Orac's remote works through the hub. Nothing changes in your Harmony app. You can still use the Harmony remote, and Orac shows what you start with it.

You write four short files for this, because Orac does not write them yet.

You need the hub in Home Assistant, with the integration `Logitech Harmony Hub`. The example on this page is a living room with a TV, a box with channels, and a receiver.

## 1. Find the names

The hub has a name for each activity and each device. On a computer, sign in to Home Assistant as an administrator:

1. Open `Settings`, `Tools`, and `States`.
2. Write `devices_list` into `Filter attributes`. The list then shows only your hubs.
3. Write down the ID of the hub, eg `remote.living_room`, and the names below `activity_list` and `devices_list`.

## 2. Write a file for an activity

Your files are in one folder, which this page calls `config`. [Where they are](files.md#where-they-are) says where to find this folder, and how to open it on your computer. Each area of Home Assistant has a folder in `config/home`.

In the folder of the room, make the folder `activities`. In this new folder, write the file `config/home/living-room/activities/watch-tv.activity`:

```yaml
hub: remote.living_room
hub name: Watch TV
```

`hub` is the ID of the hub. `hub name` is the name of the activity, exactly as the hub writes it.

A few seconds later, the living room has the tile `Watch TV` on the page `Rooms`. One push starts the activity, and `Off` ends it. The page `Remote` has no buttons for it yet.

## 3. Write a file for each device

Write these files into the folder of the room. The file of the box is `config/home/living-room/tv-box.device`:

```yaml
type: tv-box
hub: remote.living_room
hub name: TiVo DVR
```

The file of the receiver is `config/home/living-room/receiver.device`:

```yaml
type: receiver
hub: remote.living_room
hub name: Yamaha AV Receiver
```

The file of the TV also has the line `sound`. It names the device that controls the volume. If you have no receiver, leave this line out. The file is `config/home/living-room/tv.device`:

```yaml
type: tv
hub: remote.living_room
hub name: Sony TV
sound: receiver
```

In these files, `type` is one of these words:

- `tv`: a TV
- `tv-box`: a box with channels
- `player`: another device that plays on the TV, eg a game console
- `receiver`: a receiver
- `speaker`: a speaker or a soundbar

## 4. Give the activity its buttons

The line `remote` names the device that the remote controls. The file `config/home/living-room/activities/watch-tv.activity` is then:

```yaml
hub: remote.living_room
hub name: Watch TV
remote: tv-box
```

Push `Watch TV`. On the page `Remote`, the arrows, the numbers, and the channels now control the box, and the volume controls the receiver.

Do the same for each other activity that you want in Orac. An activity can also turn a lamp on or off, with [a step for the lamp](files.md#lamps-plugs-and-rooms-in-an-activity).

## 5. Correct the buttons

On the page `Devices`, open each device, and push each button once. If a button does nothing, the hub has another name for it, or does not have it. Home Assistant has all the names in one file:

1. Open `Settings`, `Devices & services`, and `Logitech Harmony Hub`.
2. Push the three dots beside your hub, and then `Download diagnostics`.
3. Open the file with a text editor, and look for the name of the device. The names of its buttons are below `commands`.

This file also says what else runs in your Home Assistant, so do not post it.

The TV in this example has other names for three buttons, and it has no `Record` and no `AV 2`. In its file, the buttons are below `keys`, and the inputs are below `inputs`. The word on Orac's page comes first, and then the name that the hub has for it. The file is `config/home/living-room/tv.device`:

```yaml
type: tv
hub: remote.living_room
hub name: Sony TV
sound: receiver
without: Record, AV 2
keys:
  Back: Return
  List: ChannelList
inputs:
  Input: Source
```

If the hub has only `PowerToggle` for your TV, write `without: On, Off`. Never write `Off: PowerToggle`. At the end of an activity, the hub turns the TV off, and then Orac sends `Off` too. With `PowerToggle`, this second `Off` turns the TV on again.

## 6. Add the hub to a file that is there

An Apple TV, a Roku, or a TV can be in Home Assistant itself, and on the hub too. Orac has written a file for it already. Add the two lines of the hub to this file, eg to `config/home/living-room/apple-tv.device`:

```yaml
type: apple-tv
entity: media_player.living_room_apple_tv
hub: remote.living_room
hub name: Apple TV
```

`On` and `Off` then go through the hub. Each other button goes to the Apple TV itself, or through the hub if that does not work. Without these two lines, Orac makes its own activity `Watch Apple TV`. This starts no activity of the hub, so eg the receiver can stay off.

## If something is wrong

- If the TV stays off or stays on, push the same tile once more. Orac then sends `On` or `Off` to the TV again. If its file has `without: On, Off`, open the page of the TV, and push `Power` there.
- If the TV stays on after you have used an Apple TV, write `before off: Home` into the file of that activity. The Apple TV then goes to its Home Screen before the hub turns the TV off.
- If the tile has a red cross, the hub did not start the activity. Compare its `hub name` with `activity_list`.
- If no button of a device works, compare its `hub name` with `devices_list`.
- If the cog on the page `Rooms` has a red mark, Orac cannot read a line. The page `Files` says which line, and why. You can correct it there.

[The made-up house](../README.md#try-the-made-up-house) has a hub in its living room. For examples, see [its files](../priv/made-up-house/home/living-room).
