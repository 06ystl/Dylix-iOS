#!/bin/bash
# ============================================================================
# Dylix rootfs preparation — Alpine 3.21.0 (bundled) -> fakefs ZIP
# ============================================================================
# Adapted from Dylix `deps/prepare_alpine_rootfs.sh`. Dylix changes:
#
#  * The minirootfs is NOT downloaded: it is the bundled archive in
#    `DylixResources/iSH/alpine-minirootfs-3.21.0-aarch64.tar.gz`,
#    verified against the fixed SHA-256 pin
#    f31202c4070c4ef7de9e157e1bd01cb4da3a2150035d74ea5372c5e86f1efac1.
#    If the bundled file is missing, this script stops and prints the
#    official download URL; it never fetches an unverified archive.
#  * `fakefsify` is built from the Dylix-patched kernel tree
#    `Vendor/iSH` (see `Vendor/iSH/DYLIX-PATCHES.md`), not from an
#    `ish` submodule.
#  * Dylix shell prompt: PS1='\u@\h:\w \$ ' (Dylix Build255).
#  * `/workspace`, `/workspace/imports`, `/workspace/projects` are
#    pre-created, and the rootfs carries the `.dylix-rootfs-v1`
#    marker whose content is the archive SHA (RootfsManager re-reads
#    and verifies it on install; a mismatch aborts the install).
#  * Output is `alpine-rootfs-3.21.0.zip` with the `alpine-rootfs/`
#    prefix that `RootfsManager` strips on extraction.
#  * Alpine 3.22 needs NO prepared zip: it is downloaded on device
#    and imported with the C `fakefs_import` call
#    (`DylixRootCatalog.importArchive`).
#
# Prerequisites (macOS): meson, ninja, libarchive, zip, shasum.
#   brew install meson ninja libarchive zip
#
# Usage:
#   ./scripts/prepare_dylix_rootfs.sh [clean]
# Output:
#   Resources/alpine-rootfs-3.21.0.zip   (bundle this file)
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISH_DIR="$SCRIPT_DIR/Vendor/iSH"
RESOURCES_DIR="$SCRIPT_DIR/DylixResources/iSH"
OUTPUT_DIR="$SCRIPT_DIR/Resources"
CACHE_DIR="$SCRIPT_DIR/.cache/dylix-rootfs"

ALPINE_VERSION="3.21.0"
ALPINE_ARCH="aarch64"
ROOTFS_FILE="alpine-minirootfs-${ALPINE_VERSION}-${ALPINE_ARCH}.tar.gz"
ROOTFS_PATH="$RESOURCES_DIR/$ROOTFS_FILE"
# Fixed SHA-256 pin (Dylix TFAIISHRootCatalog, verified on disk).
ROOTFS_SHA256="f31202c4070c4ef7de9e157e1bd01cb4da3a2150035d74ea5372c5e86f1efac1"
ROOTFS_URL="https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/$ROOTFS_FILE"

log_info()    { echo "ℹ️  $1"; }
log_success() { echo "✅ $1"; }
log_error()   { echo "❌ $1" >&2; exit 1; }

check_prerequisites() {
    for tool in meson ninja zip shasum; do
        command -v "$tool" >/dev/null 2>&1 || log_error "$tool is required"
    done
    for dir in "/opt/homebrew/opt/libarchive" "/usr/local/opt/libarchive" "/usr"; do
        if [ -f "$dir/lib/libarchive.dylib" ] || [ -f "$dir/lib/libarchive.a" ]; then
            log_success "Prerequisites check passed"
            return
        fi
    done
    log_error "libarchive is required. Install with: brew install libarchive"
}

verify_bundled_archive() {
    log_info "Verifying bundled minirootfs..."
    if [ ! -f "$ROOTFS_PATH" ]; then
        log_error "Bundled archive missing: $ROOTFS_PATH
Download the official archive yourself and place it there:
  $ROOTFS_URL
Its SHA-256 must be $ROOTFS_SHA256"
    fi
    local actual
    actual="$(shasum -a 256 "$ROOTFS_PATH" | awk '{print $1}')"
    if [ "$actual" != "$ROOTFS_SHA256" ]; then
        log_error "SHA-256 mismatch for $ROOTFS_FILE
  expected $ROOTFS_SHA256
  actual   $actual
Refusing to build a rootfs from an unverified archive."
    fi
    log_success "Bundled minirootfs verified: $(du -h "$ROOTFS_PATH" | cut -f1)"
}

build_fakefsify() {
    log_info "Building fakefsify from Dylix-patched Vendor/iSH..."
    local BUILD_DIR="$ISH_DIR/build-native"
    if [ -x "$BUILD_DIR/tools/fakefsify" ]; then
        log_info "fakefsify already built"
        return
    fi
    mkdir -p "$BUILD_DIR"
    cd "$ISH_DIR"
    if [ ! -f "$BUILD_DIR/build.ninja" ]; then
        # Deliberately no -Db_ndebug here (same reasoning as the
        # Dylix script): fakefsify is a host-side tool that runs
        # on this Mac and never ships to a device.
        meson setup "$BUILD_DIR" \
            --buildtype=release \
            -Dlog="" \
            -Dkernel=ish \
            -Dengine=asbestos \
            -Dguest_arch=arm64
    fi
    ninja -C "$BUILD_DIR" tools/fakefsify
    [ -x "$BUILD_DIR/tools/fakefsify" ] || log_error "Failed to build fakefsify"
    cd "$SCRIPT_DIR"
    log_success "fakefsify built successfully"
}

create_fakefs() {
    log_info "Creating fakefs rootfs..."
    local FAKEFSIFY="$ISH_DIR/build-native/tools/fakefsify"
    local OUTPUT_ROOTFS="$CACHE_DIR/alpine-rootfs"
    rm -rf "$OUTPUT_ROOTFS"
    mkdir -p "$CACHE_DIR"
    "$FAKEFSIFY" "$ROOTFS_PATH" "$OUTPUT_ROOTFS"
    [ -d "$OUTPUT_ROOTFS/data" ] && [ -f "$OUTPUT_ROOTFS/meta.db" ] \
        || log_error "Failed to create fakefs rootfs"
    log_success "Fakefs rootfs created"
}

configure_rootfs() {
    log_info "Configuring rootfs (Dylix Build255)..."
    local ROOTFS_DATA="$CACHE_DIR/alpine-rootfs/data"

    mkdir -p "$ROOTFS_DATA/dev" "$ROOTFS_DATA/proc" "$ROOTFS_DATA/sys"
    mkdir -p "$ROOTFS_DATA/tmp" "$ROOTFS_DATA/run" "$ROOTFS_DATA/root" "$ROOTFS_DATA/home"
    # Dylix workspace layout (bound projects live under /workspace/projects).
    mkdir -p "$ROOTFS_DATA/workspace" "$ROOTFS_DATA/workspace/imports" "$ROOTFS_DATA/workspace/projects"

    if [ -f "$ROOTFS_DATA/etc/passwd" ]; then
        sed -i.bak 's|^root:.*|root:x:0:0:root:/root:/bin/sh|' "$ROOTFS_DATA/etc/passwd"
        rm -f "$ROOTFS_DATA/etc/passwd.bak"
    fi

    # Dylix prompt (Build255): \u@\h:\w \$  — the host name is the
    # guest host name, not a fixed brand string.
    cat >> "$ROOTFS_DATA/etc/profile" << 'EOF'

# Dylix iSH Configuration (Build255)
export PS1='\u@\h:\w \$ '
export TERM=xterm-256color
export HOME=/root
export LANG=C.UTF-8
export CHARSET=UTF-8
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/opt/bin

alias ll='ls -la'
alias la='ls -A'
alias l='ls -CF'
alias grep='grep --color=auto'

cd ~
EOF

    cat > "$ROOTFS_DATA/etc/motd" << 'EOF'

  ____        _ _
 |  _ \ _   _| (_)_  __
 | | | | | | | | \ \/ /
 | |_| | |_| | | |>  <
 |____/ \__, |_|_/_/\_\
        |___/

 Welcome to Dylix Linux Shell
 Alpine Linux 3.21.0 aarch64 on iSH-ARM64

EOF

    cat > "$ROOTFS_DATA/etc/inittab" << 'EOF'
::sysinit:/sbin/openrc sysinit
::sysinit:/sbin/openrc boot
::wait:/sbin/openrc default
::ctrlaltdel:/sbin/reboot
::shutdown:/sbin/openrc shutdown
EOF

    cat > "$ROOTFS_DATA/etc/resolv.conf" << 'EOF'
nameserver 8.8.8.8
nameserver 8.8.4.4
EOF

    cat > "$ROOTFS_DATA/etc/apk/repositories" << 'EOF'
https://dl-cdn.alpinelinux.org/alpine/v3.21/main
https://dl-cdn.alpinelinux.org/alpine/v3.21/community
EOF

    # Rootfs version marker: content must equal the archive SHA.
    # RootfsManager verifies this on install and refuses a mismatch.
    printf '%s' "$ROOTFS_SHA256" > "$ROOTFS_DATA/.dylix-rootfs-v1"

    log_success "Rootfs configured"
}

create_zip_archive() {
    log_info "Creating ZIP archive..."
    mkdir -p "$OUTPUT_DIR"
    local ZIP_FILE="$OUTPUT_DIR/alpine-rootfs-3.21.0.zip"
    rm -f "$ZIP_FILE"
    cd "$CACHE_DIR"
    zip -r "$ZIP_FILE" "alpine-rootfs" \
        -x "*.db-shm" \
        -x "*.db-wal" \
        > /dev/null
    cd "$SCRIPT_DIR"
    [ -f "$ZIP_FILE" ] || log_error "Failed to create ZIP archive"
    log_success "ZIP archive created: $(du -h "$ZIP_FILE" | cut -f1)"
}

print_summary() {
    echo ""
    echo "============================================================"
    echo "  Dylix rootfs preparation complete"
    echo "============================================================"
    echo ""
    echo "Output:"
    echo "  📦 $OUTPUT_DIR/alpine-rootfs-3.21.0.zip"
    echo ""
    echo "Next steps (Mac / Xcode):"
    echo "  1. Add alpine-rootfs-3.21.0.zip to the Xcode project as a"
    echo "     bundled resource (RootfsManager expects this exact name)."
    echo "  2. Run scripts/prepare_dylix_tiers.py to regenerate"
    echo "     default_mount/usr/local/lib/dylix/tiers.json."
    echo "  3. First launch installs 3.21 from the bundle; 3.22 is"
    echo "     downloaded on device and imported via fakefs_import."
    echo ""
    echo "============================================================"
}

clean() {
    log_info "Cleaning..."
    rm -rf "$CACHE_DIR/alpine-rootfs"
    rm -rf "$ISH_DIR/build-native"
    rm -f "$OUTPUT_DIR/alpine-rootfs-3.21.0.zip"
    log_success "Clean completed"
}

main() {
    echo ""
    echo "============================================================"
    echo "  Dylix rootfs preparation — Alpine $ALPINE_VERSION ($ALPINE_ARCH)"
    echo "============================================================"
    echo ""
    check_prerequisites
    verify_bundled_archive
    build_fakefsify
    create_fakefs
    configure_rootfs
    create_zip_archive
    print_summary
}

case "${1:-}" in
    clean)
        clean
        exit 0
        ;;
    --help|-h)
        echo "Usage: $0 [clean]"
        echo ""
        echo "  clean      Remove all generated files"
        exit 0
        ;;
    *)
        main
        ;;
esac
