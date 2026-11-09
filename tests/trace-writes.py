#!/usr/bin/env python3
"""Post-process an `strace -f -y` log: print every absolute path the traced
processes opened for writing, created, renamed, unlinked, linked or chmod-ed.

Why this exists: the spec requires proof that the tool writes only inside
three directories. strace records every filesystem syscall of every process
(-f follows children: bash, jq, git, awk...). The catch is that many paths in
the log are RELATIVE: `mkdir -p` creates "2026" then "09" relative to a
directory file descriptor, and git writes ".git/objects/..." relative to its
cwd. A naive grep would either miss those or flag them as unknown.

Resolution strategy, in order:
  1. absolute path: use as is;
  2. `*at()` call with a decoded dirfd (strace -y prints `3</real/path>`):
     join the relative path to that directory;
  3. otherwise join to the process's cwd, which is tracked per pid from
     chdir()/fchdir() calls; new pids (clone/fork return values) inherit the
     parent's cwd, and the initial cwd is passed on the command line.
Only calls that succeeded (return value not negative) are counted, and opens
count only when their flags include a write or create flag."""
import re, sys, os

log, initial_cwd = sys.argv[1], sys.argv[2]
cwd = {}            # pid -> cwd
writes = set()
pending = {}
line_re = re.compile(r'^(\d+)\s+(\w+)\((.*)\)\s+=\s+(-?\d+|\?)')
str_re = re.compile(r'"((?:[^"\\]|\\.)*)"')
fd_re = re.compile(r'(?:^|,\s*)(\d+)<([^>]*)>')
CREATE_FLAGS = ('O_WRONLY', 'O_RDWR', 'O_CREAT', 'O_TRUNC')

def cwd_of(pid): return cwd.get(pid, initial_cwd)
def resolve(pid, args, path, argidx_hint=None):
    if path.startswith('/'): return path
    m = fd_re.search(args)
    if m and 'AT_FDCWD' not in args.split('"')[0]: return os.path.join(m.group(2), path)
    return os.path.join(cwd_of(pid), path)

for line in open(log, errors='replace'):
    # Concurrent children can split one syscall over two interleaved lines.
    unfinished = re.match(r'^(\d+)\s+(.*) <unfinished \.\.\.>\s*$', line)
    if unfinished:
        pending[unfinished.group(1)] = unfinished.group(2)
        continue
    resumed = re.match(r'^(\d+)\s+<\.\.\. \w+ resumed>(.*)$', line)
    if resumed:
        pid = resumed.group(1)
        line = f'{pid} {pending.pop(pid)}{resumed.group(2)}'
    m = line_re.match(line)
    if not m: continue
    pid, call, args, ret = m.group(1), m.group(2), m.group(3), m.group(4)
    strs = str_re.findall(args)
    if call in ('clone', 'clone3', 'fork', 'vfork') and ret.isdigit():
        cwd[ret] = cwd_of(pid); continue
    if ret.startswith('-'): continue
    if call == 'chdir' and strs: cwd[pid] = resolve(pid, args, strs[0]); continue
    if call == 'fchdir':
        f = fd_re.search(args)
        if f: cwd[pid] = f.group(2)
        continue
    if call in ('open', 'openat', 'openat2', 'creat'):
        if not strs: continue
        if call != 'creat' and not any(f in args for f in CREATE_FLAGS): continue
        writes.add(resolve(pid, args, strs[0]))
    elif call in ('mkdir', 'mkdirat', 'unlink', 'unlinkat', 'chmod', 'fchmodat', 'rmdir', 'truncate'):
        if strs: writes.add(resolve(pid, args, strs[0]))
    elif call in ('rename', 'renameat', 'renameat2'):
        for s in strs: writes.add(resolve(pid, args, s))
    elif call in ('symlink', 'symlinkat', 'link', 'linkat'):
        if strs: writes.add(resolve(pid, args, strs[-1]))
for w in sorted(writes): print(os.path.normpath(w))
