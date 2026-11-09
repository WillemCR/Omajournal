#!/usr/bin/env bash
# Verifies the write-root rule: runs the integration suite under strace and lists
# every path written, created, renamed, unlinked or chmod-ed outside the allowed
# roots. Allowed inside each test HOME: .config/omajournal, .local/state/omajournal
# and Journal (the journal_dir). `journal setup` is the documented exception
# (.local/bin, .config/systemd/user). The test harness's own scratch files under
# tests/.tmp, plus /dev, /proc and /tmp, are ignored.
cd "$(dirname "$0")" || exit 1
command -v strace >/dev/null || { echo "strace not installed; skipping"; exit 0; }
ROOT="$(cd .. && pwd)"; mkdir -p .tmp
trace=.tmp/strace.log
strace -f -qq -y -o "$trace" \
  -e trace=open,openat,openat2,creat,mkdir,mkdirat,rename,renameat,renameat2,unlink,unlinkat,rmdir,symlink,symlinkat,link,linkat,chmod,fchmodat,truncate,chdir,fchdir,clone,clone3,fork,vfork \
  bash ./integration.sh > .tmp/trace-tests.log 2>&1 \
  || { cat .tmp/trace-tests.log; echo "trace-writes: tracing or integration tests failed; audit incomplete"; exit 1; }
python3 ./trace-writes.py "$trace" "$PWD" > .tmp/writes.txt \
  || { echo "trace-writes: parsing failed; audit incomplete"; exit 1; }
grep -Ev "^$ROOT/tests/\.tmp/home\.[^/]+/(\.config/omajournal|\.local/state/omajournal|Journal)(/|$)" .tmp/writes.txt \
  | grep -Ev "^$ROOT/tests/\.tmp/home\.[^/]+/(\.local/bin|\.config/systemd)(/|$)" \
  | grep -Ev "^$ROOT/tests/\.tmp/home\.[^/]+/\.(config|local|local/state)$" \
  | grep -Ev "^$ROOT/tests/\.tmp/(home\.[^/]+/err|home\.[^/]+|err)$" \
  | grep -Ev "^$ROOT/tests/\.tmp/|^/dev/|^/proc/|^/tmp/" \
  > .tmp/outside.txt || true
if [[ -s .tmp/outside.txt ]]; then
  echo "trace-writes: writes outside the allowed roots:"; sed 's/^/  /' .tmp/outside.txt; exit 1
fi
echo "trace-writes: OK, no writes outside the allowed roots ($(wc -l <"$trace") trace lines checked)"
