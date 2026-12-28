# The design system of Orac

Orac has large keys, few words, and one colour that says what is on.

**[`preview.html`](preview.html) shows all of it:** the logo, the colours, the type, each part in each of its states, all signs, and the pages as they are. Open the file in a browser.

## Where each thing is

The app itself is the design system. This folder only shows it, and a test holds each colour below equal to the one in the app.

| What                                              | Where                                                              |
| ------------------------------------------------- | ------------------------------------------------------------------ |
| The colours, the type, and the sizes              | [`app.css`](../../assets/css/app.css)                              |
| The tile, the switch, the question, and the signs | [`parts.ex`](../../lib/orac_web/components/parts.ex)               |
| The keys of a remote and of a device              | [`panels.ex`](../../lib/orac_web/components/panels.ex)             |
| The pages                                         | [`screens.ex`](../../lib/orac_web/components/screens.ex)           |
| The chat                                          | [`chat.ex`](../../lib/orac_web/components/chat.ex)                 |
| The files                                         | [`file_screens.ex`](../../lib/orac_web/components/file_screens.ex) |
| What each button of a handheld does               | [`buttons.ex`](../../lib/orac_web/buttons.ex)                      |
| The icon and the logo                             | [The brand](../brand/README.md)                                    |

## The rules

1. **One push does it.** What goes on and off has a switch. What opens a page has an arrow. What shows the picture of a camera has a small camera.
2. **Yellow is on.** Beside that, only the key that a page waits for is yellow, eg `Save`.
3. **The colour of a key says what it is:** a room, an activity, a device, or a way to another page. White is where the person is now.
4. **No colour speaks alone.** A tick, a switch, a cross, or the place of the key says the same.
5. **A page explains nothing.** It has names, values, actions, errors, and the states that a person has to act on.
6. **A question comes only before something that can go wrong.** The answer that changes nothing stands first.
7. **What does not answer keeps its place.** It is dim and its switch does nothing, but a person can still read its name.
8. **All screens have the same pages.** Nearly every size is in rem, and one rem grows with the screen. So a page grows as one piece.
9. **A long name gets smaller letters, and then a third line.** Only what is still too long ends in dots.
10. **A push shows at once.** The key lights up under the finger before the house has answered.

## The colours

### What a key is

| Colour     | Value     | What it says                 |
| ---------- | --------- | ---------------------------- |
| `room`     | `#0b382b` | A room                       |
| `activity` | `#382b50` | An activity, and its Off     |
| `brick`    | `#26343a` | A device, and each other key |
| `way`      | `#1b2529` | A way to another page        |

### On, off, and wrong

| Colour   | Value     | What it says                   |
| -------- | --------- | ------------------------------ |
| `yellow` | `#f2c230` | It is on                       |
| `edge`   | `#47595f` | A switch that is off, and a no |
| `red`    | `#d8362f` | It did not work                |

### The ground and the words

| Colour  | Value     | What it says                                   |
| ------- | --------- | ---------------------------------------------- |
| `ink`   | `#0b0e0f` | The ground, and the words on a light key       |
| `paper` | `#f6f6f3` | The words, where the person is, and a question |
| `quiet` | `#bfd6da` | A second line, and a sign beside a name        |

### The colour keys of a remote

| Colour  | Value     | What it says  |
| ------- | --------- | ------------- |
| `green` | `#3e9b5c` | The green key |
| `blue`  | `#3d7fd6` | The blue key  |

The red key and the yellow key have `red` and `yellow`. The key for a colour of a lamp has that colour, and `app.css` has these values beside the keys.

On the page of one device, `ink` and `brick` change places. So a glance tells that page from a remote.

[A test](../../test/orac_web/shades_test.exs) holds the words as easy to read on `room`, `activity`, and `way` as they are on `brick`.

## The type

- **Space Grotesk Bold** is for names: of a room, a device, an activity, and a key.
- **Inter** is for all other words: what somebody says, and the state below a name.

`preview.html` has the sizes of the letters and of the parts, on a phone and on a wide screen. It takes them from the pages that it shows.

## The states

| State                     | What a person sees                       |
| ------------------------- | ---------------------------------------- |
| Off                       | The colour of what it is                 |
| On                        | Yellow, with a tick or a switch          |
| It starts                 | A yellow light that goes on and off      |
| It does not answer        | Dim, with `Not answering` below the name |
| The last push did nothing | A cross on red                           |

## The screens

| Screen                  | What is different there                                                                                 |
| ----------------------- | ------------------------------------------------------------------------------------------------------- |
| A phone                 | The numbers of a remote stand below its arrows                                                          |
| A wide screen           | The numbers stand beside the arrows                                                                     |
| A handheld with buttons | Each key also has the name of its button, and a white ring goes round the tile that the button A pushes |

## After a change of the look

Draw `preview.html` again, at the top of this repo:

```sh
mix assets.build
mix run --no-start design/system/source/gen.exs
```

The app draws it with a made-up house. The page names the last commit that changed the app itself.
