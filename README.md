# Mesh to Housing

Mesh to Housing takes a 3D model and works out how to rebuild it inside a game's housing system, where you only get a limited number of objects and the editor won't let you place them exactly where you want.

There are two main parts to it, and neither depends on a particular game.

The first is **sparsification**. You have a detailed model and a small budget of points, and you want the points that keep the shape and its important details recognizable.

The second is **fitting**. Instead of points, you have huge libraries of real in-game items, of any shape and size. The question is which ones to use and how to place, turn and scale each one so that together they look like the model.

Then each game needs its own groundwork. You have to know what every item actually looks like in that game: its size, where its pivot is, how it can be rotated and scaled. And you need a way to get each item into the position the plan asks for, using only what the game's editor and addon API allow. That second part turns out to be a project of its own in every game.

---

## Overview

```text
3D model
   │
   ▼
Mesh preparation
   │
   ├── Sparsification ──► sparse guide points
   │
   └── Fitting ─────────► item placement plan
   │
   ▼
Per-game layer
   │
   ├── item geometry
   └── placement in game (ESO, WoW, ...)
   │
   ▼
In-game build
```

The geometry side is kept separate from the game-specific side, so a new game only needs its own layer.

---

## Where it stands

### Sparsification prototype

The idea was first tried end to end in **The Elder Scrolls Online**. A model was turned into points, important features were picked out with some help from computer vision and then by hand, the rest was thinned out, and the result was brought into the game as a guide to build from.

#### Face

| Source mesh | CV-assisted feature selection | Sparse guide |
| --- | --- | --- |
| ![](assets/prototype/face_mesh_full.png) | ![](assets/prototype/face_mesh_CV.png) | ![](assets/prototype/face_mesh_sparse.png) |

| In-game guide | Reconstruction in progress | Finished build |
| --- | --- | --- |
| ![](assets/prototype/face_mesh_ESO.png) | ![](assets/prototype/face_mesh_eso_progress.png) | ![](assets/prototype/face_mesh_eso_final.png) |

#### Dragon

Same workflow, different shape.

| Sparse guide | Guide transferred in-game | Finished build |
| --- | --- | --- |
| ![](assets/prototype/dragon_mesh.png) | ![](assets/prototype/dragon_start.png) | ![](assets/prototype/dragon_full.png) |

Those experiments ran in notebooks that aren't part of this repository. The library now has proper versions of the geometric sampling methods. The computer-vision feature detection hasn't been brought over yet.

### Fitting

Fitting fills a model with in-game items, using their real shapes, and picks a position, rotation and scale for each. A fit is described as a pipeline in YAML.

It's still early, and the results are rough. Here's where the dinosaur is at:

| Target mesh | Current fit |
| --- | --- |
| <img src="assets/fitting/dinosaur_target.png" width="320"> | <img src="assets/fitting/dinosaur_fit.png" width="320"> |

### World of Warcraft

[Mouse Housing Tools](integrations/wow/MouseHousingTools) is the WoW addon. It builds shapes and saved models from copies of a decor item: you click each copy, and the addon moves, turns and resizes it into place using the housing editor's own controls.

---

## The problem

### Sparsification

Ordinary downsampling keeps the overall shape but tends to lose the small things that make a model recognizable, like the eyes on a face or the claws on a dragon.

So with a fixed number of points, you're juggling a few things at once: covering the whole surface, keeping the important details, and respecting points someone picked by hand.

If some points are chosen first, by hand or by feature detection, the rest should be picked around them. Thinning the model on its own and adding the important points on top afterwards wastes part of the budget.

### Fitting

Items aren't points. Each one has a fixed shape, can only be scaled up or down so much, can only be turned in certain ways, and counts against the house's object limit.

A good fit covers the model's surface and silhouette, doesn't stick out past it, doesn't waste items on overlap, and gets there with a sensible number of items and in a reasonable time.

---

## Methods

Everything is compared at the same budget, whether that's points or items.

### Sparsification

Uniform sampling, farthest-point sampling and mesh simplification are the baselines. They only look at geometry.

On top of that, important points get fixed first, and the remaining budget is spread over the rest of the model around them. Those points can come from manual picks, from geometric saliency, from computer-vision landmark detection, or later from learned models if that turns out to help.

### Fitting

A fit is built up in stages, and each stage mixes a few kinds of steps. Some steps add items, picking the best of a pool of candidate placements. Others go back over what's already there: they take an item out and put back whatever helps most, or try small shifts, turns and swaps for other items and keep the ones that improve the fit. So placing an item early doesn't lock it in.

Candidates come from a few places: random spots across the model, spots aimed at whatever is still uncovered, and whole chains of items laid along the surface or through the middle of thin parts like legs and tails. With big candidate pools, a cheaper score narrows them down first, and only the best few get the full score.

---

## Getting it into a game

Out of the core pipeline comes either a set of guide points or a plan of item placements. Neither is tied to a game. Getting them into one takes two things.

### Item geometry

For every item a build uses, you need to know how it really behaves in that game: its size at normal scale, where its pivot is, which way it faces, and which rotations and scales the editor allows. Some of this can be pulled from the game's files, and some has to be measured in game.

### Placement

Housing editors rarely let an addon put an item at exact coordinates, so each game needs its own way around that.

In **World of Warcraft**, an addon can copy a placed item and trigger the editor's move, rotate and resize actions, but it can't select an item or set a position directly. So the addon times each movement precisely, corrects for each item's pivot, and has the player click each copy as it goes.

### Showing guides

Guide points can be shown as markers if the game's addon API supports drawing in 3D. If it doesn't, ordinary in-game objects can stand in for the points, with different objects or colors marking the important ones.

The first games are **The Elder Scrolls Online** and **World of Warcraft**. Others can be added as separate adapters without touching the core.

---

## Evaluation

Methods are compared at the same budgets by how well the result matches the original shape and silhouette, whether the important details survive, and what it costs in items and fitting time.

