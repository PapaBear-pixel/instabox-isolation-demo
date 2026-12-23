#!/usr/bin/env bash
# Toy demo: isolated workspaces keep test files separate.
#
# Local mode (default): creates two isolated workspace directories
# (workspaces/agent-a and workspaces/agent-b) plus a host area, writes
# test fixtures into each, and proves they do not leak across.
#
# The same checks map 1:1 onto InstaBox machines — see README.md
# ("Run it on InstaBox") for the exact `instabox create` / `instabox exec`
# commands. Nothing here needs network, payment, or dependencies.
set -u
cd "$(dirname "$0")"

ROOT="workspaces"
A="$ROOT/agent-a"
B="$ROOT/agent-b"
HOST="$ROOT/host"
FAIL=0

pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; FAIL=1; }

rm -rf "$ROOT"
mkdir -p "$A/tests" "$B/tests" "$HOST"

echo "== Setup =="
echo "workspace A: $A"
echo "workspace B: $B"
echo "host area:   $HOST"
echo

# Each agent writes its own test fixtures. Same filenames, different
# contents — exactly what breaks when agents share one filesystem.
printf 'agent=agent-a\nTEST_API_KEY=fake-a-only-1111\n' > "$A/config.test.env"
printf 'agent=agent-b\nTEST_API_KEY=fake-b-only-2222\n' > "$B/config.test.env"
echo "fixture written by agent-a" > "$A/tests/fixture.txt"
echo "fixture written by agent-b" > "$B/tests/fixture.txt"
echo "a-only scratch file" > "$A/tests/a-only.txt"
echo "b-only scratch file" > "$B/tests/b-only.txt"

echo "== Checks =="

# 1. Same filename, different contents — no overwrite collision.
if grep -q 'fake-a-only-1111' "$A/config.test.env" && grep -q 'fake-b-only-2222' "$B/config.test.env"; then
  pass "same filename (config.test.env) holds different values in A and B"
else
  fail "config.test.env values collided between A and B"
fi

# 2. A's secret-like fixture is not visible from B, and vice versa.
if ! grep -rq 'fake-a-only' "$B" && ! grep -rq 'fake-b-only' "$A"; then
  pass "agent-a fixture value does not appear anywhere in workspace B (and vice versa)"
else
  fail "fixture value leaked across workspaces"
fi

# 3. Workspace-private files stay private.
if [ -f "$A/tests/a-only.txt" ] && [ ! -e "$B/tests/a-only.txt" ] && \
   [ -f "$B/tests/b-only.txt" ] && [ ! -e "$A/tests/b-only.txt" ]; then
  pass "a-only.txt exists only in A; b-only.txt exists only in B"
else
  fail "workspace-private file leaked across workspaces"
fi

# 4. Host area stays clean — agent test files do not land on the host.
if [ -z "$(ls -A "$HOST")" ]; then
  pass "host area is empty: no agent test files leaked to the host"
else
  fail "host area is not empty"
fi

# 5. Deleting A's fixtures does not touch B (safe cleanup / fork reset).
rm -rf "$A/tests" "$A/config.test.env"
if [ -f "$B/tests/fixture.txt" ] && grep -q 'fake-b-only-2222' "$B/config.test.env"; then
  pass "wiping workspace A left workspace B fixtures intact"
else
  fail "wiping workspace A affected workspace B"
fi

echo
if [ "$FAIL" -eq 0 ]; then
  echo "RESULT: all isolation checks passed"
else
  echo "RESULT: isolation checks FAILED"
fi
exit "$FAIL"
