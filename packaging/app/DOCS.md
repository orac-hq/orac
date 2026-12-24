# Orac

## Start

1. Push `Start`. Orac puts itself into the sidebar.
2. Open Orac there. You need no other login and no token.

## Phones and tablets

Everybody in the sidebar has signed in to Home Assistant. For a page with no login, open Orac's own port:

1. Open Orac in the sidebar, as an administrator. Push `Rooms`.
2. Push `Let phones and tablets in`, at the end of that page. Orac starts again, and the page is away for a few seconds.
3. On the phone, open the address that now stands beside this button, eg `http://homeassistant.local:4650`.

Everybody on your home network can now open Orac's page and push every key. Never open this port to the internet. A second push on `Let phones and tablets in` closes it.

## Claude

You can write to Orac, and Claude, the AI from Anthropic, pushes the keys. For that, Orac needs a key of your own, and Anthropic sends you the bill. With no key, everything else works.

1. Make a key on [platform.claude.com](https://platform.claude.com).
2. In Home Assistant, open `Configuration` of this app. Type the key under `Key for Claude`, and push `Save`.

`Limit for Claude` says how much Claude may cost in one day, for the whole house. With 0, Claude is off. Orac needs no new start for either of them.

## The files of your house

Orac keeps the files of your house in a folder of its own. You find it in the `app_configs` of Home Assistant. An update of Orac leaves these files alone, and a backup of Home Assistant has them. Such a backup also has your key for Claude in it, so keep it to yourself.

## Updates

Home Assistant shows when there is a new version. Turn on `Create backup before updating` before you push `Update`. With that backup, you can go back.

## Help

If something does not work, tell us on [GitHub](https://github.com/builtwith-orac/orac/issues). The `Log` of the app helps us. It has no password and no key in it.
