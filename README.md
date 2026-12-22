# DJ Game

A rhythm game where the level is a DJ mix. The mix script draws the notes, sets
the target sound and scores you, and your moves change the live audio.

Built with **Godot 4.8 stable** (standard version, not .NET).

## Play the transition test

Import `project.godot` in Godot, plug in a controller and press F5.

| Move | DualSense | Keyboard |
| --- | --- | --- |
| Crossfader (stays where you leave it) | Left stick left / right | A / D |
| Deck A bass on/off | L1 | Q |
| Deck B bass on/off | R1 | E |
| Filter sweep on deck A (release to open) | Right stick up | W |
| Play / restart | Cross | Space |
| Hear the target mix | Triangle | T |

Keep the white dot on the coloured line. Shaded areas are the scored moves.

## Layout

- `levels/`: mix scripts. `lanes` are automation points as `[beat, value]`; `moves` are the scored windows.
- `src/input/`: `DjInput` is the device-independent control state. A new controller is a new subclass.
- `src/mix/`: mix script and scoring.
- `src/audio/`: the live two-deck mixer.
- `audio/`: tracks, with licences in `LICENSES.md`.

## Tests

```
godot --headless --path . --import
godot --headless --path . -s tests/run_tests.gd
```
