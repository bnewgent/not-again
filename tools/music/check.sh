#!/bin/sh
# usage: sh check.sh NAME  -> mp3 + reference-style stats (needs ../../../chess_music)
cd "$(dirname "$0")/out" && ffmpeg -loglevel error -y -i "$1.wav" -b:a 256k "$1.mp3"
rm -rf ../an && mkdir -p ../an && cp "$1.mp3" ../an/
cd ../../../../chess_music && PYTHONIOENCODING=utf-8 python analyze.py "../paint huffing simulator/tools/music/an" "../paint huffing simulator/tools/music/an/a.json" >/dev/null 2>&1
PYTHONIOENCODING=utf-8 python summarize.py "../paint huffing simulator/tools/music/an/a.json" | sed -n '2,25p' | grep -v "p10.*p10" ; PYTHONIOENCODING=utf-8 python summarize.py "../paint huffing simulator/tools/music/an/a.json" | sed -n '2,11p' | awk '{print $1, $3}'
