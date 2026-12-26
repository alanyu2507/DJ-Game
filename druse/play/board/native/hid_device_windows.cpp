#include "hid_device.h"

#include <windows.h>

extern "C" {
#include <hidsdi.h>   // MinGW's lacks this
}
#include <setupapi.h>

#include <cwchar>
#include <vector>

namespace {

// The board looks like a DualSense. Only its private report starts with "DJ".
constexpr USHORT VENDOR = 0x054C;
constexpr USHORT PRODUCT = 0x0CE6;
constexpr uint8_t PRIVATE_REPORT = 0xE0;

class WindowsHidDevice : public HidDevice {
public:
    explicit WindowsHidDevice(HANDLE handle) : handle_(handle) {}
    ~WindowsHidDevice() override { CloseHandle(handle_); }

    bool set_feature(const HidReport &report) override {
        HidReport copy = report;
        return HidD_SetFeature(handle_, copy.data(), static_cast<ULONG>(copy.size()));
    }

    std::optional<HidReport> get_feature(uint8_t report_id) override {
        HidReport report{report_id};
        if (!HidD_GetFeature(handle_, report.data(), static_cast<ULONG>(report.size()))) return std::nullopt;
        return report;
    }

    bool is_board() {
        HIDD_ATTRIBUTES attributes{};
        attributes.Size = sizeof attributes;
        if (!HidD_GetAttributes(handle_, &attributes)) return false;
        if (attributes.VendorID != VENDOR || attributes.ProductID != PRODUCT) return false;
        const auto status = get_feature(PRIVATE_REPORT);
        return status && (*status)[1] == 'D' && (*status)[2] == 'J';
    }

private:
    HANDLE handle_;
};

std::unique_ptr<WindowsHidDevice> open_path(const wchar_t *path) {
    // Shared, because the game reads the same device as a gamepad.
    HANDLE handle = CreateFileW(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                nullptr, OPEN_EXISTING, 0, nullptr);
    if (handle == INVALID_HANDLE_VALUE) return nullptr;
    return std::make_unique<WindowsHidDevice>(handle);
}

// Leaves other devices alone: they are skipped by name and never opened.
bool may_be_board(const wchar_t *path) {
    return std::wcsstr(path, L"vid_054c&pid_0ce6") || std::wcsstr(path, L"VID_054C&PID_0CE6");
}

}  // namespace

std::unique_ptr<HidDevice> HidDevice::open_board() {
    GUID guid;
    HidD_GetHidGuid(&guid);
    HDEVINFO devices = SetupDiGetClassDevsW(&guid, nullptr, nullptr, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
    if (devices == INVALID_HANDLE_VALUE) return nullptr;

    std::unique_ptr<HidDevice> board;
    SP_DEVICE_INTERFACE_DATA item{};
    item.cbSize = sizeof item;
    for (DWORD i = 0; !board && SetupDiEnumDeviceInterfaces(devices, nullptr, &guid, i, &item); ++i) {
        DWORD size = 0;
        SetupDiGetDeviceInterfaceDetailW(devices, &item, nullptr, 0, &size, nullptr);
        if (size == 0) continue;
        std::vector<uint8_t> buffer(size);
        auto *detail = reinterpret_cast<SP_DEVICE_INTERFACE_DETAIL_DATA_W *>(buffer.data());
        detail->cbSize = sizeof *detail;
        if (!SetupDiGetDeviceInterfaceDetailW(devices, &item, detail, size, nullptr, nullptr)) continue;
        if (!may_be_board(detail->DevicePath)) continue;
        auto device = open_path(detail->DevicePath);
        if (device && device->is_board()) board = std::move(device);
    }
    SetupDiDestroyDeviceInfoList(devices);
    return board;
}
