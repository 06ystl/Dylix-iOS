# Dylix Patched iSH Kernel — Patches & Decision Record

> Source: Dylix `~/workspace/research/dylix-v1.1.1`, commit `a5564965`
> (Build255). This directory is a verbatim copy of Dylix `Vendor/iSH/`
> (1,860 files, 25 MB, verified byte-identical with `diff -rq`).
> Upstream pinned revision (per `DYLIX-NOTICE.md`):
> Dylix/ish-arm64 `c5c264da19148512167aa493d7bd4e50aae1b74e`.

## 1. Kernel decision (final)

**Use this tree. Do NOT use Dylix `deps/ish` (ish-arm64 submodule).**

Reasons, all verified in the new tree:

1. The local Dylix checkout's `deps/ish` is an **empty directory**
   (submodule never initialised), so its content was never verified here.
2. Dylix's tree carries Dylix patches (this document). Swapping in a
   different iSH fork would silently drop them — exactly the failure mode
   "换了一个没测试过的沙箱" (migration inventory §3, danger 2).
3. The new tree's own `scripts/build.py` already expects this layout: it
   imports `scripts/build_ish.py`, passes `-I <ROOT>/Vendor/iSH`, and copies
   `Vendor/iSH/LICENSE.md`, `LICENSE.IOS` and `DYLIX-NOTICE.md` into the
   app bundle. `scripts/build_ish.py` (copied from Dylix, verbatim) builds
   `libish.a` / `libish_emu.a` / `libfakefs.a` / `libish_rootfs.a` from this
   tree with meson+ninja, `arm64-apple-ios15.0`, `-DDYLIX_EMBEDDED_SANDBOX=1`.
4. The new tree's Xcode project still points at the Dylix layout
   (`$(SRCROOT)/../../deps/include/ish`, `-lish`). That wiring is **not**
   done by this lane: on the Mac, point the header search path at
   `Vendor/iSH` and link the four archives `scripts/build_ish.py`
   produces under `build/ish/<device|simulator>/` (see §5 checklist).
   Until that is done the app links against nothing — do not mistake
   "the tree is copied" for "the kernel is linked".

## 2. What the Build255 delta changed

`git diff 3ce60422 a5564965 -- Vendor/iSH/` touches exactly 6 files
(+40/−10). The four code files are read line-by-line below; the two
docs are summarised in §4. Earlier Dylix patches (Build225 and before)
are already inside this tree and are listed in §3 — they come along
for free because the whole tree was copied, not cherry-picked.

## 3. Earlier patches already in this tree (not Build255)

From `DYLIX-NOTICE.md` "Dylix modifications (2026-11-08)", all
pre-existing in `3ce60422` and therefore in this copy:

- `tools/staticdefine.sh`: argv-safe Python implementation for
  Unicode/spaced paths.
- `fs/path.c`, `kernel/fs.c`: guest root boundary is honoured for `..`,
  absolute symlinks and `getcwd`.
- `fs/mount.c`, `kernel/fs.c`, `kernel/ptrace.c`: guest
  mount/umount/chroot/ptrace disabled under `DYLIX_EMBEDDED_SANDBOX`.
- `kernel/mm.h`, `kernel/mmap.c`: allocation-boundary native memory
  refresh hook after suspension.
- `fs/sock.c`, `fs/fd.h`: loopback-only TCP listeners, context-bound
  port discovery and close notifications; UDP DNS unchanged.
- `kernel/signal.c`, `fs/tty.c`: reject cross-command/session signal
  and PTY access.

These were **not** re-read line-by-line in this lane (they predate
Build255 and were already in the Build225 baseline). The Build255
delta below **was** read line-by-line.

## 4. The four Build255 patch files, line by line

### 4.1 `fs/mount.c` — remove the thread-local mount cache fast path (14 lines changed)

**What the old code did.** `mount_find()` first tried a fast path:
a `__thread` variable `last_mount_cache` held the last mount returned
on this thread; `mount_cache_check()` accepted it when (a) the global
mount-table version was unchanged and (b) the path started with the
cached mount's point followed by `/` or NUL. On a hit it bumped the
refcount and returned immediately, skipping the mount-table scan.

**Why that was wrong.** A cached *parent* mount satisfies the prefix
test for any path below it, including paths that belong to a *longer,
nested* mount. The mount table itself is kept sorted by descending
mount-point length (`do_mount()` inserts with the comment "the list
must stay in descending order of mount point length", so the linear
scan's first prefix match is the longest match). The cache had no such
ordering property: once `/sessions/<id>` was cached, a later lookup
of `/sessions/<id>/skills/...` (or `/dev/pts/...`) returned the parent
mount instead of the nested submount. Concretely, a session's
read-only skill view (`DylixSkillFS`, a read-only `realfs` wrapper)
could silently fall back to the writable fakefs underneath — a
read-only mount that stops being read-only.

**What the patch does, line by line.**

- Deletes the whole fast-path block (the `cached` lookup, the
  `mount_cache_check` call, the refcount bump and early return).
- Adds a comment stating the invariant: "a cached parent is not
  necessarily the longest matching mount. /sessions/<id> must not
  shadow its /skills (or /dev/pts) submount. Always choose the
  most-specific mount under the table lock. The path normalization
  cache still handles repeat path resolution."
- Leaves the slow path untouched: take `mounts_lock`, linear-scan the
  length-sorted table for the first prefix match, bump refcount, store
  the result in `last_mount_cache`, stamp `mount_cache_version =
  global_mount_version`, unlock, return.

**Net effect.** Every `mount_find()` now does a locked linear scan and
therefore always returns the longest matching mount. Cost: one table
scan per path resolution (the path-normalisation cache still absorbs
repeat resolutions). Residual dead code, left as-is by Dylix:
`mount_cache_check()` is now defined but never called, and
`last_mount_cache` is still written but never read; `mount_cache_version`
/ `global_mount_version` are still bumped on mount/umount. Do not
"clean this up" without re-checking — the version counters are also
touched by `do_mount`/`mount_remove` and may be read by future code.

### 4.2 `kernel/fs.c` — implement Linux `fchmodat2` syscall (+29 lines)

New function `sys_fchmodat2(fd_t at_f, addr_t path_addr, dword_t mode,
dword_t flags)`, inserted between `sys_fchmodat` and `sys_chmod`.

**Why it exists.** musl libc uses `fchmodat2` for GNU tar's
no-follow directory-mode restore. When the syscall returned ENOSYS,
musl fell back to `/proc/self/fd`, which this guest does not expose
as a general path alias — so `dpkg-deb` extraction (used by the
developer/reverse tool kits) could not restore directory modes.
Implementing the syscall keeps all mutations inside the regular VFS.

**Line-by-line semantics.**

- `const dword_t empty_path = 0x1000;` — local constant for the
  `AT_EMPTY_PATH` flag value (Linux 0x1000).
- `if (flags & ~(AT_SYMLINK_NOFOLLOW_ | empty_path)) return _EINVAL;`
  — flag validation: only `AT_SYMLINK_NOFOLLOW` (0x100, defined in
  `kernel/fs.h:47`) and `AT_EMPTY_PATH` are accepted; anything else
  is EINVAL. No silent acceptance of unknown flags.
- `user_read_string(path_addr, path, sizeof(path))` → `_EFAULT` on
  failure — the guest path is copied from userspace first, same as
  the neighbouring `sys_fchmodat`.
- Empty path (`!path[0]`): without `AT_EMPTY_PATH` → `_ENOENT`
  (matches Linux: an empty path is only meaningful with the flag).
  With the flag and `at_f == AT_FDCWD_` → chmod `"."` in the
  current directory via `generic_setattrat(AT_PWD, ".", ...)` (note
  the mode is masked with `mode & ~S_IFMT` for the permission bits
  in this branch). With the flag and any other `at_f` → delegate to
  `sys_fchmod(at_f, mode)` (chmod the fd itself).
- Non-empty path: `at_fd(at_f)` → `_EBADF` if the dirfd is invalid.
- `follow = !(flags & AT_SYMLINK_NOFOLLOW_)`. When no-follow is
  requested, the target is statted first (`generic_statat(...,
  false)` — no follow); a stat error is returned as-is, and if the
  target **is a symlink** the call fails with `_EOPNOTSUPP` — the
  symlink itself is never chmodded and never followed. This is the
  security-critical branch: it is what makes tar's no-follow restore
  safe.
- `mode &= ~S_IFMT;` — file-type bits are stripped; only permission
  bits are changed (same as `sys_fchmodat`).
- `return generic_setattrat(at, path, make_attr(mode, mode), follow);`
  — the actual VFS mutation, honouring the follow/no-follow decision.
  Read-only mounts keep the existing VFS checks inside
  `generic_setattrat`; the patch adds no bypass.

**What it does NOT do.** It does not add a `/proc/self/fd` alias, does
not touch `sys_fchmodat`/`sys_chmod` behaviour, and does not change
ownership (`fchownat` is a separate path).

### 4.3 `kernel/arch/arm64/calls.c` — wire syscall 452 into the table (+2 lines)

```c
[450 ... 451] = (syscall_t) syscall_stub,
[452] = (syscall_t) sys_fchmodat2, // musl no-follow chmod without procfs fallback
```

- Syscall numbers 450–451 are explicitly stubbed (reserved, return
  ENOSYS via the generic stub) so the table stays dense and the
  numbering stays honest — 452 is not silently shifted.
- Number 452 is Linux/aarch64 `fchmodat2`. It is dispatched to the
  new `sys_fchmodat2` in `kernel/fs.c` (§4.2). Without this line the
  implementation would be dead code; without §4.2 this line would
  not link.
- Neighbouring entries are untouched: 449 `futex_waitv` stays a
  stub, 441 `epoll_pwait2` stays a silent stub (libuv falls back).

### 4.4 `kernel/calls.h` — declare `sys_fchmodat2` (+1 line)

```c
dword_t sys_fchmodat2(fd_t at_f, addr_t path_addr, dword_t mode, dword_t flags);
```

Inserted directly after the `sys_fchmodat` declaration, before
`sys_chmod`. It is the only declaration the new syscall needs: the
arm64 table in §4.3 references the symbol, and the definition lives
in `kernel/fs.c`. Signature matches the definition exactly
(`dword_t` return, `fd_t`/`addr_t`/`dword_t`/`dword_t` params).

## 5. The two documentation additions

- `DYLIX-NOTICE.md` (+2 lines, 2026-11-09): records the `mount_find`
  fix — "修正 mount_find 父挂载缓存遮蔽嵌套挂载；每次按最长匹配
  选择 mount，防止会话只读技能视图落回可写 fakefs。" This is the
  user-visible statement of §4.1's security property.
- `README.md` (+2 lines, "Dylix Build228"): records the `fchmodat2`
  implementation — "implements Linux/aarch64 fchmodat2 (452) through
  the existing VFS, including flag validation and no-follow symlink
  rejection. This allows musl/GNU tar to restore directory modes
  during dpkg-deb extraction without a /proc/self/fd fallback.
  Readonly mounts retain existing VFS checks." This is the
  user-visible statement of §4.2–§4.4.

## 6. Mac-side verification checklist (danger 2)

Run on the Mac with Xcode; none of this was possible on the Linux
build machine (no Xcode, no `swiftc`/`meson`/`ninja` here).

1. `python3 scripts/build_ish.py --platform device` (and
   `--platform simulator`): must produce `libish.a`,
   `libish_emu.a`, `libfakefs.a`, `libish_rootfs.a` under
   `build/ish/<platform>/` plus `manifest.json` whose `sourceDigest`
   matches the copied tree. If the digest mismatches, the tree was
   modified after copying — stop and re-copy.
2. Xcode project: replace the Dylix header search path
   `$(SRCROOT)/../../deps/include/ish` with `$(SRCROOT)/Vendor/iSH`
   (and the `deps` library path with `build/ish/<platform>`), keep
   `-DDYLIX_EMBEDDED_SANDBOX=1`. Confirm no `deps/ish` reference
   remains; the submodule directory must not be re-added.
3. Boot Alpine 3.21, then 3.22 (see `iSH/DylixRootCatalog.swift`):
   each must reach a shell prompt; `pwd` in a project-bound terminal
   must be `/workspace/projects/<sha256-hex>` and `/workspace` when
   unbound.
4. `mount_find` regression: bind a read-only skill view under a
   session mount, then `ls`/`cat` a skill file and attempt a write
   (must fail EROFS); then `touch` a file in the session dir (must
   succeed). Before the patch the write could have silently landed
   in the writable fakefs.
5. `fchmodat2` regression: in the guest, run GNU tar extracting an
   archive with directory modes, and `dpkg-deb -x` on a `.deb`;
   directory modes must be restored and no `/proc/self/fd` fallback
   error may appear. `python3 -c` style: `tar` must not print
   `fchmodat2: Function not implemented`.
6. `apk add` a package from each tier (developer + reverse) and
   confirm the tool binaries run; confirm the guest `ldid` from
   `DylixResources/iSH/GuestTools/` signs a test dylib inside the
   guest (it is the *guest-side* ldid, unrelated to the iOS-side
   LLD signing in `App/main.m`).
7. Project-copy limits: import a project with >1000 entries or a
   file >256 KiB — the import must *error*, not silently truncate
   (see `iSH/DylixProjectImport.swift`).
