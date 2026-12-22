#!/usr/bin/env bash
# Packs the unsigned app into an IPA for SideStore.
# The app-group entitlement is written into the binaries, because an unsigned build drops it.
# SideStore reads it from there, and without it the widget cannot see the app's data.
set -euo pipefail
APP="$1"; OUT="$2"
rm -rf Payload "$OUT"; mkdir Payload
cp -R "$APP" Payload/
A=Payload/EMSPlanner.app
ldid -SWidget/EMSPlannerWidget.entitlements "$A/PlugIns/EMSPlannerWidget.appex/EMSPlannerWidget"
ldid -SApp/EMSPlanner.entitlements "$A/EMSPlanner"
# Checks, so a broken IPA never reaches the phone.
for b in "$A" "$A/PlugIns/EMSPlannerWidget.appex"; do
  exe=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$b/Info.plist")
  test -x "$b/$exe"
  ldid -e "$b/$exe" | grep -q group.sa.almalki.planner
  echo "$b: $exe, $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$b/Info.plist"), name $(/usr/libexec/PlistBuddy -c 'Print CFBundleDisplayName' "$b/Info.plist"), $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$b/Info.plist") ($(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$b/Info.plist"))"
done
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' $A/Info.plist)" = sa.almalki.planner
test -d "$A/PlugIns/EMSPlannerWidget.appex/Metadata.appintents"
zip -qry "$OUT" Payload
ls -lh "$OUT"
