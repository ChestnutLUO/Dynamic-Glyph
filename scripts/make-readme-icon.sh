#!/bin/sh
# Makes Docs/Media/app-icon.gif, the README's icon: the app's seven icons as
# the system draws them (Liquid Glass), one colour every 1.5 seconds, each fading into
# the next. Needs Xcode's Icon Composer and ffmpeg. Run from the repository
# root.
set -eu

hold=1.2   # seconds a colour stands still
fade=0.3   # seconds it takes to turn into the next
rate=20    # frames a second while fading

ictool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT

count=0
for name in "" Cobalt Crimson Emerald Graphite Orchid Violet; do
    "$ictool" "Apps/DynamicGlyph/DynamicGlyph$name.icon" --export-image \
        --output-file "$work/icon$count.png" --platform iOS --rendition Default \
        --width 256 --height 256 --scale 1 >/dev/null
    count=$((count + 1))
done

# Each colour is a clip of hold + fade seconds; consecutive clips overlap by
# the fade. The first colour comes again at the end, and the result runs from
# the end of the first clip's own fade-in slot for count * (hold + fade)
# seconds, so it ends on the fade back into the frame it began with.
step=$(echo "$hold + $fade" | bc)
clip=$(echo "$step + $fade" | bc)
total=$(echo "$count * $step" | bc)
inputs=""
graph="[0]format=rgba,settb=AVTB[v0];"
previous="[v0]"
index=0
while [ "$index" -le "$count" ]; do
    inputs="$inputs -loop 1 -framerate $rate -t $clip -i $work/icon$((index % count)).png"
    if [ "$index" -gt 0 ]; then
        offset=$(echo "$index * $step" | bc)
        graph="${graph}[${index}]format=rgba,settb=AVTB[v${index}];"
        graph="${graph}${previous}[v${index}]xfade=transition=fade:duration=${fade}:offset=${offset}[x${index}];"
        previous="[x${index}]"
    fi
    index=$((index + 1))
done

mkdir "$work/frames"
# shellcheck disable=SC2086  # the inputs are separate arguments
ffmpeg -v error -y $inputs -filter_complex "${graph}${previous}trim=start=${fade}:duration=${total},setpts=PTS-STARTPTS[out]" \
    -map "[out]" -r "$rate" "$work/frames/%04d.png"

# Frames that repeat the one before are dropped, so a still colour is one
# long frame. A palette per frame keeps each colour's gradient; GIF has one
# transparent colour, so the rounded corners are cut at half opacity.
ffmpeg -v error -y -framerate "$rate" -i "$work/frames/%04d.png" -filter_complex \
    "mpdecimate=hi=1:lo=1:frac=1,split[a][b];[a]palettegen=reserve_transparent=1:stats_mode=single:max_colors=255[p];[b][p]paletteuse=new=1:alpha_threshold=128:dither=sierra2_4a" \
    -fps_mode vfr -loop 0 Docs/Media/app-icon.gif
