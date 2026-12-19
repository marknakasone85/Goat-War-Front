#!/bin/bash
# Cuts the game's goat sounds (sounds/goats/) out of a public-domain recording, "Herd of goats bleating" by stephan
# (https://commons.wikimedia.org/wiki/File:Herd_of_goats_bleating.ogg, released into the public domain worldwide).
#   curl -L -o /tmp/goats/herd_of_goats_bleating.ogg https://upload.wikimedia.org/wikipedia/commons/b/bc/Herd_of_goats_bleating.ogg
#   tools/make_goat_sounds.sh /tmp/goats sounds/goats
# Needs ffmpeg. 2.0.13 (the owner: "there's no like bah bah"): the first cut took half-second slices that began or
# ended in the middle of a bleat, and pitched the hurt ones up 30%. Now every clip is one WHOLE bleat, start to
# finish (found by loudness and pitch: a bleat is voiced, 0.5 to 1.9 s long), with a little air either side.
# Each clip: rumble and hiss filtered out, light noise reduction, short fades, then its peak set to -1.5 dB.
# hurt = slightly higher, death = lower and fading away, two battle cries lower (big billies).
set -e
D="$1"; O="$2"
SRC="$D/herd_of_goats_bleating.ogg"
CLEAN="highpass=f=200,lowpass=f=7000,afftdn=nf=-28"
clip() {  # start end out [pitch factor] [fade-out seconds]
  local pitch="${4:-1.0}" fo="${5:-0.1}" tmp="$D/_clip.wav" peak gain
  ffmpeg -hide_banner -loglevel error -y -ss "$1" -to "$2" -i "$SRC" -ac 1 \
    -af "aresample=22050,asetrate=22050*$pitch,aresample=22050,$CLEAN,afade=t=in:d=0.03,areverse,afade=t=in:d=$fo,areverse" \
    -ar 22050 -c:a pcm_s16le "$tmp"
  peak=$(ffmpeg -hide_banner -i "$tmp" -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \(-*[0-9.]*\) dB.*/\1/p')
  gain=$(echo "-1.5 - ($peak)" | bc -l)
  ffmpeg -hide_banner -loglevel error -y -i "$tmp" -af "volume=${gain}dB" -ar 22050 -c:a pcm_s16le "$3"
  rm -f "$tmp"
}
i=0
for r in "1.22 2.03" "2.57 3.58" "3.57 4.83" "5.87 6.58" "7.67 8.93" "13.47 14.63" "24.17 26.23" "16.57 17.28"; do
  set -- $r; i=$((i+1)); clip "$1" "$2" "$O/goat_bleat/bleat_$i.wav"
done
clip 39.17 40.83 "$O/goat_baah/baah_1.wav"
clip 3.57 4.83 "$O/goat_baah/baah_2.wav" 0.9
clip 13.47 14.63 "$O/goat_baah/baah_3.wav" 0.86
clip 4.78 5.42 "$O/goat_hurt/hurt_1.wav" 1.12
clip 8.88 9.68 "$O/goat_hurt/hurt_2.wav" 1.15
clip 5.87 6.58 "$O/goat_hurt/hurt_3.wav" 1.18
clip 24.17 26.23 "$O/goat_death/death_1.wav" 0.85 0.8
clip 7.67 8.93 "$O/goat_death/death_2.wav" 0.8 0.5
for f in "$O"/*/*.wav; do echo "$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f") ${f#$O/}"; done
