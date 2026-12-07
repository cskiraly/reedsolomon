#!/bin/bash
# The arm64 run for the commits that answer the review of klauspost/reedsolomon#350, on a Linux
# arm64 runner: the CI's test steps at the new head, and the numbers the review asks for. The same
# steps as the macOS kit; only the host step differs. Test binaries in bin/: the new head (plain,
# nounsafe, noasm, race), master and the pushed head. Each step writes one file under out/.
#   ROUNDS   benchmark rounds (default 5); each round runs every binary once, in turn
set -u
mkdir -p out
ROUNDS=${ROUNDS:-5}
NEW=bin/rs-new.test; U=bin/rs-new-nounsafe.test; N=bin/rs-new-noasm.test; R=bin/rs-new-race.test
MASTER=bin/rs-master.test; OLD=bin/rs-old.test
step() { # step NAME COMMAND...: run once, keep the output and the time, done only on exit status 0
  local f=out/$1.txt; shift
  local t0=$(date +%s)
  { echo "# $(date -u +%FT%TZ) $*"; "$@"; rc=$?; echo "rc=$rc"; echo "seconds=$(( $(date +%s) - t0 ))"; [ $rc = 0 ] && echo "step done $(date -u +%FT%TZ)"; } > "$f.tmp" 2>&1
  mv "$f.tmp" "$f"; tail -1 "$f" | grep -q '^step done' && echo "ok: $f ($(grep '^seconds=' "$f"))" || echo "FAILED: $f"
}
step host bash -c 'uname -a; lscpu; grep -m1 -i "^Features" /proc/cpuinfo; nproc; free -m; uptime; go version; cat bin/commits.txt; md5sum bin/*.test'
# Tests: the CI's steps at the new head.
step test-full "./$NEW" -test.count=1 -test.timeout 20m
step test-short-nounsafe "./$U" -test.count=1 -test.short
step test-short-noasm "./$N" -test.count=1 -test.short
# mulgf16Xor8 now uses NEON under nounsafe too: its tests list the implementations they ran.
step test-xor8-nounsafe "./$U" -test.count=1 -test.v -test.run '^(TestMulgf16Xor8|TestMulgf16Xor8CrossValidate|TestMulgf16Xor8InputAlias|TestLeopardGF16KernelsVsReference|TestLeopardGF16Golden)$'
step test-race-short "./$R" -test.count=1 -test.short -test.cpu 1,4 -test.v -test.timeout 20m
# Benchmarks, one thread, each binary in turn in every round: master, the pushed head f4685be
# (16 KiB chunk floor; per-scalar mulgf16Xor8) and the new head (master's 4 KiB floor; blocked
# mulgf16Xor8). 800+200 encode and reconstruct of 64 KiB shards, and GF16MulSliceXor8 (the
# library's default kernels: pure Go on master, EOR3 on a CPU with SHA3 at both heads).
RS='^(BenchmarkEncode800x200|BenchmarkReconstruct800x200)$/^65536$'
LL='^BenchmarkGF16MulSliceXor8$/^(64|1024|65536|1048576)$'
for i in $(seq 1 "$ROUNDS"); do
  for b in master old new; do
    case $b in master) T=$MASTER ;; old) T=$OLD ;; new) T=$NEW ;; esac
    step "bench-rs-$b-r$i" env GOMAXPROCS=1 "./$T" -test.run '^$' -test.bench "$RS" -test.benchtime 1s -test.count 1 -test.cpu 1
    step "bench-ll-$b-r$i" env GOMAXPROCS=1 "./$T" -test.run '^$' -test.bench "$LL" -test.benchtime 1s -test.count 1 -test.cpu 1
  done
done
step host-after bash -c 'uptime'
want=$(( 7 + 6 * ROUNDS ))
n=$(grep -l '^step done' out/*.txt | wc -l | tr -d ' ')
echo "steps done: $n of $want"
[ "$n" = "$want" ]
