"""World of Warcraft copy strings for the MouseHousingTools addon"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass, field
from typing import Iterable, Sequence

import numpy as np

from . import packing

GAME = "wow"
VERSION = 2
COLORS = ("any", "same", "none")


def _number(value: float, digits: int) -> str:
    text = f"{value:.{digits}f}".rstrip("0").rstrip(".")
    return "0" if text in ("", "-0") else text


def rotation_degrees(matrix: Sequence[Sequence[float]]) -> tuple[float, float, float]:
    m = [[float(value) for value in row] for row in matrix]
    y = math.asin(max(-1.0, min(1.0, -m[2][0])))
    if abs(m[2][0]) < 1 - 1e-9:
        x = math.atan2(m[2][1], m[2][2])
        z = math.atan2(m[1][0], m[0][0])
    else:
        x, z = 0.0, math.atan2(-m[0][1], m[1][1])
    return math.degrees(x), math.degrees(y), math.degrees(z)


def rotation_matrix(x: float, y: float, z: float) -> np.ndarray:
    """Turns about x, then y, then z, like the game."""
    def about(axis, degrees):
        c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
        return {0: np.array([[1, 0, 0], [0, c, -s], [0, s, c]]),
                1: np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]),
                2: np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])}[axis]
    return about(2, z) @ about(1, y) @ about(0, x)


@dataclass
class Build:
    """A copy string read back."""

    item_id: int
    centers: list[tuple[float, float, float]] = field(default_factory=list)
    rotations: list[np.ndarray] = field(default_factory=list)
    scales: list[float] = field(default_factory=list)
    colors: list[str] = field(default_factory=list)
    preview: str = ""


def build(
    item_id: int,
    centers: Iterable[Sequence[float]],
    rotations: Iterable[Sequence[Sequence[float]]],
    scales: Iterable[float],
    colors: str | Iterable[str] = "same",
    preview: str = "",
) -> str:
    """The build text after the header: decor ID, then every instance of this decor."""
    centers, rotations, scales = list(centers), list(rotations), list(scales)
    colors = [colors] * len(centers) if isinstance(colors, str) else list(colors)
    if not (len(centers) == len(rotations) == len(scales) == len(colors)) or not centers:
        raise ValueError("centers, rotations, scales and colors need one entry per instance")
    lines = []
    for center, rotation, scale, color in zip(centers, rotations, scales, colors):
        if color not in COLORS:
            raise ValueError(f"unknown color {color!r}; use one of {', '.join(COLORS)}")
        shift = ",".join(_number(value, 3) for value in center)
        turn = ",".join(_number(value, 2) for value in rotation_degrees(rotation))
        lines.append(f"{shift} r{turn} s{_number(scale, 3)} {color}")
    text = f"id={int(item_id)}:\n" + ";\n".join(lines)
    return text + "\n" + preview if preview else text


def plain_text(*args, **kwargs) -> str:
    return packing.with_header(GAME, VERSION, build(*args, **kwargs))


def encode(*args, **kwargs) -> str:
    """The packed copy string players paste into the addon"""
    return packing.pack(plain_text(*args, **kwargs))


def read(text: str) -> Build:
    """Reads a packed or plain-text copy string."""
    header = re.match(r"^\s*([A-Za-z]+):(\d+)\s*/(.*)$", packing.unpack(text), re.DOTALL)
    if header[1] != GAME or int(header[2]) > VERSION:
        raise ValueError(f"not a {GAME} copy string this version can read")
    body, _, preview = header[3].partition("preview=")
    match = re.match(r"^\s*id=(\d+):(.*)$", body, re.DOTALL)
    if not match:
        raise ValueError("the copy string has no item ID")
    result = Build(int(match[1]), preview="preview=" + preview if preview.strip() else "")
    for entry in match[2].split(";"):
        tokens = entry.split()
        if not tokens:
            continue
        turn, scale, color = (0.0, 0.0, 0.0), 1.0, "same"
        for token in tokens[1:]:
            if token in COLORS:
                color = token
            elif token[0] == "r":
                turn = tuple(float(value) for value in token[1:].split(","))
            elif token[0] == "s":
                scale = float(token[1:])
            else:
                raise ValueError(f"unknown instance field {token!r}")
        result.centers.append(tuple(float(value) for value in tokens[0].split(",")))
        result.rotations.append(rotation_matrix(*turn))
        result.scales.append(scale)
        result.colors.append(color)
    return result
