#!/bin/bash
# App Store pictures with sample data, in $1/<display type>/. Run by mac_session.sh for commits marked [store].
to=$1; hinge=$2; APP=com.dg21032.monitorthesituation
mkdir -p "$to"
# A stuck simulator must not use up the session. macOS has no timeout command.
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
start() {
  id=$(xcrun simctl list devices available | grep -E "^ *$1 \(" | tail -1 | grep -oE '[0-9A-F-]{36}')
  xcrun simctl list devices booted | grep -q "$id" || { xcrun simctl boot "$id"; limit 300 xcrun simctl bootstatus "$id" -b > /dev/null; }
  xcrun simctl status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
  limit 180 xcrun simctl install "$id" build-store/Build/Products/Debug-iphonesimulator/MonitorTheSituation.app
}
take() { # display type, name, launch arguments
  local kind=$1 name=$2; shift 2; mkdir -p "$to/$kind"
  limit 60 xcrun simctl launch --terminate-running-process "$id" $APP -sample YES -skipIntro YES -theme matte -appearance dark "$@" > /dev/null; sleep 14
  if [ "$kind" = APP_IPHONE_DUO ]; then HINGE_DEVICE=$id limit 60 "$hinge/bin/hinge" screenshot /tmp/shot.png; else limit 60 xcrun simctl io "$id" screenshot /tmp/shot.png; fi > /dev/null 2>&1
  # Apple refuses see-through pictures.
  sips -s format jpeg -s formatOptions 95 /tmp/shot.png --out "$to/$kind/$name.jpg" > /dev/null
}
start "iPhone 17"; P=APP_IPHONE_61
# Two with live data first, to see that the open sources answer. These go beside the ordinary pictures.
for b in STR MKT FAV; do
  limit 60 xcrun simctl launch --terminate-running-process "$id" $APP -skipIntro YES -board $b > /dev/null; sleep 40
  limit 60 xcrun simctl io "$id" screenshot "$to/../shots/live-$b.png" > /dev/null 2>&1
done
limit 60 xcrun simctl launch --terminate-running-process "$id" $APP -skipIntro YES -board STR -module traffic > /dev/null; sleep 40
limit 60 xcrun simctl io "$id" screenshot "$to/../shots/live-ships.png" > /dev/null 2>&1
take $P 1-ships -board STR -module traffic
take $P 2-situation -board STR
take $P 3-brief -board STR -brief YES
take $P 4-markets -board MKT
take $P 5-article -board STR -article YES
take $P 6-rates -board MKT -module world
take $P 7-hazards -board NAT -module hazards
take $P 8-theme -board MKT -theme dune
# For Apple's review of the subscription, not for the store page.
take pro pro -sheet pro -free YES; mkdir -p "$to/../shots"; mv "$to/pro/pro.jpg" "$to/../shots/pro.jpg"; rmdir "$to/pro"
xcrun simctl shutdown "$id"
start "iPhone Duo"; P=APP_IPHONE_DUO
take $P 1-closed-ships -board STR -module traffic
take $P 2-closed-situation -board STR
HINGE_DEVICE=$id limit 60 "$hinge/bin/hinge" open --wait > /dev/null; HINGE_DEVICE=$id limit 60 "$hinge/bin/hinge" orient portrait > /dev/null; sleep 3
take $P 3-open-ships -board STR -module traffic
take $P 4-open-situation -board STR
take $P 5-open-markets -board MKT
take $P 6-open-article -board STR -article YES
HINGE_DEVICE=$id limit 60 "$hinge/bin/hinge" close --wait > /dev/null
sips -g pixelWidth -g pixelHeight "$to"/*/*.jpg | grep pixel | paste - - | sort | uniq -c
