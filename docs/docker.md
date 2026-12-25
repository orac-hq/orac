# Orac with Docker

This page is for everybody whose Home Assistant is not a Home Assistant OS, eg because it runs in Docker too. In Home Assistant OS, Orac is an app, and you need nothing from this page.

You need a Linux computer that is always on, with [Docker and Compose](https://docs.docker.com/compose/install/). Best is the one that runs Home Assistant. Orac needs Home Assistant 2026.12 or newer.

## Start

1. Put this into a file with the name `compose.yaml`:

   ```yaml
   services:
     orac:
       image: ghcr.io/builtwith-orac/orac:latest
       restart: unless-stopped
       stop_grace_period: 60s
       network_mode: host
       environment:
         HOME_ASSISTANT: http://localhost:8123
         TZ: Europe/London
       volumes:
         - /PATH_TO_YOUR_CONFIG/orac:/data
   ```

   If you have such a file for Home Assistant already, put only the lines from `orac:` on into it, below `services:`.

2. Change two lines, or three:
   - `TZ` is [your time zone](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones). Orac takes the time from it.
   - `/PATH_TO_YOUR_CONFIG` is the folder with the configuration of Home Assistant. In the lines for Home Assistant, it stands in front of `:/config`. Orac makes its own folder `orac` there, so a backup of Home Assistant has it too.
   - `HOME_ASSISTANT` stays as it is when Home Assistant runs on this same computer. If not, it is the address, eg `http://192.168.77.5:8123`. You find the number in Home Assistant, under `Settings`, `System` and `Network`. A name such as `homeassistant.local` often does not work inside Docker. If your browser opens Home Assistant only with `https`, write that address, eg `https://my-home.example.org:8123`. Orac needs a certificate there that every browser trusts, so one that you made yourself does not work.
3. In the folder of that file, run `docker compose up --detach orac`.
4. In a browser, open port 4650 of this computer, eg `http://my-computer.local:4650`. If the name does not work, take the address of the computer in its place. Push `Sign in with Home Assistant`, and sign in there as an administrator. You do that once, and then nobody at home has to sign in.
5. Does Orac say "Bedroom is not set up yet." or "Orac is not set up yet."? Then your things have no area in Home Assistant, or they are plugs and switches that need one more line. The next two parts say what to do.
6. Does a plug or a switch open a door, a gate or a garage in your home? Write `show: no` into its file now, as [The files of your house](#the-files-of-your-house) says. Else one push on Orac's page can open it.

Everybody on your home network can then use Orac, also a guest. **Never open this port to the internet.**

Orac's page needs iOS or iPadOS 16.4, Chrome 111 or Firefox 128, or a later version. On a phone or a tablet with Android 7 or later, an up-to-date Chrome is new enough. An older iPhone or iPad with version 15 may work too, but nobody has tried one. [The help of the app](../packaging/app/DOCS.md#phones-and-tablets) says how a phone gets an icon for Orac.

## Your rooms

Your areas in Home Assistant are the rooms in Orac, with their lights, plugs, TVs, players and speakers. A thing with no area is not in Orac. A new Home Assistant has areas such as `Bedroom`, and nothing is in them yet.

On a computer, you can give an area to many things at once:

1. In Home Assistant, open `Settings`, `Devices & services`, and then `Devices`.
2. Push the key with the small list, `Enter selection mode`, and choose what is in one room.
3. Push `Move to area`, and choose the room. With `Add area`, you make a new one.

Orac shows them a few seconds later.

## The files of your house

Each light, plug, switch, TV, player and speaker in your rooms has a small text file, and Orac writes it. In two cases, you change that file:

- **For a plug or a switch,** because Orac does not know what it turns on. Write `type: light` for a lamp, also for a lamp behind a wall switch. Write `type: switch` for something that needs no care. With `type: heater`, for something that gets hot, Orac turns it off after 2 hours. Leave the file of a freezer as it is.
- **For something else than what you see.** With the line `name: Big TV`, a TV gets that name. [This page](files.md) has every line that a file can have.

This is how you change a file:

1. Open `/files` at Orac's address, eg `http://my-computer.local:4650/files`. Push `Sign in with Home Assistant`, and sign in there as an administrator.
2. Push the thing. You see the text of its file.
3. Change the text, and push `Save`. It counts at once. If a line is wrong, the page says which one, and why. Often, `Fix it` writes the right line for you.

This browser stays signed in for 30 days. From then on, `Files` and `Sign out` are behind the cog on the page `Rooms`. On a tablet that everybody uses, push `Sign out` when you are done.

With no `type`, Orac is careful, because a switch can open a gate, and a plug can hold a freezer. Most of them are then only on the page `Files`, as a darker tile. Nobody can turn them on or off, and Claude cannot either. That is so with Shelly, TP-Link, Tasmota, Z-Wave and most of Zigbee. Some plugs are an outlet for Home Assistant, eg those with Matter. They are on the other pages too, and Orac asks before it turns one off.

**Do you have a Harmony Hub?** Orac writes no file for what is behind it. [This page](harmony-hub.md) shows how you write them. Four short files give you a whole remote.

While a file has a mistake, the cog has a red mark.

You can also choose which keys a thing has on its page, and in which row. [This page](first-device.md) does it with one lamp, step by step.

One push can also turn several things on or off, eg all lamps for a film. On the page `Files`, push the name of their room, and then `New group`. Give the group a name, take out what you do not want, and push `Save`. For things in several rooms, push `Home` in place of the room. [This page](files.md#several-things-with-one-push) says more.

You can also open the files with an editor. They are in the folder `orac/config/home`, in the folder with the configuration of Home Assistant. They belong to the user `root`, as those of Home Assistant do, so you may need `sudo` to write there. Orac takes in a file about 2 seconds after you save it. The log calls the folder `/data/config`.

## What you type on a TV

When you type a text on a TV with Orac, Home Assistant keeps that text for 10 days, also a password. [The help of the app](../packaging/app/DOCS.md#what-you-type-on-a-tv) says how you stop that.

## Claude

Push the microphone at the top right, and write what you want, eg `turn the TV off`. Or ask a question, eg `do I need an umbrella today`. On a phone, you can also say it, with the microphone on its keyboard. Orac does it with Claude, the AI from Anthropic. For that you need a key of your own and some credit at Anthropic. Without them, everything else works.

Buy the credit and make the key, as the first two steps under `Claude` in [the help of the app](../packaging/app/DOCS.md#claude) say. Then put two more lines below `TZ` in `compose.yaml`, with as many spaces in front:

```yaml
services:
  orac:
    environment:
      HOME_ASSISTANT: http://localhost:8123
      TZ: Europe/London
      ORAC_CLAUDE_KEY: <your key>
      ORAC_CLAUDE_LIMIT: 2
```

Run `docker compose up --detach orac` again.

`ORAC_CLAUDE_LIMIT` is the limit for one day, in US dollars, for the whole house. With 0, Claude is off. The help of the app also says what Claude gets, and what more you can do about the cost.

The key is now in `compose.yaml`, so keep that file to yourself.

## Voice

You can also speak to Orac, through a voice assistant in Home Assistant, as [the help of the app](../packaging/app/DOCS.md#voice) says. The voice needs your key for Claude too. With Docker, these steps come in place of the first one there:

1. If you have no voice assistant yet, start `Whisper` and `Piper`. With Docker, they are two more containers, and [the page of Whisper](https://github.com/OHF-Voice/wyoming-faster-whisper#docker-image) and [the page of Piper](https://github.com/OHF-Voice/wyoming-piper#docker-image) have the commands.
2. In Home Assistant, open `Settings` and `Devices & services`. Push `Add integration`, and choose `Wyoming Protocol`. The host is `localhost`, and the port is `10460`.
3. Do the same for Whisper with the port `10300`, and for Piper with `10200`.

For `localhost`, Home Assistant needs `network_mode: host` too, as in its own guide. If it runs on another computer, the host for Orac is the address of Orac's computer.

At its port `10460`, Orac lets in only its own computer and the one in the line `HOME_ASSISTANT`. So that line needs the address of Home Assistant itself, and not the one of a proxy on another computer. If Home Assistant does not get in, `docker compose logs orac` says which address came.

Whisper writes the words of each command into its log. With Docker, that is the log of its container, and they stay there until you delete the container. Add `--log-driver none` to the command that starts it, and Docker keeps none of them. It then keeps no message about a fault either.

The voice uses the model `haiku`. For the other one, put `ORAC_VOICE_MODEL: sonnet` under `environment`, and run `docker compose up --detach orac` again.

## Update, and go back

```bash
docker compose exec orac /opt/orac/bin/orac version
docker compose pull orac
docker compose up --detach orac
```

The first line prints the version that you have, eg `orac 1.0.0`. Write it down, because you need it to go back. The other two leave your Home Assistant as it is, also when it is in the same file. An update changes nothing in the folder `orac`.

To go back, put your old version into the line `image` of `compose.yaml`, eg `image: ghcr.io/builtwith-orac/orac:1.0.0`. Then run the last line again. When you want the next update, write `latest` there again.

## Take Orac away

1. If you use the voice, open `Settings` and `Voice assistants` in Home Assistant, and there your assistant. Under `Conversation agent`, choose `Home Assistant` again, and push `Update`. Then open `Settings`, `Devices & services` and `Wyoming Protocol`, and delete the entry `Orac`.
2. Run `docker compose rm --stop orac`, and then take the lines of Orac out of `compose.yaml`.
3. Delete the folder `orac`, in the folder with the configuration of Home Assistant. It has the files of your house and Orac's login.
4. The person who signed in for Orac opens their profile in Home Assistant, and then `Security`. Under `Refresh tokens`, they delete the one with Orac's address.
5. Delete your key for Claude on [platform.claude.com](https://platform.claude.com/keys/api-keys), if nothing else uses it.

## If something does not work

If Orac's page does not open, take the address of the computer in place of its name. If the computer has a firewall, open port 4650 there, as you did with 8123 for Home Assistant.

`docker compose logs orac` shows what Orac says. It can say more: put `ORAC_DETAILED_LOG: "true"` under `environment`, and run `docker compose up --detach orac`. The log then has each push in your home, so take that line out again later.

The page `Files` can say "Orac itself is not signed in as an administrator of Home Assistant." Then somebody else signed in at the start. Do one of these:

- **They become an administrator:** you do that in Home Assistant, under `Settings` and `People`.
- **You sign in for Orac:** first, they open their own profile in Home Assistant, and then `Security`. Under `Refresh tokens`, they delete the one with Orac's address. Orac's page then asks for a new sign-in, and that is yours.

On Fedora, and on other systems with SELinux, Orac can stop at each start with `could not write to file /data/signing_key.new: permission denied`. Then put `:z` at the end of the line under `volumes`, eg `/PATH_TO_YOUR_CONFIG/orac:/data:z`, and run `docker compose up --detach orac` again.

[The help of the app](../packaging/app/DOCS.md#help) says what to do when a TV does not go on, how to open an issue, and what to leave out of it.
