class_name World
extends Node3D
## Base of every level's scenery. The root of a world scene extends this and overrides
## what it needs. The dial, notes, words, sound and camera are not its concern.
##
## The dial lies at the origin with radius 1, facing +z. The camera looks along -z and
## sees 1.17 up and down at the dial's plane. Keep scenery behind the dial (z < 0).

## Colors for the dial and words. Empty: the crystal world's.
@export var palette: Palette
## Empty: the studio's light, sky and paper backdrop. Otherwise those are all switched
## off and this is used, so bring your own lights and background. Don't add a
## WorldEnvironment node; Godot only uses one.
@export var environment: Environment

## Camera, studio lights and paper. Set before the world is ready.
var stage: Stage
## How much the graphics card can take: 0 low, 1 medium, 2 high.
var detail := 2
## The places beside the middle are in use, as in Triad: keep marks and frames away from there.
var sides_taken := false
## 0 in the light `palette` was made for, 1 when the world is dark. Set it in `pose`; the
## studio's lights and the words outside the dial follow.
var night := 0.0


## Called at the start and whenever the window changes shape.
func arrange(_camera: Camera3D) -> void:
	pass


## Called when `detail` changed.
func use_detail() -> void:
	pass


## Called every frame, also in the menu, where `live.playing` is false.
func pose(_live: Live, _delta: float) -> void:
	pass


## The strike button was pressed: on a bar (hit) or beside one.
func on_strike(_deck: int, _hit: bool) -> void:
	pass


## A move of the wheel, slider or knob ended and the player was there in time.
func on_arrive(_deck: int, _control: String) -> void:
	pass


## A falling line landed, caught by the right knob position or not.
func on_line(_deck: int, _caught: bool) -> void:
	pass
