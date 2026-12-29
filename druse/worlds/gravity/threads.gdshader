shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled, cull_disabled;

#include "../particles/motion.gdshaderinc"
#include "forms.gdshaderinc"
#include "../../stage/light_rig.gdshaderinc"
#include "../particles/threads.gdshaderinc"
