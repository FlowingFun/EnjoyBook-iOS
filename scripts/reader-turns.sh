#!/bin/bash
# Compare identical input sequences in Release builds. Record separately so
# screen capture cannot affect frame timings.
set -euo pipefail
cd "$(dirname "$0")/.."
src=$PWD
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
results="$src/build/reader-turns"
mkdir -p "$results"
udid=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"];print(next(i["udid"] for k in sorted(d,reverse=True) if "iOS" in k for i in d[k] if i["name"].startswith("iPhone") and "Pro Max" not in i["name"]))')
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b
xcrun simctl list devices | grep "$udid"
for version in base candidate; do
    ref=HEAD
    if [[ "$version" == base ]]; then
        if [[ -z "${1:-}" ]]; then continue; fi
        ref="$1"
    fi
    echo "$version $(git rev-parse --short "$ref")"
    mkdir "$out/$version"
    git archive "$ref" EnjoyBook EnjoyBook.xcodeproj | tar -x -C "$out/$version"
    cd "$out/$version"
    bash "$src/scripts/motion-account.sh"
    sed '/^@main struct MotionGallery/,$d' "$src/Tests/Motion.swift" > EnjoyBook/EnjoyBookApp.swift
    cat "$src/Tests/TurnApp.swift" >> EnjoyBook/EnjoyBookApp.swift
    sed -i '' 's/await load(request)/if request.chapter != nil { await load(request) }/;s/try await ChapterSource.fetch(index, book: book, api: api, initial: initial)/try await Self.turnFixture(index)/;s/\.task(id: phase)/.task { await stressTurns() }.task(id: phase)/' EnjoyBook/Views/ReaderView.swift
    grep -q 'await stressTurns()' EnjoyBook/Views/ReaderView.swift
    grep -q 'try await Self.turnFixture(index)' EnjoyBook/Views/ReaderView.swift
    cat "$src/Tests/ReaderTurns.swift" >> EnjoyBook/Views/ReaderView.swift
    if [[ "${GESTURES:-}" == 1 ]]; then
        bash "$src/scripts/turn-gestures.sh" "$src" "$udid"
        exit
    fi
    xcodebuild -quiet -project EnjoyBook.xcodeproj -scheme EnjoyBook -configuration Release -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData PRODUCT_BUNDLE_IDENTIFIER=app.enjoybook.turns build
    cd "$src"
done
rounds="candidate1 candidateVideo"
if [[ -n "${1:-}" ]]; then rounds="base1 candidate1 candidate2 base2 base3 candidate3 baseVideo candidateVideo"; fi
for round in $rounds; do
    variant=${round%%[0-9V]*}
    echo "Running $round"
    xcrun simctl uninstall "$udid" app.enjoybook.turns 2>/dev/null || true
    xcrun simctl install "$udid" "$out/$variant/DerivedData/Build/Products/Release-iphonesimulator/EnjoyBook.app"
    container=$(xcrun simctl get_app_container "$udid" app.enjoybook.turns data)
    if [[ "$round" == *Video ]]; then
        xcrun simctl io "$udid" recordVideo --codec=h264 --force "$results/$round.mp4" &
        video=$!
    fi
    for delay in 1 2 3 4; do
        sleep "$delay"
        if xcrun simctl launch "$udid" app.enjoybook.turns; then break; fi
        if test "$delay" = 4; then exit 1; fi
    done
    for attempt in {1..45}; do
        if test -f "$container/Documents/motion.json"; then break; fi
        sleep 1
    done
    if [[ "$round" == *Video ]]; then
        kill -INT "$video"
        wait "$video" || true
    fi
    cp "$container/Documents/motion.json" "$results/$round.json"
    xcrun simctl terminate "$udid" app.enjoybook.turns
    python3 - "$results/$round.json" <<'PY'
import json, sys
r=json.load(open(sys.argv[1]))
print("warm: moves, crossings, wrong, progress", r["warm"], "cold: repeat, reversal, late, lost", r["boundary"])
for k in ["rapid","normal","cold"]:
    v=sorted(r[k])
    print(k,len(v),"frames",sum(t>25 for t in v),"over25",sum(t>50 for t in v),"over50 p99",round(v[int(.99*len(v))],2),"max",round(max(v),2))
PY
done
python3 - "$results" "$rounds" <<'PY'
import json, pathlib, sys
for name in sys.argv[2].split():
    r=json.loads((pathlib.Path(sys.argv[1])/(name+".json")).read_text())
    if name.startswith("candidate"):
        assert r["warm"][:2] == [72,24] and not any(r["warm"][2:]), (name,r["warm"])
        assert not any(r["boundary"]), (name,r["boundary"])
PY
