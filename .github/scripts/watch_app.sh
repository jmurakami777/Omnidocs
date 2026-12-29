#!/bin/bash
# Runs next to the screen tests. When the app stops answering, this writes down what it is busy with.
# watch_app.sh <log of the tests> <folder for the results>
SEEN=0
while sleep 5; do
  COUNT=$(grep -c "idle notification not received" "$1" 2> /dev/null)
  if [ "${COUNT:-0}" -le "$SEEN" ]; then continue; fi
  SEEN=$COUNT
  APP=$(pgrep -nx OmniDocs) || continue
  ps -o %cpu=,etime= -p "$APP" >> "$2/hang.txt"
  sudo sample "$APP" 2 -mayDie -file "$2/hang-$SEEN.txt" > /dev/null 2>&1
  sudo chmod a+r "$2/hang-$SEEN.txt"
  if [ "$SEEN" -ge 5 ]; then exit; fi
done
