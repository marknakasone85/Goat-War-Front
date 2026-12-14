#!/bin/bash
# Cuts the game's goat sounds (sounds/goats/) out of a public-domain recording, "Herd of goats bleating" by stephan
# (https://commons.wikimedia.org/wiki/File:Herd_of_goats_bleating.ogg, released into the public domain worldwide).
#   curl -L -o /tmp/goats/herd_of_goats_bleating.ogg https://upload.wikimedia.org/wikipedia/commons/b/bc/Herd_of_goats_bleating.ogg
#   tools/make_goat_sounds.sh /tmp/goats sounds/goats
# Needs ffmpeg. Each clip: rumble and hiss filtered out, light noise reduction, levelled, short fades; hurt =
# pitched up, death = pitched down and fading, the third battle cry pitched down (a big billy).
set -e
D="$1"; O="$2"
SRC="$D/herd_of_goats_bleating.ogg"
CLEAN="highpass=f=280,lowpass=f=6500,afftdn=nf=-30,loudnorm=I=-16:TP=-1.5:LRA=11"
clip() {  # start end out [pitch factor] [fade-out seconds]
  local pitch="${4:-1.0}" fo="${5:-0}"
  local tail=""
  if [ "$fo" != "0" ]; then tail=",areverse,afade=t=in:d=$fo,areverse"; fi
  ffmpeg -hide_banner -loglevel error -y -ss "$1" -to "$2" -i "$SRC" -ac 1 \
    -af "aresample=22050,asetrate=22050*$pitch,aresample=22050,$CLEAN,aresample=22050,afade=t=in:d=0.02,areverse,afade=t=in:d=0.06,areverse$tail" \
    -ar 22050 -c:a pcm_s16le "$3"
}
i=0
for r in "3.00 3.50" "4.25 4.75" "7.55 8.10" "8.55 9.05" "16.55 17.15" "23.65 24.35" "28.05 28.65" "40.35 41.05"; do
  set -- $r; i=$((i+1)); clip "$1" "$2" "$O/goat_bleat/bleat_$i.wav"
done
clip 39.15 40.35 "$O/goat_baah/baah_1.wav"
clip 4.25 5.60 "$O/goat_baah/baah_2.wav"
clip 39.15 40.35 "$O/goat_baah/baah_3.wav" 0.86
clip 3.00 3.50 "$O/goat_hurt/hurt_1.wav" 1.3
clip 8.55 9.05 "$O/goat_hurt/hurt_2.wav" 1.35
clip 23.65 24.35 "$O/goat_hurt/hurt_3.wav" 1.25
clip 28.05 28.65 "$O/goat_death/death_1.wav" 0.8 0.4
clip 16.55 17.15 "$O/goat_death/death_2.wav" 0.78 0.4
for f in "$O"/*/*.wav; do echo "$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f") ${f#$O/}"; done
