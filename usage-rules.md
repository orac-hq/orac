# Rules for an AI agent in this repo

Read [CONTRIBUTING.md](CONTRIBUTING.md) first. It says how to start Orac, how to test it, and what a change needs.

## Intent

The person who looks after Orac plans the work with [Intent](https://github.com/builtwith-intent/intent). Its notes are in the folder `intent`. A change to Orac does not need Intent. If you do not have it, do not install it, and leave that folder as it is.

## Do

- Use the made-up house: `mix phx.server`. It controls no real device.
- Run `mix precommit` before each commit.
- Use these two commands, although `.claude/AGENTS.md` names `bin/devbin` for each build and each test. `mix precommit` also writes the tables of `docs/files.md`, and `bin/devbin test` does not.
- Leave the push and the pull request to the person, unless the person asks you for them.

## Never

- Never start Orac with `HOME_ASSISTANT` unless the person asks for it. With this setting, Orac controls real devices in a real home.
- Never write the name, the address, or a secret of a real home into a file, a test, a picture, or a commit message.
- Never edit the files in `orac` and `bin/.devbin/lib`, or the tables in `docs/files.md`. Programs make them.
- Never skip the check of a commit with `--no-verify`.
