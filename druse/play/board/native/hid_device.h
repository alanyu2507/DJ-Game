// One open DJ board. The implementation is chosen when building: Windows, or a fake for tests.
#pragma once
#include <array>
#include <cstdint>
#include <memory>
#include <optional>

using HidReport = std::array<uint8_t, 64>;   // starts with the report ID

class HidDevice {
public:
    virtual ~HidDevice() = default;
    virtual bool set_feature(const HidReport &report) = 0;   // false once the board is gone
    virtual std::optional<HidReport> get_feature(uint8_t report_id) = 0;

    // Finds and opens the board. Null if it isn't plugged in.
    static std::unique_ptr<HidDevice> open_board();
};
