// A board that is always there and writes what it is told to a file. For tests only.
#include "hid_device.h"

#include <chrono>
#include <cstdio>
#include <cstdlib>

namespace {

class FakeHidDevice : public HidDevice {
public:
    explicit FakeHidDevice(const char *path) : file_(std::fopen(path, "w")) {}
    ~FakeHidDevice() override {
        if (file_) std::fclose(file_);
    }
    bool set_feature(const HidReport &report) override {
        using namespace std::chrono;
        const auto now = duration_cast<microseconds>(steady_clock::now().time_since_epoch()).count();
        std::fprintf(file_, "%lld ", static_cast<long long>(now));
        for (uint8_t byte : report) std::fprintf(file_, "%02x", byte);
        std::fprintf(file_, "\n");
        std::fflush(file_);
        return true;
    }

private:
    std::FILE *file_;
};

}  // namespace

std::unique_ptr<HidDevice> HidDevice::open_board() {
    const char *path = std::getenv("BOARD_HID_LOG");
    return path ? std::make_unique<FakeHidDevice>(path) : nullptr;
}
