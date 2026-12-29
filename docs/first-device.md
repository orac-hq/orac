# Your first device

If a device has an area in Home Assistant, it is in Orac too, in the room with that name. If not, Orac asks an administrator where it is. It also asks what a plug or a switch controls, and a switch does nothing before that. Most devices need nothing more.

On this page, you change the name and the buttons of one lamp. You can try it in [the made-up house](../README.md#try-the-made-up-house) first, because no real device is connected there. [The files of a house](files.md) explains every line that you can write.

## Open its file

Each device has a small text file. To see the files, push `Rooms`, then the cog, and then `Files`.

- With Home Assistant OS, open Orac in the sidebar for this, as an administrator of Home Assistant.
- With Docker, open `/files` at Orac's address, eg `http://my-computer.local:4650/files`. Sign in as an administrator of Home Assistant.
- In the made-up house, everybody can open the files.

Push `Reading Lamp`. You see the text of the file `config/home/living-room/reading-lamp.device`:

```yaml
type: light
entity: light.living_room_reading_lamp
```

`type` says what the device is, and `entity` is its ID in Home Assistant.

## Change its name

Add the line `name`, and push `Save`. This is the new text of `config/home/living-room/reading-lamp.device`:

```yaml
type: light
entity: light.living_room_reading_lamp
name: Story Lamp
```

Every page of Orac shows the new name at once. Home Assistant keeps the old one. To change it in both, change it in Home Assistant, and do not write this line.

## Change its buttons

The panel of a device says which buttons are on its page. To open this page, push the arrow beside the lamp on the page `Devices`. A lamp that only goes on and off has no arrow.

These steps give the lamp the buttons `On` and `Off`, and remove its colours:

1. Open the file of the lamp again. Its tile has the new name now. Push `Change the panel`.
2. Orac asks `Change which panel?` Push `This one`.
3. The text of the panel is `Brightness, Colours`. You also see the buttons that it makes.
4. Write the two lines below in its place, and push `Save`.

This makes the file `config/home/living-room/reading-lamp.orac`:

```text
On, Off
Brightness
```

Each line is a row, and a comma puts two buttons beside each other. Write the word that is on a button, eg `Off`. `Brightness` and `Colours` each stand for several buttons.

To change all lights at once, push `Every light` in place of `This one`. This makes the file `light.orac`. Its tile is at the end of the page `Files`, below `Types`. A light with its own panel keeps that panel.

To undo a change, push `Delete` on the page of `reading-lamp.orac`. The lamp then has the same panel as every other light. `Delete` on the page of `light.orac` brings back the panel that comes with Orac.

## Move it, hide it, or start again

- To move the device, give it another area in Home Assistant. It is then in that room in Orac too.
- To hide it, add the line `show: no`. The device is then only on the page `Files`. To see it again, remove this line.
- To start again, push `Delete` on the page of its file. In your own house, Orac then makes a new file. In the made-up house, the lamp is gone. There, the next start with Docker brings all files back. If you run it from the source, `git checkout priv/made-up-house` does this.

## If something is wrong

- If a line is wrong, a message below the text says which one, and why. Often, `Fix it` corrects it. If you save a wrong line, Orac ignores it, and the cog has a red mark. If `type` or `entity` is wrong, Orac ignores the whole file.
- If Orac does not know a word in the new panel, eg `Of`, its button is dim. A button that the lamp cannot have, eg `Colours` for a lamp with no colours, is not on the panel.
- If no other page shows the device, its tile on the page `Files` is darker. Push the tile, then `Show it`, and then `Save`.
