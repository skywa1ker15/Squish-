#!/bin/bash
# Runs tests/test_generator.gd split over SHARDS processes (default: 200 seeds x levels 0..14, 2 shards so the
# machine stays usable for other jobs). Usage: tests/run_generator_parallel.sh [seeds] [shards]
SEEDS=${1:-200}
SHARDS=${2:-2}
cd "$(dirname "$0")/.."
PER=$(( (SEEDS + SHARDS - 1) / SHARDS ))
pids=()
for ((k = 0; k < SHARDS; k++)); do
  godot --headless --path . -s res://tests/test_generator.gd -- $PER $((k * PER)) 0 14 > /tmp/test_generator_$k.log 2>&1 &
  pids+=($!)
done
rc=0
for ((k = 0; k < SHARDS; k++)); do
  wait ${pids[$k]} || rc=1
  grep -E "PASS|FAIL|RUNS|MIN_FREE|library" /tmp/test_generator_$k.log
done
exit $rc
