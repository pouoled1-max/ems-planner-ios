#!/usr/bin/env bash
set -uo pipefail
publish() { ( cd out && rm -rf .git && git init -q -b "$BRANCH" && git add -A && git -c user.name=ci -c user.email=ci@users.noreply.github.com commit -qm "Preview $GITHUB_SHA $1" && git push -qf "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY" "$BRANCH" ) >/dev/null 2>&1; }
T0=$(date +%s); t() { echo "[$(( $(date +%s) - T0 ))s] $1"; }
if [ "$(uname -m)" = x86_64 ]; then
  mkdir -p "$HOME/t" && curl -sL https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip -o "$HOME/t/x.zip" && unzip -q "$HOME/t/x.zip" -d "$HOME/t"
  curl -sL https://github.com/ProcursusTeam/ldid/releases/latest/download/ldid_macosx_x86_64 -o "$HOME/t/xcodegen/bin/ldid"; chmod +x "$HOME/t/xcodegen/bin/ldid"
  export PATH="$HOME/t/xcodegen/bin:$PATH"
else brew install xcodegen ldid >/dev/null 2>&1; fi
which xcodegen ldid
xcodebuild -version
# --- v1 audit: what the old app really does
unzip -q archive/ems-planner-ios-v1-source.zip -d v1
cat > v1/main.swift <<'S'
import Foundation
let d = Store.defaults
d.set(try! JSONEncoder().encode([Lecture(subject: "EMS 313", weekday: 1, startMinutes: 480, endMinutes: 540)]), forKey: "lectures")
d.set(try! JSONEncoder().encode([Deadline(title: "Mine", date: Date().addingTimeInterval(9e5))]), forKey: "deadlines")
let s = Store()
print("AUDIT lectures: 1 saved, after opening v1: \(s.lectures.count)")
print("AUDIT deadlines: 1 saved, after opening v1: \(s.deadlines.count)")
d.set(Data("{broken".utf8), forKey: "deadlines")
_ = Store()
print("AUDIT unreadable deadlines get replaced by: \(Store.loadSnapshot().deadlines.map(\.title))")
let f = DateFormatter(); f.locale = Locale(identifier: "ar_SA"); f.dateFormat = "EEEE d MMMM yyyy"
print("AUDIT ar_SA calendar: \(f.calendar.identifier) \(f.string(from: Date()))")
S
swiftc v1/ems-planner-ios/Shared/*.swift v1/main.swift -o v1/audit 2>&1 | grep error; v1/audit
xcodegen generate >/dev/null
t audit; publish audit
SIM=$(bash tools/simulator.sh); echo "SIM $SIM"; xcrun simctl list devices | grep "$SIM"
xcodebuild build-for-testing -project EMSPlanner.xcodeproj -scheme EMSPlanner -destination "id=$SIM" -derivedDataPath simbuild CODE_SIGNING_ALLOWED=NO > simbuild.log 2>&1
echo "SIM BUILD EXIT $?"; grep "error:" simbuild.log | sed "s#$PWD/##g" | sort -u | head -60; t compiled; publish compiled
xcrun simctl bootstatus "$SIM" -b >/dev/null; t booted
xcodebuild test-without-building -project EMSPlanner.xcodeproj -scheme EMSPlanner -destination "id=$SIM" -derivedDataPath simbuild CODE_SIGNING_ALLOWED=NO > test.log 2>&1
echo "TEST EXIT $?"; t tests
grep -E "error:|warning: .*(unused|never|deprecated)|WIDGETFIT|Executed|\*\* TEST|failed" test.log | sed "s#$PWD/##g" | sort -u > t.txt; head -45 t.txt; publish tests
APP=simbuild/Build/Products/Debug-iphonesimulator/EMSPlanner.app
[ -d "$APP" ] || exit 1
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged --batteryLevel 100
xcrun simctl install "$SIM" "$APP"
shoot() { xcrun simctl terminate "$SIM" sa.almalki.planner >/dev/null 2>&1; xcrun simctl launch "$SIM" sa.almalki.planner -screenshot "$1" >/dev/null; sleep ${WAIT:-7}; xcrun simctl io "$SIM" screenshot --type=jpeg "out/$2.jpg" >/dev/null 2>&1; echo "shot $2"; }
xcrun simctl launch "$SIM" sa.almalki.planner -screenshot detail >/dev/null; sleep 25
for s in today countdown detail plan editor study timer stats schedule university grades course settings data widgets; do shoot $s $s; done
publish shots1; xcrun simctl ui "$SIM" content_size accessibility-large
for s in today countdown study stats grades; do shoot $s big-$s; done
t shots; publish shots
ls ~/Library/Logs/DiagnosticReports/ | grep -i emsplanner
xcodebuild -project EMSPlanner.xcodeproj -scheme EMSPlanner -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" CURRENT_PROJECT_VERSION=$((GITHUB_RUN_NUMBER + 100)) build > build.log 2>&1
echo "BUILD EXIT $?"; grep "error:" build.log | sort -u | head
bash tools/package-ipa.sh build/Build/Products/Release-iphoneos/EMSPlanner.app out/EMSPlanner.ipa
