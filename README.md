<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/brand/svg/logo/logo-on-dark.svg">
    <img src="design/brand/svg/logo/logo-on-light.svg" alt="Orac" width="220">
  </picture>
</h1>

Orac is one remote control for the whole house. It is an app or a web page, for phones, tablets, and computers. It controls TVs, players, speakers, lights, and plugs through [Home Assistant](https://www.home-assistant.io). One push on `Watch TV` turns on everything it needs.

You can also tell Orac what you want, or ask it a question. For this, it uses [Claude](https://claude.com), the AI from [Anthropic](https://www.anthropic.com).

![Orac on a phone: the remote of the living room, the rooms of the house, and the lights and devices of the living room](docs/images/orac.png)

## What you need

- Home Assistant 2026.12 or newer. To see your version, open `Settings` and then `About`.
- Home Assistant OS, or a Linux computer with Docker.
- About 45 MB for the download, and 160 MB of memory.
- A key from Anthropic, if you want to use Claude.

For a Mac with Apple silicon and macOS 26 or newer, [download the app](https://github.com/orac-hq/orac/releases/latest/download/Orac.app.zip). [The app](native/apple/Orac/README.md) for iPhone and iPad is not in the App Store yet. Until then, use the web page. Orac's text is in English. Orac has not been tested with Home Assistant on a Raspberry Pi yet.

## Supported devices

| Device                                                                                                            | Buttons                                                        | Tested          |
| ----------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------- | --------------- |
| Apple TV HD and 4K, Roku, and devices on a Harmony Hub                                                            | Full remote                                                    | Yes             |
| Android TV, Google TV, Fire TV, Xbox, and TVs from LG, Panasonic, Philips, Samsung, and Sony, or with Roku inside | Full remote                                                    | Not yet         |
| Older Apple TV                                                                                                    | Full remote, but no On, Off, or volume                         | Not yet         |
| Other TVs, players, and receivers, eg Chromecast and Denon                                                        | On, Off, volume, Play, Pause, and Skip, if the device has them | Not yet         |
| Speakers, eg Sonos                                                                                                | Volume, Mute, Play, Pause, and Skip, if the speaker has them   | Volume and Mute |
| Plugs and switches, eg for a lamp                                                                                 | On and Off                                                     | Yes             |
| Lights                                                                                                            | On, Off, brightness, and colour, if the light has them         | Not yet         |

If your device is not tested yet, please [report which buttons work](https://github.com/orac-hq/orac/issues/new?template=keys.yml). For devices on a Harmony Hub, you write [a few short files](docs/harmony-hub.md).

Only the app for iPhone and iPad shows the picture of a camera. Orac does not control heating, blinds, fans, or a PlayStation. For automations, use Home Assistant.

## Try the made-up house

With Docker, you can try Orac without Home Assistant and without an account:

```bash
docker run --rm --publish 4650:4650 ghcr.io/orac-hq/orac
```

Open <http://localhost:4650>. No real device is connected, so you can push every button. The chat does not use Claude there, and it knows only a few sentences, eg `what is on`. To stop Orac, push Ctrl+C. Your changes are then gone.

## Install Orac

On Home Assistant OS:

1. [Add Orac to your Home Assistant](https://my.home-assistant.io/redirect/supervisor_app/?app=6b29da19_orac&repository_url=https%3A%2F%2Fgithub.com%2Forac-hq%2Forac). If the page asks for an address, type the one that you use for Home Assistant, eg `http://homeassistant.local`.
2. Push `Add`, then `Install`, and then `Start`.
3. Open Orac in the sidebar, as an administrator of Home Assistant. Your areas are the rooms in Orac.
4. Orac asks where each device without an area is, and what your plugs and switches control. If one of them opens a door, a gate, or a garage, choose `It opens a door or a gate`. **Do not push its tile before that.**
5. For phones and tablets, push `Rooms`, then the cog, and turn on `Let phones and tablets in`. The address is below that switch.

[The help](packaging/app/DOCS.md) explains each step, and [how to remove Orac](packaging/app/DOCS.md#take-orac-away).

With Docker, follow the steps in [Orac with Docker](docs/docker.md).

## Security

Orac has no login for phones and tablets at home. Everybody on your home network can push every button. They can also read and change your shopping list and your alarms, and use Claude at your cost. **Never open Orac's port to the internet.** [SECURITY.md](SECURITY.md) explains how to stay safe.

## Claude

With [your own key from Anthropic](packaging/app/DOCS.md#claude), you can write to Orac, eg `turn the TV off` or `put milk on the shopping list`. Orac also answers questions, and searches the web when necessary. With [a voice assistant in Home Assistant](packaging/app/DOCS.md#voice), you can [speak to Orac](docs/voice.md) and set timers. Alarms need a voice device. Voice devices, timers, and alarms have not been tested in a real home yet.

You pay Anthropic for each message. In tests, a written message cost 0.3 to 5 US cents, or 6 to 18 cents with a web search. A spoken one cost less. Orac stops using Claude at US$2 in one day, and you can change this limit.

Your words go to Anthropic as text, with the names of your rooms and devices, and with what is on. The sound of your voice never goes there. [PRIVACY.md](PRIVACY.md) lists everything that goes there, and how long it stays. Without a key, nothing goes there, and all buttons still work.

## Change names and buttons

Each device has a small text file, where you can change its name and its buttons. You can also add your own activities, eg `Good Night` for the whole house. [Your first device](docs/first-device.md) shows how to do it, and [The files of a house](docs/files.md) explains every line.

## Contribute

[CONTRIBUTING.md](CONTRIBUTING.md) explains how you can help. Claude writes most of Orac's code, and Matthew Sinclair decides what goes in. Do not open an issue for a security problem. [Report it in private](SECURITY.md#report-a-problem-in-private).

## Licence

Orac is free, under the [MIT licence](LICENSE).

Orac is not made or approved by Home Assistant, Anthropic, the makers of your devices, or the makers of the TV series Blake's 7. The name comes from the computer in that series.
