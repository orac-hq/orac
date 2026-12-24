# Orac with Docker

This page is for everybody whose Home Assistant is not a Home Assistant OS, eg because it runs in Docker too. In Home Assistant OS, Orac is an app, and you need nothing from this page.

You need a Linux computer that is always on, with [Docker and Compose](https://docs.docker.com/compose/install/). Best is the one that runs Home Assistant.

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
   - `TZ` is [your time zone](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones).
   - `/PATH_TO_YOUR_CONFIG` is the folder with the configuration of Home Assistant. Orac makes its own folder `orac` there, so a backup of Home Assistant has it too.
   - `HOME_ASSISTANT` stays as it is when Home Assistant runs on this same computer. If not, it is the address, eg `http://192.168.77.5:8123`. You find the number in Home Assistant, under `Settings`, `System` and `Network`. A name such as `homeassistant.local` often does not work inside Docker.
3. In the folder of that file, run `docker compose up --detach orac`.
4. In a browser, open port 4650 of this computer, eg `http://my-computer.local:4650`. Push `Sign in with Home Assistant`, and sign in there as an administrator. You do that once, and then nobody at home has to sign in.

Everybody on your home network can then use Orac, also a guest. **Never open this port to the internet.**

## The files of your house

Your areas in Home Assistant are the rooms in Orac, with their lights, plugs, TVs, players and speakers. If one is missing, give it an area in Home Assistant. With no area at all, Orac says "Orac is not set up yet." Then make your first area in Home Assistant, under `Settings` and `Areas, labels & zones`.

Each of them has a small text file, and Orac writes it. In three cases, you change that file:

- **For a plug,** because Orac does not know what is in it. Until you say it, Orac asks before it turns the plug off, because a freezer can be in it. So leave the file of a freezer as it is. Write `type: light` for a lamp, and `type: switch` for something that needs no care. With `type: heater`, for something that gets hot, Orac turns it off after 2 hours.
- **For a switch that is no plug,** because it can open a door or a gate. With no `type` in its file, nobody can push it in Orac, and Claude cannot either. If you want that, write a `type`. If your gate is on a page all the same, Home Assistant calls its switch a plug. Then write `show: no` into its file.
- **For something else than what you see.** With the line `name: Big TV`, a TV gets that name. [This page](files.md) has every line that a file can have.

This is how you change a file:

1. Open `/files` at Orac's address, eg `http://my-computer.local:4650/files`. Push `Sign in with Home Assistant`, and sign in there as an administrator.
2. Push the thing. You see the text of its file.
3. Change the text, and push `Save`. It counts at once. If a line is wrong, the page says which one, and what to write.

This browser stays signed in for 30 days, and `Files` is behind the cog on the page `Rooms` now. `Sign out` is there too. Push it when you are done on a tablet that everybody uses.

On the page `Files`, a darker tile is a thing that Orac shows nowhere else, eg a switch with no `type`. While a file has a mistake, the cog has a red mark.

With a file of your own, one push turns several things on or off. [This example](files.md#several-things-with-one-push) says what to write. The page cannot make a new file yet, so you make it in the folder `orac/config/home`, in the folder with the configuration of Home Assistant. Each room has a folder there. The files belong to the user `root`, as those of Home Assistant do, so you may need `sudo` to write there.

Orac takes in a new file about 2 seconds after you save it. The log calls the folder `/data/config`.

## Claude

Push the microphone at the top right, and write what you want, eg `turn the TV off`. Claude, the AI from Anthropic, does it. For that you need a key of your own and some credit at Anthropic. Without them, everything else works.

Make the key as the first step under `Claude` in [the help of the app](../packaging/app/DOCS.md#claude) says. Then put two more lines into `compose.yaml`, so that this part has four, and run `docker compose up --detach orac` again:

```yaml
environment:
  HOME_ASSISTANT: http://localhost:8123
  TZ: Europe/London
  ORAC_CLAUDE_KEY: <your key>
  ORAC_CLAUDE_LIMIT: 2
```

`ORAC_CLAUDE_LIMIT` is the limit for one day, in US dollars, for the whole house. With 0, Claude is off. The help of the app also says what Claude gets, and what more you can do about the cost.

The key is now in `compose.yaml`, so keep that file to yourself.

## Voice

If you have a voice assistant in Home Assistant, you can also speak to Orac, as [the help of the app](../packaging/app/DOCS.md#voice) says. With Docker, only the first step is different:

1. In Home Assistant, open `Settings` and `Devices & services`. Push `Add integration`, and choose `Wyoming Protocol`.
2. The host is `localhost`, and the port is `10460`. This needs `network_mode: host` for Home Assistant too, as in its own guide. If Home Assistant runs on another computer, the host is the address of Orac's computer.

At that port, Orac lets in only its own computer and the one in the line `HOME_ASSISTANT`. So that line needs the address of Home Assistant itself, and not the one of a proxy on another computer. If Home Assistant does not get in, `docker compose logs orac` says which address came.

The voice uses the model `haiku`. For the other one, put `ORAC_VOICE_MODEL: sonnet` under `environment`, and run `docker compose up --detach orac` again.

## Update, and go back

```bash
docker compose pull orac
docker compose up --detach orac
```

With `orac` at the end, both commands leave your Home Assistant as it is, also when it is in the same file. An update changes nothing in the folder `orac`.

To go back, write the version that you had into `compose.yaml` in place of `latest`, eg `orac:1.0.0`, and run the second line again. Write `latest` again when you want the next update.

## If something does not work

`docker compose logs orac` shows what Orac says. It can say more: put `ORAC_DETAILED_LOG: "true"` under `environment`, and run `docker compose up --detach orac`. The log then has each push in your home, so take that line out again later.

The page `Files` can say "Orac itself is not signed in as an administrator of Home Assistant." Then somebody else signed in at the start. Make that person an administrator in Home Assistant, under `Settings` and `People`. Or they delete Orac's login, as [SECURITY.md](../SECURITY.md) says, and then you sign in.

On Fedora, and on other systems with SELinux, Orac can stop at each start with `could not write to file /data/signing_key.new: permission denied`. Then put `:z` at the end of the line under `volumes`, eg `/PATH_TO_YOUR_CONFIG/orac:/data:z`, and run `docker compose up --detach orac` again.

[The help of the app](../packaging/app/DOCS.md#help) says how to open an issue, and what to leave out of it.
