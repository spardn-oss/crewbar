#!/bin/bash
# Run by the LaunchAgent at login. Opens CrewBar the normal way (via `open`,
# so macOS shows its Control Strip item; a bare exec from launchd doesn't),
# then waits. If CrewBar stops without you choosing Quit (a crash, or a restart
# after saving config.json), this exits non-zero and launchd runs it again.
APP="$HOME/Applications/CrewBar.app"
QUIT_FLAG="$HOME/.crewbar/quit-requested"

rm -f "$QUIT_FLAG"
/usr/bin/open -g "$APP" || exit 1
sleep 3
while /usr/bin/pgrep -qx CrewBar; do sleep 3; done

if [ -f "$QUIT_FLAG" ]; then
  rm -f "$QUIT_FLAG"
  exit 0      # you quit it: stay quit until next login
fi
exit 1        # anything else: bring it back
