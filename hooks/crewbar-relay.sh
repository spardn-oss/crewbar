#!/bin/bash
# Relays a Claude Code hook payload (JSON on stdin) to the CrewBar app's
# unix socket. Exits 0 no matter what — a missing or stopped CrewBar
# should never break your Claude Code session.
SOCKET="$HOME/.crewbar/crewbar.sock"

if [ -S "$SOCKET" ]; then
  /usr/bin/nc -U -w 1 "$SOCKET" >/dev/null 2>&1
else
  cat > /dev/null
fi

exit 0
