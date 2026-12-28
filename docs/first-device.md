# Your first device

Connect a light, a plug, a switch, a TV, a player or a speaker to Home Assistant. If it has an area there, it is in Orac too, in the room with that name. If not, Orac asks an administrator where it is. For a plug or a switch, Orac also asks what it is. Most devices need nothing more.

This page gives one lamp another name and another panel. You can do it in [the made-up house](../README.md#try-the-made-up-house) first, because nothing real moves there. [The files of a house](files.md) has every line and every word that you can write.

## Open its file

Orac keeps a small text file for each device. Push `Rooms`, then the cog, and then `Files`:

- **In Home Assistant OS,** open Orac in the sidebar for that, as an administrator of Home Assistant.
- **With Docker,** open `/files` at Orac's address, eg `http://my-computer.local:4650/files`. Sign in there as an administrator of Home Assistant.
- **In the made-up house,** everybody can do it.

Each device has a tile there, below the name of its room. Push `Reading Lamp`. You see the text of the file `config/home/living-room/reading-lamp.device`:

```yaml
type: light
entity: light.living_room_reading_lamp
```

`type` says what the device is, and `entity` is its ID in Home Assistant.

## Give it another name

Write one more line, and push `Save`. The file `config/home/living-room/reading-lamp.device`:

```yaml
type: light
entity: light.living_room_reading_lamp
name: Story Lamp
```

Every page of Orac has the new name at once. Home Assistant keeps the old one. To change it in both, change it in Home Assistant, and leave this line out.

## Change its panel

A panel is the page with the keys of a device. On the page `Devices`, the arrow beside the lamp opens it. A lamp that only goes on and off has no arrow, because one push does all of it.

These steps give the lamp a key for On and one for Off, and take its colours away:

1. Open the file of the lamp again. Its tile has the new name now. Push `Change the panel`.
2. Orac asks `Change which panel?` Push `This one`.
3. You see the panel of now as a text, `Brightness, Colours`, and the keys that this text makes.
4. Write these two lines in its place, and push `Save`. That makes the file `config/home/living-room/reading-lamp.orac`:

```text
On, Off
Brightness
```

A line is a row, and a comma puts two things beside each other. On a phone, they can stand below each other. A first row that has only keys stands at the top, beside the name of the lamp, if eg `Brightness` comes below it.

Write the word that is on a key, eg `Off`. `Brightness`, `Colours` and `Volume` each stand for some keys that belong together.

**For all lights at once,** push `Every light` in place of `This one`. That panel is the file `light.orac`, and its tile is at the end of the page `Files`, below `Types`. A light with a panel of its own keeps that one.

**To go back,** push `Delete` on the page of `reading-lamp.orac`. The lamp then has the same panel as every other light. `Delete` on the page of `light.orac` brings back the panel that comes with Orac.

## Move it, hide it, or start again

- **Move it:** give the device another area in Home Assistant. Orac moves its file to that room.
- **Hide it:** write the line `show: no`. The device is then only on the page `Files`. Without that line, it is back.
- **Start again:** push `Delete` on the page of its file. In your own house, Orac then makes a new one. In the made-up house, the lamp is gone. With Docker, the next start brings all files back. With the source, `git checkout priv/made-up-house` does.

## If something is wrong

- **A line is wrong:** a message below the text says which one, and why. Often, `Fix it` writes the right line for you. If you save the wrong line, Orac leaves it out. The cog then has a red mark, and the message is at the top of the page `Files`.
- **A key is dim:** Orac does not know its word, eg `Of`. The panel leaves out what the lamp does not have, eg `Colours` for a lamp with no colours.
- **The device is on no page:** its tile on the page `Files` is darker. Push it, then `Show it`, and then `Save`.
