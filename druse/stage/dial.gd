class_name Dial
extends MeshInstance3D
## The glass dial. Everything on it is drawn by glass.gdshader.


func pose(time: float) -> void:
	(material_override as ShaderMaterial).set_shader_parameter("clock", time)
