#!/bin/bash
# Runs tests/test_generator.gd split over 4 processes (200 seeds x levels 0..14 by default).
SEEDS=${1:-200}
cd "$(dirname "$0")/.."
PER=$(( (SEEDS + 3) / 4 ))
pids=()
for k in 0 1 2 3; do
  godot --headless --path . -s res://tests/test_generator.gd -- $PER $((k * PER)) 0 14 > /tmp/test_generator_$k.log 2>&1 &
  pids+=($!)
done
rc=0
for k in 0 1 2 3; do
  wait ${pids[$k]} || rc=1
  grep -E "PASS|FAIL|RUNS|MIN_FREE|library" /tmp/test_generator_$k.log
done
exit $rc
