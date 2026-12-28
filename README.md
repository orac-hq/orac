<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/brand/svg/logo/logo-on-dark.svg">
    <img src="design/brand/svg/logo/logo-on-light.svg" alt="Orac" width="220">
  </picture>
</h1>

Orac is one remote control for the whole house. It is an app or a web page, so it works on a phone, a tablet and a computer. One push on `Watch TV` turns on everything that it needs. You can also tell Orac in your own words what you want, or ask it a question, eg about the weather or the news. The AI behind it is Claude, from Anthropic. Orac reaches the devices through [Home Assistant](https://www.home-assistant.io).

![Orac on a phone: the remote of the living room, the rooms of the house, and the lights and devices of the living room](docs/images/orac.png)

**Orac is not ready for your house yet.** There is no release. So far it runs TVs, players, speakers, lights and plugs. But you can try it now in a made-up house, with no device and no account.

## Your TV and your player

Orac reaches a device through Home Assistant, also one behind a Harmony Hub.

| Device                                                                                                           | What it has in Orac                                                   |
| ---------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| Apple TV, Roku, and what is behind a Harmony Hub                                                                 | A whole remote                                                        |
| Android TV, Google TV, Fire TV, Xbox, and a TV from LG, Panasonic, Philips, Samsung or Sony, or with Roku inside | A whole remote (not tried yet)                                        |
| Every other TV or player in Home Assistant, eg a TV from Vizio or a Chromecast                                   | On, Off and the volume, and also Play, Pause and Skip (not tried yet) |
| A speaker in Home Assistant, eg a Sonos                                                                          | The volume and Mute, and also Play, Pause and Skip (not tried yet)    |
| A receiver or a radio in Home Assistant, eg one from Denon                                                       | The same as a speaker, and also On and Off (not tried yet)            |

"Not tried yet" means that nobody has pushed these keys at a real device. If you have one, [you can help](CONTRIBUTING.md#add-a-type-for-your-tv-or-your-player).

For what is behind a Harmony Hub, you write [some short files](docs/harmony-hub.md). Orac writes all the others.

## Try the made-up house

You need Elixir 1.20.5 and Erlang 29.2.1. [mise](https://mise.jdx.dev) and [asdf](https://asdf-vm.com) read both versions from the file `.tool-versions`. With mise, run `mise install` after `cd orac`.

```bash
git clone https://github.com/orac-hq/orac.git
cd orac
mix setup
mix phx.server
```

`mix setup` needs the internet. Then open <http://localhost:4640>. Nothing real moves there, so you can push every key:

1. Push `Watch TV`. The keys light up, and plus turns the volume up.
2. Push `Rooms` to see what is on in each room. Push `Devices` for the lights, the plugs and the other devices of one room. There, the arrow beside `Reading Lamp` opens its brightness and its colours.
3. Push the microphone at the top right, and write `what is on` or `off`. A stand-in answers here in place of Claude. It knows only a few words, and it costs nothing.
4. This house is made of small text files. Push `Rooms`, then the cog, and then `Files`. Push `Reading Lamp` there, write `name: Story Lamp` below the last line, and push `Save`. The page `Devices` has the new name at once. Take the line out again, push `Save`, and the old name is back. The files are in [`priv/made-up-house`](priv/made-up-house), so a text editor works too.

Your own house gets such files too. [Your first device](docs/first-device.md) gives one lamp another name and another panel, step by step. [The files of a house](docs/files.md) has every line that you can write.

## Open it on a phone

At first, only your own computer can open the page. This start lets in the phones and tablets on your home network:

```bash
LISTEN_ALL=1 mix phx.server
```

On the phone, use the name or the address of your computer, eg `http://my-computer.local:4640`. Orac has no login, so everybody on that network can open the page. Never open this port to the internet.

## Help with Orac

[CONTRIBUTING.md](CONTRIBUTING.md) says how you can help. If you find a security problem, do not open an issue. [SECURITY.md](SECURITY.md) says how to report it in private.

## Licence

Orac is under the [MIT licence](LICENSE).

Orac is a project of its own. Nobody from Home Assistant, from Anthropic or from a maker of your devices made it or approved it. Its name comes from the computer in the series Blake's 7, and nobody from the series made or approved Orac either.
