# Security

## Report a problem in private

Do not open an issue for a security problem, because everybody can read an issue.

1. Open this repo on GitHub, and select `Security and quality`.
2. Select `Report a vulnerability`.
3. Say what you did, what happened, and which version or commit of Orac you have. Steps in the made-up house help most, because anybody can repeat them.

Only you and the person who looks after Orac can read your report. Even so, leave out your secrets, your addresses, and the names in your home.

One person looks after Orac, so this page promises no date for an answer.

## Which version gets a fix

Only the newest release gets fixes.

## Check the signature

GitHub builds the image of each version from this repo, and signs it. Home Assistant OS and Docker run this image. [GitHub's command line](https://cli.github.com) checks the signature of the newest version:

```bash
gh attestation verify oci://ghcr.io/orac-hq/orac:latest -R orac-hq/orac
```

For your version, write its number in place of `latest`, eg `0.1.2`.

## How to stay safe

**Orac has no login.** Everybody on your home network can open its page and push its keys. That is on purpose, so that a guest can turn on the TV.

- **Keep the page at home.** Never open its port to the internet. A stranger could then use your devices, and see which rooms are in use.
- **From outside, use a VPN** into your home network.
- **Some visitors must not push keys?** Put them on a guest network, if your router keeps that network apart.

**Orac sends nothing to a lock, a door, a garage, a gate, a valve or a burglar alarm.** It starts no scene and no script either. A speaker gets only the keys of a remote, eg Pause, so nobody can make it speak through Orac. No file can change that, and Claude cannot either.

**But a plug or a switch can open a gate or a garage, and Orac cannot know that.** What Home Assistant calls an outlet works from the start. Any other switch does nothing until an administrator has said what it is. With the answer `It opens a door or a gate`, it is only on the page `Files`, and Claude does not see it. So give that answer before anybody pushes its tile.

**A camera opens only on a phone that an administrator has trusted,** in Orac's app, and only after a look at your face. A finger or the code of the phone counts too. So who knows that code can open the camera. In a browser, the room shows only the name of the camera, and nobody can open it there. So everybody at home can see that a room has a camera, also a guest. Claude and Siri do not know that it is there. Orac changes nothing at a camera. But a camera can have a lamp, a speaker or a plug of its own, eg a floodlight. Everybody at home can use that one, and its name can tell Claude that there is a camera.

**When a phone is lost,** open `Trusted phones` in Orac's settings first, and push `Remove` beside it. From then on, Orac refuses each new look from it. A picture that it shows at that moment ends too, but it is the app that ends it: Home Assistant itself cannot take a picture back. After you bring back an old backup, look at that list: a phone that you had removed can be there again.

At Orac's own port, eg with Docker, an administrator signs in anew before they trust a phone. In some homes, Home Assistant asks for no password on the home network ([trusted networks](https://www.home-assistant.io/docs/authentication/providers/#trusted-networks)). Then everybody at home can trust a phone, and change your files.

**A web page can hold a hidden order for Claude, or an offer to you,** eg "Shall I turn on the heater?" So the Claude that searches the web has no keys, and of your home it knows only the time zone and the country. By voice, the Claude with the keys gets no word of the answer. In the chat, it gets only the answer, with the site and the title of each page behind it. Orac then asks you before it pushes anything for you, and before it changes your shopping list or an alarm. Later in the same chat, it does at once only what your own words say plainly, eg "Turn on the heater in the bedroom". For all else, it asks. An answer can have links, and a link can take words of your chat to its site. Behind the name of each link stands its site, eg "times and prices (museum.example.org)". So you see where a link goes before you push it. Orac opens none of them by itself, and it shows no picture from an answer. What Orac says aloud has none of the usual wake words in front of an order, because another voice device in the room can hear it too.

**The title of a film, your shopping list and the name of a timer are words of other people too.** They can hold an order for Claude as a web page can. So after Claude has read one of them, Orac asks you before something goes on, gets warmer or moves, before an activity starts, and before an alarm changes. After a title or the list, it also asks before a timer changes. It does not ask when your own words say plainly what to do with which thing. In the chat, it also asks before a search with a word from the list that you have not said. This ends when a new chat begins. For the volume, an Off and the pause of a film, nothing changes.

**Apart from your Home Assistant, Orac talks only to Anthropic,** and only when it has your key for Claude. [Privacy](PRIVACY.md#what-goes-to-anthropic) says what goes there, and how long it stays. Orac sends nothing to the people who make it, and its pages load nothing from another site. On the app, these people get only [what Apple gives them](PRIVACY.md#who-else-gets-something).

**Only an administrator of Home Assistant can change your files on Orac's page.** In Home Assistant OS, the page `Files` opens only in the sidebar, and not at Orac's own port. Elsewhere, eg with Docker, a person first signs in at Home Assistant. Their browser then has the page for 30 days, or until somebody pushes `Sign out`. The sign-in at the start, with which Orac gets its login, counts for that too. So push `Sign out` on a tablet that everybody uses. After that, no copy of its cookie counts any more. Only an administrator says where a new device is, and what is in a plug. Before the page opens and before each change, Orac asks Home Assistant if the person still has that right. The made-up house has no login, so everybody who can open it can change its files.

With `mix phx.server`, only your own computer can open the page. `LISTEN_ALL=1` lets in your home network, as [CONTRIBUTING.md](CONTRIBUTING.md#start-orac-from-its-source) says. The one file from `bin/devbin build` and the image for Docker let it in from the first start. In Home Assistant OS, only a person with a login there can open Orac, until an administrator lets in the phones and tablets.

**The voice has a port of its own, 10460, and it has no login either.** Orac lets in only its own computer and the one of Home Assistant, which it knows by its address. If these are two computers, what you say goes from one to the other with no encryption. But everybody near a voice device can speak to it, also a person on the TV.

**A web site that you have open cannot push your keys.** It can only open Orac's page, as a link does, and such a page waits a moment before it takes a push. Inside Home Assistant, it does not wait. So close a page of Orac that you have not opened yourself. When you come back from a link in the chat, the page waits too, also inside Home Assistant.

Orac also answers only to an address or a name that belongs to a home network:

- a private address
- a name with no dot, eg `my-computer`
- a name that ends in `.local`, `.internal` or `.home.arpa`, or in `.ts.net` from the VPN Tailscale

If you use another name of your own, add it to the start: `LISTEN_ALL=1 PHX_HOST=orac.example.org mix phx.server`. With Docker, put `PHX_HOST: orac.example.org` under `environment`.

**Home Assistant keeps what you type on a TV with Orac,** also a password. It does so for 10 days, or for as long as you have set there. [Four lines in its settings](packaging/app/DOCS.md#what-you-type-on-a-tv) stop that.

**Keep your secrets to yourself.** They are your key for Claude, Orac's login at Home Assistant, and a key of Orac's own. Orac writes none of them into its log. Put them into no issue, no picture and no pull request. If somebody else has seen one of them, make it worthless:

- **The key for Claude:** delete it on [platform.claude.com](https://platform.claude.com/keys/api-keys), and make a new one.
- **The login, in the file `home_assistant`:** open your user profile in Home Assistant, and then **Security**. Under **Refresh tokens**, delete the one with Orac's address. Orac's page then asks you to sign in again.
- **Orac's own key, in the file `signing_key`:** delete the file and start Orac again. Then Orac makes a new key, and nobody is signed in on its page any more. Orac's app for the iPhone and the iPad then takes this Orac for a new house. So push its name in the app, trust each phone again, and choose again each key outside the app, eg on the Lock Screen. Under `Trusted phones`, remove the old entries.

Both files are in `~/Library/Application Support/orac` on a Mac, and in `~/.local/share/orac` on Linux. With Docker, they are in the folder `orac`, in the folder with the configuration of Home Assistant. The file `alarms.json` beside them has the times and the rooms of your alarms. A backup of Home Assistant can have your secrets in it, so keep it as safe as a password.

You sign in on Home Assistant's own page, so Orac never sees your password. For the page `Files`, Orac asks Home Assistant who you are, and it gives that login back at once. Only your browser keeps your ID.

## What to report

Report each of these in private:

- Somebody outside your home network can see the page or push a key. That includes a web site that you have open.
- A computer other than Orac's own and the one of Home Assistant gets in at the port of the voice.
- Somebody who is no administrator of Home Assistant changes a file of your house on Orac's page, or gives a device a room there.
- The log or an error shows one of your secrets, what you typed or said, your chat, or for when an alarm is set.
- Orac keeps the sound of a spoken command, or gives it to a company that you had not chosen for your speech.
- A text that Claude reads, eg the name of a device or a web page, makes Claude push a key that nobody asked for.
- A link in an answer opens another site than the one that stands there.
- Something goes to Anthropic that [Privacy](PRIVACY.md#what-goes-to-anthropic) does not name, eg the address of your house.
- Orac sends something to a lock, a door, a garage, a gate, a valve or a burglar alarm, or it changes something at a camera that is not its lamp, its speaker or its plug.
- A camera opens on a phone that no administrator has trusted, or with no look at the face.
- A page in a browser, Orac's log or a file of Orac has the picture of a camera, or an address that opens it.

Everybody on your home network can use the page with no login. And a page that another site has opened takes your push after a moment. Orac works like that on purpose, so you do not need to report it.
