# Mouse Housing Tools

Mouse Housing Tools applies mesh-to-housing to World of Warcraft's housing
system. The housing API can't place an item at a chosen position and
rotation. So the addon first works out how to get an item into an exact pose
using only what the editor allows. On top of that it builds shapes and
3D models that mesh-to-housing represents as a set of decor items.

The main window has three tabs:

- **Shapes:** stairs, arches, circles, domes and spheres, grids, cones and
  trees, built from copies of any decor item. The preview shows the shape next
  to a room for scale, with the item count and about how long the build takes.
- **Move:** moves placed items by the same distance, one after another.
- **3D Sculpt:** builds a saved model from the decor item it was made for.

Models come from the library, which holds a few fitted models. Import codes,
pasted into the 3D Sculpt tab, will bring models from the web platform.
Users see "Coming soon" for now; dev mode shows the import field.

## Around the builds

- **Settings page.** The game's settings can't open inside the housing editor,
  so the window has its own page behind the gear button (or `/mht settings`).
  It holds the dye choice, the housing bar button, the tutorial switch and the
  key bindings. Options > AddOns only links to it.
- **Key bindings.** Open the window, Prepare/Continue/Build, Move item, Stop
  move, Capture, Copy hovered item, and Copy and place hovered item. They get
  their own section in the game's Key Bindings, and no keys are set by default.
- **Copies from storage.** Every copy comes from storage, and the dye choice
  decides which ones count: the same color as the source, undyed, or any
  color. The 3D Sculpt tab shows how many of the needed copies are in storage
  and how much of the decor budget the build uses. Preparing stops early if there aren't
  enough copies or budget.
- **Hover copy.** The two copy bindings copy the item under the cursor, or copy
  it and place it right there, without starting a build.
- **Tutorial and warnings.** A small mouse gives tips the first time through a
  build or a move, and warns when something stops the work. The tips can be
  turned off; the warnings always show.
- **Camera watch.** Moves follow the camera, so a camera drag, zoom, walking or
  an editor key while an item moves or a pile is made would spoil the result.
  The addon notices these and stops: a build pauses so it can be resumed, and
  making a pile, a move or a capture ends. It only listens, so the user's
  keys keep working.
- **Housing bar button.** An optional mouse button on Blizzard's housing bar,
  next to the exit button. It follows the bar into the editor.
- **Preview detail.** Big or slow shapes are drawn with less detail. The user
  can pick the level for a shape, and that choice holds.

Commands: `/mht` opens or closes the window, `/mht prepare` does what the main
footer button does, `/mht settings` opens the settings page, `/mht tips`
restarts the tutorial,
`/mht resetwindow` resets the window and shape settings and ends any build,
and `/mht help` lists them all.

## Folders

| Folder | What it holds | WoW-specific? |
|---|---|---|
| `Geometry/` | The plan definition (`Plan.lua`: which items go where, relative to the source item), orientations as rotation matrices (`Rotation.lua`), and which edges the preview can see (`HiddenLines.lua`) | No |
| `Shapes/` | Presets that produce plans. Each shape file (stairs, arch, circle, dome, grid, cone, tree) registers itself with `Layout.lua`, which turns any shape's settings into a plan | No |
| `ModelLibrary/` | Saved models for the 3D tabs. `ModelCatalog.lua` holds them as copy strings, `CopyString.lua` reads and checks those strings, and `ModelLibrary.lua` turns a model into a plan | No |
| `Items/` | What we know about decor items: logged and calibrated pivots, ring directions and sizes. `ItemProfiles.lua` defines a profile's fields and reads them; `ItemCatalog.lua` holds the logged profiles, and `BuildingBlocks.lua` the calibrated building pieces. `RotationAxes.lua` has the default ring directions, and `ResizeModes.lua` says which point of an item stays put when it's resized (floor, wall, ceiling and so on) | Yes |
| `Placement/` | How WoW gets an item to its place: editor calls (`Housing.lua`), turning a plan item into editor moves (`Maneuver.lua`), timed key holds (`Motion.lua`), and the build session (`Placement.lua`) with its two steps, making the pile (`Preparation.lua`) and moving copies (`Assembly.lua`). The Move tab's work is in `Mover.lua`. `KeyCapture.lua` and `MovementCapture.lua` record the user's own move keys, for the Move tab and the dev tools. `HoverCopy.lua` runs the copy bindings, and `CameraWatch.lua` notices camera and key use during a move | Yes |
| `Dev/` | Calibration and test logic, including test figures in `Dev/Figures/`. `Dev/ItemProfiles.lua` lays saved calibration over the catalog in dev mode. Release builds leave this folder out | Yes |
| `UI/` | Everything drawn on screen. Building blocks: `Theme.lua` (the look: colors, fonts, skins, icons, logo), `UI.lua` (widgets), `Preview.lua` with the room sizes it can show (`Rooms.lua`). The main window: `Window.lua`, its settings column `SettingsPanel.lua`, `Footer.lua`, and the settings page `OptionsPage.lua` (`AddonSettings.lua` is the Options > AddOns link to it). `Tutorial.lua` decides when the mouse speaks and `Guide.lua` draws it; `CursorMarker.lua` is the cross that shows where the cursor has to stay. `UI/Tabs/` holds each tab's settings: Shapes, Move, 3D Sketch and 3D Sculpt, with the shared `ModelPicker.lua`. `UI/Editor/` holds what goes into Blizzard's housing editor: `EditorControls.lua` brings the window into the editor and adds the housing bar button, and `EditorChrome.lua` adjusts the editor's own UI. Dev tools open in their own window (`UI/Dev/DeveloperWindow.lua`) | Yes |

The top-level files are the setup: `Init.lua` (loads last, sets `MHT.DEV_MODE`,
and registers the commands and events), `Preferences.lua` (saved user
choices), `Bindings.lua` and `Bindings.xml` (key bindings) and `Util.lua`.

## Dev mode and release builds

`MHT.DEV_MODE` in `Init.lua` is false, and a `--@debug@` block turns it on when
the addon runs from source. Release builds comment that block out, so dev mode
stays off unless someone changes the line by hand. Dev mode shows unfinished
parts, such as the 3D Sketch tab and the import field.

Release builds also leave out `Dev/` and `UI/Dev/` (see `.pkgmeta` and the
`#@do-not-package@` lines in the TOC). The window works without them, and the
Developer tools button only shows when dev mode is on and those files are there.

## What the housing editor allows

The editor has no call that puts an item at given coordinates. It can't put
a new item anywhere on its own either. What an addon can do:

- **Copy a placed item.** While the cursor hovers a placed item, the addon
  can start placing another copy. The new item comes from storage
  and lands wherever the cursor points.
- **Move the selected item.** In Advanced mode, the addon can trigger the
  editor's move, rotate and resize actions, the same ones its key bindings
  trigger. They only act on the selected item, and only the user can select
  an item, by clicking it.

**Movement is timed, not measured.** The addon can't move an item by a set
amount. It can only start continuous movement and stop it after a set time. The
editor moves at fixed speeds:
- move: about 1 unit per second
- turn: about 45° per second
- resize: about 20% per second

Holding Shift makes them faster: move 5×, resize 2.5×, turn 2×. Time held
with Shift counts for more, in the addon's moves and in Capture alike.

`Motion.lua` holds each action for distance ÷ speed.

## How a build works

Because of those limits, every shape or model is built in two steps:

1. **Make a pile.** The addon places copies of the source item, all in the
   same spot.
2. **Move each copy.** The addon switches to Advanced mode. The user clicks a
   copy, and the addon moves, turns and resizes it into its place in the plan,
   then saves it. The user clicks the next copy, and so on.

Every copy starts from the same known spot, so each target can be reached as
a fixed move from the pile.

### Making the pile

The user hovers the source and keeps the cursor still. A copy lands wherever
the cursor points, so if the cursor leaves that spot, copying waits until it's
back and still again. What happens next depends on the item:

- **The cursor stays on the source.** After a copy is placed, the cursor
  still hovers the source item. The addon keeps copying and placing, with no
  clicks, and every copy lands in the same spot.
- **The cursor ends up on the new copy.** The next copy would land on top of
  this one, not in the same spot. So the addon switches to Advanced mode, the
  user clicks the new copy, and the addon moves it aside by a fixed step. If the
  copy still covers the cursor, the user clicks it again and it moves another
  step. Once it's clear, the addon switches back and places the next copy. If
  the cursor hasn't moved, that copy lands in the original spot again, and one
  move by the same total distance puts it exactly onto the first copy. The pile
  forms beside the source.

A pile from an earlier build can be used again: with **Use existing pile**,
the build skips this step and starts moving copies.

### Moving copies

An Advanced-mode edit only applies to the selected item, and switching modes
or changing the selection cancels it if it isn't finished. So the user clicks
each copy once, after the mode switch, and the addon finishes it before the
user clicks the next.

A build can pause after the current item. If something interrupts an item, the
build pauses and keeps its progress. The user can then resume that item or
skip it. Progress is saved, so a build also carries on after `/reload`.

## Moving items by a set distance

The Move tab shifts items that are already placed. It moves the selected item
the way a build moves a copy: it holds the editor's move keys for
distance ÷ speed, then saves.

- **Capture** takes the distance from one move the user makes with their
  move keys. Mouse drags aren't counted.
- **Move on select** moves each item the user clicks. As with the pile, only
  a real click counts, and an item that was just moved doesn't move again
  until another one is clicked.

## The pipeline

```
shape settings ──> plan (list of items: position, rotation, scale)
                     │   Shapes/, Geometry/
                     ▼
source item ──> item data (pivots, ring directions, size)
                     │   Items/
                     ▼
                     Preparation: the pile of copies
                     │   Placement/
                     ▼
for each plan item:  Maneuver: editor commands (move, resize, turn X/Y/Z)
                     Motion: hold actions for the right times
                     Assembly: click, move, save, next
                         Placement/
```

## Why rotation is hard here

A plan gives each item's rotation as a matrix, relative to a freshly placed
copy. Turning a real item into that orientation isn't simple:

- **The rotation axes are attached to the item.** The editor turns one ring
  at a time (X, then Y, then Z). Each turn also turns the other two axes with
  the item. So the matrix has to be broken down into three angles that,
  applied in this order, give the same orientation.
- **For some items the axes don't meet in one point.** They are still
  perpendicular to each other, but each ring turns around its own pivot, and resizing has its own
  pivot too. So every turn also moves the item, and turning alone can carry an
  item away from where it was. `Maneuver.lua` works out that drift and adds
  the opposite shift to the move, so the item ends up where the plan says.
- **None of this is in the API.** The game reports neither the pivots nor the
  item's pose after an edit. Pivots, ring directions and sizes have to be
  found by experiments in game.

## Calibration (dev tools)

The dev tools measure items in game. Users never use them: each item is
calibrated once and its values are logged in `Items/ItemCatalog.lua`, so users
build without measuring anything. In dev mode, saved calibration replaces
logged values, so a new item can be tested before its values go into the
catalog.

**Movement capture** turns hand movement into numbers. While the user aligns a copy
with the movement keys, it records which keys they hold and for how long. The
measured speeds then turn those times into units.

### Rotation pivots

This is the most important measurement. Each of the X, Y and Z rings is
measured on its own:

1. The addon places two copies on top of each other.
2. The addon turns one copy 180° on the ring being measured. It swings around
   the ring's pivot and ends up displaced by twice the pivot's offset from the
   item's center.
3. The user moves it back by hand until the two copies overlap again. The
   pivot is minus half of that movement.

The automatic test checks a pivot in reverse. It turns a copy 180°, moves it
back by the trial pivot, and the user checks by eye that the copies overlap.

### Rotation axes

The user clicks a placed copy, the addon turns it +90° on one ring, and the
user answers where its top surface went. That tells which item axis the ring
turns around and in which direction.

### Size

For simple, box-like items such as tiles and walls, the exact size is logged.
The addon places two copies, and the user moves one along an axis until its
face touches the other. That movement is the size on that axis. The test moves a copy by the full X, Y
and Z sizes, and the two should meet corner to corner.

### Resize pivot

Resizing doesn't scale an item around its center either. The resize pivot can
sit off-center, even outside the item itself.

It is measured much like the rotation pivots, and it needs the item's size
first:

1. The addon lifts a copy and shrinks it to 50%. The copy shifts toward the
   resize pivot as it shrinks.
2. The user moves the small copy by hand until it lines up with the full-size
   one on one side.
3. Comparing how far the user had to move it with the item's size gives the
   pivot.

## Tests (dev tools)

- **Corner test:** checks that the rotation math matches the game. The user
  places small marker items on the corners of a calibrated tile. The addon turns the
  tile with raw ring turns, works out where each corner should have gone, and
  moves each marker there. In game, the markers should sit on the turned
  tile's corners.
- **Figure tests:** full builds that use several rings at once, as an
  end-to-end check of a calibrated item. They live in `Dev/Figures/`:
  - Cube: 6 square tiles; each face needs at most one ring.
  - Sphere: 30 square tiles, a rhombicosidodecahedron with triangular and
    pentagonal openings.
  - Tilted circle: 5 tiles, 72° apart and tilted 30° outward, so each tile
    needs combined turns.

  They use the item's saved size, pivots and rotation axes, plus the resize
  pivot when the figure resizes tiles.
