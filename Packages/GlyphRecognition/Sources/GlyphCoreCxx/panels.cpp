// Result, gear and portal panel geometry, and the command notice box.
// Reference: ResultPanelDetector.swift, GearDropPanelDetector.swift,
// PortalScreenDetector.swift, CommandNoticeDetector in CommandNoticeReader.swift.

#include "glyph_core.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <type_traits>
#include <vector>

#if defined(__ARM_NEON) || defined(__ARM_NEON__)
#include <arm_neon.h>
#endif

// The Swift oracle never fuses a multiply and an add; neither may this file,
// or Int(x * Double(width)) could land one pixel away from it.
#if defined(__clang__)
#pragma clang fp contract(off)
#else
#pragma STDC FP_CONTRACT OFF
#endif

namespace {

/// `Int(value)` on a non-negative Double: truncation toward zero.
inline int32_t truncated(double value) { return static_cast<int32_t>(value); }

/// The portrait phone layouts the detectors were measured on.
inline bool isPortraitPhone(int32_t width, int32_t height) {
    if (width <= 0 || height <= 0) return false;
    const double aspect = static_cast<double>(height) / static_cast<double>(width);
    return aspect >= 2.1 && aspect <= 2.25 && width >= 280;
}

inline bool hasValidGeometry(const gc_gray_image &image) {
    return image.data != nullptr && image.width > 0 && image.height > 0 && image.bytesPerRow >= image.width;
}

inline bool hasValidGeometry(const gc_color_image &image) {
    return image.data != nullptr && image.width > 0 && image.height > 0 && image.bytesPerPixel >= 3 &&
           static_cast<int64_t>(image.bytesPerRow) >= static_cast<int64_t>(image.width) * image.bytesPerPixel &&
           image.redOffset >= 0 && image.redOffset < image.bytesPerPixel && image.greenOffset >= 0 &&
           image.greenOffset < image.bytesPerPixel && image.blueOffset >= 0 && image.blueOffset < image.bytesPerPixel;
}

inline uint8_t grayAt(const gc_gray_image &image, int32_t x, int32_t y) {
    return image.data[static_cast<size_t>(y) * static_cast<size_t>(image.bytesPerRow) + static_cast<size_t>(x)];
}

struct RGB {
    int red;
    int green;
    int blue;
};

inline int clampByteInt(int32_t value) {
    if (value < 0) return 0;
    if (value > 255) return 255;
    return static_cast<int>(value);
}

/// Exact BT.709 16.16 fixed-point coefficients shared with `gc_rgb_from_nv12`.
struct NV12RGBCoeff {
    int32_t yScale;
    int32_t yOffset;
    int32_t rCr;
    int32_t gCb;
    int32_t gCr;
    int32_t bCb;
};
constexpr NV12RGBCoeff kFullNV12{65536, 0, 103206, 12276, 30679, 121608};
constexpr NV12RGBCoeff kVideoNV12{76309, 16, 117489, 13975, 34925, 138438};
constexpr int32_t kNV12Half = 1 << 15;

inline bool hasValidNV12(const gc_frame_planes &frame) {
    return !frame.bgra && frame.base != nullptr && frame.chroma != nullptr && frame.width > 0 && frame.height > 0 &&
           frame.bytesPerRow >= frame.width && frame.chromaBytesPerRow >= ((frame.width + 1) / 2) * 2;
}

/// Packed RGB/BGRA pixel source over a band starting at `bandTop`.
struct ColorBandSource {
    gc_color_image image;
    int32_t bandTop;

    inline int32_t width() const { return image.width; }

    inline bool hasRow(int32_t y) const {
        const int32_t row = y - bandTop;
        return row >= 0 && row < image.height;
    }

    inline bool pixelAt(int32_t x, int32_t y, RGB *out) const {
        const int32_t row = y - bandTop;
        if (row < 0 || row >= image.height || x < 0 || x >= image.width) return false;
        const uint8_t *pixel = image.data + static_cast<size_t>(row) * static_cast<size_t>(image.bytesPerRow) +
                               static_cast<size_t>(x) * static_cast<size_t>(image.bytesPerPixel);
        out->red = pixel[image.redOffset];
        out->green = pixel[image.greenOffset];
        out->blue = pixel[image.blueOffset];
        return true;
    }
};

/// Native NV12 pixel source evaluating only the queried coordinates with the
/// exact fixed-point formula of `gc_rgb_from_nv12` (zero intermediate buffer).
struct NV12Source {
    gc_frame_planes frame;
    NV12RGBCoeff k;

    explicit NV12Source(gc_frame_planes f) : frame(f), k(f.videoRange ? kVideoNV12 : kFullNV12) {}

    inline int32_t width() const { return frame.width; }

    inline bool hasRow(int32_t y) const { return y >= 0 && y < frame.height; }

    inline bool pixelAt(int32_t x, int32_t y, RGB *out) const {
        if (y < 0 || y >= frame.height || x < 0 || x >= frame.width) return false;
        const uint8_t *lumaRow = frame.base + static_cast<size_t>(y) * static_cast<size_t>(frame.bytesPerRow);
        const uint8_t *chromaRow =
            frame.chroma + static_cast<size_t>(y >> 1) * static_cast<size_t>(frame.chromaBytesPerRow);
        const int32_t luma = (static_cast<int32_t>(lumaRow[x]) - k.yOffset) * k.yScale;
        const size_t cIdx = static_cast<size_t>(x >> 1) * 2;
        const int32_t cb = static_cast<int32_t>(chromaRow[cIdx]) - 128;
        const int32_t cr = static_cast<int32_t>(chromaRow[cIdx + 1]) - 128;
        out->red = clampByteInt((luma + k.rCr * cr + kNV12Half) >> 16);
        out->green = clampByteInt((luma - k.gCb * cb - k.gCr * cr + kNV12Half) >> 16);
        out->blue = clampByteInt((luma + k.bCb * cb + kNV12Half) >> 16);
        return true;
    }
};

// ---------------------------------------------------------------------------
// Gear drop panel

inline bool isLavenderRGB(const RGB &p) {
    return p.red >= 65 && p.red < 220 && p.green >= 55 && std::abs(p.red - p.green) < 40 && p.blue > p.red + 15;
}

template <typename Source>
inline bool isLavender(const Source &source, int32_t x, int32_t y) {
    RGB p;
    return source.pixelAt(x, y, &p) && isLavenderRGB(p);
}

/// `border(_:from:to:)`: 74 of 80 samples across the row are lavender.
/// Stops immediately once 7 samples miss (mathematically impossible to reach 74).
template <typename Source>
inline bool gearBorder(const Source &source, int32_t y, const int32_t (&xs)[80]) {
    if (!source.hasRow(y)) return false;
    int hits = 0;
    for (int sample = 0; sample < 80; ++sample) {
        if (isLavender(source, xs[sample], y)) hits += 1;
        if (hits + (79 - sample) < 74) return false;
    }
    return hits >= 74;
}

/// `box(_:sides:sideColumns:from:to:)` over the rows of `rowsBegin..<rowsEnd` that
/// pass `gearBorder` with the same `left`/`right`. The Swift code filters the
/// rows first and then takes the first line and the first line 7.5% below it;
/// here the rows are walked once, which finds the same two.
template <typename Source>
bool gearBox(const Source &source, int32_t frameHeight, int32_t rowsBegin, int32_t rowsEnd, double borderLeft,
             double borderRight, int sidesNeeded, const double (&sideColumns)[2][2], double left, double right,
             gc_panel_bounds *out) {
    const double width = static_cast<double>(source.width());
    const double height = static_cast<double>(frameHeight);
    int32_t borderXs[80];
    for (int sample = 0; sample < 80; ++sample) {
        borderXs[sample] = truncated((borderLeft + static_cast<double>(sample) * (borderRight - borderLeft) / 79) * width);
    }
    int32_t top = -1, bottom = -1;
    for (int32_t y = rowsBegin; y < rowsEnd; ++y) {
        if (!gearBorder(source, y, borderXs)) continue;
        if (top < 0) {
            top = y;
            if (static_cast<double>(top) / height >= 0.40) return false;
            continue;
        }
        if (static_cast<double>(y - top) / height >= 0.075) {
            bottom = y;
            break;
        }
    }
    if (top < 0 || bottom < 0) return false;
    // The title band's background must be dark across most of the box.
    int dark = 0;
    int32_t y = top + truncated(height * 0.009);
    if (y > frameHeight - 1) y = frameHeight - 1;
    for (int sample = 0; sample < 40; ++sample) {
        const int32_t x = truncated((left + static_cast<double>(sample) * (right - left) / 39) * width);
        RGB p;
        if (source.pixelAt(x, y, &p) && p.red < 55 && p.green < 55 && p.blue < 85) dark += 1;
        if (dark + (39 - sample) < 34) return false;
    }
    if (dark < 34) return false;
    // Item sparks can cross either horizontal stroke. A half-width stroke
    // needs independent support from BOTH vertical sides; a full-width one
    // needs one side at the panel's edge (the key inventory's narrower
    // cards stack, and a card's bottom border above the next card's makes a
    // box with no side there). Each side is tested over separate segments
    // so one spark does not erase it.
    static const double starts[3] = {0.1, 0.4, 0.7};
    const double span = static_cast<double>(bottom - top);
    int32_t sideYs[3][80];
    for (int seg = 0; seg < 3; ++seg) {
        for (int sample = 0; sample < 80; ++sample) {
            sideYs[seg][sample] = top + truncated((starts[seg] + static_cast<double>(sample) * 0.2 / 79) * span);
        }
    }
    int sides = 0;
    for (const auto &side : sideColumns) {
        const int32_t firstColumn = truncated(side[0] * width), lastColumn = truncated(side[1] * width);
        bool supported = false;
        for (int32_t x = firstColumn; x <= lastColumn && !supported; ++x) {
            for (int seg = 0; seg < 3; ++seg) {
                int hits = 0;
                for (int sample = 0; sample < 80; ++sample) {
                    if (isLavender(source, x, sideYs[seg][sample])) hits += 1;
                    if (hits + (79 - sample) < 74) break;
                }
                if (hits >= 74) {
                    supported = true;
                    break;
                }
            }
        }
        if (supported) sides += 1;
    }
    if (sides < sidesNeeded) return false;
    out->top = static_cast<double>(top) / height;
    out->bottom = static_cast<double>(bottom) / height;
    return true;
}

template <typename Source>
bool gearCandidateImpl(const Source &source, int32_t frameHeight, gc_panel_bounds *out) {
    if (out == nullptr || !isPortraitPhone(source.width(), frameHeight)) return false;
    const double height = static_cast<double>(frameHeight);
    const int32_t rowsBegin = truncated(height * 0.275), rowsEnd = truncated(height * 0.62);
    // Measured panel sides sit at 0.030-0.032 and 0.968-0.970 of the width;
    // the key inventory's cards at 0.069-0.071 and 0.929. The full-width
    // search reaches outward to 0.015/0.985 for wider phones.
    static const double fullSides[2][2] = {{0.015, 0.042}, {0.958, 0.985}};
    static const double halfSides[2][2] = {{0.028, 0.042}, {0.958, 0.972}};
    if (gearBox(source, frameHeight, rowsBegin, rowsEnd, 0.055, 0.945, 1, fullSides, 0.06, 0.94, out)) {
        return true;
    }
    static const double halves[2][2] = {{0.52, 0.945}, {0.055, 0.48}};
    for (const auto &half : halves) {
        if (gearBox(source, frameHeight, rowsBegin, rowsEnd, half[0], half[1], 2, halfSides, half[0], half[1], out)) {
            return true;
        }
    }
    return false;
}

// ---------------------------------------------------------------------------
// Portal screen

inline bool isResistance(const RGB &p) {
    return p.blue > 80 && p.green > 60 && p.red < 110 && p.blue - p.red > 40 && p.blue >= p.green;
}

inline bool isEnlightened(const RGB &p) {
    return p.green > 80 && p.red < 50 && p.blue < 60 && p.green - p.blue > 40;
}

inline bool isMachina(const RGB &p) {
    return p.red > 110 && p.green < 40 && p.blue < 30;
}

struct Bar {
    int32_t lower;
    int32_t upper;
};

/// A band of 0.36 of the height holds at most twelve bars of 0.03 of it; the
/// capacity has room for the aspect ratios the detector accepts.
constexpr int kMaxBars = 32;

/// Single-pass 3-faction bar scanner over one edge strip `[x0, x1)` of the
/// portal band. Bit-exact with running `portalBars` separately per faction.
template <typename Source>
void portalBarsAll(const Source &source, int32_t frameHeight, double x0, double x1, int32_t shortest, int32_t longest,
                   Bar (&bars)[3][kMaxBars], int (&counts)[3]) {
    const double width = static_cast<double>(source.width());
    const int32_t firstColumn = truncated(x0 * width), endColumn = truncated(x1 * width);
    int32_t bandBegin, bandEnd;
    gc_portal_band(frameHeight, &bandBegin, &bandEnd);
    int32_t start[3] = {-1, -1, -1};
    counts[0] = counts[1] = counts[2] = 0;
    auto close = [&](int f, int32_t end) {
        const int32_t length = end - start[f];
        if (length >= shortest && length <= longest && counts[f] < kMaxBars) {
            bars[f][counts[f]++] = Bar{start[f], end};
        }
        start[f] = -1;
    };
    for (int32_t y = bandBegin; y < bandEnd; ++y) {
        bool lit[3] = {false, false, false};
        if (source.hasRow(y)) {
            if constexpr (std::is_same_v<Source, NV12Source>) {
                const uint8_t *lumaRow =
                    source.frame.base + static_cast<size_t>(y) * static_cast<size_t>(source.frame.bytesPerRow);
                const uint8_t *chromaRow =
                    source.frame.chroma + static_cast<size_t>(y >> 1) * static_cast<size_t>(source.frame.chromaBytesPerRow);
                const int32_t clampedEnd = std::min(endColumn, source.frame.width);
                const uint8_t cNeutralMax = source.frame.videoRange ? 10 : 11;
                const uint8_t yDarkMax = source.frame.videoRange ? 60 : 52;
                int32_t x = std::max<int32_t>(0, firstColumn);
                auto testPixel = [&](const RGB &p) {
                    if (!lit[0] && isResistance(p)) lit[0] = true;
                    if (!lit[1] && isEnlightened(p)) lit[1] = true;
                    if (!lit[2] && isMachina(p)) lit[2] = true;
                };
                if ((x & 1) != 0 && x < clampedEnd) {
                    RGB p;
                    if (source.pixelAt(x, y, &p)) testPixel(p);
                    x += 1;
                }
                while (x < clampedEnd && !(lit[0] && lit[1] && lit[2])) {
                    int32_t blockEnd = clampedEnd;
#if defined(__ARM_NEON) || defined(__ARM_NEON__)
                    if (x + 16 <= clampedEnd) {
                        const uint8x16_t cv = vld1q_u8(chromaRow + x);
                        const uint8x16_t cdiff = vabdq_u8(cv, vdupq_n_u8(128));
                        const uint8_t maxC = vmaxvq_u8(cdiff);
                        if (maxC <= cNeutralMax) {
                            x += 16;
                            continue;
                        }
                        if (maxC <= 20) {
                            const uint8x16_t yv = vld1q_u8(lumaRow + x);
                            if (vmaxvq_u8(yv) <= yDarkMax) {
                                x += 16;
                                continue;
                            }
                        }
                        blockEnd = x + 16;
                    }
#endif
                    for (; x + 1 < blockEnd; x += 2) {
                        const int32_t cb = static_cast<int32_t>(chromaRow[x]) - 128;
                        const int32_t cr = static_cast<int32_t>(chromaRow[x + 1]) - 128;
                        const int32_t rOff = source.k.rCr * cr + kNV12Half;
                        const int32_t gOff = -source.k.gCb * cb - source.k.gCr * cr + kNV12Half;
                        const int32_t bOff = source.k.bCb * cb + kNV12Half;
                        const int32_t l0 = (static_cast<int32_t>(lumaRow[x]) - source.k.yOffset) * source.k.yScale;
                        const int32_t l1 = (static_cast<int32_t>(lumaRow[x + 1]) - source.k.yOffset) * source.k.yScale;
                        const RGB p0{clampByteInt((l0 + rOff) >> 16), clampByteInt((l0 + gOff) >> 16),
                                     clampByteInt((l0 + bOff) >> 16)};
                        testPixel(p0);
                        const RGB p1{clampByteInt((l1 + rOff) >> 16), clampByteInt((l1 + gOff) >> 16),
                                     clampByteInt((l1 + bOff) >> 16)};
                        testPixel(p1);
                        if (lit[0] && lit[1] && lit[2]) break;
                    }
                    if (x < blockEnd && !(lit[0] && lit[1] && lit[2])) {
                        RGB p;
                        if (source.pixelAt(x, y, &p)) testPixel(p);
                        x += 1;
                    }
                }
            } else {
                for (int32_t x = firstColumn; x < endColumn; ++x) {
                    RGB p;
                    if (!source.pixelAt(x, y, &p)) continue;
                    if (!lit[0] && isResistance(p)) lit[0] = true;
                    if (!lit[1] && isEnlightened(p)) lit[1] = true;
                    if (!lit[2] && isMachina(p)) lit[2] = true;
                    if (lit[0] && lit[1] && lit[2]) break;
                }
            }
        }
        for (int f = 0; f < 3; ++f) {
            if (lit[f] && start[f] < 0) start[f] = y;
            if (!lit[f] && start[f] >= 0) close(f, y);
        }
    }
    for (int f = 0; f < 3; ++f) {
        if (start[f] >= 0) close(f, bandEnd);
    }
}

template <typename Source>
gc_faction portalFactionImpl(const Source &source, int32_t frameHeight) {
    if (!isPortraitPhone(source.width(), frameHeight)) return GC_FACTION_NONE;
    static const gc_faction factions[3] = {GC_FACTION_RESISTANCE, GC_FACTION_ENLIGHTENED, GC_FACTION_MACHINA};
    const double height = static_cast<double>(frameHeight);
    const int32_t shortest = truncated(height * 0.03), longest = truncated(height * 0.08);
    const double offset = height * 0.012;
    const double edgeMargin = 0.01;
    Bar left[3][kMaxBars], right[3][kMaxBars];
    int leftCounts[3], rightCounts[3];
    portalBarsAll(source, frameHeight, edgeMargin, 0.1, shortest, longest, left, leftCounts);
    // A faction needs at least two paired bars, so no left edge with fewer than
    // two candidate bars for every faction can ever yield a faction.
    if (leftCounts[0] < 2 && leftCounts[1] < 2 && leftCounts[2] < 2) return GC_FACTION_NONE;
    portalBarsAll(source, frameHeight, 0.9, 1 - edgeMargin, shortest, longest, right, rightCounts);
    int counts[3] = {0, 0, 0};
    for (int f = 0; f < 3; ++f) {
        int pairs = 0;
        for (int i = 0; i < leftCounts[f]; ++i) {
            for (int j = 0; j < rightCounts[f]; ++j) {
                if (std::fabs(static_cast<double>(right[f][j].lower - left[f][i].lower)) <= offset &&
                    std::fabs(static_cast<double>(right[f][j].upper - left[f][i].upper)) <= offset) {
                    pairs += 1;
                    break;
                }
            }
        }
        counts[f] = pairs;
    }
    // The faction with the most pairs, two at least; a tie names neither.
    int best = -1;
    bool tied = false;
    for (int i = 0; i < 3; ++i) {
        if (counts[i] < 2) continue;
        if (best < 0 || counts[i] > counts[best]) {
            best = i;
            tied = false;
        } else if (counts[i] == counts[best]) {
            tied = true;
        }
    }
    if (best < 0 || tied) return GC_FACTION_NONE;
    return factions[best];
}

/// `CommandNoticeDetector.isEdgeObject(_:width:)`: a run of lit columns that
/// reaches within w/20 of an edge and stays on that side of the centre column
/// is an object at the edge, no part of a notice box.
inline bool isCommandEdgeObject(int32_t first, int32_t last, int32_t w) {
    const int32_t margin = w / 20;
    return (first < margin && 2 * last < w - 1) || (last >= w - margin && 2 * first > w - 1);
}

} // namespace

// ---------------------------------------------------------------------------

extern "C" bool gc_result_candidate(gc_gray_image luma) {
    if (!hasValidGeometry(luma) || !isPortraitPhone(luma.width, luma.height)) return false;
    const int32_t width = luma.width, height = luma.height;
    int32_t radius = width / 180;
    if (radius < 1) radius = 1;
    auto bright = [&](double x, double y) -> bool {
        const int32_t px = truncated(x * static_cast<double>(width));
        int32_t py = truncated(y * static_cast<double>(height));
        if (py > height - 1) py = height - 1;
        if (py < 0) py = 0;
        for (int32_t dx = -radius; dx <= radius; ++dx) {
            int32_t xx = px + dx;
            if (xx > width - 1) xx = width - 1;
            if (xx < 0) xx = 0;
            if (grayAt(luma, xx, py) > 65) return true;
        }
        return false;
    };
    // Two tall sides, away from the labels, value flashes, and timer.
    int left = 0, right = 0;
    for (int step = 0; step < 20; ++step) {
        const double y = 0.34 + static_cast<double>(step) * 0.012;
        if (bright(0.086, y)) left += 1;
        if (bright(0.920, y)) right += 1;
    }
    return left >= 16 && right >= 16;
}

extern "C" void gc_gear_band(int32_t frameHeight, int32_t *top, int32_t *bottom) {
    if (top == nullptr || bottom == nullptr) return;
    if (frameHeight <= 0) {
        *top = 0;
        *bottom = 0;
        return;
    }
    const double height = static_cast<double>(frameHeight);
    *top = truncated(height * 0.275);
    const int32_t end = truncated(height * 0.62) + truncated(height * 0.009) + 2;
    *bottom = end < frameHeight ? end : frameHeight;
}

extern "C" bool gc_gear_candidate(gc_color_image band, int32_t frameHeight, int32_t bandTop, gc_panel_bounds *out) {
    if (out == nullptr || !hasValidGeometry(band)) return false;
    return gearCandidateImpl(ColorBandSource{band, bandTop}, frameHeight, out);
}

extern "C" bool gc_gear_candidate_nv12(gc_frame_planes frame, gc_panel_bounds *out) {
    if (out == nullptr || !hasValidNV12(frame)) return false;
    return gearCandidateImpl(NV12Source(frame), frame.height, out);
}

extern "C" void gc_portal_band(int32_t frameHeight, int32_t *top, int32_t *bottom) {
    if (top == nullptr || bottom == nullptr) return;
    if (frameHeight <= 0) {
        *top = 0;
        *bottom = 0;
        return;
    }
    const double height = static_cast<double>(frameHeight);
    *top = truncated(height * 0.30);
    *bottom = truncated(height * 0.66);
}

extern "C" gc_faction gc_portal_faction(gc_color_image band, int32_t frameHeight, int32_t bandTop) {
    if (!hasValidGeometry(band)) return GC_FACTION_NONE;
    return portalFactionImpl(ColorBandSource{band, bandTop}, frameHeight);
}

extern "C" gc_faction gc_portal_faction_nv12(gc_frame_planes frame) {
    if (!hasValidNV12(frame)) return GC_FACTION_NONE;
    return portalFactionImpl(NV12Source(frame), frame.height);
}

extern "C" void gc_command_band(int32_t frameWidth, int32_t frameHeight, int32_t *top, int32_t *bottom) {
    if (top == nullptr || bottom == nullptr) return;
    if (frameWidth <= 0 || frameHeight <= 0) {
        *top = 0;
        *bottom = 0;
        return;
    }
    // CGRect(x: 0, y: h * 0.16, width: w, height: h * 0.13).integral: the
    // origin floored, the far edge ceiled.
    const double height = static_cast<double>(frameHeight);
    const double y = height * 0.16;
    const double maxY = y + height * 0.13;
    int32_t first = static_cast<int32_t>(std::floor(y));
    int32_t end = static_cast<int32_t>(std::ceil(maxY));
    if (first < 0) first = 0;
    if (end > frameHeight) end = frameHeight;
    if (end < first) end = first;
    *top = first;
    *bottom = end;
}

extern "C" bool gc_command_box_detect(gc_gray_image bandLuma, gc_command_box *out) {
    if (out == nullptr || !hasValidGeometry(bandLuma)) return false;
    const int32_t w = bandLuma.width, h = bandLuma.height;
    // Each column's first and last lit row, -1 when it has none.
    std::vector<int32_t> firstRows(static_cast<size_t>(w), -1), lastRows(static_cast<size_t>(w), -1);
    for (int32_t y = 0; y < h; ++y) {
        const uint8_t *row = bandLuma.data + static_cast<size_t>(y) * static_cast<size_t>(bandLuma.bytesPerRow);
        for (int32_t x = 0; x < w; ++x) {
            if (row[x] <= 45) continue;
            if (firstRows[static_cast<size_t>(x)] < 0) firstRows[static_cast<size_t>(x)] = y;
            lastRows[static_cast<size_t>(x)] = y;
        }
    }
    // The bounding box of every lit pixel, less objects at the edges.
    int32_t left = w, right = 0, top = h, bottom = 0;
    for (int32_t x = 0; x < w;) {
        if (lastRows[static_cast<size_t>(x)] < 0) { ++x; continue; }
        int32_t end = x;
        while (end + 1 < w && lastRows[static_cast<size_t>(end + 1)] >= 0) ++end;
        if (!isCommandEdgeObject(x, end, w)) {
            if (x < left) left = x;
            if (end > right) right = end;
            for (int32_t column = x; column <= end; ++column) {
                top = std::min(top, firstRows[static_cast<size_t>(column)]);
                bottom = std::max(bottom, lastRows[static_cast<size_t>(column)]);
            }
        }
        x = end + 1;
    }
    const int32_t width = right - left, height = bottom - top;
    if (!(width > w / 5 && width < w * 4 / 5 && height > h / 4 && height < h * 3 / 4 &&
          std::abs(left + right - w) < w / 16 && top > 1 && bottom < h - 2)) {
        return false;
    }
    // Require horizontal borders on both sides of the text, not just a
    // centered phrase on a result or a floating window.
    auto border = [&](int32_t start, int32_t end) -> bool {
        for (int32_t y = start; y <= end; ++y) {
            int32_t hits = 0;
            for (int32_t x = left; x <= right; ++x) {
                if (grayAt(bandLuma, x, y) > 45) hits += 1;
            }
            if (hits > width * 4 / 5) return true;
        }
        return false;
    };
    const int32_t topEnd = bottom < top + 5 ? bottom : top + 5;
    const int32_t bottomStart = top > bottom - 5 ? top : bottom - 5;
    if (!border(top, topEnd) || !border(bottomStart, bottom)) return false;
    for (int32_t y = 0; y < 16; ++y) {
        for (int32_t x = 0; x < 64; ++x) {
            const int32_t sampleX = left + x * width / 64, sampleY = top + y * height / 16;
            out->signature[y * 64 + x] = grayAt(bandLuma, sampleX, sampleY) > 140 ? 1 : 0;
        }
    }
    out->x = left - 1;
    out->y = top - 1;
    out->width = width + 3;
    out->height = height + 3;
    return true;
}
