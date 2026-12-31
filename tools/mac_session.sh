#!/bin/bash
# Follows the `dev` branch on one Mac: build, unit tests, pictures (shots.txt), screen tests (ui_tests.txt), then wait.
# Results go to the branch named by RESULTS_BRANCH, in the repository that runs this. Ends after 20 idle minutes or 2.5 hours, or when a commit asks for an upload.
# [testflight] uploads the full edition and [appstore] the store edition. [store] or [appstore] also takes store pictures.
APP=com.dg21032.monitorthesituation
project="-project MonitorTheSituation.xcodeproj -scheme MonitorTheSituation -derivedDataPath build"
fast="ARCHS=arm64 ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO"
D=$(xcrun simctl list devices available | grep 'iPhone Duo' | tail -1 | grep -oE '[0-9A-F-]{36}')
hinge=$RUNNER_TEMP/hinge; clock=$RUNNER_TEMP/started; [ -f "$clock" ] || date +%s > "$clock"
idle=$(date +%s); done_sha=$UPLOADED_SHA

out=$RUNNER_TEMP/results; rm -rf "$out"; git init -q "$out"
git -C "$out" config user.name github-actions; git -C "$out" config user.email github-actions@users.noreply.github.com
branch=${RESULTS_BRANCH:-dev-results}
auth="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$RESULTS_TOKEN" | base64 | tr -d '\n')"
publish() {
  # Kept for the whole session, because each push replaces the other results.
  [ -f "$RUNNER_TEMP/uploads.txt" ] && cp "$RUNNER_TEMP/uploads.txt" "$out/uploads.txt"
  git -C "$out" add -A
  git -C "$out" commit -qm "$1" --allow-empty
  git -C "$out" -c "http.https://github.com/.extraheader=$auth" push -qf "https://github.com/$GITHUB_REPOSITORY" HEAD:refs/heads/$branch
}
note() { echo "$1 $(( $(date +%s) - now ))s" >> "$out/result.txt"; }
fold() { HINGE_DEVICE=$D "$hinge/bin/hinge" "$@" < /dev/null >> "$out/shots.txt" 2>&1; }

pictures() {
  xcrun simctl install "$D" build/Build/Products/Debug-iphonesimulator/MonitorTheSituation.app
  # simctl cannot picture a folding phone. This is a small script, fixed to a reviewed version.
  [ -d "$hinge" ] || { git clone -q https://github.com/artemnovichkov/hinge "$hinge" && git -C "$hinge" checkout -q 8dd901d7042e2235d94ec0476f027571147d4c10; }
  # Each line: name, seconds to wait, launch arguments. "@fold open" and "@fold close" change the display.
  while read -r name wait args; do
    [ -z "$name" ] && continue
    [ "$name" = "@fold" ] && { fold "$wait" --wait; sleep 4; continue; }
    xcrun simctl launch --terminate-running-process "$D" $APP -skipIntro YES $args < /dev/null > /dev/null
    sleep "$wait"; fold screenshot "$out/shots/$name.png"
  done < tools/shots.txt
  for report in $(find ~/Library/Logs/DiagnosticReports -name 'MonitorTheSituation*.ips' -newer "$out/sha.txt" 2>/dev/null | head -3); do
    grep -oE '"(symbol|sourceFile|sourceLine|type|signal|indicator)" ?: ?("[^"]*"|[0-9]+)' "$report" | head -90 | tr '\n' ' ' >> "$out/crashes.txt"; echo >> "$out/crashes.txt"
  done
}

# Loads every starter board the way a widget does, with live sources. $1 is the folder of the build.
widget_check() {
  xcrun simctl boot "$D" 2> /dev/null; limit 60 xcrun simctl install "$D" "$1/Build/Products/Debug-iphonesimulator/MonitorTheSituation.app"
  limit 60 xcrun simctl launch --terminate-running-process "$D" $APP -skipIntro YES -widgetCheck YES > /dev/null; sleep 90
  limit 120 xcrun simctl spawn "$D" log show --last 2m --style compact --predicate 'subsystem == "com.dg21032.monitorthesituation"' 2>/dev/null | grep -E "CHECK|failed" | cut -c1-260 >> "$out/check.txt"
}

# macOS has no timeout command.
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
run_tests() { # destination file, then -only-testing arguments
  local file=$1; shift
  limit 1500 xcodebuild test-without-building $project -destination "id=$D" "$@" CODE_SIGNING_ALLOWED=NO \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 360 -retry-tests-on-failure -test-iterations 2 2>&1 \
    | grep -E " error: |Test skipped|exceeded execution time|Executed [0-9]+ tests|TEST EXECUTE" | sort -u | grep -v "with 0 failures" | head -80 >> "$file"
  grep -q "TEST EXECUTE SUCCEEDED" "$file"
}

if [ -n "$UPLOADED_SHA" ]; then
  echo "$UPLOADED_SHA" > "$out/sha.txt"; echo "UPLOAD $UPLOAD" > "$out/result.txt"
  [ "$UPLOAD" = success ] || grep -iE "error|add the|create the|invalid|denied" "$RUNNER_TEMP/upload.log" | tail -25 >> "$out/result.txt"
  { echo "UPLOAD $UPLOAD of ${UPLOADED_SHA::7}"; tail -n +2 "$out/result.txt"; } >> "$RUNNER_TEMP/uploads.txt"
  publish "Upload $UPLOAD"
else
  # A push made while a session ran also queued this run. Skip it if that session covered it.
  git fetch -q --depth 1 "https://github.com/$GITHUB_REPOSITORY" "$branch" && [ "$(git show FETCH_HEAD:sha.txt)" = "$(git rev-parse HEAD)" ] \
    && git show FETCH_HEAD:result.txt | grep -qE "ALL DONE|BUILD FAILED|UPLOAD" && exit 0
fi

while :; do
  git fetch -q --depth 1 origin dev; sha=$(git rev-parse FETCH_HEAD); now=$(date +%s)
  if [ "$sha" = "$done_sha" ]; then
    [ $((now - idle)) -gt 1200 ] || [ $((now - $(cat "$clock"))) -gt 9000 ] && break
    sleep 4; continue
  fi
  before=$(git hash-object tools/mac_session.sh); git checkout -qf FETCH_HEAD
  # A push may change this script too. Start over with the new one.
  [ "$before" = "$(git hash-object tools/mac_session.sh)" ] || UPLOADED_SHA= exec bash tools/mac_session.sh
  rm -rf "$out"/*.txt "$out"/shots; mkdir -p "$out/shots"
  echo "$sha" > "$out/sha.txt"; passed=""
  if xcodebuild build-for-testing $project -destination 'generic/platform=iOS Simulator' $fast > build.log 2>&1; then
    note "BUILD OK"; grep "warning:" build.log | grep -v appintents | sort -u | head -20 >> "$out/result.txt"
    publish "Built ${sha::7}"
    # The simulator starts after the first build, because both together starve this small Mac.
    xcrun simctl list devices booted | grep -q "$D" || {
      # A simulator sometimes never finishes starting. Erasing it and trying again usually helps.
      limit 60 xcrun simctl boot "$D"
      limit 420 xcrun simctl bootstatus "$D" -b > /dev/null || {
        note "SIMULATOR STUCK"; limit 60 xcrun simctl shutdown "$D"; limit 60 xcrun simctl erase "$D"
        limit 60 xcrun simctl boot "$D"; limit 420 xcrun simctl bootstatus "$D" -b > /dev/null; }
      note "SIMULATOR UP"; publish "Simulator ${sha::7}"; }
    # Apple's test store often doesn't answer on a new simulator, so the purchase test runs apart and can't stop an upload.
    # Its result is in purchase.txt. Read it after changing ProStore.
    purchase=MonitorTheSituationTests/ProTests/testBuyingTurnsProOnAndARefundTurnsItOff
    run_tests "$out/result.txt" -only-testing:MonitorTheSituationTests -skip-testing:$purchase && passed=1
    note "TESTS DONE"; publish "Tested ${sha::7}"
    # [quick] is for uploading code that already passed: no pictures and no screen tests.
    quick=$(git log -1 --format=%B | grep -F "[quick]")
    [ -n "$quick" ] || { pictures; widget_check build; }; publish "Pictures ${sha::7}"
    if git log -1 --format=%B | grep -qE "\[store\]|\[appstore\]"; then
      # The store edition is compiled apart, so it is built here too before it can be uploaded.
      xcodebuild build -project MonitorTheSituation.xcodeproj -scheme MonitorTheSituation -derivedDataPath build-store \
        -destination 'generic/platform=iOS Simulator' $fast EDITION_FLAGS=STORE_EDITION > build.log 2>&1 && note "STORE BUILD OK" \
        || { passed=""; echo "STORE BUILD FAILED" >> "$out/result.txt"; grep "error:" build.log | sort -u | head -60 >> "$out/result.txt"; }
      [ -n "$passed" ] && [ -z "$quick" ] && widget_check build-store
      # What the open ship sources really send, to compare with the decoders.
      for u in "hormuz.data-tracking.net/api/ships?limit=5000" "hormuz.data-tracking.net/api/bab/ships" \
        "hormuz.data-tracking.net/api/crossings/daily/by_cat?days=30" \
        "meri.digitraffic.fi/api/ais/v1/locations?latitude=59.8&longitude=25.2&radius=222&from=$(( ($(date +%s) - 3600) * 1000 ))" \
        "meri.digitraffic.fi/api/ais/v1/vessels?from=$(( ($(date +%s) - 43200) * 1000 ))"; do
        curl -sS --compressed -m 40 -A "MonitorTheSituation/1.0 (+https://github.com/dg21032/monitor-the-situation)" -w '\n%{http_code} %{size_download}\n' "https://$u" > one.json 2>&1
        { echo "== $u"; head -c 900 one.json; echo; tail -n 1 one.json; grep -oE '"(mmsi|day)"' one.json | sort | uniq -c; } >> "$out/live.txt"; rm -f one.json
      done
      publish "Store build ${sha::7}"
      [ -n "$passed" ] && [ -z "$quick" ] && ! git log -1 --format=%B | grep -qF "[nopics]" && bash tools/store_shots.sh "$out/store" "$hinge" >> "$out/shots.txt" 2>&1; publish "Store pictures ${sha::7}"
    fi
    [ -n "$quick" ] || run_tests "$out/purchase.txt" -only-testing:$purchase
    only=$(sed '/^$/d; s/^/-only-testing:MonitorTheSituationUITests\//' tools/ui_tests.txt)
    if echo "$only" | grep -q WidgetHome; then # the only way to see what the widget itself does
      ( n=10; while :; do sleep 8; fold screenshot "$out/shots/home-$n.png" > /dev/null 2>&1; n=$((n + 1)); done ) & shooter=$!
    fi
    [ -n "$only" ] && [ -z "$quick" ] && { run_tests "$out/ui.txt" $only || passed=""; }
    if [ -n "$shooter" ]; then
      kill $shooter; shooter=""
      limit 120 xcrun simctl spawn "$D" log show --last 12m --style compact --predicate 'subsystem == "com.dg21032.monitorthesituation"' 2>&1 | tail -60 | cut -c1-300 > "$out/widget.txt"
      limit 120 xcrun simctl spawn "$D" log show --last 12m --style compact --predicate 'eventMessage CONTAINS "MonitorWidgets" OR process == "MonitorWidgets"' 2>&1 \
        | grep -iE "error|fail|exceed|jetsam|kill|crash|terminat|denied|invalid|perform" | tail -50 | cut -c1-400 >> "$out/widget.txt"
      for report in $(find ~/Library/Logs/DiagnosticReports -name 'MonitorWidgets*.ips' 2>/dev/null | head -2); do
        grep -oE '"(symbol|sourceFile|sourceLine|type|signal|indicator)" ?: ?("[^"]*"|[0-9]+)' "$report" | head -90 | tr '\n' ' ' >> "$out/widget.txt"; echo >> "$out/widget.txt"
      done
    fi
    note "ALL DONE"
  else
    { echo "BUILD FAILED"; grep "error:" build.log | sort -u | head -80; } > "$out/result.txt"
  fi
  publish "Finished ${sha::7}"
  done_sha=$sha; idle=$(date +%s)
  if [ -n "$passed" ] && git log -1 --format=%B | grep -q -E "\[testflight\]|\[appstore\]"; then
    xcrun simctl shutdown all # a running simulator starves the upload's build
    { echo "release=true"; echo "sha=$sha"; } >> "$GITHUB_OUTPUT"; exit 0
  fi
done
exit 0
