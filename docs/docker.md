# Orac with Docker

Use this page if your Home Assistant is not Home Assistant OS, eg because it runs in Docker too. With Home Assistant OS, Orac is an app.

You need:

- A Linux computer that is always on, with [Docker and Compose](https://docs.docker.com/compose/install/). The best one is the computer that runs Home Assistant. A NAS has not been tested.
- Home Assistant 2026.12 or newer. To see your version, open `Settings` and then `About`.

## Start

1. Put this into a file with the name `compose.yaml`. If you have such a file for Home Assistant already, add only the lines from `orac:` on, below `services:`.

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

2. Change these lines:
   - `TZ` is [your time zone](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones). Write it exactly as in that list. With a wrong name, Orac's clock shows UTC, and it sets no alarm. Use the same time zone as Home Assistant. If the two are different, an alarm can ring at the wrong time.
   - `/PATH_TO_YOUR_CONFIG` is the folder with the configuration of Home Assistant. In the lines for Home Assistant, it is the part before `:/config`. Orac makes its own folder `orac` there, so a backup of Home Assistant contains it.
   - `HOME_ASSISTANT` is the address of Home Assistant. Keep it if Home Assistant runs on this computer. If not, write its address with the number, eg `http://192.168.77.5:8123`. You find the number in Home Assistant, under `Settings`, `System`, and `Network`. A name such as `homeassistant.local` often does not work inside Docker. If your browser opens Home Assistant only with `https`, write that address, eg `https://my-home.example.org:8123`. Every browser has to trust its certificate, so one that you made yourself does not work.
3. In the folder with `compose.yaml`, run `docker compose up --detach orac`.
4. In a browser, open port 4650 of this computer, eg `http://my-computer.local:4650`. If the name does not work, use the number of the computer. Push `Sign in with Home Assistant`, and sign in as an administrator. Orac keeps this login, so nobody else at home has to sign in.
5. If Orac says eg "20 devices are not set up yet.", push `Set them up`. Orac then asks where each device without an area is, and what your plugs and switches control.
6. If a plug or a switch opens a door, a gate, or a garage, choose `It opens a door or a gate`. **Do not push its tile before that.** Some plugs work before you answer, so one push could open the gate.

Phones and tablets open the same address. Everybody on your home network can use Orac there, including guests. **Never open this port to the internet.**

## Read the help of the app too

[The help of the app](../packaging/app/DOCS.md) is written for Home Assistant OS, but most of it is the same with Docker:

- [Your rooms](../packaging/app/DOCS.md#your-rooms), [your plugs and switches](../packaging/app/DOCS.md#your-plugs-and-switches), and [the files of your house](../packaging/app/DOCS.md#the-files-of-your-house)
- [An icon for Orac on a phone](../packaging/app/DOCS.md#phones-and-tablets)
- [What Claude can do, and what it costs](../packaging/app/DOCS.md#claude)
- [What Home Assistant keeps when you type on a TV](../packaging/app/DOCS.md#what-you-type-on-a-tv)
- [Help if something does not work](../packaging/app/DOCS.md#help)

With Docker, this is different:

- Orac is not in the sidebar of Home Assistant. Use the browser in which you have signed in. For 30 days, you can change your house there. Only this browser shows `Not set up yet` on the page `Rooms`, and `Files` and `Sign out` behind the cog. In another browser, open `/files` at Orac's address, eg `http://my-computer.local:4650/files`, and sign in. On a tablet that everybody uses, push `Sign out` when you are done.
- Orac has no page `Configuration`. You write [the settings](#settings) into `compose.yaml`.
- The files of your house are in the folder `orac/config/home`, in the folder with the configuration of Home Assistant. You can also change them with an editor. They belong to the user `root`, so you may need `sudo`. Orac reads a file about 2 seconds after you save it.

## Claude

1. Buy credit and make a key, as the first two steps under `Claude` in [the help of the app](../packaging/app/DOCS.md#claude) say.
2. Add two lines below `TZ` in `compose.yaml`, with the same number of spaces in front:

   ```yaml
   services:
     orac:
       environment:
         HOME_ASSISTANT: http://localhost:8123
         TZ: Europe/London
         ORAC_CLAUDE_KEY: <your key>
         ORAC_CLAUDE_LIMIT: 2
   ```

3. Run `docker compose up --detach orac`, and open Orac again. Push the microphone at the top right, and write what you want.

The key is in `compose.yaml` now, so do not show that file to anybody. [Privacy](../PRIVACY.md) says what goes to Anthropic.

## Voice

[The help of the app](../packaging/app/DOCS.md#voice) says how to connect the voice. With Docker, these steps replace the first one there:

1. If you have no voice assistant yet, start `Whisper` and `Piper` as two more containers. [The page of Whisper](https://github.com/OHF-Voice/wyoming-faster-whisper#docker-image) and [the page of Piper](https://github.com/OHF-Voice/wyoming-piper#docker-image) have the commands.
2. In Home Assistant, open `Settings` and `Devices & services`. Push `Add integration`, and choose `Wyoming Protocol`. For Orac, the host is `localhost`, and the port is `10460`.
3. Do the same for Whisper with the port `10300`, and for Piper with `10200`.

For `localhost`, Home Assistant needs `network_mode: host`, as in its own guide. If it runs on another computer, the host for Orac is the address of Orac's computer.

At the port `10460`, Orac lets in only its own computer and the one in the line `HOME_ASSISTANT`. So this line needs the address of Home Assistant itself. With the address of a proxy, the voice does not work. If Home Assistant does not get in, `docker compose logs orac` says which address came.

Whisper writes the words of each command into its log. With Docker, they stay in the log of its container until you delete the container. To keep none of them, add `--log-driver none` to the command that starts it. Docker then keeps no message about a fault either.

## Settings

Write these lines below `environment` in `compose.yaml`, and run `docker compose up --detach orac` after a change.

| Line                         | What it does                                                                                                                                                                                                                                          |
| ---------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ORAC_CLAUDE_KEY`            | Your key for Claude.                                                                                                                                                                                                                                  |
| `ORAC_CLAUDE_LIMIT: 2`       | The limit for one day, in US dollars, for the whole house. With `0`, Claude is off.                                                                                                                                                                   |
| `ORAC_VOICE_MODEL: sonnet`   | The model for the voice, `haiku` or `sonnet`. `sonnet` costs about 15 times as much. Without this line, it is `haiku`.                                                                                                                                |
| `ORAC_VOICE_DAYS: 30`        | Home Assistant keeps the sound of each answer, and Orac lets it delete what was not played for 30 days. Without this line, it is 90 days.                                                                                                             |
| `ORAC_DETAILED_LOG: "true"`  | The log also has each push in your home. Use this to find a fault, and remove the line again later.                                                                                                                                                   |
| `ORAC_MEASURE_VOICE: "true"` | Use this if you have chosen `Orac` under `Speech-to-text`, and it ends a spoken command too early or too late. Home Assistant then decides when your command is over, and the log gets its length and its longest pause. Remove the line again later. |

## Cameras

[See a camera in Orac](cameras.md) has the steps. Open `Trusted phones` in the browser in which you have signed in. Orac can ask you to sign in once more there. The picture goes from Home Assistant straight to your phone, so Home Assistant needs `network_mode: host`, as in its own guide.

## Update, and go back

```bash
docker compose exec orac /opt/orac/bin/orac version
docker compose pull orac
docker compose up --detach orac
```

The first line prints your version, eg `orac 1.0.0`. Write it down, because you need it to go back. The other two lines update Orac. They change nothing in your Home Assistant and nothing in the folder `orac`.

To go back, write your old version into the line `image` of `compose.yaml`, eg `image: ghcr.io/orac-hq/orac:1.0.0`. Then run the last line again. For the next update, write `latest` there again.

## Take Orac away

1. If you use the voice, open `Settings` and `Voice assistants` in Home Assistant, and then your assistant. Under `Conversation agent`, choose `Home Assistant`. If `Orac` is under `Speech-to-text` too, choose another one there. Push `Update`. Then open `Settings`, `Devices & services`, and `Wyoming Protocol`, and delete the entry `Orac`.
2. Run `docker compose rm --stop orac`, and then remove the lines of Orac from `compose.yaml`.
3. Delete the folder `orac`, in the folder with the configuration of Home Assistant. It has the files of your house and Orac's login.
4. The person who signed in for Orac opens their profile in Home Assistant, and then `Security`. Under `Refresh tokens`, they delete the one with Orac's address.
5. If you have used the voice, Home Assistant still has the sound of Orac's answers. Delete it with the action `Clear TTS cache`, as [the page on the voice](voice.md#what-stays-in-your-home) says.
6. Delete your key for Claude on [platform.claude.com](https://platform.claude.com/keys/api-keys), if nothing else uses it.

## If something is wrong

- If Orac's page does not open, use the number of the computer in place of its name. If the computer has a firewall, open port 4650 there, as you did with 8123 for Home Assistant.
- `docker compose logs orac` shows the log of Orac. With `ORAC_DETAILED_LOG`, it says more.
- If Orac says "Orac itself is not signed in as an administrator of Home Assistant.", somebody who is no administrator signed in at the start. Make this person an administrator, in Home Assistant under `Settings` and `People`. Or sign in for Orac yourself: first, the other person deletes Orac's login, as step 4 of [Take Orac away](#take-orac-away) says. Orac's page then asks for a new sign-in.
- On Fedora, and on other systems with SELinux, Orac can stop at each start with `could not write to file "/data/signing_key.new": permission denied`. Then put `:z` at the end of the line under `volumes`, eg `/PATH_TO_YOUR_CONFIG/orac:/data:z`, and run `docker compose up --detach orac` again.
