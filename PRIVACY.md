# Privacy

Orac runs on a computer in your home, and it sends nothing to the people who make it. You need no account for it. It shows no advertising, and it tracks nobody.

Orac has no login of its own. So everybody who can open it sees what is on, and can ask for your shopping list and your alarms. [Security](SECURITY.md#how-to-stay-safe) says how you keep strangers out.

## What stays in your home

- **Orac** keeps some files on its computer. They are the files of your house, its login at your Home Assistant, and your alarms. They also say since when each lamp and plug is on, what Claude has cost today, which sign-ins for the page `Files` have ended, and which services your voice assistants use for your speech. The help says [how you take Orac away](packaging/app/DOCS.md#take-orac-away), and what stays then.
- **Orac's log** says which page somebody opened, and what each message to Claude cost. With `Detailed log` on, it also has each push, eg the numbers of a PIN. It never has what you wrote or said.
- **A chat** is only in Orac's memory, and no other phone, tablet or computer shows it. Orac forgets it one hour after its last use, and what you said by voice after ten minutes. The round arrow in the chat clears it at once, eg on a tablet that everybody uses.
- **The sound of your voice** comes to Orac only if you have chosen `Orac` under `Speech-to-text`. Orac keeps it only in its memory, and forgets it when the command is over. It gives it only to the service that this voice assistant had before, or to one that you have set up with the `Wyoming Protocol`, eg Whisper.
- **Your Home Assistant** keeps each command of Orac for 10 days. So it has what you typed on a TV, also a password, and what Orac put on your shopping list. An administrator can read that. [Four lines in its settings](packaging/app/DOCS.md#what-you-type-on-a-tv) stop it.
- **The voice** leaves [more in Home Assistant](docs/voice.md#what-stays-in-your-home). It keeps the sound of each answer, and each night Orac lets it delete what nobody has heard for 90 days. If the program Whisper writes down your voice, its log has your words, and that can be for months. An administrator can read that log.
- **Your browser** keeps the order of your rooms, the ones that you hide, and the one that you opened last. It also keeps a mark that says that Orac was open there before. The mark is the same for everybody. When you have signed in for the page `Files`, it keeps your ID at Home Assistant too. That goes when you push `Sign out`, or when you stay away for a year.
- **A backup** of Home Assistant can have Orac's files, those commands, and your key for Claude. So keep it as safe as a password.

## What goes to Anthropic

Claude, the AI from Anthropic, answers you and does what you write or say. For that, somebody in your home has put a key for Claude into Orac. Without that key, nothing goes to Anthropic.

With each message, this goes there:

- your words as text, with the rest of the same chat
- the names of your house, your rooms, your activities and your devices, with the buttons of each device and the names of their files
- what is on, how bright or how loud it is, and when it goes off by itself
- what plays or is paused, without its title, and what does not answer
- the room whose page is open, or the room of the voice device
- the time, the date, your time zone and your country
- the key, which says whose account pays, and the internet address of your home

This goes there only when Claude needs it for your message. It then stays in that chat:

- the title of what plays, with its series or its artist, its channel and its app
- the weather forecast, without the name of your town
- what is on your shopping list
- your timers, and your alarms with their rooms

This never goes there:

- the sound of your voice
- who is at home, your town, and the addresses in your home network
- your passwords, and what you type on a TV
- the pictures of your cameras
- a room or a thing with the line `show: no` in [its file](docs/files.md#a-device-device)

But your words and the names in your house go there as they are, eg a name with your street in it. A voice device can also take the words of a film, or of another person, for yours. Then those words go there. A room that you only hide in your browser goes there too.

When Orac searches the web, Claude writes a question for that. It can have what you wrote, eg your town, but Orac adds nothing about your home. It goes to Anthropic as a message of its own, with the time, the date, your time zone and your country. Other companies search the web for Anthropic, so they can get the words of that search. [Anthropic's list](https://www.anthropic.com/subprocessors) names them.

## What Anthropic does with it

All of this goes there only so that Claude can answer you. By [Anthropic's terms](https://www.anthropic.com/legal/commercial-terms), your messages are confidential. Anthropic uses them only for its service, and it trains no model with them. The companies that work for it have to protect them too. A court or a law can still ask for them. These are its terms for companies. Anthropic says that [a person at home may use such a key too](https://support.claude.com/en/articles/8987200-can-i-use-the-claude-api-for-individual-use), and that the same terms count then.

Its programs check each message for misuse, and [a small team there can read what they find](https://platform.claude.com/docs/en/manage-claude/enterprise-frontier-safeguards/human-review-and-access-transparency).

Anthropic [deletes each message within 30 days](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data), unless a law asks for more. If that check finds that a message breaks its rules, it can keep that one for up to 2 years. The result of the check can stay for up to 7 years. It [stores all of this in the USA](https://platform.claude.com/docs/en/manage-claude/data-residency), and its computers in other countries can answer you too.

## How you stop that

Take the key for Claude out of Orac's settings. Then nothing goes to Anthropic any more, and all buttons still work. With Docker, take it out of `compose.yaml`, and run `docker compose up --detach orac` again.

What Anthropic has already goes within 30 days, as above. It says that it [deletes no single message sooner](https://privacy.claude.com/en/articles/7996875-can-you-delete-data-that-i-sent-via-api).

## Who else gets something

- **GitHub,** because Orac and its new versions come from there. It sees the internet address of your home. Everybody can read what you write to us there.
- **The services of your voice assistant.** You choose them in Home Assistant. One writes down your voice, so it gets the sound. Another speaks the answers, so it gets their words. With `faster-whisper` and `piper`, all of that stays in your home.
- **The maker of your phone's keyboard,** if you push the microphone on it. It can get the sound.
- **The service that brings messages to your phone,** when a timer ends there. Home Assistant sends it eg "Pasta finished".
- **The maker of a device,** if Home Assistant reaches that device through a service of its maker. The maker then learns what you switch.
- **A web site,** when you open its link in an answer. The link can have words of your chat in it. Orac opens none by itself.

## Questions

Ask us on [GitHub](https://github.com/builtwith-orac/orac/issues). [The history of this page](https://github.com/builtwith-orac/orac/commits/main/PRIVACY.md) shows each change.
