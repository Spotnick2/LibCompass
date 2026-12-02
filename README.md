# LibCompass-1.0

A compass ring under the character that points at one target, for World of Warcraft: Forever
(Interface 16001) addons: the target's icon on a dark lens, a thin rim (tinted, or none), an
arrow outside the rim toward the target with a highlight arc beneath it, the distance in a
capsule below, an optional tooltip on hover (mouse motion only: clicks reach the world), and
Alt-drag to move it, clamped to the screen.

Extracted from NodeRadar's compass (NodeRadar #143; GlassPearls carried a hand port). The
library draws and points; your addon decides what to point at, and when.

Embedded with LibStub; players don't install it separately.

> **Status:** r1 built locally, not published or tagged yet.

## Embedding

`.pkgmeta`:

```yaml
externals:
  Libs/LibCompass-1.0:
    url: https://github.com/Spotnick2/LibCompass
    tag: r1

ignore:
  # CurseForge's packager doesn't apply an external's own ignore list.
  - Libs/LibCompass-1.0/tests
  - Libs/LibCompass-1.0/docs
  - Libs/LibCompass-1.0/Tools
  - Libs/LibCompass-1.0/AGENTS.md
  - Libs/LibCompass-1.0/CLAUDE.md
  - Libs/LibCompass-1.0/README.md
```

TOC, before your own files:

```
Libs\LibCompass-1.0\LibCompass-1.0.xml
```

**The embed path is part of the contract.** The six textures are read from
`Interface\AddOns\<your addon>\Libs\LibCompass-1.0\Media\` (the addon whose copy is the newest
loaded). A copy anywhere else draws blank textures, with no error. Don't use the folder for your
own art. The file names (`CompassShadow`, `CompassLens`, `CompassRim`, `CompassArc`,
`CompassArrow`, `CompassPill`, `.tga`) are fixed within 1.0. `Tools/make_media.py` generates them.

For a dev copy, `pwsh ..\LibCompass\Tools\deploy.ps1 -Addon <YourAddon>` copies this checkout's
shipped files into your addon's `Libs\LibCompass-1.0` and prints its commit.

## Usage

```lua
local compass = LibStub("LibCompass-1.0"):New({     -- colon call; a dot call errors
    size = "medium",                                  -- small | medium | large (44 / 52 / 60)
    style = { tint = { 0.80, 0.62, 0.38 } },          -- or { plain = true }: no rim, no arc
    home = { 0, -160 },                               -- the default offset from UIParent's centre
    position = { get = fn, set = fn },                -- your store for the offset (below)
    near = 15,                                        -- yards: hidden inside, unless target.keepNear; false = never
    arrive = nil,                                     -- yards: at or inside, onArrive fires once
    onArrive = function(target) end,
    policy = function(target, here) return true end, -- every frame: false hides
    tooltip = function(tooltip, target) end,          -- fills GameTooltip, returns true to show it
    report = function(text, kind) end,                -- a failure (below)
})
compass.Show(target); compass.Hide(); compass.IsShown(); compass.Target()
compass.SetSize(size); compass.SetStyle(style); compass.SetLocked(locked); compass.ResetPosition()
```

Every option is optional. The defaults are `size = "medium"`, a bronze tint, `home = { 0, -160 }`
and `near = 15`. Options are checked: an unknown key, a wrong type, an unknown size or a malformed
style errors at `New`. The instance keeps its own copy in `compass.opts`.

### The target

Your own table, read live every frame:

- `icon`: a file ID or a texture path.
- `label` (optional, **r2**): short text drawn in the lens in place of the icon (GlassPearls'
  route step, "3"), `GameFontNormalLarge`, centred. When `label` and `icon` are both set, the label
  wins. A non-string, an empty string or a secret: no label (the icon shows). On a copy older than
  r2 the label is ignored and the icon shows; require r2 (`select(2, LibStub:GetLibrary(...)) >= 2`)
  if a target has only a label.
- Its position, in `UnitPosition`'s axes: `north, west`, or
  `position = function(target, here) return north, west end`. The function may return nil (no
  spot in the player's domain), which hides the ring for now. A non-number or a secret hides it
  too.
- `instance` (optional): the 4th return of `UnitPosition`. When the player's differs, the ring
  hides. Leave it out for a target whose domain `position` chooses.
- `keepNear = true` (optional): not hidden inside `near`. NodeRadar sets it on a node above or
  below the player.
- `arrive` (optional, **r2**): yards for this target, or `false` for never, in place of the
  instance's `arrive` (GlassPearls: a book arrives at 10, a route never). `onArrive` stays the
  instance's. A secret, a non-number or a negative number: the instance's.

`here` is `{ north, west, instance, facing }`, read by the library this frame. It is valid only
during the call: the table is reused.

### States

- **`Show(target)`** sets or keeps the target and dresses the ring: the style, the size, the
  place (from your store, so a change to it takes effect at the next `Show`), and the icon or the
  label when the target table **or its `icon` or `label`** changed. An owned tooltip is refreshed only when the target
  **table** changed. Then it shows the frame and **runs one evaluation before returning**, so an
  ineligible target or a stale angle never draws for a frame. `onArrive` may fire from inside
  `Show`. Calling it again with the same table is cheap: it is the wake-up call.
- **Every frame**, in this order:
  1. the player's position and facing (unreadable or secret: hidden);
  2. the target's `instance`;
  3. `policy(target, here)` (false, or an error: hidden);
  4. the target's spot (`position` or `north, west`);
  5. **arrival**: at or inside the target's `arrive`, else the instance's, the target is cleared, the ring hidden, then
     `onArrive(target)` is called, once. Cleared first, so a `Show` from inside `onArrive` (the
     next target) is kept, and `Target()` is nil during the call;
  6. **the near band**: inside `near` and not `keepNear`, hidden;
  7. the arrow and the arc at bearing minus facing, the distance in whole yards.
- **Hidden by any of those but arrival**, the target is kept (`Target()` returns it), the frame is
  hidden and its OnUpdate stops. Only your next `Show` wakes it.
- **`Hide()`** clears the target and hides. **`IsShown()`** is the frame's shown flag.

**Near versus arrival:** arrival is checked first. An instance whose targets arrive sets
`near = false` (or a `near` smaller than any `arrive`), or a ring hides in the near band before it
arrives.

### Style, size, lock, position

- `SetStyle(style)` and `SetSize(size)` apply at once to the built ring, the current target's
  icon included. A size change re-clamps. Choosing the style stays in your addon.
- `SetLocked(true)`: no grip; a drag under way ends.
- Moving: hold Alt over the ring and drag it. A drag ends when Alt is let go, the lock is set,
  the ring hides, or the UI's scale or the display's size changes. The drop is clamped so the
  whole footprint stays on screen, then stored.
- **The store:** `position = { get = function() return x, y end, set = function(x, y) end }`,
  dot-called, an offset from UIParent's centre. `get` returning nil means home. Without the
  option, the instance keeps the offset in memory (lost at a reload). `ResetPosition()` ends a
  drag, calls `set(nil, nil)` and places it at home.

### The tooltip

With a `tooltip` option, the disc takes mouse motion (never clicks). On hover, and on `Show` of
a new target table while the ring owns the tooltip, the library calls
`GameTooltip:SetOwner(disc, "ANCHOR_TOP")`, then `tooltip(GameTooltip, target)` in a pcall. A
true return shows it; a falsy return or an error hides it (the error goes to `report`, kind
`"tooltip"`). Leaving hides only a tooltip this ring owns. Without the option, the disc takes no
mouse at all.

### Failures

`report(text, kind)`, if given, receives what the library caught: `"tooltip"`, `"policy"`,
`"position"` (a target's position function or your store threw), `"arrive"` (`onArrive` threw),
and `"events"` (an input event the client refused, reported at `New`). Without it they're
swallowed.

### Several rings

Each instance keeps its own target, settings, callbacks, widgets, drag state and distance cache.
Only the input frame (Alt, the UI scale, the display size) is shared. Two rings at their defaults
would overlap, so each consumer has its own home:

| Consumer | Home (offset from UIParent's centre) |
|---|---|
| NodeRadar | `{ 0, -160 }` |
| GlassPearls | `{ -110, -160 }` |
| PetStable | `{ 110, -160 }` |

The footprints stay apart at every size.

### The test handle (not part of the contract)

`compass._test` holds the widgets (`root, body, disc, arrow, arc, rim, lens, icon, shadow, pill,
text, hit, grip`, and `label` once a labelled target has shown) and three seams (`dragging()`, `frame()`, `place()`), for tests and developer
probes only. It may change in any release; never use it in shipped code.

## Upgrades

Several addons embed copies; LibStub runs the newest loaded. A newer copy dispatches every script
and method of rings an older copy built, fills only what's missing, and never touches a frame:
**a changed builder doesn't retrofit rings already built** (they keep their layout and textures
until a reload).

## License

MIT (`LICENSE`).
