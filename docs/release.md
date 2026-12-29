# Make a release

These steps are for the person who looks after this repo. You need [GitHub's command line](https://cli.github.com), signed in with an account that can push to `main`. You also need Elixir and Erlang, as for [a start from the source](../CONTRIBUTING.md#start-orac-from-its-source).

1. In `CHANGELOG.md`, write what is new under a heading such as `## [1.1.0] - unreleased`, and commit it. Home Assistant shows this text before the update. Write what changes for a person. If they have to do something themselves, write that first.
2. Run `bin/devbin release v1.1.0`. It says what it will do, and asks once.

The command runs all tests on your computer. At the same time, GitHub runs its checks, makes the image for `aarch64` and `amd64`, and tests it in a real Home Assistant OS. If all of this works, the version gets its tag. GitHub then signs these images and gives them the version. At the end, each Home Assistant gets the new folder `orac`, and offers the update.

If the command stops, correct the cause, and run it again. It continues from there. Never change the folder `orac` or the file `repository.yaml` by hand, because the checks refuse that.

## Send the app to TestFlight

The app for the iPhone and the iPad has its own command. You need Xcode with your login in its settings, XcodeGen, and bash 5 (`brew install xcodegen bash`). Run the first line only once. It sets the team that signs the app:

```bash
git config orac.appleTeam <its ten letters and digits>
bin/devbin testflight
```

The command makes the app from a commit that is on `main` at GitHub. It checks the app, and sends it to TestFlight for the members of the team. To give it to other testers, add it to their group at App Store Connect. Apple reviews the first build of each version before they get it. The app has the version of Orac, and its build number is the number of commits. So a new build needs no change in the repo.

Keep the screen unlocked until the command ends. If the screen is locked, Xcode cannot read its login, and it forgets the account.

- `bin/devbin testflight devices` makes a file for the registered devices of the team, without TestFlight.
- `bin/devbin testflight check` only makes and checks the app. It needs no login and no team.

All three commands run the tests of the app first, and stop if a test fails. GitHub does not run these tests, because nothing of Orac runs on a Mac there.
