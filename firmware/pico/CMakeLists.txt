cmake_minimum_required(VERSION 3.13)

# The toolchain that the DualSense lever project installed in C:\Users\<you>\pico.
# Override with -DPICO_SDK_PATH=... if yours is somewhere else.
if(DEFINED ENV{USERPROFILE})
    file(TO_CMAKE_PATH "$ENV{USERPROFILE}/pico" PICO_TOOLS)
    if(EXISTS "${PICO_TOOLS}/pico-sdk")
        set(PICO_SDK_PATH "${PICO_TOOLS}/pico-sdk" CACHE PATH "pico-sdk path")
        set(PICO_TOOLCHAIN_PATH "${PICO_TOOLS}/arm-gcc" CACHE PATH "Arm GNU toolchain path")
        set(picotool_DIR "${PICO_TOOLS}/picotool/picotool" CACHE PATH "picotool CMake package")
    endif()
endif()
set(PICO_BOARD pico CACHE STRING "Board type: pico, or pico2 for a Pico 2")

include(pico_sdk_import.cmake)

project(dj_pico C CXX ASM)
set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

pico_sdk_init()

add_executable(dj_pico
    src/main.cpp
    src/controls.cpp
    src/dj_protocol.cpp
    src/dualsense_input.cpp
    src/dualsense_output.cpp
    src/feature_reports.cpp
    src/hand_angle.cpp
    src/hand_detector.cpp
    src/platter_commander.cpp
    src/slider_hold.cpp
    src/status_led.cpp
    src/stm32_link.cpp
    src/usb_descriptors.cpp
    src/usb_device.cpp
)

target_include_directories(dj_pico PRIVATE src)
target_compile_options(dj_pico PRIVATE
    -Wall -Wextra
    $<$<COMPILE_LANGUAGE:CXX>:-fno-exceptions -fno-rtti>
)
target_link_libraries(dj_pico PRIVATE
    pico_stdlib
    pico_bootrom
    pico_unique_id
    hardware_uart
    hardware_irq
    hardware_watchdog
    tinyusb_device
)

# UART0 is the STM32 link, and a USB serial port would no longer look like a DualSense.
pico_enable_stdio_usb(dj_pico 0)
pico_enable_stdio_uart(dj_pico 0)

pico_add_extra_outputs(dj_pico)
