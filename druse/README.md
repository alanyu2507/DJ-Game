# Druse

This project holds two games: Druse, and [Triad](#triad) with one or two circles, described at the end.

A rhythm game where you mix two songs through a round glass dial. Each crystal is one
stem of a song. It is its own Godot 4.8 project because it needs the Forward+ renderer.

Import `druse/project.godot` and press F5. `main.tscn` is the earlier look test, with no gameplay.

## Play

| Control | What it does | Left deck | Right deck | Keys left | Keys right |
| --- | --- | --- | --- | --- | --- |
| Turntable | Moves the port from segment to segment, right is clockwise | Left stick left / right | Right stick left / right | A D | J L |
| Slider | Grows the port at its upper end, one segment at a time | Left stick up / down | Right stick up / down | S W | K I |
| Knob | Low, medium, high: match the falling lines | D-pad left / right | Square / Circle | Q E | U O |
| Button | Hit the bright bars | Left stick press (L3) | Right stick press (R3) | F | H |

In the menu the left knob changes the level, the right knob the pace, the left button the decks, and the
right button plays, so a board with only these controls can do everything. Holding both buttons pauses;
then the right one resumes and the left one leaves. (That is a side of the game; on the board it is the control
across from it.) A DualSense can also use Cross to play, Triangle to
watch, Options for help or pause, and Create for background detail. On the keyboard: Enter, T, H, Space, G.
Tab shows the frame rate.

"Controller" in the menu (touchpad or C, remembered) says how to read the sticks:

- **Gamepad**: the sticks spring back, so a push moves the port or its width one step, and more while it is held.
- **Board**: a custom board that shows up as a DualSense with the mapping above, where each turntable goes with
  the slider, knob and button of the opposite side. Sideways is how far the hand has turned the turntable: a
  full turn goes once through the 256 readings and starts over, and it rests while only the motor turns it.
  Every eighth of a turn moves the port one segment, and the board makes the hand feel a click there. Up / down is the slider's position itself. The knob holds
  D-pad left or Square for low, D-pad right or Circle for high, and nothing for medium.

### Segments

Each half's rim is split into equal segments: 4 at slow, 6 at club, 8 at peak (`play/chart/segments.gd`). The
port covers one or more in a row, at most three quarters of the rim, and always lies on it as a whole. It grows
at its upper end and gets narrower there too. At the very top it moves down one segment to grow. The slider has
to go clearly past the edge of a step to leave it, so a shaky reading moves nothing (`play/controls/player_controls.gd`).

Charts are put on segments when they load, with turns that a hand can make: at most half a turn, and 0.2 seconds
for each eighth. `tools/build_song.py` already writes such moves. The mixes are composed freely, and their music
keeps following what was composed.

### Motorized turntables

In Board mode the game also drives the board's turntables (`play/board/turntables.gd`): they spin while
someone plays and stop in the pause, the menu and a watched game. A turntable hums for as long as its port
cuts both lasers, and a hit shakes it much harder. These keys change them, also during a level, and the values are remembered:

| Key | What it does |
| --- | --- |
| M | Motors on or off, or restart them after they stopped by themselves |
| - and = | Resistance on top of what is tuned into the STM32, which is where it starts |
| [ and ] | Speed, 3 to 60 rpm |

If the game stutters, the board stops the motors, and they start again by themselves if it lasted less than a
second. Otherwise a motor that stopped by itself stays off until the player restarts it, as the STM32 demands:
after a fault, a longer freeze of the game or a pulled cable. The game says which one stopped. M, or pausing and resuming, restarts
it; that switches both off for a moment, because they share one switch. Tab shows what each one is doing.
The exported game also writes `druse-log.txt` next to `Druse.exe` (`play/board/play_log.gd`), with every change of
the motors, every stutter and the frame rate.

A DualSense has no command for this, so the game sends the board feature report 0xE0
(`play/board/board_message.gd`, and `firmware/pico/README.md` for the other end). It goes through a small
Windows library, `play/board/native/`; its `SConstruct` says how to rebuild it. Godot reports the library as
missing on other systems, which is harmless: hits then rumble as on any gamepad. The library must stay
next to `Druse.exe`.

The scene is drawn larger than the window when the graphics card has time to spare, then
shrunk (`stage/sharpness.gd`). Keys 1 to 4 fix that at 1x, 1.25x, 1.5x or 2x; 0 is automatic.
Each change stops the picture for a moment, so during a level it only goes down, when the graphics card can't keep up.

## How a level works

The player never changes the music. Hitting something on time adds a sound of its own
(`tools/build_hits.py`): a stroke for a strike, a small tick when a move lands on its beat.

A level is either one finished song that plays untouched (see "A level from one song") or a DJ mix
of two. In a mix, `play/levels/NAME.json` holds the moves and strikes, written by hand, and the same
moves draw the dial, mix the music and score the player. Falling
lines and crystal light come from the songs themselves (`NAME.music.json`, measured by
`tools/build_level.py`). `play/chart/chart_rules.gd` holds the design rules and the tests enforce them:

- At most two things change at once. A strike counts only at its own instant.
- A deck's wheel and knob never move together, because one thumb works both.
- A deck never opens onto a stem that is silent in the song.

A new level: split both songs with `tools/build_stems.py`, write the chart, then run
`tools/build_level.py`. Both songs must share a tempo; stretch one first if needed:
`ffmpeg -i in.flac -af rubberband=tempo=1.0416667 out.flac` took "aestate" from 120 to 125 BPM.

## A level from one song

```
ffmpeg -i SONG.mp3 -ar 44100 -ac 2 song.wav
python tools/build_stems.py --vocals song.wav MODEL_DIR STEMS
python tools/build_song.py tools/songs/NAME.json song.wav STEMS
```

`tools/songs/NAME.json` is the song sheet, written by hand: tempo, where bar 1 starts, and for each
section which parts of the song each hand follows. The script picks the notes from what those parts
really play. Every pace has its own notes. What makes a pace hard is `FIGURES` in the
script: both wheels turning opposite ways, a turn on one side with a new width on the other, and the
falling lines changing width several beats in a row. Presses fill the space in between. The stems are only listened to; the game plays the song file.

The song goes to `play/levels/songs/`, which git ignores: these songs belong to someone else and must
not be pushed. Without the file the level is missing from the menu, and the tests still check its chart.

## Making a level

Drop two things in; no shared file changes and the menu finds the level by itself.

1. `play/levels/NAME.json`, as above, plus `"name"` (one short word for the menu), `"order"` (place in
   the menu), `"world"` (its scene) and `"drops"` (beats on which the full beat comes in).
2. `worlds/NAME/`, a scene whose root extends `World` (`play/world.gd`). Override what you need:
   `arrange(camera)` on resize, `pose(live, delta)` every frame, `on_strike(deck, hit)`,
   `on_line(deck, caught)`, `use_detail()` for the `detail` setting (0 to 2).

`live` (`play/live.gd`) is what is happening right now: `beat`, `kick`, `build`, `drop`, `energy` (what
you hear of each stem), `loud` (what the song plays), `ports`, `knobs`, flashes for hits and
misses, `since_hit(deck, stem)`. `live.feed(material)` hands the usual ones to a shader.

Set on the world's root in the inspector:

- `palette` (`play/palette.gd`): colors of the glass, the light in it and the words outside it. The
  defaults are the crystal world's. On a dark world make `outside_text` light and `pale` dark. Set
  `night` (0 to 1) when the world darkens, and the words follow.
- `environment`: switches the studio's light, sky and paper backdrop off and uses this. Bring
  your own lights and background; don't add a WorldEnvironment node.

### Light

Give the world a `LightRig` node (`stage/light_rig.gd`), list the materials that show its beams in
`lit`, call `play(live, delta)` from `pose`, and pass on `on_strike`,
`on_arrive`, `on_line` and `use_detail`. Its
lamps are real `SpotLight3D`s, so lit materials and the dial answer by themselves. Unlit shaders
include `stage/light_rig.gdshaderinc`: `rig_air` is the beams in the air along a ray, `rig_on` what
lands on a surface, `rig_in` what passes through a point. Colors, places and power are set per world.
Don't name a local variable like one of the world's uniforms; Godot mixes them up across includes.

A level is dark most of the time. Its own light (`house`) is nearly off in play, goes out in the last
bar before each of the level's `drops`, and comes on fully at the drop, racing outwards from the dial.
In between, what the player does lights it: a hit, a move made in time (`on_arrive`) or a caught line
sends a wave of light over the scenery. So multiply everything the world shows by `rig_house` plus
`rig_wash`, both at `rig_spot(SCREEN_UV, VIEWPORT_SIZE)`, and add `rig_wash` where the scenery has no
light of its own to multiply. `wash`, `flare` and `drop_light` on the rig set how strong that is per
world. The more is lit already, the less a hit adds, or quick hits would flash. `Live.dark` and
`Live.blaze` are the same two moments for anything else that should follow them.

Set `night` (0 to 1) in `pose` when the world goes dark: the studio light and the words follow. The
lens widens at drops (`stage/stage.gd`), so read the camera's position and `fov`, don't assume them.

The dial's glass shows what was drawn in the opaque pass. Transparent and additive things are missing
from it. A shader with `depth_draw_never` counts as transparent too. If they matter, draw the world into a SubViewport and show that on an opaque sheet behind
the dial, which also makes feedback trails possible.

## The dial

Three solid pieces of glass (`play/dial/glass_shape.gd`) with a metal cuff on each rim for the port.
`glass_body.gdshader` follows a look through them: bent at the front, past the notes at their depth,
bent again at the back, then into the world. There is no ink on it and there are no arrows. Before a
turn, light gathers on the rim where the port goes next, and it is full when the turn ends.

Each edge of the coming light is a laser, and the port has an end for each (`play/dial/laser_ends.gd`).
An end that stands on its laser shears it off in sparks; arriving on the beat gives a burst. An end that
doesn't lets the laser run on past the glass in red, and the light behind it turns gray. During a move two
thin sights show where the lasers will land. Strike bars are hit inside the white box at the rim, and
break into splinters (`shatter.gd`). All of this makes its own light, so it also shows in a dark world.
`--off=0.15` plays a watched game with the ports turned that far away. Splinters are opaque, so the
glass shows them too. Mistakes
cloud the glass; the score itself only shows in the pause and at the end.

It is lit by the world's own Light3D nodes: lights beside and behind it (z -3 to 0) make its edges
glow, lights in front run over its face. Each port has a SpotLight3D that shines into the world.

## Tests

```
godot --headless --path druse --import
godot --headless --path druse -s tests/run_tests.gd
```

Levels that glitch or flash also need a check against photosensitive seizures. Record the
level and measure it, see `tests/check_flashes.py`.

## Layout

- `play/`: the game. `world.gd`, `live.gd`, `palette.gd` are what a level's world builds on. `chart/` level data and rules, `controls/` input (a new controller is a new
  subclass of `Controls`), `sound/` the music and hit sounds, `dial/` the glass you play on, `session.gd` scoring.
- `play/board/`: the motorized turntables of the DJ board.
- `stage/`: shared by every world. Studio light, backdrop, glass dial (`glass.gdshader`) and fine print.
- `worlds/crystal/`: the amethyst scenery only. `crystal_ring.tscn` is its layout for play, `crystal_world.tscn` for the look test.
- `worlds/ink/`: ink hands and wings on white paper. The pipeline is described at the top of `ink_world.gd`.
- `worlds/coral/`: the reef level. Each stem is a coral colony (`coral.gdshader`) that grows while it is heard.
  `reaction.gd` and `reaction.glsl` run a live reaction-diffusion pattern on the graphics card for the fan
  behind it, `scan.gdshaderinc` holds the scanner's looks, `scanner_hud.gd` draws marks, windows and meters.
- `worlds/particles/`: threads, a wireframe and up to a million dots, for the level "Particles". `PROGRAM` in
  `particle_world.gd` says which form the cloth takes from which beat; `forms.gdshaderinc` holds the forms.
- `worlds/gravity/`: built on the particle world for "Don't Let Me Down". Its script changes the colors, the program
  and the frames, and a shader in this folder replaces the one of the same name there. Its lights are
  `LightRig.Dance.TOWERS`: a row of beams from the ground instead of ones that swing freely.
- `tools/`: builds the rock and coral meshes, textures and dial print. Nothing is drawn by hand or downloaded.

## Rebuild the art

```
pip install numpy numba scipy scikit-image shapely OpenEXR fast-simplification pillow
python tools/build_rocks.py
python tools/build_corals.py
python tools/build_textures.py
node tools/build_print.mjs <folder with the unpacked @fontsource packages>
python tools/build_hits.py
python tools/build_hand.py
```

The pane outlines live in `panes()` in `build_textures.py`; the print in `build_print.mjs` follows them.

## Render stills

```
godot --path druse -- --shot=out.png --size=1920x1080 --beat=40,157     # the game, at these beats
godot --path druse -- --level=NAME --shot=out.png --beat=40 --warm     # another level; --warm draws frames first, for trails
godot --path druse main.tscn -- --shot=out.png --size=1920x1080 --at=3  # the look test
```

## Licences

Meshes and textures are generated by the scripts here. The fonts in `stage/fonts`
(Bodoni Moda, JetBrains Mono) and `play/dial/` (Chakra Petch) are under the SIL Open Font
License, included beside them. The songs are listed in `play/levels/audio/LICENSES.md`.

# Triad

A second game in the same project, for the same worlds, light and DJ board: `triad/triad.tscn`. It has four
songs, Rockabye, Cheap Thrills, I'm a Mess and Don't Let Me Down, and either two circles, one for each side, or a single one in the middle.

Each circle is cut into thirds, and the player's bar covers one of them. The circle stands at the top, in the middle or at
the bottom. Bars come in from outside, from the side of one third and towards one of the heights. Be there with
the circle and with the bar, and press as it lands. A long bar has to be held until its end.

A level for two circles is made of stretches, each played in one of three ways, and never in any other:

- **Left**: only the left circle, with its turntable, slider and button.
- **Right**: only the right circle, the same.
- **Both, only turn**: both turntables and nothing else. The circles stay in the middle, and a bar is caught when it
  lands on the player's bar. These bars have the color of the lasers. Every drop is played like this.

Before a change four arcs count down around the circle that comes next, its name and what to do with it stand in the
middle, and the circle that rests gets small. A circle starts in the middle and stays there until its slider moves.

A bar glows more the nearer it is: dim when it appears, brightest when it has to be caught.
While both circles are turned, the next bar on each side glows fully from the start.

| Control | What it does | Left circle | Right circle | Keys left | Keys right |
| --- | --- | --- | --- | --- | --- |
| Turntable | Turns the bar by a third, right is clockwise | Left stick left / right | Right stick left / right | A D | J L |
| Slider | Moves the circle up or down | Left stick up / down | Right stick up / down | S W | K I |
| Button | Catches a bar | Left stick press or L1 | Right stick press or R1 | F | H |

A single circle ("Circles: One" in the menu) listens to the controls of both sides, so one hand can turn a turntable while
the other has a slider and a button. The slider that moved last places it. It has levels of its own with more bars per circle.

What the player does shows on the glass: bars caught in a row make it glow and draw motes around it, a clean hit bends the
scenery behind it, and a missed bar cracks it from that side. The cracks close within seconds, faster with every hit.

The knobs only work in the menu, which is otherwise like the one below. In Board mode the
platter has three fixed zones, and the one it stands in is the third that the bar covers. The motor clicks at the borders
between them (`Turntables.clicks`), so turning back over a click takes the bar back right there. A turntable that is
played stands still, so every movement is the hand's. Only the one of a resting circle spins, and nothing on that side
counts (`RingChart.spins()`, `Turntables.feel`). It stops before its circle comes into play. The menu and the pause have
a setting for how strongly the turntables click (also the keys `,` and `.`). After a change both can be tried out for a while. The slider's lower, middle and upper third are the three heights.

- `triad/chart/`: levels and their rules. `ring_rules.gd` makes sure that crossed hands can play a level on the
  board: the hand that turns one circle works the slider and the button of the other, so nobody turns one while holding the other.
- The ways of playing are `stretches` in a level. `RingChart.way()` says what a circle does at a beat, `plan()` in
  `build_triad.py` lays them out, and `triad/rings/ring_handover.gd` shows the changes.
- `triad/controls/`, `triad/ring_session.gd`: input and scoring. `triad/rings/`: how it looks.
- `triad/levels/`: written by `python tools/build_triad.py tools/songs/NAME.json STEMS`, after `build_song.py`.
- Worlds see the circle's height as the turntable and its third as the knob. `World.sides_taken` keeps their
  marks away from the circles.

```
godot --path druse res://triad/triad.tscn
godot --headless --path druse -s tests/run_triad_tests.gd
godot --headless --path druse --export-release Triad build/triad/Triad.exe
```
