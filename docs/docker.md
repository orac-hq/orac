# Orac with Docker

This page is for everybody whose Home Assistant is not a Home Assistant OS, eg because it runs in Docker too. In Home Assistant OS, Orac is an app, and you need nothing from this page.

You need a Linux computer that is always on, with [Docker and Compose](https://docs.docker.com/compose/install/). Best is the one that runs Home Assistant. A NAS that has both should work too, but nobody has tried one yet. Orac needs Home Assistant 2026.12 or newer: `Settings` and `About` there say which version you have.

## Start

1. Put this into a file with the name `compose.yaml`:

   ```yaml
   services:
     orac:
       image: ghcr.io/orac-hq/orac:latest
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
   - `TZ` is [your time zone](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones). Write it as that list does, also the capital letters. Orac takes the time from it. With a wrong name, its clock shows UTC, and it sets no alarm. When Home Assistant has another time zone, an alarm can ring at the wrong time, and Orac says so when you set it.
   - `/PATH_TO_YOUR_CONFIG` is the folder with the configuration of Home Assistant. In the lines for Home Assistant, it stands in front of `:/config`. Orac makes its own folder `orac` there, so a backup of Home Assistant has it too.
   - `HOME_ASSISTANT` stays as it is when Home Assistant runs on this same computer. If not, it is the address, eg `http://192.168.77.5:8123`. You find the number in Home Assistant, under `Settings`, `System` and `Network`. A name such as `homeassistant.local` often does not work inside Docker. If your browser opens Home Assistant only with `https`, write that address, eg `https://my-home.example.org:8123`. Orac needs a certificate there that every browser trusts, so one that you made yourself does not work.
3. In the folder of that file, run `docker compose up --detach orac`.
4. In a browser, open port 4650 of this computer, eg `http://my-computer.local:4650`. If the name does not work, take the address of the computer in its place. Push `Sign in with Home Assistant`, and sign in there as an administrator. You do that once, and then nobody at home has to sign in.
5. Does Orac say "20 devices are not set up yet.", or has its page `Rooms` a last row `Not set up yet`? Push `Set them up`, or that row. Orac then asks where each device is, and what is in a plug or behind a switch. The next two parts say more.
6. Does a plug or a switch open a door, a gate or a garage in your home? Do not push its tile before you have given the answer `It opens a door or a gate`. Some plugs work before the answer, so one push could open the gate.

**The browser in which you have signed in can change your house** for 30 days. Only there, you see `Not set up yet` on the page `Rooms`, and `Files` and `Sign out` behind the cog. In another browser, open `/files` at Orac's address, eg `http://my-computer.local:4650/files`, and sign in there. On a tablet that everybody uses, push `Sign out` when you are done.

A phone or a tablet opens the same address. Everybody on your home network can use Orac there, also a guest. **Never open this port to the internet.**

Orac's page needs iOS or iPadOS 16.4, Chrome 111 or Firefox 128, or a later version. On a phone or a tablet with Android 7 or later, an up-to-date Chrome is new enough. An older iPhone or iPad with version 15 may work too, but nobody has tried one. [The help of the app](../packaging/app/DOCS.md#phones-and-tablets) says how a phone gets an icon for Orac.

## Your rooms

Your areas in Home Assistant are the rooms in Orac, with their lights, plugs, TVs, players and speakers. A player is what plays on a TV, eg an Apple TV, a Roku or a Chromecast. It brings an activity, eg `Watch Apple TV`, and one push on that turns on the TV of the room too. A TV brings one too, eg `Watch Samsung TV`. Beside a player, it does so only when Home Assistant can turn that TV on. [The help of the app](../packaging/app/DOCS.md#help) says which TVs need an automation for that.

In a new Home Assistant, most things have no area yet. Orac lists them at the end of the page `Rooms`, below `Not set up yet`. Only an administrator of Home Assistant sees that, in a browser that has signed in.

1. Push `Not set up yet`. Orac asks about one thing after the other, eg `Where is Bedroom Display?`
2. Push its room. Home Assistant gets that area too. With `New room`, you make a new one, eg `Outside` for the lamps in the garden.
3. Push `Hide it` for a thing that you do not want in Orac. It is then only on the page `Files`.

The arrow beside the question leaves a thing for later. A push beside the card ends the questions, and `Not set up yet` brings back the rest. Was a room wrong? Give the thing another area in Home Assistant, and Orac follows.

A room with nothing for Orac says "Garage has no devices yet.", eg when it has only a gate.

Do you have very many things with no area? On a computer, Home Assistant gives an area to many at once:

1. In Home Assistant, open `Settings`, `Devices & services`, and then `Devices`.
2. Push the key with the small list, `Enter selection mode`, and choose what is in one room.
3. Push `Move to area`, and choose the room. With `Add area`, you make a new one.

Orac shows them a few seconds later.

## Your plugs and switches

What is a light in Home Assistant is one in Orac too. But Orac does not know what a plug or a switch turns on. So after the rooms, it asks that. If you have several, the first question is `Which ones are lamps?` A name such as `Hall Light` has its tick already. Look at each tick, and push `Save`, also when none of them is a lamp.

Then Orac asks about each of the others, eg `What is Fan?`

- **`A lamp`:** it goes on and off with the lights of its room.
- **`It gets hot`,** eg a fan heater or a coffee machine: Orac turns it off after 2 hours.
- **`It stays on`,** eg a freezer: Orac asks before it turns it off.
- **`It opens a door or a gate`:** it is only on the page `Files`, and Claude does not see it.
- **`Something else`,** eg a fan: one push turns it on or off.

Before the answer, a switch does nothing. Its tile says `What is it?`, and a push on it brings the question. Some plugs are an outlet for Home Assistant, eg those with Matter. They work before the answer, and Orac asks before it turns one off.

## The files of your house

Each light, plug, switch, TV, player and speaker in your rooms has a small text file, and Orac writes it. Your answers are in there too. You change a file when you want something else than what you see. With the line `name: Big TV`, a TV gets that name. [This page](files.md) has every line that a file can have.

This is how you change a file:

1. In the browser in which you have signed in, push the cog on the page `Rooms`, and then `Files`.
2. Push the thing. You see the text of its file.
3. Change the text, and push `Save`. It counts at once. If a line is wrong, the page says which one, and why. Often, `Fix it` writes the right line for you.

**Was an answer wrong?** Change it in the file of that thing. Write `type: light` for a lamp, `type: heater` for what gets hot, or `type: switch` for anything else. With the line `ask: Off`, Orac asks before it turns the thing off. With `ask: no`, it goes off with no question, also by voice. To bring back what you have hidden, push its darker tile on the page `Files`, and then `Delete`. Orac then asks about it again.

**Do you have a Harmony Hub?** Orac writes no file for what is behind it. [This page](harmony-hub.md) shows how you write them. Four short files give you a whole remote.

While a file has a mistake, the cog has a red mark.

You can also choose which keys a thing has on its page, and in which row. [This page](first-device.md) does it with one lamp, step by step.

One push can also turn several things on or off, eg all lamps for a film. On the page `Files`, push the name of their room, and then `New group`. Give the group a name, take out what you do not want, and push `Save`. For things in several rooms, push `Home` in place of the room. [This page](files.md#several-things-with-one-push) says more.

You can also open the files with an editor. They are in the folder `orac/config/home`, in the folder with the configuration of Home Assistant. They belong to the user `root`, as those of Home Assistant do, so you may need `sudo` to write there. Orac takes in a file about 2 seconds after you save it. The log calls the folder `/data/config`.

## Cameras

Orac's app for the iPhone and the iPad also shows your cameras, on a phone that an administrator has trusted. [The help for Home Assistant OS](../packaging/app/DOCS.md#cameras) says how. With Docker, the row `Trusted phones` is behind the cog in the browser in which you have signed in. Before you trust a phone there, Orac can ask you to sign in once more. The picture goes from Home Assistant straight to your phone. So Home Assistant needs `network_mode: host` for it, as in its own guide.

## What you type on a TV

When you type a text on a TV with Orac, Home Assistant keeps that text, also a password. It does so for 10 days, or for as long as you have set there. [The help of the app](../packaging/app/DOCS.md#what-you-type-on-a-tv) says how you stop that.

## Claude

Orac does what you write, eg `turn the TV off`, and it answers questions, eg `do I need an umbrella today`. It does that with Claude, the AI from Anthropic. For that you need a key of your own and some credit at Anthropic. Without them, everything else works.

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

Run `docker compose up --detach orac` again, and open Orac again. A microphone now stands at the top right. Push it, and write what you want. On a phone, you can also say it, with the microphone on its keyboard.

`ORAC_CLAUDE_LIMIT` is the limit for one day, in US dollars, for the whole house. With 0, Claude is off. [Privacy](../PRIVACY.md) says what goes to Anthropic. The help of the app also says where the weather comes from, and what more you can do about the cost.

The key is now in `compose.yaml`, so keep that file to yourself.

## Voice

You can also speak to Orac, through a voice assistant in Home Assistant, as [the help of the app](../packaging/app/DOCS.md#voice) says. The voice needs your key for Claude too, and [this page](voice.md) says what you can say. With Docker, these steps come in place of the first one there:

1. If you have no voice assistant yet, start `Whisper` and `Piper`. With Docker, they are two more containers, and [the page of Whisper](https://github.com/OHF-Voice/wyoming-faster-whisper#docker-image) and [the page of Piper](https://github.com/OHF-Voice/wyoming-piper#docker-image) have the commands.
2. In Home Assistant, open `Settings` and `Devices & services`. Push `Add integration`, and choose `Wyoming Protocol`. The host is `localhost`, and the port is `10460`.
3. Do the same for Whisper with the port `10300`, and for Piper with `10200`.

For `localhost`, Home Assistant needs `network_mode: host` too, as in its own guide. If it runs on another computer, the host for Orac is the address of Orac's computer.

At its port `10460`, Orac lets in only its own computer and the one in the line `HOME_ASSISTANT`. So that line needs the address of Home Assistant itself, and not the one of a proxy on another computer. If Home Assistant does not get in, `docker compose logs orac` says which address came.

Whisper writes the words of each command into its log. With Docker, that is the log of its container, and they stay there until you delete the container. Add `--log-driver none` to the command that starts it, and Docker keeps none of them. It then keeps no message about a fault either.

The voice uses the model `haiku`. For the other one, put `ORAC_VOICE_MODEL: sonnet` under `environment`, and run `docker compose up --detach orac` again.

Home Assistant keeps the sound of each answer, and Orac lets it delete what nobody has heard for 90 days. For another number, put eg `ORAC_VOICE_DAYS: 30` there.

## Update, and go back

```bash
docker compose exec orac /opt/orac/bin/orac version
docker compose pull orac
docker compose up --detach orac
```

The first line prints the version that you have, eg `orac 1.0.0`. Write it down, because you need it to go back. The other two leave your Home Assistant as it is, also when it is in the same file. An update changes nothing in the folder `orac`.

To go back, put your old version into the line `image` of `compose.yaml`, eg `image: ghcr.io/orac-hq/orac:1.0.0`. Then run the last line again. When you want the next update, write `latest` there again.

## Take Orac away

1. If you use the voice, open `Settings` and `Voice assistants` in Home Assistant, and there your assistant. Under `Conversation agent`, choose `Home Assistant` again. If `Orac` is under `Speech-to-text` too, choose another one there. Push `Update`. Then open `Settings`, `Devices & services` and `Wyoming Protocol`, and delete the entry `Orac`.
2. Run `docker compose rm --stop orac`, and then take the lines of Orac out of `compose.yaml`.
3. Delete the folder `orac`, in the folder with the configuration of Home Assistant. It has the files of your house and Orac's login.
4. The person who signed in for Orac opens their profile in Home Assistant, and then `Security`. Under `Refresh tokens`, they delete the one with Orac's address.
5. If you have used the voice, Home Assistant still has the sound of Orac's answers. Delete it with the action `Clear TTS cache`, as [the page on the voice](voice.md#what-stays-in-your-home) says.
6. Delete your key for Claude on [platform.claude.com](https://platform.claude.com/keys/api-keys), if nothing else uses it.

## If something does not work

If Orac's page does not open, take the address of the computer in place of its name. If the computer has a firewall, open port 4650 there, as you did with 8123 for Home Assistant.

`docker compose logs orac` shows what Orac says. It can say more: put `ORAC_DETAILED_LOG: "true"` under `environment`, and run `docker compose up --detach orac`. The log then has each push in your home, so take that line out again later.

If you have chosen `Orac` under `Speech-to-text`, and it ends your sentences too early or too late, put `ORAC_MEASURE_VOICE: "true"` there, and run `docker compose up --detach orac`. Home Assistant then ends each command, and the log gets its numbers, with no word of what you said. Take `ORAC_MEASURE_VOICE` out again later, because Orac does not hear when you have finished while it is there.

Orac can say "Orac itself is not signed in as an administrator of Home Assistant." Then somebody else signed in at the start. Do one of these:

- **They become an administrator:** you do that in Home Assistant, under `Settings` and `People`.
- **You sign in for Orac:** first, they open their own profile in Home Assistant, and then `Security`. Under `Refresh tokens`, they delete the one with Orac's address. Orac's page then asks for a new sign-in, and that is yours.

On Fedora, and on other systems with SELinux, Orac can stop at each start with `could not write to file "/data/signing_key.new": permission denied`. Then put `:z` at the end of the line under `volumes`, eg `/PATH_TO_YOUR_CONFIG/orac:/data:z`, and run `docker compose up --detach orac` again.

[The help of the app](../packaging/app/DOCS.md#help) says what to do when something is not answering, or when a TV does not go on. It also says how to open an issue, and what to leave out of it.
