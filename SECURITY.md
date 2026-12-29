# Security

## Report a problem in private

Do not open an issue for a security problem, because everybody can read an issue.

1. Open this repo on GitHub, and select `Security and quality`.
2. Select `Report a vulnerability`.
3. Write what you did, what happened, and which version of Orac you have. In Orac, push `Rooms`, then the cog, and then `Info`. From the source, write the commit. If you can, give the steps in [the made-up house](README.md#try-the-made-up-house).

Only you and the person who looks after Orac can read your report. But leave out your secrets, your addresses, and the names in your home.

One person looks after Orac, so there is no fixed date for an answer.

## Which version gets a fix

Only the newest release gets fixes.

## Check the signature

GitHub builds the image of each version from this repo, and signs it. Home Assistant OS and Docker run this image. To check the newest version, install [GitHub's command line](https://cli.github.com). The first line signs you in, and the second one checks the image:

```bash
gh auth login
gh attestation verify oci://ghcr.io/orac-hq/orac:latest -R orac-hq/orac
```

For another version, write its number in place of `latest`, eg `0.1.2`.

## How to stay safe

### Orac has no login

Everybody on your home network can open Orac's page and push its buttons. This is on purpose, so that a guest can turn on the TV. With Home Assistant OS, an administrator must first let in the phones and tablets.

- Never open the port of this page to the internet. A stranger could then use your devices, and see which rooms are in use.
- From outside your home, use a VPN into your home network.
- If some visitors must not push buttons, put them on a guest network. Your router must keep that network apart.

### What Orac cannot control

Orac sends nothing to a lock, a door, a garage, a gate, a valve, or a burglar alarm. It starts no scene and no script. A speaker gets only the commands of a remote, eg Pause, so nobody can make it speak through Orac. Neither a file nor Claude can change this.

But a plug or a switch can open a gate or a garage, and Orac cannot know that. If Home Assistant calls a device an outlet, it works from the start. Any other switch does nothing until an administrator has said what it is. If a plug or a switch opens a door or a gate, choose `It opens a door or a gate` before anybody pushes its tile. The device is then only on the page `Files`, and Claude does not see it.

### Cameras

A camera opens only in Orac's app, on an iPhone or an iPad that an administrator has trusted. Each time, it asks for Face ID, Touch ID, or its passcode. So a person who knows the passcode can open the camera.

In a browser, nobody can open a camera, but everybody at home can see its name, even a guest. Claude and Siri do not know that the camera is there. Orac changes nothing at a camera.

But a camera can have its own lamp, speaker, or plug, eg a floodlight. Everybody at home can use these, and their names can tell Claude that there is a camera.

### If you lose a phone

Open `Trusted phones` in Orac's settings, and push `Remove` beside the phone. Orac then opens no camera on it any more. If the phone shows a picture at that moment, the app ends it. Home Assistant itself cannot do that.

If you restore an old backup, look at this list again. A phone that you have removed can be there again.

At Orac's own port, eg with Docker, an administrator signs in again before they trust a phone. In some homes, Home Assistant asks for no password on the home network ([trusted networks](https://www.home-assistant.io/docs/authentication/providers/#trusted-networks)). Then everybody at home can trust a phone, and change your files.

### Hidden instructions for Claude

A web page can contain a hidden instruction for Claude. It can also contain a question that seems to come from Orac, eg "Shall I turn on the heater?" These rules protect you:

- Orac sends a search to a second Claude, which cannot push a button. It gets only the question, the time, the date, your time zone, and your country.
- By voice, the first Claude gets no word of the answer. In the chat, it gets only the answer, with the site and the title of each page.
- Right after a search, Orac asks you before it pushes anything, and before it changes your shopping list or an alarm. Later in the same chat, it does at once only what your own words clearly say, eg "Turn on the heater in the bedroom". It asks before everything else.
- An answer can have links, and a link can take words of your chat to its site. Orac writes the site after the name of each link, eg "times and prices (museum.example.org)", so you see it before you push. Orac opens no link by itself, and it shows no picture from an answer.
- Orac never says one of the usual wake words before a command, because another voice device can hear it.

The title of a film, your shopping list, and the name of a timer can contain a hidden instruction too. After Claude has read one of them, Orac asks you:

- before something goes on, gets warmer, or moves
- before an activity starts
- before an alarm changes
- before a timer changes, if Claude has read a title or the list
- in the chat, before a search with a word from the list that you have not said

If your own words clearly say what to do with which device, Orac does not ask. The volume, `Off`, and the pause of a film work as before. A new chat starts without these questions.

### What leaves your home

Apart from your Home Assistant, Orac talks only to Anthropic, and only if it has your key for Claude. [Privacy](PRIVACY.md#what-goes-to-anthropic) says what goes there, and how long it stays. Orac sends nothing to the people who make it, and its pages load nothing from another site. These people get only [some numbers and reports](PRIVACY.md#the-people-who-make-orac), from Apple and GitHub.

### Who can change your files

Only an administrator of Home Assistant can change your files on Orac's page. Only an administrator says where a new device is, and what a plug controls. Before the page opens and before each change, Orac asks Home Assistant if the person still has this right.

- With Home Assistant OS, the page `Files` opens only in the sidebar.
- Elsewhere, eg with Docker, a person first signs in at Home Assistant. Their browser can then open the page for 30 days, or until somebody pushes `Sign out`. The first sign-in, with which Orac gets its login, also opens the page for 30 days. So push `Sign out` on a tablet that everybody uses. After that, no copy of its cookie works any more.
- The made-up house has no login, so everybody who can open it can change its files.

### Who can open the page

- With `mix phx.server`, only your own computer can open the page. `LISTEN_ALL=1` lets in your home network, as [CONTRIBUTING.md](CONTRIBUTING.md#start-orac-from-its-source) says.
- The one file from `bin/devbin build` and the image for Docker let in your home network from the first start.
- With Home Assistant OS, only a person with a login there can open Orac, until an administrator lets in the phones and tablets.

A web site that you have open cannot push your buttons. It can only open Orac's page, as a link does. That page waits a moment before it takes a push. It also waits when you come back from a link in the chat. Inside Home Assistant, it waits only then. So close a page of Orac that you have not opened yourself.

Orac answers only to an address or a name that belongs to a home network:

- a private address
- a name with no dot, eg `my-computer`
- a name that ends in `.local`, `.internal`, or `.home.arpa`, or in `.ts.net` from the VPN Tailscale

If you use another name, start Orac with it: `LISTEN_ALL=1 PHX_HOST=orac.example.org mix phx.server`. With Docker, put `PHX_HOST: orac.example.org` under `environment`.

### The voice

The voice has its own port, 10460, and it has no login either. Orac lets in only its own computer and the computer of Home Assistant, which it knows by its address. If these are two computers, what you say goes from one to the other without encryption. Everybody near a voice device can speak to it, even a person on the TV.

### What you type on a TV

Home Assistant keeps what you type on a TV with Orac, even a password. It keeps this for 10 days, or for as long as you have set there. [Four lines in its settings](packaging/app/DOCS.md#what-you-type-on-a-tv) stop that.

### Your secrets

Your secrets are your key for Claude, Orac's login at Home Assistant, and a key of Orac's own. Orac writes none of them into its log. Do not put them into an issue, a picture, or a pull request. If somebody else has seen one of them, make it useless:

- Your key for Claude: delete it on [platform.claude.com](https://platform.claude.com/keys/api-keys), and make a new one.
- The login, in the file `home_assistant`: open your user profile in Home Assistant, and then `Security`. Under `Refresh tokens`, delete the one with Orac's address. Orac's page then asks you to sign in again.
- Orac's own key, in the file `signing_key`: delete the file, and start Orac again. Orac then makes a new key, and nobody is signed in on its page any more. For Orac's app on the iPhone and the iPad, this Orac is then a new house. So push its name in the app, and trust each phone again. Then choose each button outside the app again, eg on the Lock Screen. Under `Trusted phones`, remove the old entries.

Both files are in `~/Library/Application Support/orac` on a Mac, and in `~/.local/share/orac` on Linux. With Docker, they are in the folder `orac`, in the folder with the configuration of Home Assistant. The file `alarms.json` beside them has the times and the rooms of your alarms. A backup of Home Assistant can have your secrets in it, so keep it as safe as a password. An older backup brings the old secrets back. After you restore one, make them useless once more.

You sign in on Home Assistant's own page, so Orac never sees your password. For the page `Files`, Orac asks Home Assistant who you are, and ends that login at once. Only your browser keeps your ID.

With Home Assistant OS, there is no file `home_assistant`, and you cannot open the folder with `signing_key`. To make a new key there, install Orac again. The files of your house stay, but you lose your settings, your alarms, and the list of trusted phones.

1. In Home Assistant, open `Settings`, `Apps`, and `Orac`, and push [`Uninstall`](packaging/app/DOCS.md#take-orac-away). Leave `Also delete the app's configuration folder (if used)` off.
2. [Install Orac](README.md#install-orac) again.
3. Under `Configuration`, enter your key for Claude and your other settings.
4. Turn on `Let phones and tablets in`, if it was on before.
5. In Orac's app on the iPhone and the iPad, push the name of this Orac, and trust each phone. Then choose each button outside the app.
6. If you use the voice, push `Add` on the card `Orac`, as [Voice](packaging/app/DOCS.md#voice) says.
7. Set your alarms.

## What to report

If something in Orac is not as this page or [Privacy](PRIVACY.md) says, report it in private. Some examples:

- Somebody outside your home network can see the page or push a button. This includes a web site that you have open.
- The log or an error shows one of your secrets, what you typed or said, your chat, or the time of an alarm.
- A text that Claude reads, eg the name of a device or a web page, makes Claude push a button that nobody asked for.
- A camera opens on a phone that no administrator has trusted, or without Face ID, Touch ID, or the passcode.
- A page in a browser, Orac's log, or a file of Orac has the picture of a camera, or an address that opens it.

Two things are on purpose, so do not report them. Everybody on your home network can use the page without a login. A page that another site has opened takes your push after a moment.
