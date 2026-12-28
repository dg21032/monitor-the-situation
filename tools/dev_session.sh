#!/bin/bash
# Keeps one Mac busy with the `dev` branch: build, unit tests, a few pictures, then wait for the next push.
# Results go to the `dev-results` branch. Ends after 15 idle minutes or 2.5 hours.
APP=com.dg21032.monitorthesituation
start=${DEV_START:-$(date +%s)}; idle=$(date +%s); done_sha=""
D=$(xcrun simctl list devices available | grep 'iPhone Duo' | tail -1 | grep -oE '[0-9A-F-]{36}')
booted=${DEV_BOOTED:-}
fast="ARCHS=arm64 ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO"
out=$RUNNER_TEMP/results; rm -rf "$out"; git init -q "$out"
git -C "$out" config user.name github-actions; git -C "$out" config user.email github-actions@users.noreply.github.com
auth=$(git config --get-regexp 'http.*extraheader' | cut -d' ' -f2-)
publish() {
  git -C "$out" add -A
  git -C "$out" commit -qm "$1" --allow-empty
  git -C "$out" -c "http.https://github.com/.extraheader=$auth" push -qf "https://github.com/$GITHUB_REPOSITORY" HEAD:refs/heads/dev-results
}
while :; do
  git fetch -q --depth 1 origin dev; sha=$(git rev-parse FETCH_HEAD); now=$(date +%s)
  if [ "$sha" = "$done_sha" ]; then
    [ $((now - idle)) -gt 900 ] || [ $((now - start)) -gt 9000 ] && break
    sleep 5; continue
  fi
  before=$(git hash-object tools/dev_session.sh); git checkout -qf FETCH_HEAD
  # A push may change this script too. Start over with the new one.
  [ "$before" = "$(git hash-object tools/dev_session.sh)" ] || DEV_START=$start DEV_BOOTED=$booted exec bash tools/dev_session.sh
  rm -rf "$out"/*.txt "$out"/shots; mkdir -p "$out/shots"
  echo "$sha" > "$out/sha.txt"
  if xcodebuild build-for-testing -project MonitorTheSituation.xcodeproj -scheme MonitorTheSituation -derivedDataPath build \
      -destination 'generic/platform=iOS Simulator' $fast > build.log 2>&1; then
    echo "BUILD OK $(( $(date +%s) - now ))s" > "$out/result.txt"
    grep "warning:" build.log | sort -u | head -20 >> "$out/result.txt"
    publish "Built ${sha::7}"
    # The simulator starts after the first build, because both together starve this small Mac.
    [ -z "$booted" ] && { xcrun simctl boot "$D"; xcrun simctl bootstatus "$D" -b > /dev/null; booted=1; echo "SIMULATOR UP $(( $(date +%s) - now ))s" >> "$out/result.txt"; }
    xcodebuild test-without-building -project MonitorTheSituation.xcodeproj -scheme MonitorTheSituation -derivedDataPath build \
      -destination "id=$D" -only-testing:MonitorTheSituationTests CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|Executed [0-9]+ tests, with [1-9]|FAILED|SUCCEEDED" | sort -u | head -60 >> "$out/result.txt"
    echo "TESTS DONE $(( $(date +%s) - now ))s" >> "$out/result.txt"
    publish "Tested ${sha::7}"
    xcrun simctl install "$D" build/Build/Products/Debug-iphonesimulator/MonitorTheSituation.app
    # simctl cannot picture a folding phone, so this uses the same reviewed version of hinge as screenshots.yml.
    hinge=$RUNNER_TEMP/hinge
    [ -d "$hinge" ] || { git clone -q https://github.com/artemnovichkov/hinge "$hinge" && git -C "$hinge" checkout -q 8dd901d7042e2235d94ec0476f027571147d4c10; }
    # Each line: name, seconds to wait, launch arguments.
    while read -r name wait args; do
      [ -z "$name" ] && continue
      # "@fold open" and "@fold close" change the display.
      [ "$name" = "@fold" ] && { HINGE_DEVICE=$D "$hinge/bin/hinge" "$wait" --wait < /dev/null >> "$out/shots.txt" 2>&1; sleep 4; continue; }
      xcrun simctl launch --terminate-running-process "$D" $APP -skipIntro YES $args < /dev/null > /dev/null
      sleep "$wait"; HINGE_DEVICE=$D "$hinge/bin/hinge" screenshot "$out/shots/$name.png" < /dev/null >> "$out/shots.txt" 2>&1
    done < tools/dev_shots.txt
    for report in $(find ~/Library/Logs/DiagnosticReports -name 'MonitorTheSituation*.ips' -newer "$out/sha.txt" 2>/dev/null | head -3); do
      grep -oE '"(symbol|sourceFile|sourceLine|type|signal|indicator)" ?: ?("[^"]*"|[0-9]+)' "$report" | head -90 | tr '\n' ' ' >> "$out/crashes.txt"; echo >> "$out/crashes.txt"
    done
    publish "Pictures ${sha::7}"
    # Slow screen tests, only the ones named here.
    only=$(sed '/^$/d; s/^/-only-testing:MonitorTheSituationUITests\//' tools/dev_ui_tests.txt)
    [ -n "$only" ] && xcodebuild test-without-building -project MonitorTheSituation.xcodeproj -scheme MonitorTheSituation -derivedDataPath build \
      -destination "id=$D" $only CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|Executed|FAILED|SUCCEEDED" | sort -u | head -80 > "$out/ui.txt"
    echo "ALL DONE $(( $(date +%s) - now ))s" >> "$out/result.txt"
  else
    { echo "BUILD FAILED"; grep "error:" build.log | sort -u | head -80; } > "$out/result.txt"
  fi
  publish "Finished ${sha::7}"
  done_sha=$sha; idle=$(date +%s)
done
