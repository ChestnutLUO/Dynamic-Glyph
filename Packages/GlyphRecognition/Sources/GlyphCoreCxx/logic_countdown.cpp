// The countdown model, ported from HackCountdowns.swift. Every rule, constant
// and order of checks follows the Swift tracker, so the equivalence tests can
// hold the two to the same readings and countdowns after every call.

#include "glyph_logic_countdown.h"

#include <algorithm>
#include <cmath>
#include <new>
#include <vector>

namespace {

/// `HackCountdownTracker.portalTolerance`, `minimumGap`, `portalWindow`, `droneAgreement`.
constexpr double kPortalTolerance = 2.0;
constexpr double kMinimumGap = 0.1;
constexpr double kPortalWindow = 3.0;
constexpr double kDroneAgreement = 1.5;

double endOf(const gl_countdown_read &read) { return read.sourceTime + static_cast<double>(read.seconds); }

/// Portal and burnout reads agree on the same number; drone reads on the end.
bool statesFixedTime(gl_countdown_kind kind) { return kind != GL_COUNTDOWN_KIND_DRONE; }

constexpr int kKinds = 3;

struct Confirmed {
    bool has = false;
    gl_countdown_read reading{};
    double lastRead = 0;
};

struct Pending {
    bool has = false;
    gl_countdown_read read{};
};

}  // namespace

struct gl_countdown_tracker {
    std::vector<gl_countdown> countdowns;
    int64_t revision = 0;
    Pending pending[kKinds];
    Confirmed confirmed[kKinds];

    gl_countdown_tracker() { countdowns.reserve(GL_COUNTDOWN_CAPACITY); }

    static bool agrees(const gl_countdown_read &first, const gl_countdown_read &second) {
        const double gap = second.sourceTime - first.sourceTime;
        if (!(gap >= kMinimumGap)) return false;
        if (statesFixedTime(first.kind)) return gap <= kPortalWindow && first.seconds == second.seconds;
        return std::fabs(endOf(first) - endOf(second)) <= kDroneAgreement;
    }

    static bool repeats(const gl_countdown_read &read, const gl_countdown_read &reading, double lastRead) {
        if (!(read.sourceTime >= reading.sourceTime)) return false;
        if (statesFixedTime(read.kind)) {
            return read.seconds == reading.seconds && read.sourceTime - lastRead <= kPortalWindow;
        }
        return std::fabs(endOf(read) - endOf(reading)) <= kDroneAgreement;
    }

    bool accept(const gl_countdown_read &read, gl_countdown_read &out) {
        if (read.seconds <= 0) return false;
        const int slot = static_cast<int>(read.kind);
        Confirmed &last = confirmed[slot];
        if (last.has && repeats(read, last.reading, last.lastRead)) {
            last.lastRead = std::max(last.lastRead, read.sourceTime);
            return false;
        }
        Pending &earlier = pending[slot];
        if (!earlier.has || !agrees(earlier.read, read)) {
            if (earlier.has && read.sourceTime >= earlier.read.sourceTime &&
                read.sourceTime - earlier.read.sourceTime < kMinimumGap && read.seconds == earlier.read.seconds) {
                return false;
            }
            earlier.has = true;
            earlier.read = read;
            return false;
        }
        const gl_countdown_read reading = earlier.read;
        earlier.has = false;
        last.has = true;
        last.reading = reading;
        last.lastRead = read.sourceTime;
        add(reading);
        out = reading;
        return true;
    }

    void add(const gl_countdown_read &reading) {
        const gl_countdown countdown{reading.kind, endOf(reading), reading.sourceTime};
        if (statesFixedTime(reading.kind)) {
            for (const gl_countdown &running : countdowns) {
                if (running.kind == reading.kind &&
                    std::fabs(running.endTime - countdown.endTime) <= kPortalTolerance) {
                    return;
                }
            }
        } else {
            countdowns.erase(std::remove_if(countdowns.begin(), countdowns.end(),
                                            [](const gl_countdown &c) { return c.kind == GL_COUNTDOWN_KIND_DRONE; }),
                             countdowns.end());
        }
        if (countdowns.size() >= GL_COUNTDOWN_CAPACITY) {
            std::size_t oldest = 0;
            for (std::size_t index = 1; index < countdowns.size(); ++index) {
                const gl_countdown &a = countdowns[index], &b = countdowns[oldest];
                if (a.sourceTime < b.sourceTime || (a.sourceTime == b.sourceTime && a.endTime < b.endTime)) oldest = index;
            }
            countdowns.erase(countdowns.begin() + static_cast<std::ptrdiff_t>(oldest));
        }
        std::size_t index = 0;
        while (index < countdowns.size()) {
            const gl_countdown &c = countdowns[index];
            if (c.endTime > countdown.endTime || (c.endTime == countdown.endTime && c.sourceTime > countdown.sourceTime)) {
                break;
            }
            ++index;
        }
        countdowns.insert(countdowns.begin() + static_cast<std::ptrdiff_t>(index), countdown);
        ++revision;
    }

    bool expire(double time) {
        const std::size_t before = countdowns.size();
        countdowns.erase(std::remove_if(countdowns.begin(), countdowns.end(),
                                        [time](const gl_countdown &c) { return c.endTime <= time; }),
                         countdowns.end());
        if (countdowns.size() == before) return false;
        ++revision;
        return true;
    }

    void reset() {
        const bool hadCountdowns = !countdowns.empty();
        countdowns.clear();
        for (int kind = 0; kind < kKinds; ++kind) {
            pending[kind] = Pending{};
            confirmed[kind] = Confirmed{};
        }
        if (hadCountdowns) ++revision;
    }
};

gl_countdown_tracker *gl_countdown_tracker_create(void) { return new (std::nothrow) gl_countdown_tracker(); }

void gl_countdown_tracker_destroy(gl_countdown_tracker *tracker) { delete tracker; }

void gl_countdown_tracker_reset(gl_countdown_tracker *tracker) {
    if (tracker) tracker->reset();
}

bool gl_countdown_tracker_accept(gl_countdown_tracker *tracker, gl_countdown_read read, gl_countdown_read *out) {
    if (!tracker || (read.kind != GL_COUNTDOWN_KIND_PORTAL && read.kind != GL_COUNTDOWN_KIND_DRONE &&
                     read.kind != GL_COUNTDOWN_KIND_BURNOUT)) {
        return false;
    }
    gl_countdown_read reading{};
    if (!tracker->accept(read, reading)) return false;
    if (out) *out = reading;
    return true;
}

bool gl_countdown_tracker_expire(gl_countdown_tracker *tracker, double time) {
    return tracker ? tracker->expire(time) : false;
}

bool gl_countdown_tracker_next(const gl_countdown_tracker *tracker, double time, gl_countdown *out) {
    if (!tracker) return false;
    for (const gl_countdown &countdown : tracker->countdowns) {
        if (countdown.endTime > time) {
            if (out) *out = countdown;
            return true;
        }
    }
    return false;
}

int32_t gl_countdown_tracker_running(const gl_countdown_tracker *tracker, double time) {
    if (!tracker) return 0;
    int32_t count = 0;
    for (const gl_countdown &countdown : tracker->countdowns) count += countdown.endTime > time ? 1 : 0;
    return count;
}

int64_t gl_countdown_tracker_revision(const gl_countdown_tracker *tracker) { return tracker ? tracker->revision : 0; }

int32_t gl_countdown_tracker_countdowns(const gl_countdown_tracker *tracker, gl_countdown *out) {
    if (!tracker) return 0;
    const int32_t count = static_cast<int32_t>(tracker->countdowns.size());
    for (int32_t index = 0; out && index < count; ++index) out[index] = tracker->countdowns[static_cast<std::size_t>(index)];
    return count;
}
