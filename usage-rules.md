# Rules for an AI agent in this repo

This page is for an AI agent that works on Orac. Read [CONTRIBUTING.md](CONTRIBUTING.md) first. It says how to start Orac, how to test it, and what a change needs.

## Intent

The people who look after Orac plan their work with [Intent](https://github.com/builtwith-intent/intent), and its notes are in the folder `intent`. A change to Orac does not need Intent. If you do not have it, do not install it, and leave that folder as it is.

## Do

- Use the made-up house: `mix phx.server`. It controls no real device.
- Run `mix precommit` before each commit.
- Leave the push and the pull request to the person, unless the person asks you for them.

## Never

- Never start Orac with `HOME_ASSISTANT` unless the person asks for it. Orac then controls real devices in a real home.
- Never write the name, the address, or a secret of a real home into a file, a test, a picture, or a commit message.
- Never edit the files in `orac` and `bin/.devbin/lib`, or the tables in `docs/files.md`. Programs make them.
- Never skip the check of a commit with `--no-verify`.
