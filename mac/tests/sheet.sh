#!/bin/sh
# planche contact des captures d'un dossier
cd "$1" && rm -f sheet.jpg && i=0 && for f in $(ls shot_*.png | sort -t_ -k2 -n); do i=$((i+1)); cp $f _$(printf %02d $i).png; done
ffmpeg -v error -y -i _%02d.png -vf "scale=640:-1,tile=3x4" -frames:v 1 sheet.jpg; rm -f _*.png
