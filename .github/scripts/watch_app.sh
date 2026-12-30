#!/bin/bash
# Runs next to the screen tests. When the app does not come to rest, this writes down what it is busy with.
# watch_app.sh <log of the tests> <folder for the results> <suffix for the names of the results>
quiet() { echo $(($(date +%s) - $(stat -f %m "$1"))); }
COUNT=0
while sleep 3 && [ "$COUNT" -lt 8 ]; do
  if [ ! -s "$1" ] || [ "$(quiet "$1")" -lt 12 ]; then continue; fi
  if ! tail -n 1 "$1" | grep -q "to idle"; then continue; fi
  APP=$(pgrep -nx OmniDocs) || continue
  COUNT=$((COUNT + 1))
  {
    echo "== $COUNT: $(date +%T)"
    tail -n 3 "$1"
    top -l 2 -s 1 -n 12 -o cpu -stats pid,command,cpu,threads,state | tail -n 13
  } >> "$2/hang$3.txt"
  sudo sample "$APP" 2 -mayDie -file "$2/hang$3-$COUNT.txt" > /dev/null 2>&1
  sudo chmod a+r "$2/hang$3-$COUNT.txt"
  # Once is enough for each time.
  while [ "$(quiet "$1")" -ge 12 ]; do sleep 2; done
done
