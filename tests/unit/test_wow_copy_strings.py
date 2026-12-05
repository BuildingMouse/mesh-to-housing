from pathlib import Path

import numpy as np
import pytest

from mesh_to_housing.exporters import wow_integration, wow_preview

ADDON = Path(__file__).resolve().parents[2] / "integrations/wow/MouseHousingTools"
COLUMN = 23559  # a plain 0.8 x 0.8 x 1.8 box
UPRIGHT = np.eye(3)


def column_code(centers, preview=True):
    code = wow_integration.encode(COLUMN, centers, [UPRIGHT] * len(centers), [1] * len(centers), "any")
    return wow_preview.with_preview(code) if preview else code


def preview_lines(code):
    return wow_preview.PreviewBlock.read(wow_integration.read(code).preview).segments


def test_copy_strings_read_back_what_was_written():
    turn = wow_integration.rotation_matrix(10, -20, 30)
    code = wow_integration.encode(COLUMN, [(1, 2, 3)], [turn], [1.5], "none")
    assert wow_integration.packing.unpack(code).startswith("wow:2/")
    build = wow_integration.read(code)
    assert build.item_id == COLUMN and build.centers == [(1, 2, 3)] and build.scales == [1.5]
    assert build.colors == ["none"] and build.preview == ""
    assert np.allclose(build.rotations[0], turn, atol=1e-3)


def test_stacked_columns_read_as_one_box():
    lines = preview_lines(column_code([(0, 0, 0.9), (0, 0, 2.7)]))
    assert len(lines) == 12
    assert not any(abs(a[2] - 1.8) < 0.05 and abs(b[2] - 1.8) < 0.05 for a, b in lines), "no line at the flush join"
    assert sorted(round(float(np.linalg.norm(b - a)), 2) for a, b in lines)[-4:] == [3.6] * 4


def test_a_column_buried_in_another_adds_no_lines():
    alone = preview_lines(column_code([(0, 0, 0.9)]))
    assert len(alone) == 12
    inside = wow_integration.encode(COLUMN, [(0, 0, 0.9), (0, 0, 0.9)], [UPRIGHT] * 2, [1, 0.5], "any")
    assert len(preview_lines(wow_preview.with_preview(inside))) == 12


def test_preview_points_survive_the_grid():
    segments = [(np.array([0.0, 0, 0]), np.array([1.0, 0, 0])), (np.array([1.0, 0, 0]), np.array([1.0, 2.5, -0.4]))]
    read = wow_preview.PreviewBlock.read(wow_preview.PreviewBlock(0.02, segments).write()).segments
    assert len(read) == 2
    for (a, b), (c, d) in zip(segments, read):
        assert np.allclose(a, c, atol=0.01) and np.allclose(b, d, atol=0.01)


def test_the_addon_reads_the_same_preview_lines():
    lupa = pytest.importorskip("lupa.lua51")
    code = column_code([(0, 0, 0.9), (1, 0, 0.5)])
    expected = preview_lines(code)
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    lua.execute("MHT = { Util = { Finite = function(v) return type(v) == 'number' and v == v and v ~= 1/0 and v ~= -1/0 end } }")
    for name in ("Geometry/Rotation.lua", "Geometry/Plan.lua", "ModelLibrary/CopyString.lua"):
        lua.execute(f'assert(loadfile([[{ADDON / name}]]))("MouseHousingTools", MHT)')
    read = lua.eval("function(text) return MHT.CopyString.Read(text) end")
    model = read(wow_integration.packing.unpack(code))
    lines = [(np.array(list(line[1].values())), np.array(list(line[2].values())))
             for line in model.preview.lines.values()]
    assert model.preview.step == 0.02 and len(lines) == len(expected)
    for (a, b), (c, d) in zip(expected, lines):
        assert np.allclose(a, c) and np.allclose(b, d)
    empty = read(wow_integration.packing.unpack(column_code([(0, 0, 0.9)], preview=False)))
    assert len(empty.instances) == 1 and empty.preview is None
