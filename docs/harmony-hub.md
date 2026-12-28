# A house with a Harmony Hub

Orac starts the activities of your Harmony Hub, and its remote sends keys through the hub. The hub keeps its steps, so nothing changes in your Harmony app. You can also go on using the Harmony remote, because Orac shows what it starts.

Orac does not write the files for this yet. You write them, and each one has two to four lines. Four of them give you a whole remote.

You need the hub in Home Assistant, with its integration `Logitech Harmony Hub`. The examples are for a living room with a TV, a box with channels and a receiver.

## 1. Find the names

The hub has a name for each activity and for each device. On a computer, sign in to Home Assistant as an administrator:

1. Open `Settings`, then `Tools`, and then `States`.
2. Write `devices_list` into `Filter attributes`. Then only your hubs are left.
3. Write down the ID of the hub, eg `remote.living_room`, and the names below `activity_list` and `devices_list`.

## 2. Write a file for an activity

Your files are in one folder, and `config` stands for it on this page. [This part](files.md#where-they-are) says where it is, and how your computer opens it. Each area of Home Assistant has a folder there.

In the folder of the room, make the folder `activities`. In that one, write the file `config/home/living-room/activities/watch-tv.activity`:

```yaml
hub: remote.living_room
hub name: Watch TV
```

`hub` is the ID of the hub. `hub name` is the name of the activity, exactly as the hub writes it.

A few seconds later, the room has the tile `Watch TV` on the page `Rooms`. One push starts that activity, and `Off` ends it. The page `Remote` has no keys for it yet.

## 3. Write a file for each device

These files go into the folder of the room. The box is `config/home/living-room/tv-box.device`:

```yaml
type: tv-box
hub: remote.living_room
hub name: TiVo DVR
```

The receiver is `config/home/living-room/receiver.device`:

```yaml
type: receiver
hub: remote.living_room
hub name: Yamaha AV Receiver
```

In the file of the TV, `sound` names the device that gets the volume keys. If you have no receiver, leave that line out. The TV is `config/home/living-room/tv.device`:

```yaml
type: tv
hub: remote.living_room
hub name: Sony TV
sound: receiver
```

These words for `type` are enough here:

- `tv` is a TV.
- `tv-box` is a box with channels.
- `player` is what else plays on the TV, eg a game console.
- `receiver` is a receiver.
- `speaker` is a speaker or a soundbar.

## 4. Give the activity its keys

The line `remote` names the device that gets the keys. The file `config/home/living-room/activities/watch-tv.activity` is then:

```yaml
hub: remote.living_room
hub name: Watch TV
remote: tv-box
```

Push `Watch TV`. On the page `Remote`, the arrows, the numbers and the channels now go to the box, and the volume goes to the receiver.

Do the same for each other activity that you want in Orac. To turn a lamp off with one of them too, add [a step for the lamp](files.md#lamps-plugs-and-rooms-in-an-activity).

## 5. Correct the keys

On the page `Devices`, open each device, and push each key once. If a key does nothing, the hub has another name for it, or none. Home Assistant has all the names in one file:

1. Open `Settings`, then `Devices & services`, and then `Logitech Harmony Hub`.
2. Push the three dots beside your hub, and then `Download diagnostics`.
3. Open the file with a text editor, and look for the name of the device. Its keys are below `commands`.

That file also says what else runs in your Home Assistant, so do not post it.

This TV has other names for three keys, and it has no `Record` and no `AV 2`. Its file `config/home/living-room/tv.device`:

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

Below `keys` and `inputs`, the word on Orac's page comes first. The name that the hub has for it comes second.

**Does the hub have only `PowerToggle` for your TV?** Then write `without: On, Off`. Never write `Off: PowerToggle`. The hub turns the TV off, and then Orac sends its `Off` too, so the TV would come on again.

## 6. Add the hub to a file that is there

An Apple TV, a Roku or a TV can be in Home Assistant itself, and behind the hub too. Orac has written a file for it already. Add the two lines of the hub there, eg to `config/home/living-room/apple-tv.device`:

```yaml
type: apple-tv
entity: media_player.living_room_apple_tv
hub: remote.living_room
hub name: Apple TV
```

Its `On` and its `Off` go through the hub. Each other key goes to the Apple TV itself, and through the hub if that does not work. Without the two lines, Orac makes an activity of its own for it, `Watch Apple TV`. That one starts no activity of the hub, so eg the receiver can stay off.

## If something is wrong

- **The TV stayed dark, or it stayed on:** push the same tile once more. Orac then sends the TV its `On` or its `Off` again. If its file says `without: On, Off`, open the page of the TV and push `Power` there.
- **The TV stays on after `Off` when you have used an Apple TV:** write `before off: Home` into the file of that activity. The Apple TV then goes to its first page before the hub turns the TV off. One Samsung TV took no `Off` at all while its Apple TV showed the page for AirPlay.
- **The tile gets a red cross:** the hub did not start the activity. Compare its `hub name` with `activity_list`.
- **No key of a device works:** compare its `hub name` with `devices_list`.
- **The cog on the page `Rooms` has a red mark:** Orac cannot read a line. The page `Files` says which one, and why. You can also correct it there.

[The made-up house](../README.md#try-the-made-up-house) has a hub in its living room. [Its files](../priv/made-up-house/home/living-room) are a good example.
