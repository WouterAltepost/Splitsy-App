#!/bin/zsh
# Captures the app screens the posts use, from the booted Simulator, in marketing mode
# (fictional names and pubs, mock data only; see Features/Debug/MarketingMode.swift).
#
#   marketing/instagram/capture.sh <path/to/GSPOT.app> [screen ...]
#
# Without screen names it captures the full list below. Screens land in marketing/instagram/screens/<name>.png.
set -euo pipefail

APP=${1:?"usage: capture.sh <path/to/GSPOT.app> [screen ...]"}
shift
DIR=${0:A:h}/screens
BUNDLE=com.altepost.GSPOT.dev
WAIT=${WAIT:-8}
mkdir -p $DIR

SCREENS=($@)
if (( ${#SCREENS} == 0 )); then
  SCREENS=(
    welcome scanViewfinderLevel scanAnalysing scanResult scanPerfect scanDetail
    groups groupDetail leaderboard winner crewPlans eventDetail
    map mapClustered barSheet barSheetRated bestPours
    profile profileBadgeUnlock profileInsights
  )
fi

xcrun simctl status_bar booted override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl install booted $APP

# Mock mode keeps "seen badges" in a throwaway store, so the badge unlock sheet would cover the profile on every
# launch. Passing the list as a launch argument marks them seen; `profileBadgeUnlock` is the profile with the sheet.
SEEN=(-gspot.seenBadges '(clean_split,perfect_split,hat_trick,five_bars,crowned)')

for s in $SCREENS; do
  screen=$s extra=($SEEN)
  [[ $s == profileBadgeUnlock ]] && screen=profile extra=()
  xcrun simctl terminate booted $BUNDLE 2>/dev/null || true
  sleep 1
  xcrun simctl launch booted $BUNDLE -GSPOTScreen $screen -GSPOTMarketing YES $extra >/dev/null
  sleep $WAIT
  xcrun simctl io booted screenshot --type=png $DIR/$s.png >/dev/null 2>&1
  echo "captured $s"
done
xcrun simctl terminate booted $BUNDLE 2>/dev/null || true
