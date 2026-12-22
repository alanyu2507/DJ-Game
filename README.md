# DJ Game

A rhythm game where the level is a DJ mix. The mix script draws the notes, sets
the target sound and scores you, and your moves change the live audio.

Built with **Godot 4.8 stable** (standard version, not .NET).

The game itself is now in [`druse/`](druse/README.md), its own Godot project. The
transition test below came first.

## Play the transition test

Import `project.godot` in Godot, plug in a controller and press F5.

| Control | What it does | Deck A | Deck B | Keyboard A | Keyboard B |
| --- | --- | --- | --- | --- | --- |
| Wheel | Moves the needle; it stays where you leave it | Left stick | Right stick | A / D | J / L |
| Slider | Tile width and color, and deck volume | L2 | R2 | S / W | K / I |
| Button | Hits the bumps | L1 | R1 | Q | U |
| Tempo knob | Keeps the deck on the beat | D-pad left / right | Square / Circle | Z / X | N / M |

Options or Space plays. Create or T plays the target mix by itself.
Hold L2 from the start: deck A opens at full volume.

- A needle that is off the tile muffles its deck.
- Arrows on a lane mean turn the tempo knob that way until the dial matches. Miss
  it and the deck drifts off the beat: you hear it, and the beat lines break apart.
- Bass and filter are played by the mix.

## Level rule

At most two things may change at any moment, because the player has two hands. A
button press counts only at its own instant, so another change can start right on
it. Difficulty is the rest between changes (`gap_beats` in the level). The rule
lives in `src/mix/level_rules.gd` and the tests enforce it.

## Layout

- `levels/`: mix scripts. `lanes` (played) and `automation` (automatic) are points as `[beat, value]`; `bumps` are beats.
- `tools/build_level.py`: cuts the audio and derives wheel paths and bumps from the music.
- `src/input/`: `DjInput` is the device-independent control state. A new controller is a new subclass.
- `src/mix/`: the mix script and level rules.
- `src/game/`: rules and scoring (`game_session.gd`), drawing (`highway_view.gd`) and `main.gd`, which connects them.
- `src/audio/`: the live two-deck mixer.
- `audio/`: tracks, with licences in `LICENSES.md`.

## Tests

```
godot --headless --path . --import
godot --headless --path . -s tests/run_tests.gd
```
