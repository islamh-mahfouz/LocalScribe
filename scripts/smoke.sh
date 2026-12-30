#!/bin/bash
# Exercise the compiled app without recording from the microphone or pasting text.
set -euo pipefail
bin=$1
mode=$2
work=$(mktemp -d "${TMPDIR:-/tmp}/LocalScribe-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
say -v Majed -o "$work/ar.aiff" 'السلام عليكم ورحمة الله وبركاته. هذا اختبار لتحويل الصوت إلى نص باللغة العربية.'
say -v Samantha -o "$work/en.aiff" 'This is a test of English speech recognition on this computer.'
for lang in ar en; do
    ffmpeg -nostdin -loglevel error -i "$work/$lang.aiff" -ar 16000 -ac 1 -c:a pcm_s16le "$work/$lang.wav"
done
ffmpeg -nostdin -loglevel error -f lavfi -i anullsrc=r=16000:cl=mono -t 2 "$work/silence.wav"
"$bin" "$mode" "$work"
