# Privacy

Orac runs on a computer in your home. Neither Orac nor [its app for an iPhone, an iPad, and a Mac](native/apple/Orac/README.md) sends anything to the people who make them. These people get only [some numbers and reports](#the-people-who-make-orac), from Apple and GitHub. You need no account for Orac or its app. They show no ads, and they track nobody.

If Orac has a key for Claude, what you write or say to Orac goes to [Anthropic](#what-goes-to-anthropic), with the names in your home.

Orac has no login of its own. Everybody who can open it sees what is on, and can ask for your shopping list and your alarms. [Security](SECURITY.md#orac-has-no-login) says how to keep strangers out.

## What stays in your home

### Orac's files

Orac keeps files on its computer. They include:

- the files of your house
- its login at your Home Assistant, and a key of its own
- your alarms
- the list of the phones that you trust
- since when each lamp and plug is on
- which files of your house Orac has written itself
- the area in which each device was last
- what Claude has cost today
- which sign-ins for the page `Files` have ended
- which services your voice assistants use for your speech
- which TV or speaker is muted because somebody speaks to a voice device, and since when

The help says [how to take Orac away](packaging/app/DOCS.md#take-orac-away), and what stays then.

### Orac's log

The log says which page somebody opened, what each message to Claude cost, and what happened, eg:

- that somebody stopped an alarm
- how long a timer runs
- how many things went on your shopping list
- which push did not work

If `Detailed log` is on, the log also contains each push, eg the numbers of a PIN, and each change of a device. It then also says when somebody spoke to a voice device, in which room, and when Orac muted a TV for that. It never contains what you wrote or said.

### A chat

At home, a chat is only in Orac's memory, and no other device shows it. Orac forgets it one hour after its last use. After ten minutes, it forgets what you said by voice. The round arrow in the chat clears it at once.

### The sound of your voice

The sound comes to Orac only if a voice assistant has `Orac` under `Speech-to-text`. Orac keeps it only in its memory, and forgets it when the command is over. It gives the sound only to the service that this voice assistant had before, or to one with the `Wyoming Protocol`, eg Whisper.

If you push the microphone in the app, your device writes down your words, and the sound never leaves it.

### The picture of a camera

The picture opens only in the app, on an iPhone or an iPad that you trust. It is encrypted, and it goes to the phone from your Home Assistant, or straight from a service of the camera's maker. Orac never has the picture.

### Your Home Assistant

Home Assistant keeps each command of Orac for 10 days, or for as long as you have set there. This includes what you typed on a TV, even a password, and what Orac put on your shopping list. An administrator can read it. [Four lines in its settings](packaging/app/DOCS.md#what-you-type-on-a-tv) stop this.

If you use the voice, Home Assistant keeps [more](docs/voice.md#what-stays-in-your-home):

- It keeps the sound of each answer. Each night, Orac lets it delete what nobody has heard for 90 days. You can change this number in Orac's settings.
- If the program Whisper writes down your voice, its log contains your words, maybe for months. An administrator can read this log.

### Your browser

Your browser keeps:

- the order of your rooms, the rooms that you hide, and the room that you opened last
- a mark that Orac was open there before. This mark is the same for everybody
- a cookie with a random number. It stops other web sites from pushing your buttons
- your ID at Home Assistant, if you have signed in for the page `Files`. The browser deletes it when you push `Sign out`, or after a year with no visit

Until you close the page, it also keeps the number of its chat, and how the page was opened. The same is true of text on the page `Files` that you have not saved.

### The app

The app talks only to your Home Assistant and your Orac. Only the picture of a camera can come straight from a service of its maker.

The app keeps what a browser keeps, and also:

- the names and the addresses of your houses, and the names of their rooms and buttons
- what your last pushes outside the app did
- when a house last gave no answer
- which room is in the menu bar of a Mac
- the number of your chat through Siri
- your permission for Claude
- if a house trusts your phone: a key that works only in this phone

It keeps no picture of a camera. The phone checks your face, and tells the app only that it was you. No house gets what the app keeps of another house.

To remove a house and all that the app keeps of it, hold its name and push `Forget`. On a Mac, right-click its name. Your permission for Claude and the number of your chat through Siri stay, because they are for the whole app.

On an iPhone and an iPad, all of it is deleted with the app. On a Mac, remove your houses before you delete it. A backup of your device can still have it.

### A backup of Home Assistant

A backup can contain Orac's files, the commands that Home Assistant keeps, and your key for Claude. Keep it as safe as a password.

## What goes to Anthropic

Claude is the AI from Anthropic. It answers you, and does what you write or say. Without a key for Claude in Orac's settings, nothing goes to Anthropic.

The app asks you before it sends the first word there. A browser and a voice device do not ask, because the person who put in the key has said yes for the whole home.

With each message, this goes there:

- your words as text, with the rest of the same chat
- the names of your house, your rooms, your activities, and your devices, with the buttons of each device and the names of their files
- what is on, how bright or how loud it is, and when it goes off by itself
- what plays or is paused, without its title
- which devices do not answer, and which did not do their last push
- how many devices are not set up yet
- the room whose page is open, or the room of the voice device
- whether your words come from a page, by voice, or through Siri
- whether Orac is in the sidebar of Home Assistant
- the time, the date, your time zone, and your country
- the key, which says whose account pays, and the internet address of your home

This goes there only when Claude needs it for your message:

- the title of what plays, with its series or its artist, its channel, and its app
- the weather forecast, without the name of your town
- what is on your shopping list
- your timers, and your alarms with their rooms

It then stays in that chat.

By voice, Claude can also learn that an alarm has just rung beside you, without its time and its room. This goes there only in the first 15 minutes, and only when your words can mean that you want more sleep, eg "Ten more".

This never goes there:

- the sound of your voice
- who is at home, your town, and the addresses in your home network
- your passwords, and what you type on a TV
- the pictures and the names of your cameras, and that you have a camera. Only the name of a lamp, a speaker, or a plug that belongs to a camera can say that you have one
- the phones that you trust
- a room or a device with the line `show: no` in [its file](docs/files.md#a-device-device)

But your words and the names in your house go there as they are, eg a name with your street in it. If a voice device takes the words of a film or of another person for yours, they go there too. So does the name of a room that you only hide in your browser.

### A search of the web

For a search of the web, Claude writes a question. It can contain what you wrote, eg your town, and the title of what plays. Orac tells Claude to leave out the names in your home.

If the question contains a word from your shopping list that you have not said, the chat shows it to you and asks first. By voice, Orac asks before each search that you have not asked for. It does not say the words of the search, and they can contain something from your shopping list too.

The question goes to Anthropic as a message of its own, with the time, the date, your time zone, and your country. Other companies search the web for Anthropic, so they can get the words of the search. [Anthropic's list](https://www.anthropic.com/subprocessors) names them.

## What Anthropic does with it

All of this goes there only so that Claude can answer you. By [Anthropic's terms](https://www.anthropic.com/legal/commercial-terms), your messages are confidential. Anthropic uses them only for its service, and it trains no model with them. The companies that work for it have to protect them too. A court or a law can still ask for them.

These are its terms for companies. Anthropic says that [a person at home may use such a key too](https://support.claude.com/en/articles/8987200-can-i-use-the-claude-api-for-individual-use), and that the same terms count then.

Its programs check each message for misuse, and [a small team there can read what they find](https://platform.claude.com/docs/en/manage-claude/enterprise-frontier-safeguards/human-review-and-access-transparency).

Anthropic [deletes each message within 30 days](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data), unless a law asks for more. It can keep a message that breaks its rules for up to 2 years, and the result of the check for up to 7 years. It [stores all of this in the USA](https://platform.claude.com/docs/en/manage-claude/data-residency), and its computers in other countries can answer you too.

## How to turn Claude off

### In the app

Turn off `Send what I say to Claude`. On an iPhone and an iPad, it is in the Settings, under `Apps` and `Orac`. On a Mac, it is in the menu `Orac`. The chat closes, and the app asks you again before the next word goes out. Until then, no sentence goes to Claude through Siri or a shortcut either.

### For the whole home

Take the key for Claude out of Orac's settings. Then nothing goes to Anthropic any more, and all buttons still work. With Docker, take it out of `compose.yaml`, and run `docker compose up --detach orac` again.

Anthropic deletes what it already has at [the usual times](#what-anthropic-does-with-it). It [deletes no single message sooner](https://privacy.claude.com/en/articles/7996875-can-you-delete-data-that-i-sent-via-api).

## Who else gets something

### The people who make Orac

They get this from Apple:

- The App Store gives them numbers, eg how often people in each country have downloaded the app.
- If `Share With App Developers` is on, Apple also tells them how the app is used, and gives them a report when it crashes. This switch is in the Settings, under `Privacy & Security` and `Analytics & Improvements`. [None of this says who you are](https://www.apple.com/legal/privacy/data/en/app-analytics/).
- If you test the app with TestFlight, that switch does not count. [Apple then tells them](https://testflight.apple.com/) of each crash, which device you have, how often you open the app, and what you write to them there. If they have invited you by email, it also gives them your name and your email address. By Apple's rules, they use this only to make the app better, and give it to nobody. `Stop Testing` in TestFlight ends it.

GitHub tells everybody how often Orac and its app for the Mac have been downloaded.

### GitHub

Orac, its app for the Mac, and their updates come from GitHub, so it sees the internet address of your home.

### The services of your voice assistant

You choose them in Home Assistant. One writes down your voice, so it gets the sound. Another speaks the answers, so it gets their words. With `faster-whisper` and `piper`, all of that stays in your home.

### The maker of your phone's keyboard

The maker can get the sound, if you push the microphone on the keyboard.

### Apple

For the microphone of the app, your device can load your language from Apple once. No word of yours goes there for that.

On an iPhone and an iPad, the app gives the names of your rooms, activities, and devices to Siri on your device. It does this each time that you open it, even if you never use Siri. The names are for sentences such as "Watch TV with Orac", and for the search of your device.

The page `Siri` in the Settings says what goes to Apple when you talk to Siri: the sound, only the words, or neither. Your device can send names from your apps with it, so that Siri understands you better. Apple [may also take such names out of apps](https://developer.apple.com/documentation/appintents/app-shortcuts) to train its models, with nothing that says whose they are. It does not say if the names from your home are among them. [Apple says more](https://www.apple.com/legal/privacy/data/en/ask-siri-dictation/).

If you do not want Siri to use the names, open `Excluded Apps` on the same page, and add Orac. The search of your device then leaves Orac out too. This list needs iOS 27.2 or newer.

### Siri, when you give it a whole sentence for Orac

This is the action `Ask Orac`, in [a shortcut of your own](native/apple/Orac/README.md#a-shortcut-for-whole-sentences). Your sentence goes to Claude, as from the chat. Siri says the answer, so Siri gets the words of the answer too. They can contain names from your home, what plays, your timers, your alarms, and your shopping list.

This can work on the locked phone too, and then each person who asks your phone can hear them. `Allow Siri When Locked` in the settings of Siri turns that off.

### Others

- The service that brings messages to your phone, when a timer ends there. Home Assistant sends it a short text, eg "Pasta finished".
- The maker of a device, if Home Assistant reaches the device through a service of its maker. The maker then learns what you switch. If a camera sends its picture through such a service, the maker also learns when you look.
- `stun.home-assistant.io`, a server of the people who make Home Assistant. With most cameras, your Home Assistant asks it for the internet address of your home each time that you look. It gets no picture and no name of a camera.
- A web site, when you open its link in an answer. The link can contain words of your chat. Orac opens no link by itself.

## Questions

Write to [info@builtwithorac.dev](mailto:info@builtwithorac.dev), or ask on [GitHub](https://github.com/orac-hq/orac/issues), where everybody can read it. [The history of this page](https://github.com/orac-hq/orac/commits/main/PRIVACY.md) shows each change.
