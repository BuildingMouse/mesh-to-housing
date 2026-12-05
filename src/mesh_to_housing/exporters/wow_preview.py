"""Preview lines for WoW copy strings. They're worked out here, so the addon only has to draw them."""

from __future__ import annotations

import math
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Iterator

import numpy as np

from . import wow_integration

CATALOG = Path(__file__).resolve().parents[3] / "integrations/wow/MouseHousingTools/Items/ItemCatalog.lua"

# Box parts share these faces, as in the addon.
BOX_FACES = ((5, 1, 3, 7), (6, 2, 1, 5), (8, 6, 5, 7), (3, 1, 2, 4), (7, 3, 4, 8), (4, 2, 6, 8))

# Lengths in game units.
TINY = 1e-6
TOUCHING = 2e-3  # ends and lines this close count as the same
PROBE = 0.01  # how far around a line we look for the surface
SIGHT_SPACING = 0.1  # how often along a line we check whether it can be seen

PROBE_DIRECTIONS = 72
PARALLEL = 1e-3
CHUNK = 256

Segment = tuple[np.ndarray, np.ndarray]


@dataclass
class Solid:
    """One convex part of one placed item."""

    vertices: np.ndarray
    faces: list[tuple[int, ...]]
    normals: np.ndarray
    offsets: np.ndarray

    @classmethod
    def placed(cls, vertices, faces, center, turn, scale) -> Solid:
        points = (vertices * scale) @ np.asarray(turn, float).T + np.asarray(center, float)
        middle = points.mean(axis=0)
        normals = []
        for face in faces:
            corners = points[list(face)]
            normal = sum(np.cross(corners[i - 1] - corners[0], corners[i] - corners[0]) for i in range(2, len(face)))
            normal = normal / np.linalg.norm(normal)
            # Point every normal outward, whichever way the face is wound.
            normals.append(normal if normal @ (corners.mean(axis=0) - middle) > 0 else -normal)
        normals = np.array(normals)
        offsets = np.array([normal @ points[face[0]] for normal, face in zip(normals, faces)])
        return cls(points, list(faces), normals, offsets)

    @property
    def low(self) -> np.ndarray:
        return self.vertices.min(axis=0)

    @property
    def high(self) -> np.ndarray:
        return self.vertices.max(axis=0)

    def edges(self) -> set[tuple[int, int]]:
        pairs = set()
        for face in self.faces:
            for a, b in zip(face, face[1:] + face[:1]):
                pairs.add((min(a, b), max(a, b)))
        return pairs

    def holds(self, points: np.ndarray) -> np.ndarray:
        return np.all(points @ self.normals.T < self.offsets, axis=1)


def item_parts(item_id: int, catalog: Path = CATALOG) -> list[tuple[np.ndarray, list[tuple[int, ...]]]]:
    """An item's convex parts at 100%, read from the addon's catalog."""
    match = re.search(rf'^items\[{int(item_id)}\] = "([^"]+)"', catalog.read_text(), re.MULTILINE)
    if not match:
        raise KeyError(f"item {item_id} isn't in the addon's catalog")
    size, *fields = match[1].split("|")
    size = np.array([float(value) for value in size.split()])
    parts = []
    for field in fields:
        pieces = [[float(value) for value in piece.split()] for piece in field.split(";")]
        if len(pieces) == 1:
            low, high = pieces[0][:3], pieces[0][3:]
            vertices = [(x, y, z) for x in (low[0], high[0]) for y in (low[1], high[1]) for z in (low[2], high[2])]
            faces = BOX_FACES
        else:
            vertices, faces = np.reshape(pieces[0], (-1, 3)), pieces[1:]
        parts.append((np.array(vertices) * size, [tuple(int(i) - 1 for i in face) for face in faces]))
    return parts


def build_solids(build: wow_integration.Build, catalog: Path = CATALOG) -> list[Solid]:
    parts = item_parts(build.item_id, catalog)
    return [Solid.placed(vertices, faces, center, turn, scale)
            for center, turn, scale in zip(build.centers, build.rotations, build.scales)
            for vertices, faces in parts]


def preview_views(yaws: int = 32, pitches=(0.15, 0.5, 0.9, 1.4)) -> np.ndarray:
    """Directions toward the viewer at the angles the addon's preview can turn to."""
    return np.array([(-math.cos(pitch) * math.sin(yaw), -math.cos(pitch) * math.cos(yaw), math.sin(pitch))
                     for pitch in pitches for yaw in np.arange(yaws) * 2 * math.pi / yaws])


class Sightlines:
    """Which parts of lines on a build can be seen from outside it."""

    def __init__(self, solids: list[Solid], margin: float = PROBE):
        self.margin = margin
        faces = max(len(solid.normals) for solid in solids)
        self.normals = np.zeros((len(solids), faces, 3))
        # Solids with fewer faces are padded with faces that never block anything.
        self.offsets = np.ones((len(solids), faces))
        for i, solid in enumerate(solids):
            self.normals[i, :len(solid.normals)] = solid.normals
            self.offsets[i, :len(solid.offsets)] = solid.offsets

    def blocked(self, outside: np.ndarray, toward: np.ndarray) -> np.ndarray:
        """Whether looking out from each point runs into each solid."""
        with np.errstate(divide="ignore", invalid="ignore"):
            crossing = -outside / toward
        enters = np.where(toward < 0, crossing, -np.inf).max(axis=2)
        leaves = np.where(toward > 0, crossing, np.inf).min(axis=2)
        beside = ((toward == 0) & (outside >= 0)).any(axis=2)
        return (enters < leaves - TINY) & (leaves > self.margin) & ~beside

    def clear(self, points: np.ndarray, directions: np.ndarray) -> np.ndarray:
        """Which points can be seen from at least one of the directions."""
        seen = np.zeros(len(points), bool)
        outside = np.einsum("pj,sfj->psf", points, self.normals) - self.offsets
        for direction in directions:
            waiting = np.flatnonzero(~seen)
            if not len(waiting):
                break
            seen[waiting[~self.blocked(outside[waiting], self.normals @ direction).any(axis=1)]] = True
        return seen

    def visible(self, segments: list[Segment], directions: np.ndarray, spacing: float) -> list[Segment]:
        result = []
        for a, b in segments:
            count = max(1, math.ceil(np.linalg.norm(b - a) / spacing))
            middles = a + (np.arange(count) + 0.5)[:, None] / count * (b - a)
            seen = np.concatenate([self.clear(middles[i:i + CHUNK], directions) for i in range(0, count, CHUNK)])
            changes = np.flatnonzero(np.diff(np.concatenate([[0], seen.astype(int), [0]])))
            for start, end in zip(changes[::2], changes[1::2]):
                result.append((a + start / count * (b - a), a + end / count * (b - a)))
        return result


class Creases:
    """Finds where a build's outside surface bends."""

    def __init__(self, solids: list[Solid], angle: float = 30, shortest: float = 0.25):
        self.solids, self.angle, self.shortest = solids, angle, shortest
        self.lows = np.array([solid.low for solid in solids]) - 2 * PROBE
        self.highs = np.array([solid.high for solid in solids]) + 2 * PROBE
        turns = (np.arange(PROBE_DIRECTIONS) + 0.5) * 2 * math.pi / PROBE_DIRECTIONS
        self.circle = np.stack([np.cos(turns), np.sin(turns)], axis=1)

    def near(self, low, high) -> list[int]:
        low, high = np.minimum(low, high), np.maximum(low, high)
        return list(np.flatnonzero(np.all(self.lows <= high, axis=1) & np.all(self.highs >= low, axis=1)))

    def bends_at(self, point, direction, nearby) -> bool:
        """Checks a small circle around the line to see how much of it is filled."""
        across = np.cross(direction, np.eye(3)[np.argmin(np.abs(direction))])
        across /= np.linalg.norm(across)
        up = np.cross(direction, across)
        probes = point + PROBE * (self.circle[:, :1] * across + self.circle[:, 1:] * up)
        filled = np.zeros(len(probes), bool)
        for index in nearby:
            filled |= self.solids[index].holds(probes)
        if filled.all() or not filled.any():
            return False
        # Two filled stretches means two items only touch here.
        if np.sum(filled & ~np.roll(filled, 1)) > 1:
            return True
        # A flat surface fills half the circle. Whole counts keep a bend of exactly `angle` from rounding down.
        return abs(int(filled.sum()) - len(filled) / 2) * 360 / len(filled) >= self.angle

    def on_crease(self, a, b) -> list[Segment]:
        """The parts of segment a-b that lie on a crease."""
        length = np.linalg.norm(b - a)
        if length < TINY:
            return []
        nearby = self.near(a, b)
        # Whether the line is on a crease only changes where it crosses a face.
        cuts = [0.0, 1.0]
        for index in nearby:
            solid = self.solids[index]
            with np.errstate(divide="ignore", invalid="ignore"):
                at = (solid.offsets - solid.normals @ a) / (solid.normals @ (b - a))
            cuts.extend(at[(at > 0) & (at < 1)])
        cuts = np.unique(np.round(cuts, 9))
        result, start = [], None
        for t0, t1 in zip(cuts[:-1], cuts[1:]):
            middle = a + (t0 + t1) / 2 * (b - a)
            crease = (t1 - t0) * length > PROBE and self.bends_at(middle, (b - a) / length, nearby)
            if crease and start is None:
                start = t0
            elif not crease and start is not None:
                result.append((a + start * (b - a), a + t0 * (b - a)))
                start = None
        if start is not None:
            result.append((a + start * (b - a), b))
        return result

    def candidates(self) -> Iterator[Segment]:
        """Item edges, and lines where two items' faces cross."""
        for solid in self.solids:
            for i, j in solid.edges():
                yield solid.vertices[i], solid.vertices[j]
        for i, first in enumerate(self.solids):
            for j in self.near(first.low, first.high):
                if j > i:
                    yield from _face_crossings(first, self.solids[j])

    def segments(self) -> list[Segment]:
        found = [piece for a, b in self.candidates() for piece in self.on_crease(a, b)]
        sight = Sightlines(self.solids)
        found = _join_collinear(sight.visible(_join_collinear(found), preview_views(), SIGHT_SPACING))
        return [(a, b) for a, b in found if np.linalg.norm(b - a) >= self.shortest]


def _face_crossings(first: Solid, second: Solid) -> Iterator[Segment]:
    """Where a face of one solid crosses a face of the other, inside both."""
    normals = np.vstack([first.normals, second.normals])
    offsets = np.concatenate([first.offsets, second.offsets])
    for n, d in zip(first.normals, first.offsets):
        for m, e in zip(second.normals, second.offsets):
            direction = np.cross(n, m)
            if np.linalg.norm(direction) < PARALLEL:
                continue
            direction /= np.linalg.norm(direction)
            point = np.linalg.solve(np.array([n, m, direction]), np.array([d, e, 0.0]))
            # Keep the part of the line that's inside both solids.
            outside, toward = normals @ point - offsets, normals @ direction
            if np.any((np.abs(toward) < TINY) & (outside > TINY)):
                continue
            with np.errstate(divide="ignore", invalid="ignore"):
                crossing = -outside / toward
            start = np.max(crossing[toward < -TINY], initial=-math.inf)
            end = np.min(crossing[toward > TINY], initial=math.inf)
            if end - start > TOUCHING:
                yield point + start * direction, point + end * direction


def _join_collinear(segments: list[Segment]) -> list[Segment]:
    """Joins segments that lie on the same line and touch or overlap."""
    lines: dict[tuple, tuple[np.ndarray, np.ndarray, list]] = {}
    for a, b in segments:
        direction = (b - a) / np.linalg.norm(b - a)
        # Both ways along a line give the same key.
        if direction[np.flatnonzero(np.abs(direction) > TINY)[0]] < 0:
            direction = -direction
        foot = a - (a @ direction) * direction
        key = tuple(np.round(direction, 3)) + tuple(np.round(foot / TOUCHING).astype(int))
        lines.setdefault(key, (direction, foot, []))[2].append(sorted((a @ direction, b @ direction)))
    joined = []
    for direction, foot, spans in lines.values():
        spans.sort()
        low, high = spans[0]
        for start, end in spans[1:]:
            if start > high + TOUCHING:
                joined.append((foot + low * direction, foot + high * direction))
                low, high = start, end
            else:
                high = max(high, end)
        joined.append((foot + low * direction, foot + high * direction))
    return joined


@dataclass
class PreviewBlock:
    """The preview part of a copy string: lines whose ends sit on a grid."""

    step: float
    segments: list[Segment]

    def runs(self) -> tuple[list[tuple[int, int, int]], list[list[int]]]:
        """The grid points, and runs of connected lines through them."""
        points: dict[tuple[int, int, int], int] = {}
        pairs = []
        for a, b in self.segments:
            ends = [points.setdefault(tuple(int(v) for v in np.round(p / self.step)), len(points)) for p in (a, b)]
            if ends[0] != ends[1]:
                pairs.append(ends)
        touching: dict[int, list[int]] = {}
        for index, (i, j) in enumerate(pairs):
            touching.setdefault(i, []).append(index)
            touching.setdefault(j, []).append(index)
        used, runs = set(), []
        # Starting at points with an odd number of lines gives fewer runs.
        odd_first = sorted(touching, key=lambda point: len(touching[point]) % 2 == 0)
        for start in odd_first:
            for first in touching[start]:
                if first in used:
                    continue
                run, here, pair = [start], start, first
                while pair is not None:
                    used.add(pair)
                    here = pairs[pair][1] if pairs[pair][0] == here else pairs[pair][0]
                    run.append(here)
                    pair = next((p for p in touching[here] if p not in used), None)
                runs.append(run)
        return list(points), runs

    def write(self) -> str:
        grid, runs = self.runs()
        # Points are numbered as the runs reach them, so most runs just count up.
        numbers: dict[int, int] = {}
        for run in runs:
            for point in run:
                numbers.setdefault(point, len(numbers) + 1)
        steps, previous = [], (0, 0, 0)
        for point in sorted(numbers, key=numbers.get):
            steps.append(",".join(str(v - w) for v, w in zip(grid[point], previous)))
            previous = grid[point]
        lines = ["-".join(str(numbers[point]) for point in run) for run in runs]
        step = f"{self.step:.6f}".rstrip("0").rstrip(".")
        return f"preview={step}:\n" + " ".join(steps) + "\n/\n" + " ".join(lines)

    @classmethod
    def read(cls, text: str) -> PreviewBlock | None:
        """None when the copy string has no preview."""
        if not text.strip():
            return None
        match = re.match(r"^\s*preview=([^:]*):(.*?)/(.*)$", text, re.DOTALL)
        if not match:
            raise ValueError("damaged preview block")
        step = float(match[1])
        offsets = [[int(value) for value in token.split(",")] for token in match[2].split()]
        points = np.cumsum(offsets, axis=0) * step if offsets else []
        segments = []
        for run in match[3].split():
            numbers = [int(value) - 1 for value in run.split("-")]
            segments.extend((points[i], points[j]) for i, j in zip(numbers, numbers[1:]))
        return cls(step, segments)


def with_preview(code: str, *, angle: float = 30, shortest: float = 0.25, step: float = 0.02,
                 catalog: Path = CATALOG) -> str:
    """Adds a fresh preview block to a copy string. Higher settings give a shorter string."""
    build = wow_integration.read(code)
    lines = Creases(build_solids(build, catalog), angle, shortest).segments()
    return wow_integration.encode(build.item_id, build.centers, build.rotations, build.scales, build.colors,
                                  preview=PreviewBlock(step, lines).write() if lines else "")


def render(code: str, yaw: float = -0.6, pitch: float = 0.55, size: int = 600, catalog: Path = CATALOG):
    """Draws a copy string's preview lines like the addon does. Needs Pillow."""
    from PIL import Image, ImageDraw

    border, pixels_per_check = 20, 1.5
    image = Image.new("RGB", (size, size), "white")
    build = wow_integration.read(code)
    block = PreviewBlock.read(build.preview)
    if not block or not block.segments:
        return image
    c, s, cp, sp = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)

    def project(points):
        along = s * points[..., 0] + c * points[..., 1]
        return np.stack([c * points[..., 0] - s * points[..., 1], sp * along + cp * points[..., 2]], axis=-1)

    ends = project(np.array(block.segments).reshape(-1, 3))
    low = ends.min(axis=0)
    scale = (size - 2 * border) / max(ends.max(axis=0) - low)
    # Grid points can sit a little inside an item.
    sight = Sightlines(build_solids(build, catalog), margin=2 * block.step)
    toward = np.array([[-cp * s, -cp * c, sp]])
    draw = ImageDraw.Draw(image)
    for a, b in sight.visible(block.segments, toward, pixels_per_check / scale):
        (x1, y1), (x2, y2) = (project(np.array([a, b])) - low) * scale + border
        draw.line([(x1, size - y1), (x2, size - y2)], fill="black", width=1)
    return image
