// The game's line to the DJ board: talks USB from a thread, so it never holds up a frame.
#pragma once
#include <atomic>
#include <condition_variable>
#include <mutex>
#include <optional>
#include <thread>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

#include "hid_device.h"

class BoardHid : public godot::RefCounted {
    GDCLASS(BoardHid, godot::RefCounted)

public:
    BoardHid();
    ~BoardHid() override;

    // Sends this report once. It is never repeated from here: if the game hangs, the board
    // must notice the silence and stop its motors.
    void send(const godot::PackedByteArray &bytes);
    bool is_linked() const { return linked_; }

    // The board's newest answer, report ID included. Refreshed only while reports are being
    // sent; empty when there is none.
    godot::PackedByteArray status();

protected:
    static void _bind_methods();

private:
    void run();

    std::mutex mutex_;
    std::condition_variable changed_;
    std::optional<HidReport> waiting_;   // only the newest one counts
    std::optional<HidReport> status_;
    bool stopping_ = false;
    std::atomic<bool> linked_{false};
    std::thread thread_;                 // last, so it starts with everything above ready
};
