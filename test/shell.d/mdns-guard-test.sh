#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

# 1. Replaces commented cache-entries-max inside [server]
src1="$test_tmp/src1.conf"
dst1="$test_tmp/dst1.conf"
cat >"$src1" <<'CONF'
[server]
use-ipv4=yes
#cache-entries-max=4096

[publish]
publish-addresses=yes
CONF

OMARCHY_TEST_MODE=1 "$ROOT/bin/omarchy-avahi-conf" "$src1" "$dst1"
grep -qxF "cache-entries-max=256" "$dst1" || fail "must set cache-entries-max=256" "$(cat "$dst1")"
! grep -q "4096" "$dst1" || fail "must replace commented cache-entries-max line" "$(cat "$dst1")"
pass "replaces commented cache-entries-max in [server]"

# 2. Enforces minimum floor of 32 and respects valid CACHE_ENTRIES_MAX override
dst2="$test_tmp/dst2.conf"
OMARCHY_TEST_MODE=1 CACHE_ENTRIES_MAX=10 "$ROOT/bin/omarchy-avahi-conf" "$src1" "$dst2"
grep -qxF "cache-entries-max=256" "$dst2" || fail "values below 32 must fall back to 256" "$(cat "$dst2")"

dst3="$test_tmp/dst3.conf"
OMARCHY_TEST_MODE=1 CACHE_ENTRIES_MAX=512 "$ROOT/bin/omarchy-avahi-conf" "$src1" "$dst3"
grep -qxF "cache-entries-max=512" "$dst3" || fail "must honor valid CACHE_ENTRIES_MAX override" "$(cat "$dst3")"
pass "enforces minimum floor and honors CACHE_ENTRIES_MAX"

# 3. Appends [server] section when source config lacks one
src4="$test_tmp/src4.conf"
dst4="$test_tmp/dst4.conf"
printf '[publish]\npublish-addresses=yes\n' >"$src4"
OMARCHY_TEST_MODE=1 "$ROOT/bin/omarchy-avahi-conf" "$src4" "$dst4"
grep -qxF "[server]" "$dst4" || fail "must add [server] section when absent" "$(cat "$dst4")"
grep -qxF "cache-entries-max=256" "$dst4" || fail "must set cache-entries-max in added [server]" "$(cat "$dst4")"
pass "adds [server] section when source lacks one"
