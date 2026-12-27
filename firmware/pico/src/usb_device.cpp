#include "usb_device.h"

#include <string.h>

#include "dualsense_input.h"
#include "dualsense_output.h"
#include "feature_reports.h"
#include "pico/time.h"
#include "tusb.h"

namespace usb_device {
namespace {

PlatterCommander *commander = nullptr;
pc_protocol::Status currentStatus{};
Restart restart = Restart::None;

uint8_t inputReport[dualsense::INPUT_REPORT_SIZE];
uint8_t reportCounter = 0;

uint16_t copyOut(const void *data, uint16_t size, uint8_t *buffer, uint16_t capacity) {
    if (size > capacity) size = capacity;
    memcpy(buffer, data, size);
    return size;
}

void handleOutputReport(const uint8_t *report, uint16_t size) {
    Rumble rumble;
    if (dualsense::parseOutputReport(report, size, rumble)) commander->onRumble(rumble);
}

void handleRequest(const uint8_t *data, uint16_t size) {
    using namespace pc_protocol;
    Request request{};
    if (size < offsetof(Request, platters)) return;
    memcpy(&request, data, size < sizeof request ? size : sizeof request);
    if (memcmp(request.magic, MAGIC, sizeof MAGIC) != 0 || request.version != VERSION) return;

    switch (request.operation) {
    case PLATTERS:
        if (size >= sizeof request) {
            commander->onGameCommand(request.platters, to_ms_since_boot(get_absolute_time()));
        }
        break;
    case BOOTSEL: restart = Restart::Bootsel; break;
    case RESTART: restart = Restart::Normal; break;
    default: break;
    }
}

}  // namespace

void init(PlatterCommander &platterCommander) {
    commander = &platterCommander;
    feature_reports::init();
    dualsense::buildInputReport(GamepadState{}, 0, 0, inputReport);
    tud_init(BOARD_TUD_RHPORT);
}

void poll() {
    tud_task();
    commander->setUsbActive(active());
}

bool active() { return tud_mounted() && !tud_suspended(); }

void sendInput(const GamepadState &pad) {
    if (!tud_hid_ready()) return;
    dualsense::buildInputReport(pad, reportCounter, time_us_32(), inputReport);
    if (tud_hid_report(dualsense::INPUT_REPORT_ID, inputReport, sizeof inputReport)) ++reportCounter;
}

void setStatus(const pc_protocol::Status &status) { currentStatus = status; }
Restart restartRequested() { return restart; }

}  // namespace usb_device

// TinyUSB calls these two from tud_task().

uint16_t tud_hid_get_report_cb(uint8_t, uint8_t id, hid_report_type_t type, uint8_t *buffer,
                               uint16_t capacity) {
    using namespace usb_device;
    if (type == HID_REPORT_TYPE_INPUT && id == dualsense::INPUT_REPORT_ID) {
        return copyOut(inputReport, sizeof inputReport, buffer, capacity);
    }
    if (type != HID_REPORT_TYPE_FEATURE) return 0;

    const uint16_t size = feature_reports::get(id, buffer, capacity);
    if (id == pc_protocol::REPORT_ID) copyOut(&currentStatus, sizeof currentStatus, buffer, size);
    return size;
}

void tud_hid_set_report_cb(uint8_t, uint8_t id, hid_report_type_t type, const uint8_t *buffer,
                           uint16_t size) {
    using namespace usb_device;
    if (type == HID_REPORT_TYPE_OUTPUT && id == 0) {
        handleOutputReport(buffer, size);   // interrupt endpoint: the report ID is in the buffer
    } else if (type == HID_REPORT_TYPE_OUTPUT) {
        uint8_t report[CFG_TUD_HID_EP_BUFSIZE] = {id};   // control request: it is not
        handleOutputReport(report, 1 + copyOut(buffer, size, report + 1, sizeof report - 1));
    } else if (type == HID_REPORT_TYPE_FEATURE && id == pc_protocol::REPORT_ID) {
        handleRequest(buffer, size);
    }
}
