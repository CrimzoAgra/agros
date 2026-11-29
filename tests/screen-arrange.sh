#!/usr/bin/env bash
# Screens: the pointer between two screens of different heights (crossing.lua, LittleBigMouse's way): the edge matched
# end to end both ways where the screens' sizes aren't known, the taller one's corner past the shorter one's edge leading over too, Hyprland's own crossing
# and a pointer sliding along an edge or warped across left alone; and the settings' drag (Nexus's Display page,
# AgrosDisplay.qml's snap, normal): a screen let go snaps to a side of the other, lined up, never over it, the top left at 0,0
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
if command -v lua >/dev/null; then
    out=$(cd "$here" && lua -e '
hl, dots = {}, { setting = function() end }
local c = dofile(".config/caelestia/user/crossing.lua")
-- a 2560x1440 at 0,0, a 1920x1080 to its right, tops lined up
c.set_boxes({ { x = 0, y = 0, w = 2560, h = 1440 }, { x = 2560, y = 0, w = 1920, h = 1080 } })
local function say(p) io.write(p and string.format("%.0f,%.0f", p.x, p.y) or "-", "\n") end
say(c.step({ x = 2561, y = 540 }, { x = 2559, y = 540 }))     -- crossed right at 540: 3/8 down the edge
say(c.step({ x = 2558.9999, y = 1300 }, { x = 2400, y = 1300 })) -- pushed into the corner below the small one (where Hyprland stops it)
say(c.step({ x = 2558, y = 1000 }, { x = 2561, y = 1000 }))   -- crossed left at 1000
say(c.step({ x = 2559, y = 500 }, { x = 2558, y = 500 }))     -- at the edge where Hyprland crosses itself
say(c.step({ x = 2559, y = 1300 }, { x = 2559, y = 1250 }))   -- sliding down the edge
say(c.step({ x = 3520, y = 540 }, { x = 1280, y = 720 }))     -- warped to the other screen (a key)
say(c.step({ x = 0, y = 700 }, { x = 1, y = 700 }))           -- the left edge, nothing beyond
')
    want=$'2561,405\n2562,975\n2558,1333\n-\n-\n-\n-'
    [[ $out == "$want" ]] || fail "the pointer between screens: got"$'\n'"$out"$'\n'"want"$'\n'"$want"
    # By real size: a 27" 2560x1440 (600x330 mm) beside a 24" 1080p one standing on its side (290x520 mm): the pointer
    # at the same height in millimetres, tops lined up, then bottoms; past the shorter one's end it stays on its own
    # screen (pushed into the edge: left there; crossed where Hyprland crosses itself: put back at the edge); and the
    # edges matched end to end where a size isn't known
    out=$(cd "$here" && lua -e '
hl, dots = {}, { setting = function() end }
local c = dofile(".config/caelestia/user/crossing.lua")
local function say(p) io.write(p and string.format("%.0f,%.0f", p.x, p.y) or "-", "\n") end
c.set_boxes({ { x = 0, y = 0, w = 2560, h = 1440, mw = 600, mh = 330 }, { x = 2560, y = 0, w = 1080, h = 1920, mw = 290, mh = 520 } })
say(c.step({ x = 2561, y = 720 }, { x = 2559, y = 720 }))         -- 165 mm down: 609 px down the tall one
say(c.step({ x = 2560.5, y = 1500 }, { x = 2562, y = 1500 }))     -- 406 mm down, below the short one: held, a pixel back
say(c.step({ x = 2560, y = 1000 }, { x = 2561, y = 1050 }))       -- pushed on, up where they meet: Hyprland crosses itself
say(c.step({ x = 2558, y = 1400 }, { x = 2561, y = 1400 }))       -- crossed by Hyprland at 379 mm, below it: back
c.set_boxes({ { x = 0, y = 480, w = 2560, h = 1440, mw = 600, mh = 330 }, { x = 2560, y = 0, w = 1080, h = 1920, mw = 290, mh = 520 } })
say(c.step({ x = 2561, y = 1200 }, { x = 2559, y = 1200 }))       -- bottoms lined up: 355 mm down the tall one
say(c.step({ x = 2558, y = 1311 }, { x = 2561, y = 1311 }))       -- and back
c.set_boxes({ { x = 0, y = 480, w = 2560, h = 1440, mw = 0, mh = 0 }, { x = 2560, y = 0, w = 1080, h = 1920, mw = 290, mh = 520 } })
say(c.step({ x = 2561, y = 1200 }, { x = 2559, y = 1200 }))       -- a size unknown: halfway down to halfway down
')
    want=$'2561,609\n2562,1500\n-\n2562,1400\n2561,1311\n2558,1200\n2561,960'
    [[ $out == "$want" ]] || fail "the pointer between screens by real size: got"$'\n'"$out"$'\n'"want"$'\n'"$want"
    # With monitors.lua's gap between them (Hyprland can't cross it, so never shows the pointer at the old pixel row
    # first): the pointer pushed into the edge goes over it, onto the other screen at its height
    out=$(cd "$here" && lua -e '
hl, dots = {}, { setting = function() end, screen_gap = 64 }
local c = dofile(".config/caelestia/user/crossing.lua")
local function say(p) io.write(p and string.format("%.0f,%.0f", p.x, p.y) or "-", "\n") end
c.set_boxes({ { x = 0, y = 187, w = 2560, h = 1440, mw = 600, mh = 330 }, { x = 2624, y = 0, w = 1080, h = 1920, mw = 290, mh = 520 } })
say(c.step({ x = 2558.9999, y = 907 }, { x = 2550, y = 907 }))  -- right, 165 mm down the short one
say(c.step({ x = 2624.5, y = 880 }, { x = 2630, y = 880 }))      -- and back
say(c.step({ x = 2558.9999, y = 907 }, { x = 2558.9999, y = 900 })) -- sliding along the edge: stays
say(c.step({ x = 2624.5, y = 1850 }, { x = 2630, y = 1850 }))     -- 501 mm down the tall one, below the short one: held
say(c.step({ x = 2625, y = 1750 }, { x = 2625, y = 1850 }))       -- slid up along the edge, still below it: held
say(c.step({ x = 2625, y = 1000 }, { x = 2625, y = 1100 }))       -- slid on, no push, up where the short one is: over
say(c.step({ x = 2624, y = 1000 }, { x = 2625, y = 1050 }))       -- pushed on into the edge, up where the short one is: over
say(c.step({ x = 2558.9999, y = 1046 }, { x = 2558, y = 1046 }))  -- and straight back from where it landed: a push, over again
say(c.step({ x = 2625, y = 1000 }, { x = 2626, y = 1000 }))       -- ...and back again from there, as far as the pointer goes (2625)
')
    want=$'2626,883\n2558,904\n-\n2626,1850\n2626,1750\n2558,1046\n2558,1046\n2626,1000\n2558,1046'
    [[ $out == "$want" ]] || fail "the pointer over the gap between screens: got"$'\n'"$out"$'\n'"want"$'\n'"$want"
    # (a wider seam monitors.lua had to leave, said in screen_seam: gone over too)
    out=$(cd "$here" && lua -e '
hl, dots = {}, { setting = function() end, screen_gap = 64, screen_seam = 128 }
local c = dofile(".config/caelestia/user/crossing.lua")
c.set_boxes({ { x = 0, y = 0, w = 2560, h = 1440 }, { x = 2688, y = 0, w = 2560, h = 1440 } })
local function say(p) io.write(p and string.format("%.0f,%.0f", p.x, p.y) or "-", "\n") end
say(c.step({ x = 2558.9999, y = 700 }, { x = 2550, y = 700 }))  -- pushed into the edge: over
say(c.step({ x = 2690, y = 700 }, { x = 2550, y = 1400 }))      -- carried over by Hyprland itself, at another row: its height matched')
    [[ $out == $'2690,700\n2690,1400' ]] || fail "the pointer not over a 128 px seam, or its height not matched there: $out"
    # The gap itself (monitors.lua): each screen placed in the Settings app moved on by it past every screen edge before
    # it; none while a screen has no position of its own there
    gaps() { cd "$here" && HOME=$t lua -e '
local list = { { name = "DP-1", description = "MSI X", width = 2560, height = 1440, scale = 1, transform = 0 },
               { name = "HDMI-A-1", description = "Sam Y", width = 1920, height = 1080, scale = 1, transform = 0 } }
local v = { ["screens.MSI X.position"] = os.getenv("MSI") or "0x187", ["screens.Sam Y.position"] = os.getenv("SAM") or "2560x0",
            ["screens.Sam Y.transform"] = os.getenv("SAMT") or "3" }
-- (a third: LAP its position, LAPW and LAPH its size)
if os.getenv("LAP") then
    list[3] = { name = "eDP-1", description = "Lap Z", width = tonumber(os.getenv("LAPW")), height = tonumber(os.getenv("LAPH")), scale = 1, transform = 0 }
    v["screens.Lap Z.position"] = os.getenv("LAP")
    -- (LAPFIRST: Hyprland listing it first, as it often lists a laptop panel)
    if os.getenv("LAPFIRST") then table.insert(list, 1, table.remove(list)) end
end
hl = { config = function() end, on = function() end, get_monitors = function() return list end,
       monitor = function(r) if (r.output or ""):match("^desc:") then io.write(r.output, " ", r.position, "\n") end end,
       bind = function() end }
dots = { setting = function(k) return v[k] end,
         settings = function(p) local o = {} for k, x in pairs(v) do if k:sub(1, #p) == p then o[k] = x end end return o end }
dofile(".config/caelestia/user/monitors.lua")'; }
    [[ $(gaps) == $'desc:MSI X 0x187\ndesc:Sam Y 2624x0' ]] || fail "no gap between the screens: $(gaps)"
    # (the other one under it instead: the gap down, not across)
    [[ $(SAM=none gaps) == $'desc:MSI X 0x187\ndesc:Sam Y auto' ]] || fail "a gap with a screen not placed: $(SAM=none gaps)"
    [[ $(SAM=0x1627 gaps) == $'desc:MSI X 0x187\ndesc:Sam Y 0x1691' ]] || fail "a screen below: $(SAM=0x1627 gaps)"
    # Three: one beside the big one, one under it: each one gap from the big one, not two (the side one's edge counted
    # for the one under it, which crossing.lua then couldn't reach)
    out=$(MSI=0x0 SAM=2560x0 SAMT=0 LAP=320x1440 LAPW=1920 LAPH=1200 gaps)
    [[ $out == $'desc:MSI X 0x0\ndesc:Sam Y 2624x0\ndesc:Lap Z 320x1504' ]] || fail "three screens: not one gap each: $out"
    # (a step: each on from the one it touches, so the last two aren't left touching with no gap)
    # (a laptop centred under both, whatever order Hyprland lists them in: the two above apart too, not left touching)
    for first in "" 1; do
        out=$(MSI=0x0 SAM=2560x0 SAMT=0 LAP=1600x1440 LAPW=1920 LAPH=1200 LAPFIRST=$first gaps | sort)
        [[ $out == $'desc:Lap Z 1600x1504\ndesc:MSI X 0x0\ndesc:Sam Y 2624x0' ]] || fail "a laptop under two screens (listed ${first:+first}${first:-last}): $out"
    done
    # Any number: layout "<name>:<W>x<H>@<X>,<Y>"... gives each one's place and, last, the widest seam left (seam N)
    layout() { cd "$here" && HOME=$t lua - "$@" <<'L'
local list, v = {}, {}
for _, a in ipairs(arg) do
    local n, w, h, x, y = a:match("^(%w+):(%d+)x(%d+)@(%d+),(%d+)$")
    list[#list + 1] = { name = n, description = "D " .. n, width = tonumber(w), height = tonumber(h), scale = 1, transform = 0 }
    v["screens.D " .. n .. ".position"] = x .. "x" .. y
end
local out = {}
hl = { config = function() end, on = function() end, get_monitors = function() return list end, bind = function() end,
       monitor = function(r) if (r.output or ""):match("^desc:") and r.position then out[#out + 1] = r.output:sub(8) .. " " .. r.position end end }
dots = { setting = function(k) return v[k] end,
         settings = function(p) local o = {} for k, x in pairs(v) do if k:sub(1, #p) == p then o[k] = x end end return o end }
dofile(".config/caelestia/user/monitors.lua")
table.sort(out)
io.write(table.concat(out, " "), " seam ", dots.screen_seam, "\n")
L
    }
    # (two meeting at a corner only: not slid over each other)
    out=$(layout T:1000x1000@1000,0 L:1000x1000@0,1000 A:1000x1000@1000,1000 B:1000x1000@2000,2000)
    [[ $out == "A 1064x1064 B 2128x2000 L 0x1000 T 1064x0 seam 64" ]] || fail "screens meeting at a corner overlapped: $out"
    # (a wide one over two, both beside a tall one: one seam can't be one gap, and the widest is said, for crossing.lua)
    out=$(layout U:3840x1080@0,0 L:1920x1080@0,1080 R:1920x1080@1920,1080 P:1080x1920@3840,0)
    [[ $out == *" seam 128" ]] || fail "the widest seam not said: $out"
    # (a step: the big one, the upright one beside it, a third beside that one below the big one's bottom: each on from
    # the one it touches, so the last two aren't left touching with no gap)
    out=$(MSI=0x0 SAM=2560x0 SAMT=1 LAP=3640x1440 LAPW=1920 LAPH=1080 gaps | sed 's/^desc:[^ ]* [^ ]* //')
    [[ $out == $'0x0\n2624x0\n3768x1440' ]] || fail "a step of screens: not one gap at each seam: $out"
else
    skipped "no lua: the pointer's crossing not checked"
fi
if command -v node >/dev/null; then
    qml=$here/.local/share/caelestia-overlay/AgrosDisplay.qml
    fns=$(for f in snap normal; do sed -n "/^    function $f(/,/^    }$/p" "$qml"; done |
        sed -E '/^    function /{s/: (var|int|real)([,)])/\2/g; s/\): var \{$/) {/}')
    [[ -n $fns ]] || fail "the Settings app's screen snapping not found"
    out=$(node -e "$fns
const arrangeSnap = snap, arrangeNormal = normal;
const big = { x: 0, y: 0, w: 2560, h: 1440 }, small = { x: 2560, y: 0, w: 1920, h: 1080 };
const show = p => p.x + ',' + p.y;
console.log(show(arrangeSnap([big, small], 1, 2600, 30)));    // near its right side: lined up with the top
console.log(show(arrangeSnap([big, small], 1, -1900, 200)));  // to the left
console.log(show(arrangeSnap([big, small], 1, 300, 1400)));   // below
console.log(show(arrangeSnap([big, small], 1, 1000, 500)));   // dropped on top of it: out by the nearest side (below)
console.log(show(arrangeSnap([big, small], 1, 2560, 1300)));  // too low to touch: up to share a quarter
console.log(arrangeNormal([big, { ...small, x: -1920, y: 180 }]).map(show).join(' '));")
    want=$'2560,0\n-1920,180\n320,1440\n1000,1440\n2560,1170\n1920,0 0,180'
    [[ $out == "$want" ]] || fail "the Settings app's screen snapping: got"$'\n'"$out"$'\n'"want"$'\n'"$want"
else
    skipped "no node: the Settings app's screen snapping not checked"
fi
echo "ok screen-arrange"
