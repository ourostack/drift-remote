#!/usr/bin/env bash
# Photographs Drift Remote's App Store scenes on the Duo tour's iPhone Duo, one for each way the Duo is held.
#   photograph.sh <udid> <out-dir>
# Needs HUB, the ouro-devicehub binary that presses Device Hub's buttons (the Duo tour workflow sets it). The app
# must be installed, which the tour's tests leave it, and the Duo open wide, which is how the tour's test ends.
#
#   remote-open-wide.png  2853x2007  the remote, open flat like a book
#   remote-tabletop.png   2007x2853  the remote, half open and standing like a small laptop
#   remote-closed.png     1398x2034  the remote on the cover screen
#   setup-closed.png      1398x2034  the steps on the cover screen
#
# Display 1 is the cover screen and display 3 the inner screen. A missing, blank or wrongly sized picture fails the
# run: the App Store would refuse the wrong size and show the blank one. After spoonjoy/spoonjoy-apple's Duo tour.
set -uo pipefail

udid="${1:?usage: photograph.sh <udid> <out-dir>}"
out="${2:?usage: photograph.sh <udid> <out-dir>}"
: "${HUB:?set HUB to the ouro-devicehub binary}"
bundle="app.driftremote"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
failed=0
turns=0
mkdir -p "$out"

press() {
  "$HUB" press "$1" || { echo "::error::Device Hub would not press $1"; failed=1; }
  if [[ "$1" == "Rotate Right" ]]; then sleep 3; else sleep 6; fi
}

# pose <quarter-turns> [hinge]: open flat first, because the Duo turns reliably only when open, then turn, then bend.
pose() {
  press "Open"
  while (( turns % 4 != $1 )); do
    press "Rotate Right"
    turns=$(( turns + 1 ))
  done
  if [[ -n "${2:-}" ]]; then press "$2"; fi
}

# launch <fixture>: the app, fresh, on that fixture. Right after a fold or a turn the simulator can refuse a launch.
launch() {
  local try
  for try in 1 2 3; do
    if xcrun simctl launch --terminate-running-process "$udid" "$bundle" \
      -drift-fixture "$1" -AppleLanguages "(en)" -AppleLocale en_US >/dev/null 2>&1; then
      sleep 8
      return 0
    fi
    sleep 10
  done
  echo "::error::The simulator refused to launch Drift Remote on the $1 fixture three times."
  failed=1
}

# shoot <name> <display> <width> <height>: asking for a display that is off can hang, so a picture gets 30 seconds. It gets three
# tries, because on a swamped Mac one took longer than that with the display on (drift-remote#47).
shoot() {
  local picture="$out/$1.png" bytes size try
  for try in 1 2 3; do
    perl -e 'alarm shift; exec @ARGV' 30 xcrun simctl io "$udid" screenshot --display="$2" "$picture" >/dev/null 2>&1 && break
    rm -f "$picture"
    echo "Try $try of 3: no picture of $1."
    sleep 5
  done
  if [[ ! -e "$picture" ]]; then
    echo "::error::No picture of $1 was taken."
    failed=1
    return
  fi
  bytes="$(wc -c < "$picture" | tr -d ' ')"
  size="$(sips -g pixelWidth -g pixelHeight "$picture" | awk '/pixel/ { printf "%s ", $2 }')"
  echo "| $1.png | ${size% } | $bytes |" >> "$summary"
  # A screen that was off comes out one flat colour, which is a small file: 75,869 bytes for the inner screen in
  # tour 51225732108, where the smallest real picture (the cover, sideways) was 506,056.
  if (( bytes < 200000 )); then
    echo "::error::$1 is blank ($bytes bytes): the screen was off when it was photographed."
    failed=1
  fi
  # Either way round: the summary's table shows which way the simulator saved a screen that is held turned.
  if [[ "$size" != "$3 $4 " && "$size" != "$4 $3 " ]]; then
    echo "::error::$1 is ${size% } pixels, not $3 $4."
    failed=1
  fi
}

# scene <name> <fixture> <display> <width> <height>: launched twice, because the first launch after a fold or a turn
# can still be on the launch screen when the picture is taken.
scene() {
  launch "$2"
  launch "$2"
  shoot "$1" "$3" "$4" "$5"
}

xcrun simctl io "$udid" enumerate || true
xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --operatorName '' --batteryState discharging --batteryLevel 100 || true
xcrun simctl ui "$udid" appearance dark || true
xcrun simctl ui "$udid" content_size large || true

{
  echo "### Drift Remote's App Store scenes on the iPhone Duo"
  echo
  echo "| Picture | Pixels | Bytes |"
  echo "|---|---|---|"
} >> "$summary"

pose 0
scene remote-open-wide connected 3 2853 2007
pose 1 "Partially Open"
scene remote-tabletop connected 3 2007 2853
pose 0 "Closed"
scene remote-closed connected 1 1398 2034
scene setup-closed readyToPair 1 1398 2034

exit "$failed"
