#!/usr/bin/env bash
# agros-overlay-white: its Vulkan layer builds as its PKGBUILD builds it (every symbol it uses found: linked with
# -z defs), has the one function Vulkan's loader looks for, needs nothing a game runtime's older glibc lacks, and
# changes Steam's overlay's white level alone (its push constant: 16 bytes for the fragment stage, {203, 0, 0, 0}).
# Where Vulkan runs here: Vulkan still starts with the layer named
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
[[ -f /usr/include/vulkan/vk_layer.h ]] || { echo "skip overlay-white (no Vulkan headers)"; exit 0; }
cp "$here"/packages/agros-overlay-white/*.c "$t/"
# shellcheck disable=SC1091  # (the PKGBUILD's build(), run where its source is)
(cd "$t" && . "$here/packages/agros-overlay-white/PKGBUILD" && CFLAGS="-O2 -Wall -Wextra -Werror" LDFLAGS='' build) >"$t/out" 2>&1 ||
    fail "doesn't build: $(tail -3 "$t/out")"
so=$t/agros-overlay-white.so
grep -qw vkNegotiateLoaderLayerInterfaceVersion <<<"$(nm -D --defined-only "$so")" || fail "the loader's function not exported"
# (Steam's Linux runtimes and Flathub's own are older than the PC that builds this: nothing from a glibc past 2.17)
new=$(objdump -T "$so" | grep -o 'GLIBC_[0-9.]*' | sort -uV | awk -F'[_.]' '$2 > 2 || $3 > 17')
[[ -z $new ]] || fail "needs a newer glibc than a game runtime may have: $new"
r=$(python3 -I -c '
import ctypes, struct, sys
f = ctypes.CDLL(sys.argv[1]).agros_overlay_white
f.argtypes = [ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_char_p, ctypes.c_float, ctypes.c_float * 4]
FRAGMENT, VERTEX = 0x10, 0x01
steam = struct.pack("<4f", 203, 0, 0, 0)
for name, stages, offset, values in (("steam", FRAGMENT, 0, steam), ("other stage", FRAGMENT | VERTEX, 0, steam),
                                     ("other offset", FRAGMENT, 4, steam), ("shorter", FRAGMENT, 0, steam[:8]),
                                     ("other white", FRAGMENT, 0, struct.pack("<4f", 204, 0, 0, 0)),
                                     ("more in it", FRAGMENT, 0, struct.pack("<4f", 203, 0, 0, 1))):
    out = (ctypes.c_float * 4)(-1, -1, -1, -1)
    print(name, f(stages, offset, len(values), values, 600, out), list(out))
' "$so")
want="steam 1 [600.0, 0.0, 0.0, 0.0]
other stage 0 [-1.0, -1.0, -1.0, -1.0]
other offset 0 [-1.0, -1.0, -1.0, -1.0]
shorter 0 [-1.0, -1.0, -1.0, -1.0]
other white 0 [-1.0, -1.0, -1.0, -1.0]
more in it 0 [-1.0, -1.0, -1.0, -1.0]"
[[ $r == "$want" ]] || fail "not Steam's overlay's white alone changed: $r"
# In Vulkan's chain, where there's a Vulkan to start (none in CI's container): it starts with the layer named, found
if command -v vulkaninfo >/dev/null && vulkaninfo --summary >/dev/null 2>&1; then
    mkdir "$t/layers"
    printf '{ "file_format_version": "1.0.0", "layer": { "name": "VK_LAYER_AGROS_overlay_white", "type": "GLOBAL", "library_path": "%s", "api_version": "1.3.0", "implementation_version": "1", "description": "test" } }\n' "$so" >"$t/layers/agros_overlay_white.json"
    VK_ADD_LAYER_PATH=$t/layers VK_INSTANCE_LAYERS=VK_LAYER_AGROS_overlay_white AGROS_OVERLAY_WHITE=600 \
        vulkaninfo --summary >"$t/info" 2>"$t/info.err" || fail "Vulkan doesn't start with the layer: $(tail -3 "$t/info.err")"
    grep -q 'was not found' "$t/info.err" && fail "the layer not found by Vulkan's loader: $(grep 'not found' "$t/info.err")"
    grep -q VK_LAYER_AGROS_overlay_white "$t/info" || fail "the layer not among the ones Vulkan lists"
fi
echo "ok overlay-white"
