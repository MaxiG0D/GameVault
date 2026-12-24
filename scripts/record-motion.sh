#!/bin/sh
# Records a simulator and looks for pops in what it shows.
#   scripts/record-motion.sh start <udid> [display]    Duo: 1 closed, 3 open. iPad: leave it out.
#   ...open and close the screen, leave a second still at each end...
#   scripts/record-motion.sh stop                      Prints the pops, exits with 1 if there are any.
# The clock and battery are skipped: iOS switches their colour in one frame.
set -e
dir="${TMPDIR:-/tmp}/gamevault-motion"; mkdir -p "$dir"
case "$1" in
start)
    if [ -f "$dir/pid" ]; then echo "Already recording: run stop first."; exit 2; fi
    case "$3" in
        3) echo "--ignore 0.9,0,0.1,0.17" ;;
        1) echo "--ignore 0.8,0,0.2,0.24" ;;
        *) echo "--ignore 0,0,1,0.042" ;;
    esac > "$dir/ignore"
    nohup xcrun simctl io "$2" recordVideo --display="${3:-internal}" --codec=h264 --force "$dir/motion.mp4" > "$dir/log" 2>&1 &
    echo $! > "$dir/pid"
    sleep 1.5
    ;;
stop)
    kill -INT "$(cat "$dir/pid")"; rm "$dir/pid"; sleep 1.5
    echo "$dir/motion.mp4"
    "$(dirname "$0")/find-pops.py" "$dir/motion.mp4" $(cat "$dir/ignore")
    ;;
*) sed -n 2,7p "$0"; exit 2 ;;
esac
