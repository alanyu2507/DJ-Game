#include "board_hid.h"

#include <algorithm>
#include <chrono>

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace {

constexpr auto SEARCH_EVERY = std::chrono::seconds(1);
constexpr auto READ_EVERY = std::chrono::milliseconds(100);

}  // namespace

BoardHid::BoardHid() : thread_(&BoardHid::run, this) {}

BoardHid::~BoardHid() {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        stopping_ = true;
    }
    changed_.notify_one();
    thread_.join();
}

void BoardHid::send(const PackedByteArray &bytes) {
    HidReport report{};
    std::copy_n(bytes.ptr(), std::min<size_t>(bytes.size(), report.size()), report.begin());
    {
        std::lock_guard<std::mutex> lock(mutex_);
        waiting_ = report;
    }
    changed_.notify_one();
}

PackedByteArray BoardHid::status() {
    PackedByteArray bytes;
    std::lock_guard<std::mutex> lock(mutex_);
    if (status_) {
        bytes.resize(status_->size());
        std::copy(status_->begin(), status_->end(), bytes.ptrw());
    }
    return bytes;
}

void BoardHid::run() {
    std::unique_ptr<HidDevice> board;
    std::chrono::steady_clock::time_point read_at;
    std::unique_lock<std::mutex> lock(mutex_);
    while (true) {
        if (!board) {
            lock.unlock();
            board = HidDevice::open_board();
            lock.lock();
            linked_ = board != nullptr;
            waiting_.reset();   // may be old by now
            if (!board) {
                if (changed_.wait_for(lock, SEARCH_EVERY, [this] { return stopping_; })) return;
                continue;
            }
        }
        changed_.wait(lock, [this] { return stopping_ || waiting_; });
        if (waiting_) {         // also the last one before stopping
            const HidReport report = *waiting_;
            waiting_.reset();
            lock.unlock();
            const bool sent = board->set_feature(report);
            const auto now = std::chrono::steady_clock::now();
            const bool reading = sent && now - read_at >= READ_EVERY;
            std::optional<HidReport> status;
            if (reading) {
                status = board->get_feature(report[0]);
                read_at = now;
            }
            lock.lock();
            if (reading) status_ = status;
            if (!sent) {
                board.reset();
                linked_ = false;
                status_.reset();
            }
        }
        if (stopping_) return;
    }
}

void BoardHid::_bind_methods() {
    ClassDB::bind_method(D_METHOD("send", "bytes"), &BoardHid::send);
    ClassDB::bind_method(D_METHOD("is_linked"), &BoardHid::is_linked);
    ClassDB::bind_method(D_METHOD("status"), &BoardHid::status);
}
