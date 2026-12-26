// A board that is always there and writes what it is told to a file. For tests only.
// Like the STM32, its motors need "off" for 50 ms before "on". $BOARD_HID_FAULT_MS is how long
// the left one then runs before it stops with a fault, once.
#include "hid_device.h"

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "../../../../firmware/pico/src/pc_protocol.h"

namespace {

using Clock = std::chrono::steady_clock;

class FakeHidDevice : public HidDevice {
public:
    explicit FakeHidDevice(const char *path) : file_(std::fopen(path, "w")) {
        if (const char *ms = std::getenv("BOARD_HID_FAULT_MS")) fault_after_ = std::chrono::milliseconds(std::atoi(ms));
    }
    ~FakeHidDevice() override {
        if (file_) std::fclose(file_);
    }

    bool set_feature(const HidReport &report) override {
        const auto now = Clock::now();
        const auto us = std::chrono::duration_cast<std::chrono::microseconds>(now.time_since_epoch()).count();
        std::fprintf(file_, "%lld ", static_cast<long long>(us));
        for (uint8_t byte : report) std::fprintf(file_, "%02x", byte);
        std::fprintf(file_, "\n");
        std::fflush(file_);

        pc_protocol::Request request;
        std::memcpy(&request, report.data() + 1, sizeof request);
        const bool wanted = request.platters.flags & dj::COMMAND_ENABLE_MOTORS;
        if (wanted != wanted_) {
            if (wanted && now - changed_at_ >= std::chrono::milliseconds(50)) running_[0] = running_[1] = true;
            if (!wanted) running_[0] = running_[1] = false;
            wanted_ = wanted;
            changed_at_ = now;
        }
        if (running_[0] && fault_after_.count() > 0 && now - changed_at_ >= fault_after_) {
            running_[0] = false;
            fault_after_ = {};
        }
        return true;
    }

    std::optional<HidReport> get_feature(uint8_t report_id) override {
        pc_protocol::Status status{};
        std::memcpy(status.magic, pc_protocol::MAGIC, sizeof status.magic);
        status.version = pc_protocol::VERSION;
        status.flags = pc_protocol::STM32_ALIVE;
        for (int side = 0; side < 2; ++side) {
            status.platterFlags[side] =
                dj::PLATTER_ONLINE | (running_[side] ? dj::PLATTER_MOTOR_ON : dj::PLATTER_NEEDS_RESTART);
        }
        status.errors[0] = wanted_ && !running_[0] ? 0x40 : 0;
        HidReport report{report_id};
        std::memcpy(report.data() + 1, &status, sizeof status);
        return report;
    }

private:
    std::FILE *file_;
    std::chrono::milliseconds fault_after_{0};
    Clock::time_point changed_at_{};
    bool wanted_ = false;
    bool running_[2] = {false, false};
};

}  // namespace

std::unique_ptr<HidDevice> HidDevice::open_board() {
    const char *path = std::getenv("BOARD_HID_LOG");
    return path ? std::make_unique<FakeHidDevice>(path) : nullptr;
}
