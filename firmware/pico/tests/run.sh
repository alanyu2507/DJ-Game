#!/bin/sh
# Tests everything that needs no hardware, on a PC with g++.
set -e
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
g++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined -fno-sanitize-recover -I../src -o "$out/tests" tests.cpp \
    ../src/dj_protocol.cpp ../src/hand_angle.cpp ../src/hand_detector.cpp ../src/slider_hold.cpp ../src/controls.cpp ../src/platter_commander.cpp ../src/dualsense_input.cpp \
    ../src/dualsense_output.cpp
"$out/tests"
