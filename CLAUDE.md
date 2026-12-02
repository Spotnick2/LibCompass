# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

LibCompass-1.0 is the **compass ring for World of Warcraft: Forever 1.60.1** (Interface `16001`)
addons, written in **Lua 5.1**, as an **embedded LibStub library**. Single owner (Spotnick). It
is NodeRadar's `Compass.lua` (its drawing and pointing half) extracted, as planned in NodeRadar
#143 (reviewed with Codex to consensus, 2026-11-14). GlassPearls carried a hand port; PetStable
needs it for its tamer helper (PetStable#53).

Players never install it: each addon embeds a copy under `Libs\LibCompass-1.0\` through
`.pkgmeta` externals, and LibStub runs the newest copy loaded.

**Status (2026-12-02): r1 and r2 tagged.** NodeRadar's pilot pins r1. r2 (MINOR 2: a `label` in
the lens and a per-target `arrive`, #2) is for GlassPearls (#172), and was tagged on the owner's
word before its in-game check, which GlassPearls' adoption makes. The repo is
`Spotnick2/LibCompass`, **public** (the packager clones externals anonymously). MIT. Consumers:
NodeRadar (the pilot, #143), then GlassPearls and PetStable in their own releases. The README is
the contract; the issue (NodeRadar #143) is the design.

## Layout

- **No TOC.** Entry point `LibCompass-1.0.xml`: `LibStub\LibStub.lua`, then `LibCompass.lua`.
- **`LibCompass.lua`**: the one runtime file. `MAJOR, MINOR = "LibCompass-1.0", N`.
- **`Media\`**: the six textures (`Compass{Shadow,Lens,Rim,Arc,Arrow,Pill}.tga`), uncompressed
  32-bit TGA. **`Tools\make_media.py`** generates them (moved from NodeRadar's
  `Tools/make_media.py` with them, byte for byte): never hand-edit the outputs, change the
  generator and run `python Tools/make_media.py`, then check `git diff Media`.
- **`Tools\deploy.ps1`**: copies this checkout into `AddOns\<Addon>\Libs\LibCompass-1.0`
  (preflight: the XML, every file it loads, LICENSE, the six textures; stale files removed;
  prints the commit). Consumers call it from their own deploy.
- **`tests\`**: see Testing. No probe yet: the facts it draws on were measured by NodeRadar
  (its `docs/FOREVER-PROBE.md`, "The compass, first round", 70450).

## The contract (read before changing anything)

Within `LibCompass-1.0` **the API only grows**: never remove, rename or change the meaning of a
function, option, default, public table, table key or texture file name. A breaking change is
`LibCompass-2.0`.

- **`LibCompass:New(opts)`** (colon; a dot call errors) returns a per-addon **instance**. Options
  are checked (unknown key, wrong type, unknown size, malformed style: an error). The instance
  keeps its own copy in `inst.opts`.
- Instance methods, **dot-called**: `Show(target)`, `Hide()`, `IsShown()`, `Target()`,
  `SetSize(size)`, `SetStyle(style)`, `SetLocked(locked)`, `ResetPosition()`.
- The target, the states and the per-frame order (position and facing, instance, policy, spot,
  arrival, near band, draw) are the README's. `Show` evaluates once before returning.
- Public tables, filled in place: `lib.SIZES`, `lib.PILL`, `lib.TEXTURES`, `lib.DEFAULTS`,
  `lib.OPTIONS`, `lib.METHODS`, `lib.INPUT_EVENTS`; the geometry numbers `lib.DISC`, `ICON`,
  `ARROW`, `ORBIT`, `REACH`, `PILL_TOP`, `FOOT`.
- **The media path** `Interface\AddOns\<host>\Libs\LibCompass-1.0\Media\` (`lib.MEDIA`, set after
  the version guard from the XML's `...`, read at call time).
- `inst._test` (the widgets and the `dragging`, `frame`, `place` seams) is **test-only, not the
  contract**. NodeRadar's tests and probes read it through its adapter.

## Upgrade rules (several addons ship copies; the newest one wins, and it may not be yours)

These follow `C:\Projects\WoW\References\Docs\EMBEDDED-LIBRARIES.md` §5. Treat it as fact.

- **Dispatch at call time.** Every script (the root's OnUpdate, the disc's OnEnter/OnLeave, the
  grip's OnDragStart/OnDragStop/OnHide/OnMouseDown), the shared input frame's OnEvent, every
  instance method and every `_test` seam is `function(...) return lib.impl.X(inst, ...) end`.
  Never capture an implementation function in anything that outlives the load.
- **One shared input frame** (`lib.inputFrame`), created once, each event registered once
  (`lib.events`); it walks `lib.instances`. Never recreated or registered again.
- **Reuse tables in place.** `lib.impl`, `lib.instances`, `lib.events`, `lib.eventFailures`,
  `lib.inputFrame` and every public table keep their identity.
- **Narrow migration** (`I.Migrate`): fills missing option keys (`== nil`) and missing methods
  on older instances, and **never touches a frame** (no repaint, no rebuild). A changed builder
  doesn't retrofit rings already built (the README says so).
- **Completion marker:** `lib.ready = MINOR` on the **last line**; `New` fails loudly when it
  isn't the active MINOR.

## Releasing

As LibGlass: raise `MINOR` for every behaviour change in the same PR, tag the merge commit
`r<MINOR>`, never move a tag. Consumers pin `tag: rN`, bump only in a release they make anyway,
and repeat this repo's non-dot ignores under `Libs/LibCompass-1.0/`. Before tagging: the pilot's
tests against this checkout and its in-game check against that exact commit (`commit:` pin in
the pilot's PR; **never tag a consumer with a `commit:` pin**, guide §3). After tagging: freeze
the release, whole, as `tests/fixtures/LibCompass-rN/` (its XML and every file it loads, `git show
rN:<file>`), append N to `RELEASES` in `tests/harness.lua` (`tests/test_upgrade.lua` loads each with
the current copy in both orders, and fails any change to the files while MINOR still names the newest
release), and publish a GitHub Release with hand-written notes
(`gh release create rN --verify-tag ...`). The releases are the changelog: no CHANGELOG file.

## Testing

Plain Lua 5.1 on WowTestKit (`C:\Projects\WoW\WowTestKit`; its README is the reference) at the
commit and build `tests\kit.pin` names (LibShowcase's pin when this repo was made). `tests\run.ps1`
puts that commit in `%LOCALAPPDATA%\WowTestKit\<sha>` and hands off to the kit's runner (`luac -p`
on the XML's files and the tests, then every `tests\test_*.lua`). `tests\kit.lua`, `kit.ps1` and
`fetch_kit.sh` are the kit's bootstrap copies: never edit them here. A kit need is an issue on the
kit, worked around in `tests\wow_stubs.lua` with a `-- WowTestKit #N:` comment meanwhile. CI
(`.github/workflows/check.yml`) runs `luac -p` and the tests on Linux.

- `tests\wow_stubs.lua`: the player (`WoW.pos`, `WoW.facing`, secrets and errors), Alt, the move
  model (`WoW.dropAt`), GameTooltip with `SetItemByID`, `SetRotation` / `SetTexCoord` /
  `RegisterForDrag` state, strict globals.
- `tests\harness.lua` loads the library **through the XML's order** with `(host, ns)`;
  `synthetic()` makes the newer copy for the upgrade test.
- `test_states` (the states, the three acceptance cases, the tooltip, the store, the grip, the
  style, New's checks), `test_upgrade` (a synthetic newer copy over a ring mid-drag and a hidden
  one; equal and older copies; a copy that throws; every frozen release in both orders, the newest
  byte for byte), `test_isolation` (three rings at once),
  `test_media` (the manifest: six TGAs, their format, the deploy list, the generator), `test_methods`
  (`Kit.checkMethods`), `test_parity`.
- **Behaviour parity:** `tests/test_parity.lua` runs NodeRadar's original, frozen unchanged as
  `tests/fixtures/NodeRadar-Compass.lua` (NodeRadar main `e59c198`), and the library through the
  same scenarios, and compares every compass widget's state after each step, and every call on
  every compass widget in the EXACT scenarios. Its header lists the legitimate differences.
- **Mutation-test new tests** (`lua tests\mutate.lua [filter]`, after `run.ps1` has run once):
  every mutation must turn the suite red.

## Toolchain and commands

```powershell
& 'C:\Program Files (x86)\Lua\5.1\luac.exe' -p LibCompass.lua   # syntax check; silent on success
pwsh tests\run.ps1                                              # luac -p + every tests\test_*.lua
pwsh tests\run.ps1 -KitDev                                      # against ..\WowTestKit, not the pin
& 'C:\Program Files (x86)\Lua\5.1\lua.exe' tests\mutate.lua     # mutation run
python Tools\make_media.py                                      # regenerate Media\ (then git diff)
```

## References

- `C:\Projects\WoW\References\Docs\EMBEDDED-LIBRARIES.md`: the embedded-library guide.
- NodeRadar #143 (`gh issue view 143 -R Spotnick2/NodeRadar`): the design, and its review log.
- `C:\Projects\WoW\NodeRadar` (`docs/PLAN.md`, "The compass, experimental" and "The ring,
  refined"; `docs/FOREVER-PROBE.md`, "The compass, first round"): where the look and the bearing
  were decided and measured.
- `C:\Projects\WoW\References\Forever\api\forever-api-1.60.1.<build>.md`: the API dumps; use the
  newest.

## Conventions

- **Right-size for a single maintainer.** Simplest thing that works; no speculative config.
- **Measured beats reasoned.** A claim about the client is checked in game (a ForeverProbe
  module under `Tools\`, never shipped) and recorded with its build.
- Keep `_test` for test-only internals; don't promote internals to the contract.
- Consumers are separate repos; change them only on their own branches.
