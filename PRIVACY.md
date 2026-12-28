# Privacy

Orac runs on a computer in your home. Neither Orac nor [its app for an iPhone, an iPad and a Mac](native/apple/Orac/README.md) sends anything to the people who make them. Only Apple gives these people [some numbers and reports on the app](#who-else-gets-something). You need no account for Orac or its app. They show no advertising, and they track nobody.

Orac has no login of its own. So everybody who can open it sees what is on, and can ask for your shopping list and your alarms. [Security](SECURITY.md#how-to-stay-safe) says how you keep strangers out.

## What stays in your home

- **Orac** keeps some files on its computer. They are the files of your house, its login at your Home Assistant, a key of its own, your alarms, and a list of the phones that you trust. They also say since when each lamp and plug is on, which files of your house Orac has written itself, in which area each device was last, what Claude has cost today, which sign-ins for the page `Files` have ended, and which services your voice assistants use for your speech. While Orac mutes a TV or a speaker because somebody speaks to a voice device, its name and the time are in there too. The help says [how you take Orac away](packaging/app/DOCS.md#take-orac-away), and what stays then.
- **Orac's log** says which page somebody opened, and what each message to Claude cost. It also says what happened, eg that somebody stopped an alarm, how long a timer runs, how many things went on your shopping list, and which push did not work. With `Detailed log` on, it also has each push, eg the numbers of a PIN. It then also says when Orac has muted a TV because somebody spoke. It never has what you wrote or said.
- **A chat** is only in Orac's memory, and no other phone, tablet or computer shows it. Orac forgets it one hour after its last use, and what you said by voice after ten minutes. The round arrow in the chat clears it at once, eg on a tablet that everybody uses.
- **The sound of your voice** comes to Orac only if you have chosen `Orac` under `Speech-to-text`. Orac keeps it only in its memory, and forgets it when the command is over. It gives it only to the service that this voice assistant had before, or to one that you have set up with the `Wyoming Protocol`, eg Whisper. When you speak to the app, your device itself writes down your words, and the sound never leaves it.
- **The picture of a camera** opens only in the app, on a phone that you trust. It is encrypted, and it goes from your Home Assistant to that phone, or straight from a service of the camera's maker. Orac only brings the two together. It never has the picture itself, so it keeps nothing of it.
- **Your Home Assistant** keeps each command of Orac for 10 days, or for as long as you have set there. So it has what you typed on a TV, also a password, and what Orac put on your shopping list. An administrator can read that. [Four lines in its settings](packaging/app/DOCS.md#what-you-type-on-a-tv) stop it.
- **The voice** leaves [more in Home Assistant](docs/voice.md#what-stays-in-your-home). It keeps the sound of each answer, and each night Orac lets it delete what nobody has heard for 90 days. If the program Whisper writes down your voice, its log has your words, and that can be for months. An administrator can read that log.
- **Your browser** keeps the order of your rooms, the ones that you hide, and the one that you opened last. It also keeps a mark that says that Orac was open there before. The mark is the same for everybody. When you have signed in for the page `Files`, it keeps your ID at Home Assistant too. That goes when you push `Sign out`, or when you stay away for a year. A cookie with a random number keeps other web sites from pushing your keys. Until you close the page, the browser also keeps the number of its chat, and what you have written on the page `Files` and not saved.
- **The app** talks only to your Home Assistant and to your Orac. Only the picture of a camera can come straight from a service of its maker. The app keeps what a browser keeps, and also the names and the addresses of your houses, the names of their rooms and buttons, what your last pushes outside the app did, when a house last gave no answer, which room is in the menu bar of a Mac, the number of your chat through Siri, and your yes to Claude. It keeps no picture of a camera. When a house trusts your phone, the app has a key for that, and the key works only in this phone. Your face stays with the phone, which tells the app only that it was you. What it keeps of one house, no other house gets. To take out a house with its names and with what its pages keep, hold its name and push `Forget`. On a Mac, click the name with the right button for that. Your yes to Claude and the number of your chat through Siri stay then, because they are for the whole app. On an iPhone and an iPad, all of it goes when you delete the app. On a Mac, take your houses out before you delete it. A backup of your device can still have it.
- **A backup** of Home Assistant can have Orac's files, those commands, and your key for Claude. So keep it as safe as a password.

## What goes to Anthropic

Claude, the AI from Anthropic, answers you and does what you write or say. For that, somebody in your home has put a key for Claude into Orac. Without that key, nothing goes to Anthropic.

The app asks you before it sends the first word there. A browser and a voice device do not ask. There, the person who put the key into Orac has said yes for the whole home.

With each message, this goes there:

- your words as text, with the rest of the same chat
- the names of your house, your rooms, your activities and your devices, with the buttons of each device and the names of their files
- what is on, how bright or how loud it is, and when it goes off by itself
- what plays or is paused, without its title, what does not answer, and what did not do its last push
- how many devices are not set up yet
- the room whose page is open, or the room of the voice device
- if your words come from a page, by voice or through Siri, and if Orac is in the sidebar of Home Assistant
- the time, the date, your time zone and your country
- the key, which says whose account pays, and the internet address of your home

This goes there only when Claude needs it for your message. It then stays in that chat:

- the title of what plays, with its series or its artist, its channel and its app
- the weather forecast, without the name of your town
- what is on your shopping list
- your timers, and your alarms with their rooms
- that an alarm has just rung beside you, without its time and its room. This goes there only by voice, in the first 15 minutes, and only when your words can mean more sleep, eg "Ten more"

This never goes there:

- the sound of your voice
- who is at home, your town, and the addresses in your home network
- your passwords, and what you type on a TV
- your cameras: no picture, no name, and not that you have some. Only the name of a lamp, a speaker or a plug that belongs to a camera can say it
- the phones that you trust
- a room or a thing with the line `show: no` in [its file](docs/files.md#a-device-device)

But your words and the names in your house go there as they are, eg a name with your street in it. A voice device can also take the words of a film, or of another person, for yours. Then those words go there. A room that you only hide in your browser goes there too.

When Orac searches the web, Claude writes a question for that. It can have what you wrote, eg your town, and the title of what plays. Orac tells Claude to leave out the names in your home. When the question has a word from your shopping list that you have not said, the chat shows it to you and asks first. By voice, Orac asks before each search that you have not asked for. It does not say the words of a search, and they can have something from your shopping list too. The question goes to Anthropic as a message of its own, with the time, the date, your time zone and your country. Other companies search the web for Anthropic, so they can get the words of that search. [Anthropic's list](https://www.anthropic.com/subprocessors) names them.

## What Anthropic does with it

All of this goes there only so that Claude can answer you. By [Anthropic's terms](https://www.anthropic.com/legal/commercial-terms), your messages are confidential. Anthropic uses them only for its service, and it trains no model with them. The companies that work for it have to protect them too. A court or a law can still ask for them. These are its terms for companies. Anthropic says that [a person at home may use such a key too](https://support.claude.com/en/articles/8987200-can-i-use-the-claude-api-for-individual-use), and that the same terms count then.

Its programs check each message for misuse, and [a small team there can read what they find](https://platform.claude.com/docs/en/manage-claude/enterprise-frontier-safeguards/human-review-and-access-transparency).

Anthropic [deletes each message within 30 days](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data), unless a law asks for more. If that check finds that a message breaks its rules, it can keep that one for up to 2 years. The result of the check can stay for up to 7 years. It [stores all of this in the USA](https://platform.claude.com/docs/en/manage-claude/data-residency), and its computers in other countries can answer you too.

## How you stop that

**In the app,** turn off `Send what I say to Claude`. On an iPhone and an iPad, it is in the Settings, under `Apps` and `Orac`. On a Mac, it is in the menu `Orac`. The chat closes, and the app asks you again before the next word goes out. Until then, no sentence goes to Claude through Siri or a shortcut either.

**For the whole home,** take the key for Claude out of Orac's settings. Then nothing goes to Anthropic any more, and all buttons still work. With Docker, take it out of `compose.yaml`, and run `docker compose up --detach orac` again.

What Anthropic has already goes within 30 days, as above. It says that it [deletes no single message sooner](https://privacy.claude.com/en/articles/7996875-can-you-delete-data-that-i-sent-via-api).

## Who else gets something

- **We, the people who make Orac, through Apple.** The App Store gives us numbers, eg how often people in each country have downloaded the app. While `Share With App Developers` is on, Apple also tells us how the app is used, and gives us a report when it crashes. That switch is in the Settings, under `Privacy & Security` and `Analytics & Improvements`. [None of this says who you are](https://www.apple.com/legal/privacy/data/en/app-analytics/). If you test the app with TestFlight, the switch does not count. [Apple then gives us](https://testflight.apple.com/) a report of each crash, which device you have, how often you open the app, and what you write to us there. If we have invited you by email, it gives us your name and your email address too. By Apple's rules, we use that only to make the app better, and give it to nobody. `Stop Testing` in TestFlight ends it.
- **GitHub,** because Orac and its new versions come from there. It sees the internet address of your home. Everybody can read what you write to us there.
- **The services of your voice assistant.** You choose them in Home Assistant. One writes down your voice, so it gets the sound. Another speaks the answers, so it gets their words. With `faster-whisper` and `piper`, all of that stays in your home.
- **The maker of your phone's keyboard,** if you push the microphone on it. It can get the sound.
- **Apple, when you use the app.** For its microphone, your device can load your language from there once. No word of yours goes there for that.
- **Apple, through Siri.** On an iPhone and an iPad, the app gives the names of your rooms, activities and devices to Siri on your device each time that you open it, also when you never use Siri. That is for sentences such as "Watch TV with Orac", and for the search of your device. The page `Siri` in the Settings says what goes to Apple when you talk to Siri: the sound, only the words, or neither. Your device can send names from your apps with it, so that Siri understands you better. And Apple [may take such names out of apps](https://developer.apple.com/documentation/appintents/app-shortcuts) to train its models, with nothing that says whose they are. It does not say if the names from your home are among them. If you do not want Siri to use them, open `Excluded Apps` on the same page, and add Orac. Then the search of your device leaves Orac out too. This list is there since iOS 27.2. [Apple says more](https://www.apple.com/legal/privacy/data/en/ask-siri-dictation/).
- **Siri, when you give it a whole sentence for Orac.** That is the action `Ask Orac`, in [a shortcut of your own](native/apple/Orac/README.md#a-shortcut-for-whole-sentences). Your sentence then goes to Claude, as from the chat. Siri says the answer, so it gets its words. They can have names from your home, what plays, your timers, your alarms and your shopping list. This can work on the locked phone too, and then each person who asks your phone can hear them. `Allow Siri When Locked` in the settings of Siri turns that off.
- **The service that brings messages to your phone,** when a timer ends there. Home Assistant sends it eg "Pasta finished".
- **The maker of a device,** if Home Assistant reaches that device through a service of its maker. The maker then learns what you switch. A camera can also send its picture through such a service. Then the maker learns when you look.
- **A server of the people who make Home Assistant,** `stun.home-assistant.io`. With most cameras, your Home Assistant asks it for the internet address of your home each time that you look. It gets no picture and no name of a camera.
- **A web site,** when you open its link in an answer. The link can have words of your chat in it. Orac opens none by itself.

## Questions

Write to [info@builtwithorac.dev](mailto:info@builtwithorac.dev), or ask on [GitHub](https://github.com/orac-hq/orac/issues), where everybody can read it. [The history of this page](https://github.com/orac-hq/orac/commits/main/PRIVACY.md) shows each change.
