#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

#include "board_hid.h"

using namespace godot;

namespace {

void initialize(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) ClassDB::register_class<BoardHid>();
}

void terminate(ModuleInitializationLevel) {}

}  // namespace

extern "C" GDExtensionBool GDE_EXPORT board_hid_init(GDExtensionInterfaceGetProcAddress get_proc_address,
                                                     GDExtensionClassLibraryPtr library,
                                                     GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(initialize);
    init.register_terminator(terminate);
    init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
