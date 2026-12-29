# Help with Orac

You can help in four ways:

- Try [the made-up house](README.md#try-the-made-up-house). Open an issue for each step that does not work, and for each sentence that is not clear.
- Report a mistake. Write the steps in the made-up house, what you expected, and what happened. For a security problem, read [SECURITY.md](SECURITY.md) first.
- Test the buttons of your TV or player, or [add a type](#add-a-type-for-your-tv-or-your-player) for a new make.
- Send a small fix as a pull request.

For a bigger change, open an issue before you write the code. The change may not fit, or somebody else may have started it.

One person looks after Orac, and decides on each pull request. This can take a long time. Your change comes under the [MIT licence](LICENSE), like the rest of Orac. You do not sign an agreement.

## Start Orac from its source

You need Elixir 1.20.5 and Erlang 29.2.1. [mise](https://mise.jdx.dev) and [asdf](https://asdf-vm.com) read both versions from the file `.tool-versions`. With mise, run `mise install` after `cd orac`.

```bash
git clone https://github.com/orac-hq/orac.git
cd orac
mix setup
mix phx.server
```

`mix setup` needs the internet. Then open <http://localhost:4640>. This is the made-up house, and it controls no real device. A stand-in answers in place of Claude. It knows only a few sentences, and it costs nothing.

The files of this house are in `priv/made-up-house`. Change one in a text editor, and the page changes about 2 seconds after you save it.

At first, only your own computer can open the page. To let in the phones and tablets on your home network, start Orac like this:

```bash
LISTEN_ALL=1 mix phx.server
```

On the phone, use the name or the address of your computer, eg `http://my-computer.local:4640`. Orac has no login here, so everybody on that network can open the page. Never open this port to the internet.

## Run it with your own home

This start uses your own Home Assistant in place of the made-up house. Each push then controls a real device.

```bash
HOME_ASSISTANT=http://homeassistant.local:8123 mix phx.server
```

Use the address that your browser shows for Home Assistant. A new Home Assistant OS has no `:8123` in its address. Open <http://localhost:4640>, and push `Sign in with Home Assistant`. Orac then writes a small file for each TV, player, speaker, light, plug, and switch that has an area there. The log names the folder with these files.

## Add a type for your TV or your player

A type is a small text file with the buttons of one make, eg [`samsung-tv`](priv/types/samsung-tv.device). In the file, the buttons are under `keys:`. A TV without a type of its own has no arrows and no `OK` in Orac. [This table](docs/files.md#the-types) has every type.

If your type is in the table with `(not tested yet)`, push each button once, and look at the device. Then [open an issue](https://github.com/orac-hq/orac/issues/new?template=keys.yml) with the model, the buttons that work, and the buttons that do nothing.

You can make a type for a device that has a `remote` in Home Assistant, eg `remote.living_room`. Arrows for a device without one, eg Kodi, need new code in Orac. Open an issue for that first.

To make or correct a type, run Orac [with your own home](#run-it-with-your-own-home).

1. In the folder that the log names, make the file `meta/types/acme-tv.device`. This is not the folder `config` of this repo. To correct a type of Orac, start with a copy of its file. Orac then uses yours. A new type starts like this:

   ```yaml
   # A TV from Acme.
   type: tv
   fits: acme
   keys:
     Up: KEY_UP
     OK: KEY_ENTER
   ```

   - The first line says what it is, with a full stop. This sentence goes into the table.
   - `type` is the type that yours builds on: `tv`, `player`, or `tv-box` for a box with channels.
   - `fits` is the last part of the address of the integration's page in Home Assistant. New devices of this integration get your type.
   - `keys` has a line for each button: [the word on Orac's page](docs/files.md#a-type-of-your-own-a-device-file-in-metatypes), and then the command. The page of the integration has the commands, eg [the one for Philips](https://www.home-assistant.io/integrations/philips_js/#remote).

2. Write the arrows, `OK`, and `Back`. Write Play, Pause, Stop, Skip back, and Skip forward too. A device with its own commands gets these only from its file.
3. Leave out On, Off, and Power, because Orac turns the device on and off through Home Assistant. Leave out each command that you do not know, and each one that restarts the device or changes its settings.
4. Find the file that has the entity of your device, eg `media_player.living_room`. Write the name of your type into it, eg `type: acme-tv`. Push each button once, and remove the ones that do nothing. If the device has no volume of its own, write `without: Volume`.
5. Copy your type into `priv/types`. If its first line says `(not tested yet)`, remove these words.
6. Run `mix precommit`. It writes the table, and its tests read every type. Your type needs no test of its own.
7. Commit your type and `docs/files.md`, and send both in one pull request. Write the model of your device there, with a link to the page with the commands. You do not have to change the README or `CHANGELOG.md`.

## What a change needs

- One subject in each pull request.
- A test that fails without your change. A type needs none.
- The made-up house in the code, the tests, the pictures, and the messages. Leave out your own rooms, addresses, and secrets.
- No Python. Orac is written in Elixir, with some JavaScript for the pages, Swift for the app, and Rust for [the build in one file](#make-one-file-with-all-of-orac).
- No new package without a good reason. Its licence must allow Orac to stay under MIT.
- Few words, in simple English. Leave out each word and each icon that a person does not need.
- A commit message that says what was wrong, and what is right now. Give a reason only if somebody would ask for it.

You can use an AI to write a change. You are responsible for it: read it, run it, and explain it in your own words. The rules for an AI agent are in [usage-rules.md](usage-rules.md).

## Run the tests

Run this before each commit:

```bash
mix precommit
```

It compiles Orac, removes unused packages from `mix.lock`, writes the tables of [docs/files.md](docs/files.md) from the code, formats the code, and runs all tests. The tests need no device and no account. They run on macOS and on Linux. GitHub runs the same checks for each pull request.

## Keep your own home out of it

If you also run Orac at home, a check can keep private words out of your commits. Write them into a file outside the repo, one on each line. They can be the names of your rooms and your computers. Then run this once in the repo. The check needs zsh.

```bash
git config --add orac.privateWords ~/my-words.txt
git config core.hooksPath .githooks
```

git then refuses a commit that has one of these words.

git also runs the hooks of each branch that you check out. So read a branch of somebody else before you check it out, eg on its page at GitHub.

## Change the look

Read the [design system](design/system/README.md) first. It has the rules, the colours, and each part of a page in each state. After your change, draw the page of the design system again. Its last section says how.

## Make one file with all of Orac

```bash
bin/devbin build
```

This makes `dist/orac`, for a computer of the same kind as yours. The file runs without Elixir and Erlang. A Mac needs macOS 15 or newer. On Linux, the file has been tested only on Ubuntu 24.04 with an Intel or AMD processor.

The build needs Rust 1.89 or newer. On a Mac, it also needs bash 5 from Homebrew.

Start `dist/orac`, and open <http://localhost:4650>. Everybody on your home network can open this page.

## Make the image for Docker and Home Assistant OS

```bash
bin/devbin image
test/release.zsh 4655 orac:latest
```

The first command makes the image `orac:latest`, for a processor like yours. It needs Docker or Podman, and on a Mac also bash 5 from Homebrew. The second command needs zsh. It starts the image on port 4655, opens the page of the made-up house, and stops the image.

If a person goes back to the version before, that version must be able to read each file that the new one wrote. `test/way-back.zsh 4655 orac:latest` tests this.

The help and the settings for Home Assistant OS are in `packaging/app`. `bin/devbin app` makes the folder `dist/app` from these files and from `CHANGELOG.md`.

If a pull request changes the image, GitHub runs these tests. It also starts Orac with the lines from [docs/docker.md](docs/docker.md). In a real Home Assistant OS, it installs Orac, updates it, and goes back to the version before. On a Linux computer, you can do the same:

```bash
test/docker.zsh 4655 orac:latest

test/home-assistant-os/machine.zsh start
test/home-assistant-os/try.zsh orac:latest
test/home-assistant-os/machine.zsh stop
```

The first line needs Docker. The others need an Intel or AMD processor, and the programs that `machine.zsh` names in its first lines.

## Make a release

Only the person who looks after this repo can do this. [Make a release](docs/release.md) has the steps.

## Where things are

| Folder              | What is there                                                                                                                                               |
| ------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `lib/orac`          | The files of a house, its rooms and devices, the chat, the voice, and the connection to Home Assistant                                                      |
| `lib/orac_web`      | The pages                                                                                                                                                   |
| `assets`            | The JavaScript and the styles of the pages                                                                                                                  |
| `priv`              | The files of the made-up house, in `priv/made-up-house`, and the types of device, in `priv/types`                                                           |
| `docs`              | The guides, and the pictures of the README                                                                                                                  |
| `design`            | The design system, and how some of the pages were designed                                                                                                  |
| `test`              | The tests, with a made-up Home Assistant and a made-up Claude                                                                                               |
| `native/apple/Orac` | The app for the iPhone, the iPad, and the Mac. Its [README](native/apple/Orac/README.md) says how to build it                                               |
| `packaging`         | How Orac becomes one file, an image, and an app for Home Assistant. The licences of other people's work in Orac                                             |
| `orac`              | What the store of Home Assistant reads. Only a release changes this folder and `repository.yaml`                                                            |
| `bin/devbin`        | The command for the build. It comes from [Devbin](https://github.com/builtwith-intent/devbin), so change nothing in `bin/.devbin/lib`                       |
| `intent`            | The plans and the notes of the person who looks after Orac, from the tool [Intent](https://github.com/builtwith-intent/intent). A change does not need them |

Read [how Orac is made](docs/architecture.md) first. It says how the parts work together, and what each change must keep. Then read `lib/orac/house.ex` and `lib/orac/chat.ex`. They say what a page can ask for, and what it gets back.
