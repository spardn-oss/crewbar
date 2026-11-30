#!/bin/bash
# Claude Code status line relay. Claude Code pipes a JSON status (model, cost,
# and for Pro / Max plans `rate_limits`: the 5-hour and weekly usage) to this
# command. We pass it to CrewBar, then run your own status line if you had one
# (saved in ~/.crewbar/statusline-next by the installer) so it keeps working.
SOCKET="$HOME/.crewbar/crewbar.sock"
NEXT="$HOME/.crewbar/statusline-next"

input="$(cat)"
# In the background, so the status line never waits on CrewBar.
if [ -S "$SOCKET" ]; then
  (printf '%s' "$input" | /usr/bin/nc -U -w 1 "$SOCKET" >/dev/null 2>&1 &)
fi
if [ -s "$NEXT" ]; then
  printf '%s' "$input" | /bin/sh -c "$(cat "$NEXT")"
fi
exit 0
