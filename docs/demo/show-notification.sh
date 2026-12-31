#!/bin/sh
# Shows a real-looking Benah notification on the iPhone simulator, also while Benah is closed.
# For presentations only: it's sent by this Mac, not by Benah, and it can't reach a real iPhone.
# (Real pushes while the app is closed need a paid Apple Developer account: docs/remote-push.)
#
#   sh docs/demo/show-notification.sh           a member's payment reminder
#   sh docs/demo/show-notification.sh admin     a new report, for an administrator
#   sh docs/demo/show-notification.sh admin 5   the same, 5 seconds later
#
# Before: run Benah once on the simulator, allow notifications, then swipe it closed.
# The number it puts on the icon is part of the demo; opening Benah shows the real one again.

cd "$(dirname "$0")/../.." || exit 1

# This Mac's own bundle ID, if it has one (Config/Local.xcconfig).
bundle=$(cat Config/Signing.xcconfig Config/Local.xcconfig 2>/dev/null \
    | sed -n 's/^BENAH_BUNDLE_ID *= *\([^ ;/]*\).*/\1/p' | tail -1)

if [ "$1" = "admin" ]; then
    title="New report"
    body="I paid but it isn't confirmed · Family Jam'iya"
    link='"adminKind": "newReport"'
else
    title="Family Jam'iya: payment due tomorrow"
    body="Round 2 is due $(LC_ALL=C date -v+1d '+%a, %-d %b')."
    link='"module": "jamiya"'
fi

sleep "${2:-0}"
xcrun simctl push booted "$bundle" - <<JSON
{ "aps": { "alert": { "title": "$title", "body": "$body" }, "badge": 1, "sound": "default" }, $link }
JSON
