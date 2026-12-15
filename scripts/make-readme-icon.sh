#!/bin/sh
# Makes Docs/Media/app-icon.gif, the README's icon: the app's seven icons as
# the system draws them (Liquid Glass), one colour every 0.7 seconds.
# Needs Xcode's Icon Composer and ffmpeg. Run from the repository root.
set -eu

ictool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
frames="$(mktemp -d)"
trap 'rm -r "$frames"' EXIT

index=0
for name in "" Cobalt Crimson Emerald Graphite Orchid Violet; do
    "$ictool" "Apps/DynamicGlyph/DynamicGlyph$name.icon" --export-image \
        --output-file "$frames/$index.png" --platform iOS --rendition Default \
        --width 256 --height 256 --scale 1 >/dev/null
    index=$((index + 1))
done

# A palette per frame keeps each colour's gradient; GIF has one transparent
# colour, so the rounded corners are cut at half opacity.
ffmpeg -v error -y -framerate 10/7 -i "$frames/%d.png" -filter_complex \
    "split[a][b];[a]palettegen=reserve_transparent=1:stats_mode=single:max_colors=255[p];[b][p]paletteuse=new=1:alpha_threshold=128:dither=sierra2_4a" \
    -loop 0 Docs/Media/app-icon.gif
