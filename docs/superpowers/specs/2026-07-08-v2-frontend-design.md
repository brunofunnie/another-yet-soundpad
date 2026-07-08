# Soundboard v2 Frontend — Design

**Date:** 2026-07-08
**Status:** Approved
**Baseline:** v1 on `main` (62 tests green)

## Scope

Four user-facing changes: ember-glass dark theme, configurable grid columns, per-sound hover volume, and sound groups with floating grids. No audio-engine changes.

## Decisions (user-confirmed)

1. **Theme:** dark by default (forced), window transparency with glass blur, hot "ember" accent.
2. **Groups:** both assignment paths — context menu ("Move to Group ▸") AND drag tile-onto-tile (creates group) / tile-onto-pad (adds). Clicking a group pad opens a floating grid (popover) of its sounds.
3. **Trigger timing:** mouse triggers fire on RELEASE (prevents accidental fires while starting a drag). Global hotkeys remain instant.
4. **Volume:** slider appears only while the mouse hovers the tile; bottom edge, adjusts the existing `gain` field.
5. **Columns:** "Tiles per row" stepper in Settings, range 2–8, default 4.

## 1. Theme — "Ember glass"

- `.preferredColorScheme(.dark)` on the main scene content.
- Window: `NSVisualEffectView` (blendingMode `.behindWindow`, material `.underWindowBackground`, state `.active`) as root background via `NSViewRepresentable`; window made non-opaque with clear background (via a small `WindowAccessor` representable). Toolbar unified/transparent.
- Palette (new `Theme.swift`):
  - `Theme.emberGradient` = LinearGradient `#FF5F1F → #FF2D55` (topLeading→bottomTrailing)
  - `Theme.accent` = `#FF5F1F`; applied via `.tint` at the root.
  - Tile base: `.ultraThinMaterial` + `white.opacity(0.06)` fill, `white.opacity(0.10)` 1pt border, corner radius 14.
  - Playing tile: ember gradient fill + soft ember shadow (glow).
- Trim editor: waveform bars use ember for the selected region; handles + playhead ember.

## 2. Grid columns

- `@AppStorage("tilesPerRow") Int = 4`, clamped 2–8.
- `SoundGridView` uses `Array(repeating: GridItem(.flexible(), spacing: 12), count: tilesPerRow)`.
- Settings → new "Appearance" section: Stepper "Tiles per row: N".
- The group popover grid uses `min(tilesPerRow, 3)` columns.

## 3. Per-sound volume (hover slider)

- `SoundTileView` is restructured: the tile is no longer a `Button`; play fires from `.onTapGesture` on the tile content (fires on mouse-release — satisfies decision 3).
- `.onHover` toggles `isHovering`; while hovering, a compact `Slider(value: 0...2)` fades in along the tile's bottom (ember tint). Releasing the slider persists via `SoundStore.update` (single write, not per-tick).
- The slider region must not trigger play (it sits above the tap gesture's content shape).
- Trim editor's existing Volume slider reads/writes the same `gain` — no divergence.

## 4. Groups

### Model & persistence

```swift
struct SoundGroup: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var soundIDs: [UUID]
}
```

- `library.json` becomes `{ "sounds": [Sound], "groups": [SoundGroup] }` (new `Library` codable).
- **Migration:** on decode failure of `Library`, try decoding legacy `[Sound]`; on success, wrap with empty groups and save v2 format. Corrupt-file quarantine behavior unchanged.
- `SoundStore` additions:
  - `@Published private(set) var groups: [SoundGroup]`
  - `createGroup(name: String, soundIDs: [UUID]) throws -> SoundGroup`
  - `renameGroup(_ id: UUID, to: String) throws`
  - `deleteGroup(_ id: UUID) throws` (sounds return to main grid; sounds NOT deleted)
  - `move(_ soundID: UUID, toGroup: UUID?) throws` (nil = ungrouped; removes from any other group; a sound belongs to at most one group)
  - `group(containing soundID: UUID) -> SoundGroup?`
  - `var ungroupedSounds: [Sound]`
  - Deleting a sound also removes its id from any group.
  - All mutations transactional (same publish-after-save pattern).

### UI

- `SoundGridView` renders group pads first, then ungrouped sound tiles.
- `GroupPadView`: glass tile, `square.stack.3d.up.fill` icon, name, count badge. Click (release) sets `openGroup = group` → `.popover(item:)` anchored to the pad shows `GroupPopoverView`: LazyVGrid of member `SoundTileView`s (same behavior: play, hover volume, context menu + extra "Remove from Group"). Context menu on pad: Rename…, Delete Group.
- **Drag & drop:** tiles export their sound id via `.draggable(SoundIDTransfer)` (Transferable wrapping UUID string). Drop targets: another sound tile (→ `createGroup` with both ids, name "Group N") and a group pad (→ `move(id, toGroup:)`). The existing file-drop import on the grid background must keep working (URL drops vs sound-id drops are distinct payload types).
- Context menu on sound tiles gains "Move to Group ▸" submenu: each existing group + "New Group…" (alert with name field) + "Remove from Group" when grouped.

## 5. Error handling

- Store mutations throw → callers toast via existing `showToast`.
- Migration failure falls back to quarantine-and-empty (existing behavior).

## 6. Testing

- Unit: Library v1→v2 migration (legacy array file loads, groups empty, file rewritten as v2); group CRUD (create/rename/delete/move semantics incl. at-most-one-group invariant and delete-sound-cleans-group); ungroupedSounds.
- Existing 62 tests stay green (grid/tile changes are view-only; store changes additive).
- Manual: theme rendering, hover slider, drag-to-group, popover behavior, columns stepper.

## Out of scope

- Group-level hotkeys, nested groups, sound reordering, light theme toggle.
