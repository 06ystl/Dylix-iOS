#!/usr/bin/env python3
"""Build embedded iSH, never the standalone iSH application or a host shell.

Apple clang compiles host iOS objects; LLVM LLD only links the guest ELF VDSO.
Device and simulator archives are kept in different directories and validated.

Headers are installed next to the libraries, mirroring OpenMinis
deps/build_ish.sh: OUTPUT_INCLUDE is build/ish/include here (deps/include
there), and the umbrella header build/ish/include/ish/ish.h is written
byte-identical to what build_ish.sh generates (same heredoc text).
Run `python3 scripts/build_ish.py --headers-only` to regenerate the
headers without a compiler; a full build also installs them.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
REVISION = "c5c264da19148512167aa493d7bd4e50aae1b74e"
LIBS = ("libish.a", "libish_emu.a", "libfakefs.a")

# Umbrella header, byte-identical to the heredoc in OpenMinis
# deps/build_ish.sh create_umbrella_header() (cat > "$OUTPUT_INCLUDE/ish/ish.h").
# Do not hand-edit: regenerate from that script if upstream changes it.
# NOTE: emu/float80.h is included only under GUEST_X86; the Dylix tree
# (Vendor/iSH, ARM64 guest) has no such file and does not need one.
UMBRELLA_HEADER = """/*
 * iSH-ARM64 - Linux shell for iOS (ARM64 guest emulation)
 * Umbrella header for static library integration
 *
 * https://github.com/OpenMinis/ish-arm64
 */

#ifndef ISH_H
#define ISH_H

#include "misc.h"
#include "debug.h"
#include "util/verbosetrace.h"

// Kernel
#include "kernel/init.h"
#include "kernel/task.h"
#include "kernel/calls.h"
#include "kernel/fs.h"
#include "kernel/memory.h"
#include "kernel/signal.h"
#include "kernel/errno.h"

// File System
#include "fs/fd.h"
#include "fs/stat.h"
#include "fs/tty.h"
#include "fs/fake.h"
#include "fs/real.h"
#include "fs/poll.h"
#include "fs/dev.h"

// EMU
#include "emu/cpu.h"
#include "emu/tlb.h"
#include "emu/mmu.h"
#if defined(GUEST_X86)
#include "emu/float80.h"
#endif

// Platform
#include "platform/platform.h"

#endif /* ISH_H */
"""

def source_digest(source=None):
    """Include paths and contents, so edits/deletions invalidate cached archives."""
    source = source or ROOT / 'Vendor/iSH'
    digest = hashlib.sha256()
    for path in sorted(source.rglob('*')):
        if path.is_file() and '.git' not in path.parts:
            digest.update(path.relative_to(source).as_posix().encode())
            digest.update(b'\0')
            digest.update(path.read_bytes())
    digest.update(Path(__file__).read_bytes())
    return digest.hexdigest()

def install_headers(source=None, include_root=None):
    """Install iSH headers + umbrella header, mirroring OpenMinis
    deps/build_ish.sh copy_outputs() + create_umbrella_header().

    source: iSH source checkout (default ROOT/'Vendor/iSH').
    include_root: OUTPUT_INCLUDE equivalent (default ROOT/'build/ish/include',
    i.e. deps/include in the OpenMinis layout). Result:
    <include_root>/ish/ish.h plus the ish/{emu,kernel,fs,util,platform,
    asbestos} header trees it includes. The bridging header resolves
    "ish/ish.h" through this directory on HEADER_SEARCH_PATHS.
    VDSO copying is skipped: it needs a finished build dir, which the
    header-only step has by design (and this script's meson step does not
    produce a vdso .elf to copy).
    Returns the include root.
    """
    source = (source or ROOT / "Vendor/iSH").resolve()
    include_root = (include_root or ROOT / "build/ish" / "include").resolve()
    ish = include_root / "ish"

    def _cp(sub):
        src = source / sub if sub else source
        dst = ish / sub if sub else ish
        dst.mkdir(parents=True, exist_ok=True)
        n = 0
        if src.is_dir():
            for h in sorted(src.glob("*.h")):
                shutil.copy2(h, dst / h.name)
                n += 1
        return n

    total = 0
    for sub in ("", "emu", "kernel", "fs", "fs/proc", "util", "platform",
                "asbestos", "emu/arch/arm64", "kernel/arch/arm64",
                "asbestos/guest-arm64/gadgets-aarch64"):
        total += _cp(sub)
    (ish / "ish.h").write_text(UMBRELLA_HEADER)
    print(f"headers: {total} copied from {source} -> {ish}")
    return include_root


def run(argv, **kwargs):
    subprocess.run([str(x) for x in argv], check=True, **kwargs)

def build(platform, source=None, output=None):
    source = (source or ROOT / 'Vendor/iSH').resolve()
    output = (output or ROOT / 'build/ish' / platform).resolve()
    output.mkdir(parents=True, exist_ok=True)
    sdk = 'iphoneos' if platform == 'device' else 'iphonesimulator'
    sdkroot = subprocess.check_output(['xcrun', '--sdk', sdk, '--show-sdk-path'], text=True).strip()
    clang = subprocess.check_output(['xcrun', '--find', 'clang'], text=True).strip()
    # A short, ASCII alias also supports old upstream scripts and toolchains.
    alias = Path('/tmp') / ('dylix-ish-sdk-' + sdk)
    if alias.is_symlink(): alias.unlink()
    if not alias.exists(): alias.symlink_to(sdkroot, target_is_directory=True)
    target = 'arm64-apple-ios15.0' + ('-simulator' if platform == 'simulator' else '')
    cross = output / 'cross.ini'
    flags = ['-target', target, '-isysroot', str(alias)]
    ar = str(Path(clang).with_name('ar'))
    strip = str(Path(clang).with_name('strip'))
    cross.write_text("[binaries]\nc = " + repr([clang, *flags]) + "\nar = " + repr(ar) + "\nstrip = " + repr(strip) + "\npkg-config = '/usr/bin/false'\n"
        "[host_machine]\nsystem = 'darwin'\ncpu_family = 'aarch64'\ncpu = 'aarch64'\nendian = 'little'\n"
        "[properties]\nneeds_exe_wrapper = true\n[built-in options]\nc_link_args = " + repr(flags) + "\n")
    env = os.environ.copy()
    env.update({'LC_ALL': 'C', 'LANG': 'C'})
    env.pop('SDKROOT', None)
    env.pop('DYLD_LIBRARY_PATH', None)
    env.pop('DYLD_FRAMEWORK_PATH', None)
    # Do not put a downloaded clang/ld64 ahead of Apple's tools.
    lld = env.get('DYLIX_LLD') or shutil.which('ld.lld')
    if not lld: raise SystemExit('Set DYLIX_LLD to LLVM ld.lld (guest ELF linker).')
    bindir = output / 'tools'; bindir.mkdir(exist_ok=True)
    link = bindir / 'ld.lld'
    if link.is_symlink(): link.unlink()
    link.symlink_to(Path(lld).resolve())
    env['PATH'] = str(bindir) + os.pathsep + env['PATH']
    meson = shutil.which('meson')
    ninja = shutil.which('ninja')
    if not meson or not ninja: raise SystemExit('Install meson and ninja in your Python environment.')
    builddir = output / 'meson'
    command = [meson, 'setup', str(builddir), str(source), '--cross-file', str(cross),
        '-Dguest_arch=arm64', '-Dengine=asbestos', '-Djit=true', '-Djit_emit=false', '-Dc_args=-DDYLIX_EMBEDDED_SANDBOX=1', '--buildtype=release']
    if (builddir / 'build.ninja').exists(): command.append('--reconfigure')
    run(command, env=env)
    run([ninja, '-C', builddir, *LIBS], env=env)
    for name in LIBS: shutil.copy2(builddir / name, output / name)
    install_headers(source, ROOT / 'build/ish' / 'include')
    # Rootfs import/export is a library operation, not a subprocess on iOS.
    extra = []
    for file in ['tools/fakefs.c', 'util/fchdir.c']:
        obj = output / (Path(file).stem + '.o')
        run([clang, *flags, '-O2', '-DISH_INTERNAL', '-DGUEST_ARM64=1',
             '-I' + str(source), '-I' + str(ROOT / 'Vendor/libarchive-headers'),
             '-c', source / file, '-o', obj], env=env)
        extra.append(obj)
    run([ar, 'rcs', output / 'libish_rootfs.a', *extra], env=env)
    libraries = [*LIBS, 'libish_rootfs.a']
    manifest = {'source': 'https://github.com/OpenMinis/ish-arm64', 'revision': REVISION,
        'platform': sdk, 'architecture': 'arm64', 'guest': 'aarch64-linux', 'engine': 'asbestos',
        'jit': True, 'jitEmit': False, 'target': target, 'sourceDigest': source_digest(source),
        'libraries': {n: hashlib.sha256((output/n).read_bytes()).hexdigest() for n in libraries}}
    (output / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(output)
    return output

if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('--platform', choices=['device', 'simulator'], default='device')
    p.add_argument('--source', type=Path)
    p.add_argument('--output', type=Path)
    p.add_argument('--headers-only', action='store_true',
                   help='only install headers + umbrella header, no compiler needed')
    a = p.parse_args()
    if a.headers_only:
        install_headers(a.source)
    else:
        build(a.platform, a.source, a.output)
