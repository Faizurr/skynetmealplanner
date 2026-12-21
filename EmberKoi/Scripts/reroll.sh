#!/usr/bin/env bash
# Re-rolls the app's random name and random icon (and the matching accent palette).
#   ./Scripts/reroll.sh            -> new random name + icon
#   ./Scripts/reroll.sh "Name"     -> given name, random icon
# The bundle identifier is left alone so an installed copy keeps its data.
set -euo pipefail
cd "$(dirname "$0")/.."

adjectives=(Velvet Ember Quartz Nimbus Coral Lumen Drift Halcyon Ion Mango Orbit Saffron Zephyr Opal Cobalt Juniper Kiwi Static Hollow Lucky)
nouns=(Otter Comet Moth Fern Puffin Marble Lantern Pebble Koi Wisp Ripple Sprout Glider Cricket Plum Ferret Quokka Mochi Kelp Finch)

if [[ $# -ge 1 ]]; then
  name="$1"
else
  name="${adjectives[RANDOM % ${#adjectives[@]}]}${nouns[RANDOM % ${#nouns[@]}]}"
fi

sed -i.bak -E "s/^APP_DISPLAY_NAME = .*/APP_DISPLAY_NAME = ${name}/" Config/App.xcconfig && rm -f Config/App.xcconfig.bak
python3 Scripts/make_icon.py
echo "App is now called: ${name}"
