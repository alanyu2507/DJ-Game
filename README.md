# DJ Game

A rhythm game where the level is a DJ mix. The mix script draws the notes, sets
the target sound and scores you, and your moves change the live audio.

Built with **Godot 4.8 stable** (standard version, not .NET).

## Play the transition test

Import `project.godot` in Godot, plug in a controller and press F5.

| Control | What it does | Deck A | Deck B | Keyboard A | Keyboard B |
| --- | --- | --- | --- | --- | --- |
| Wheel | Moves the needle; it stays where you leave it | Left stick | Right stick | A / D | J / L |
| Button | Hits the bumps | L1 | R1 | Q | U |
| Fader | Deck volume, matched to the line beside the lane | L2 | R2 | S / W | K / I |
| Width knob | Bass | D-pad down / up | Cross / Triangle | Z / X | N / M |
| Color knob | Filter sweep | D-pad left / right | Square / Circle | C / V | , / . |

Options or Space plays. Create or T plays the target mix by itself.
Hold L2 from the start: deck A opens at full volume.

A needle that is off the tile muffles its deck. Tap a knob for a small step, hold
it for a big turn.

## Layout

- `levels/`: mix scripts. `lanes` are automation points as `[beat, value]`; `bumps` are beats.
- `tools/build_level.py`: cuts the audio and derives wheel paths and bumps from the music.
- `src/input/`: `DjInput` is the device-independent control state. A new controller is a new subclass.
- `src/mix/`: the mix script.
- `src/game/`: rules and scoring (`game_session.gd`), drawing (`highway_view.gd`) and `main.gd`, which connects them.
- `src/audio/`: the live two-deck mixer.
- `audio/`: tracks, with licences in `LICENSES.md`.

## Tests

```
godot --headless --path . --import
godot --headless --path . -s tests/run_tests.gd
```
