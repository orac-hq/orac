<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/brand/svg/logo/logo-on-dark.svg">
    <img src="design/brand/svg/logo/logo-on-light.svg" alt="Orac" width="220">
  </picture>
</h1>

Orac is one remote control for the whole house. It is an app or a web page, so it works on a phone, a tablet and a computer. One push on `Watch TV` turns on everything that it needs. You can also tell Orac in your own words what you want, or ask it a question, eg about the weather or the news. The AI behind it is [Claude](https://claude.com), from [Anthropic](https://www.anthropic.com). Orac reaches the devices through [Home Assistant](https://www.home-assistant.io), and it makes its pages by itself, from your areas there.

![Orac on a phone: the remote of the living room, the rooms of the house, and the lights and devices of the living room](docs/images/orac.png)

Orac runs TVs, players, speakers, lights and plugs. So far, it runs no heating, no blinds and no fans. The picture of a camera shows only in [Orac's app for the iPhone and the iPad](native/apple/Orac/README.md), which is not in the App Store yet. What should happen by itself, eg at sunset, stays an automation in Home Assistant. Orac is free. It needs Home Assistant 2026.12 or newer: `Settings` and `About` there say which version you have. Orac runs on Home Assistant OS or in Docker. It downloads about 45 MB, and it uses about 160 MB of memory. Its program runs on a Raspberry Pi 5 too, but nobody has tried it there in Docker or with a real Home Assistant yet. Its own words are in English, and the names of your rooms and devices can be in any language.

## Your TV and your player

Orac reaches a device through Home Assistant, also one behind a Harmony Hub.

| Device                                                                                                                              | What it has in Orac                                                         |
| ----------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- |
| Apple TV HD or 4K, Roku, and what is behind a Harmony Hub                                                                           | A whole remote                                                              |
| An older Apple TV, Android TV, Google TV, Fire TV, Xbox, and a TV from LG, Panasonic, Philips, Samsung or Sony, or with Roku inside | A whole remote (not tried yet)                                              |
| Every other TV or player in Home Assistant, eg a TV from Vizio or a Chromecast, but no PlayStation                                  | On, Off and the volume, and also Play, Pause, Stop and Skip (not tried yet) |
| A speaker in Home Assistant, eg a Sonos                                                                                             | The volume and Mute, and also Play, Pause, Stop and Skip (not tried yet)    |
| A receiver or a radio in Home Assistant, eg one from Denon                                                                          | The same as a speaker, and also On and Off (not tried yet)                  |

"Not tried yet" means that nobody has pushed these keys at a real device. If you have one, [you can help](CONTRIBUTING.md#add-a-type-for-your-tv-or-your-player).

For what is behind a Harmony Hub, you write [some short files](docs/harmony-hub.md). Orac writes all the others.

## Try the made-up house

With Docker, you can try Orac in a made-up house, with no device and no account:

```bash
docker run --rm --publish 4650:4650 ghcr.io/orac-hq/orac
```

Open <http://localhost:4650>. Nothing real moves there, so you can push every key. Push `Watch TV`, or push `Devices` for the lights. Push the microphone at the top right, and write `what is on`: a stand-in answers there in place of Claude. Ctrl+C stops Orac again, and what you changed there is gone.

## Install it on Home Assistant OS

1. [Open Orac in your Home Assistant](https://my.home-assistant.io/redirect/supervisor_app/?app=6b29da19_orac&repository_url=https%3A%2F%2Fgithub.com%2Forac-hq%2Forac). This link goes through Home Assistant's own site. The first time, that site asks for the address of your Home Assistant. Write what your browser shows, eg `http://homeassistant.local`. Home Assistant then asks if you want to add Orac's repository: push `Add`.
2. Push `Install`, and then `Start`. Orac puts itself into the sidebar.
3. Open Orac there, as an administrator of Home Assistant. Your areas are its rooms. For each device with no area, Orac asks where it is. A player is what plays on a TV, eg an Apple TV, a Roku or a Chromecast. Each one brings an activity, eg `Watch Apple TV`. A TV can bring one too, eg `Watch TV`.
4. Orac also asks what is in a plug or behind a switch. Does one of them open a door, a gate or a garage? Do not push its tile before you have given the answer `It opens a door or a gate`. [The help of the app](packaging/app/DOCS.md#your-plugs-and-switches) has all the answers.
5. For the phones and tablets at home, push `Rooms`, then the cog, and turn on `Let phones and tablets in`. The address for them then stands below that switch. [The help of the app](packaging/app/DOCS.md#phones-and-tablets) says how a phone gets an icon for Orac.

If Orac is not for you, push the three dots beside `Controls` on its page in Home Assistant, and then `Uninstall`. The help says [what else to do](packaging/app/DOCS.md#take-orac-away).

## Install it with Docker

[Orac with Docker](docs/docker.md) has the steps: a few lines for `compose.yaml`, your own values in two of them, and one push on `Sign in with Home Assistant`.

## Who can open it

In the sidebar, each person has signed in to Home Assistant. For the phones and tablets at home, Orac has no login. So everybody on your home network can push every key, also a guest. They can also write to Orac, eg to read or change the shopping list and the alarms, and you pay Anthropic for that. **Never open Orac's port to the internet.** [SECURITY.md](SECURITY.md) says how to stay safe.

## Ask Orac

Orac does what you write, eg `turn the TV off`, and it answers questions, eg `do I need an umbrella today`. For news, opening hours and much else, it searches the web. It also uses the shopping list of Home Assistant, eg with `put milk on the shopping list`. If you have a voice assistant in Home Assistant, you can also say it, and set timers. With a voice device, you can set alarms too. Orac does all of it with Claude, the AI from Anthropic. For that you need a key of your own and some credit at Anthropic. With the key, a microphone stands at the top right of the page: push it, and write. The help of the app says [how to get the key](packaging/app/DOCS.md#claude), and [how to add the voice](packaging/app/DOCS.md#voice). [Speak to Orac](docs/voice.md) says what you can say then.

What you write or say goes to Anthropic as text, with the names of your rooms and devices, and with what is on. The sound of your voice never goes there. [PRIVACY.md](PRIVACY.md) says what else goes there, when, and how long it stays.

In our tests, a message cost 0.3 to 5 US cents, and one with a search 6 to 18 cents. By voice, a sentence cost less than 0.2 cents, and one with a search 4 to 9 cents. At US$2 in one day, Claude stops, and you can change that limit. Without a key, everything else works, and Orac then talks only to your Home Assistant.

## Change a name or a panel

Each device has a small text file, and one line in it changes a name, a key or a whole panel. An administrator of Home Assistant can change it on Orac's page `Files`, and also make an activity there, eg `Good Night` for the whole house. [Your first device](docs/first-device.md) shows how. [The files of a house](docs/files.md) has every line.

## Check who made it

You do not need this to use Orac. GitHub builds Orac from the files on this page, and signs what it has built. With [GitHub's command line](https://cli.github.com), you can check that the newest Orac has this signature. For yours, write its version in place of `latest`, eg `0.1.2`:

```bash
gh attestation verify oci://ghcr.io/orac-hq/orac:latest -R orac-hq/orac
```

## Help with Orac

Claude writes most of Orac's code, and Matthew Sinclair decides what goes in. [CONTRIBUTING.md](CONTRIBUTING.md) says how you can help. If you find a security problem, do not open an issue. [SECURITY.md](SECURITY.md) says how to report it in private.

## Licence

Orac is under the [MIT licence](LICENSE).

Orac is a project of its own. Nobody from Home Assistant, from Anthropic or from a maker of your devices made it or approved it. Its name comes from the computer in the series Blake's 7, and nobody from the series made or approved Orac either.
