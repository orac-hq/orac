# Help with Orac

You can help in four ways:

- **Try the made-up house,** as the [README](README.md) says. Open an issue for each step that does not work, and for each sentence that you do not understand.
- **Report a mistake.** Open an issue with the steps in the made-up house, what you expected, and what happened. For a security problem, read [SECURITY.md](SECURITY.md) first.
- **Try the keys of your TV or your player,** or add those of a new make, [as below](#add-a-type-for-your-tv-or-your-player).
- **Send a small fix** as a pull request.

For a bigger change, open an issue before you write the code. Then nobody works on something that does not fit, or that somebody else has begun.

## What happens with a pull request

One person looks after Orac. Each pull request waits until that person has time to read it and to decide. That can take long, and this page promises no date.

Your change comes under the [MIT licence](LICENSE), like the rest of Orac. You sign nothing.

## Start Orac from its source

You need Elixir 1.20.5 and Erlang 29.2.1. [mise](https://mise.jdx.dev) and [asdf](https://asdf-vm.com) read both versions from the file `.tool-versions`. With mise, run `mise install` after `cd orac`.

```bash
git clone https://github.com/orac-hq/orac.git
cd orac
mix setup
mix phx.server
```

`mix setup` needs the internet. Then open <http://localhost:4640>. That is the made-up house, and nothing real moves there. A stand-in answers in place of Claude. It knows only a few words, and it costs nothing. The files of this house are in `priv/made-up-house`. Change one in a text editor, and the page changes about 2 seconds after you save it.

At first, only your own computer can open the page. This start lets in the phones and tablets on your home network:

```bash
LISTEN_ALL=1 mix phx.server
```

On the phone, use the name or the address of your computer, eg `http://my-computer.local:4640`. Orac has no login, so everybody on that network can open the page. Never open this port to the internet.

## Run the tests

Run this before each commit:

```bash
mix precommit
```

It compiles Orac, takes what nobody uses any more out of `mix.lock`, writes the tables of [docs/files.md](docs/files.md) from the code, formats the code, and runs all the tests. They need no device and no account, and they run on macOS and on Linux. GitHub runs the same checks for each pull request.

## Change the look

Read the [design system](design/system/README.md) first. It has the rules, the colours, and each part in each of its states. After your change, draw its page again, as the last part of it says.

## Make one file with all of Orac

```bash
bin/devbin build
```

This makes `dist/orac`. The file runs with no Elixir and no Erlang, on a computer of the same kind as yours. A Mac needs macOS 15 or newer. On Linux, the file has run only on Ubuntu 24.04 so far, with an Intel or AMD processor.

The build needs Rust 1.89 or newer, and on a Mac also bash 5 from Homebrew.

Start `dist/orac`, and open <http://localhost:4650>. It lets in your home network from the first start.

## Make the image for Docker and Home Assistant OS

```bash
bin/devbin image
test/release.zsh 4655 orac:latest
```

The first command makes the image `orac:latest`, for a processor like yours. It needs Docker or Podman, and on a Mac also bash 5 from Homebrew. The second one tests it: it starts the image on port 4655, opens the page of the made-up house, and stops the image again. It needs zsh.

A person can go back to the release before, so that one has to read each file that the new Orac writes. `test/way-back.zsh 4655 orac:latest` tries that.

The words that a person reads in Home Assistant are in `packaging/app`. From these and from `CHANGELOG.md`, `bin/devbin app` makes `dist/app`, the folder that Home Assistant OS reads.

For each pull request that changes the image, GitHub runs these tests and goes further. It starts Orac with the lines from [docs/docker.md](docs/docker.md), and a real Home Assistant OS installs it, updates it, and goes back. You can do the first on a Linux computer with Docker, with `test/docker.zsh 4655 orac:latest`. The second one needs a Linux computer with an Intel or AMD processor, and the programs that the top of `test/home-assistant-os/machine.zsh` names:

```bash
test/home-assistant-os/machine.zsh start
test/home-assistant-os/try.zsh orac:latest
test/home-assistant-os/machine.zsh stop
```

## Make a release

Only the people who look after this repo can do this.

1. Say in `CHANGELOG.md` what is new, under a heading such as `## [1.1.0] - unreleased`, and commit it. A person reads this in Home Assistant before the update. So say what changes for them, and put first what they have to do themselves.
2. Run `bin/devbin release v1.1.0`. It says what it will do, and asks once.

From then on, it goes the whole way. GitHub runs all checks, makes the image on both processors, and tries it in a real Home Assistant OS. Only then does the version get its tag. GitHub gives these same images the version and a signature, and at the end each Home Assistant gets the new folder `orac`, and offers the update.

If something stops it, put that right, and run the same command again. It goes on from there. Never change the folder `orac` and `repository.yaml` by hand: the checks refuse that.

### Send the app to TestFlight

The app for the iPhone and the iPad goes to Apple with a command of its own. You need Xcode, with your login in its settings, and XcodeGen and bash 5 (`brew install xcodegen bash`). Say once which team signs:

```bash
git config orac.appleTeam <its ten letters and digits>
bin/devbin testflight
```

It makes the app from a commit that is on `main` at GitHub, looks at it, and sends it to TestFlight for the members of the team. Other testers get it only when a person adds it to their group at App Store Connect. Apple reviews the first build of each version before they get it. The app has the version of Orac, and the number of commits is the number of the build, so nothing in the repo changes.

Keep the screen unlocked until it ends. Behind a locked screen, Xcode cannot read its login, and it forgets the account.

- `bin/devbin testflight devices` makes a file for the registered devices of the team, with no TestFlight.
- `bin/devbin testflight check` only makes the app and looks at it. It needs no login and no team.

All three run the tests of the app first, and stop when one fails. GitHub does not run these tests, because nothing of Orac runs on a Mac there.

## Run it with your own home

This start takes your own Home Assistant in place of the made-up house. So each push moves a real device.

```bash
HOME_ASSISTANT=http://homeassistant.local:8123 mix phx.server
```

Write the address there that your browser shows for Home Assistant. That of a new Home Assistant OS has no `:8123`. Open <http://localhost:4640>, and push `Sign in with Home Assistant`. Orac then writes a small file for each TV, player, speaker, light, plug and switch that has an area there. The log names the folder with these files.

## Add a type for your TV or your player

A type is a small text file with the keys of one make, eg [`samsung-tv`](priv/types/samsung-tv.device). A TV without one has no arrows and no `OK` in Orac. [This table](docs/files.md#the-types) has every type, and it says which ones are not tried yet.

If your device has a type that is not tried yet, push each key once, and look at the device. Then open an issue with the model, the keys that work, and those that do nothing. That alone helps.

You can make a type for a device that has a `remote` in Home Assistant, eg `remote.living_room`. Kodi has none, for example. Arrows for such a device need new code in Orac, so open an issue first.

This is how you make a type, or put one right. For that, Orac runs [with your own home](#run-it-with-your-own-home).

1. In the folder that the log names, make the file `meta/types/acme-tv.device`. That is not the folder `config` of this repo. To put a type of Orac right, begin with a copy of its file: yours counts before it. A new one begins like this:

   ```yaml
   # A TV from Acme.
   type: tv
   fits: acme
   keys:
     Up: KEY_UP
     OK: KEY_ENTER
   ```

   - **The first line** says what it is, with a full stop. This sentence goes into the table.
   - **`type`** is the type that yours builds on: `tv`, `player`, or `tv-box` for a box with channels.
   - **`fits`** is the last part of the address of the integration's page in Home Assistant. A new device from there then gets your type by itself.
   - **`keys`** has a line for each key: [the word on Orac's page](docs/files.md#a-type-of-your-own-a-device-file-in-metatypes), and then the command. The page of the integration has the commands, eg [the one for Philips](https://www.home-assistant.io/integrations/philips_js/#remote). The arrows, `OK` and `Back` have to be there. Write Play, Pause, Stop, Skip back and Skip forward too, because a device with commands of its own gets these only from its file.

2. Leave out a command that you do not know, and one that starts the device again or changes how it is set up. Leave out On, Off and Power too, because Orac turns the device on and off through Home Assistant.
3. Find the file that has the entity of your device, eg `media_player.living_room`. Write the name of your type into it, eg `type: acme-tv`. Push each key once, and take out what does nothing. If the device has no volume of its own, write `without: Volume`.
4. Copy your type into `priv/types`. If its first line says `(not tried yet)`, take that out, because you have tried it now.
5. Run `mix precommit`. It writes the table, and its tests read every type, so yours needs no test of its own.
6. Commit your type and `docs/files.md`, and send both as one pull request. Say the model of your device there, and give the link to the page with the commands. We put the make into the README and into `CHANGELOG.md`.

## What a change needs

- **One subject.** Send two pull requests for two subjects.
- **A test** that fails without your change. Only a new type needs none.
- **No real home.** Use the made-up house in the code, the tests, the pictures and the messages. Leave out your own rooms, addresses and secrets.
- **No Python.** Orac is written in Elixir, with some JavaScript for the page, Swift for the app, and a little Rust for the one file.
- **No new package without a good reason.** Its licence must allow Orac to stay under MIT.
- **Few words on the page.** Leave out each word and each icon that a person can do without.
- **A commit message** that says what changes for a person, and why.

You can write a change with the help of an AI. But you answer for it: read it, run it, and explain it in your own words.

## Keep your own home out of it

If you also run Orac at home, a check can keep your words out of your commits. Write them into a file outside the repo, one on each line, eg the names of your rooms and your machines. Then run this once in the repo. The check needs zsh.

```bash
git config --add orac.privateWords ~/my-words.txt
git config core.hooksPath .githooks
```

From then on, git refuses a commit that has one of these words.

Git then also runs the hooks of each branch that you check out. So read the branch of somebody else first, eg on its page at GitHub.

## Where things are

| Folder              | What is there                                                                                                                                                                                                                                                                      |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `lib/orac`          | The files of a house, its rooms and devices, the chat, the voice, and the link to Home Assistant                                                                                                                                                                                   |
| `lib/orac_web`      | The pages                                                                                                                                                                                                                                                                          |
| `assets`            | The JavaScript and the styles of the pages                                                                                                                                                                                                                                         |
| `priv`              | The files of the made-up house, in `priv/made-up-house`, and the types of device that Orac knows, in `priv/types`                                                                                                                                                                  |
| `docs`              | The pages on [how Orac is made](docs/architecture.md), on [a first device](docs/first-device.md), on [the files of a house](docs/files.md), on [a Harmony Hub](docs/harmony-hub.md), on [the voice](docs/voice.md) and on [Docker](docs/docker.md), and the pictures of the README |
| `test`              | The tests, with a made-up Home Assistant and a made-up Claude for them                                                                                                                                                                                                             |
| `native/apple/Orac` | The app for the iPhone, the iPad and the Mac. Its [README](native/apple/Orac/README.md) says how to build it                                                                                                                                                                       |
| `packaging`         | How Orac becomes one file, an image and an app, and the licences of the work of others in it                                                                                                                                                                                       |
| `bin/devbin`        | The command for the build. It comes from [Devbin](https://github.com/builtwith-intent/devbin), so change nothing in `bin/.devbin/lib`                                                                                                                                              |

Read [how Orac is made](docs/architecture.md) first. It says how the parts hang together, and what each change must keep. Then read `lib/orac/house.ex` and `lib/orac/chat.ex`. They say what a page can ask for, and what it gets back.
