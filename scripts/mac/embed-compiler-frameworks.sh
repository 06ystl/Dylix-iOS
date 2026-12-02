#!/bin/bash
# Copy the pinned Dylix toolchain used by the runtime's dlopen calls.
set -euo pipefail
case "$PLATFORM_NAME" in
    iphoneos)
        slice=ios-arm64
        frameworks=(libLLVM clang lld perl)
        ;;
    iphonesimulator)
        case " $ARCHS " in *' x86_64 '*) ;; *) exit 0 ;; esac
        slice=ios-x86_64-simulator
        frameworks=(libLLVM clang lld)
        ;;
    *) exit 0 ;;
esac

for name in "${frameworks[@]}"; do
    source="$SRCROOT/Vendor/$name.xcframework/$slice/$name.framework"
    destination="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH/$name.framework"
    if [[ ! -f "$source/$name" ]]; then
        echo "error: Missing compiler framework $source/$name (scripts/mac/01-toolchain.sh)"
        exit 1
    fi
    rm -rf -- "$destination"
    /usr/bin/ditto "$source" "$destination"
    if [[ "${CODE_SIGNING_ALLOWED:-NO}" == YES && -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]]; then
        /usr/bin/codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --preserve-metadata=identifier,flags "$destination"
    fi
done
