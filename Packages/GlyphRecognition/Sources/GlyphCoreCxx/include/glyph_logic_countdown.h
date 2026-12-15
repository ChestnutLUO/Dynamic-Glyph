#ifndef GLYPH_LOGIC_COUNTDOWN_H
#define GLYPH_LOGIC_COUNTDOWN_H

/*
 * GlyphCore logic layer, area "countdown". Follows the conventions in
 * glyph_common.h. The Swift type this mirrors is the oracle; the equivalence
 * tests in Tests/GlyphRecognitionTests/Cxx hold both to the same output.
 *
 * Swift oracle, in Sources/GlyphRecognition: HackCountdowns.swift
 * (`CountdownKind`, `CountdownRead`, `CountdownReading`, `HackCountdown`,
 * `HackCountdownTracker`).
 */

#include "glyph_common.h"

#ifdef __cplusplus
extern "C" {
#endif

/** `CountdownKind`. */
typedef enum gl_countdown_kind {
    GL_COUNTDOWN_KIND_PORTAL = 0,
    GL_COUNTDOWN_KIND_DRONE,
    GL_COUNTDOWN_KIND_BURNOUT
} gl_countdown_kind;

/** `CountdownRead`, and `CountdownReading` (the same fields). */
typedef struct gl_countdown_read {
    gl_countdown_kind kind;
    int32_t seconds;
    double sourceTime;
} gl_countdown_read;

/** `HackCountdown`. */
typedef struct gl_countdown {
    gl_countdown_kind kind;
    double endTime;
    double sourceTime;
} gl_countdown;

/** `HackCountdownTracker.capacity`: the most countdowns kept. */
#define GL_COUNTDOWN_CAPACITY 8

typedef struct gl_countdown_tracker gl_countdown_tracker;

gl_countdown_tracker *gl_countdown_tracker_create(void);
void gl_countdown_tracker_destroy(gl_countdown_tracker *tracker);
void gl_countdown_tracker_reset(gl_countdown_tracker *tracker);
/** `accept(_:)`: true with the reading in `out` when the read completes one. */
bool gl_countdown_tracker_accept(gl_countdown_tracker *tracker, gl_countdown_read read, gl_countdown_read *out);
/** `expire(at:)`. */
bool gl_countdown_tracker_expire(gl_countdown_tracker *tracker, double time);
/** `next(at:)`: false for nil. */
bool gl_countdown_tracker_next(const gl_countdown_tracker *tracker, double time, gl_countdown *out);
/** `running(at:)`. */
int32_t gl_countdown_tracker_running(const gl_countdown_tracker *tracker, double time);
/** `revision`. */
int64_t gl_countdown_tracker_revision(const gl_countdown_tracker *tracker);
/** `countdowns`, in order, into `out` (room for GL_COUNTDOWN_CAPACITY);
 *  returns the count. */
int32_t gl_countdown_tracker_countdowns(const gl_countdown_tracker *tracker, gl_countdown *out);

#ifdef __cplusplus
}
#endif

#endif
