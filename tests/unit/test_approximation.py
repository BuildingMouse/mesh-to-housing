import json
import os
from pathlib import Path
import subprocess
import sys
import numpy as np
import pytest
from scipy.spatial import ConvexHull
import trimesh

from mesh_to_housing.approximation import MeshApproximator
from mesh_to_housing.approximation import mesh as approximation


def test_generic_cli_keeps_the_source_frame_and_units(tmp_path):
    mesh = trimesh.creation.box((2, 3, 4))
    mesh.apply_translation([10, 20, 30])
    source, output = tmp_path / 'box.ply', tmp_path / 'box.json'
    mesh.export(source)
    environment = dict(os.environ, PYTHONPATH=str(Path(__file__).resolve().parents[2] / 'src'))
    result = subprocess.run([sys.executable, '-m', 'mesh_to_housing.approximation', str(source), '--out', str(output)],
                            env=environment, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    data = json.loads(output.read_text())
    np.testing.assert_allclose(data['modelCenter'], [10, 20, 30])
    np.testing.assert_allclose(data['dimensions'], [2, 3, 4])
    assert data['edgeCount'] == 12


def test_approximator_rejects_invalid_meshes():
    with pytest.raises(ValueError, match='finite triangle geometry'):
        MeshApproximator().approximate(trimesh.Trimesh())


def table_mesh():
    meshes = [trimesh.creation.box((4, 3, .2), transform=trimesh.transformations.translation_matrix((0, 0, 2)))]
    for x in (-1.6, 1.6):
        for y in (-1.1, 1.1):
            meshes.append(trimesh.creation.box((.25, .25, 2),
                          transform=trimesh.transformations.translation_matrix((x, y, .9))))
    return trimesh.util.concatenate(meshes)



def test_convex_shapes_keep_one_part_and_the_cone_tip():
    for mesh in (trimesh.creation.box((2, 3, .4)), trimesh.creation.cone(1, 3, sections=64)):
        geometry = MeshApproximator().approximate(mesh)
        assert len(geometry['parts']) == 1
        vertices = np.array(geometry['parts'][0]['vertices'])
        assert len(vertices) <= 16
        np.testing.assert_allclose(vertices.min(axis=0), [-.5, -.5, -.5], atol=.03)
        np.testing.assert_allclose(vertices.max(axis=0), [.5, .5, .5], atol=.03)
    assert any(np.allclose(p, [0, 0, .5]) for p in vertices)



@pytest.mark.parametrize('budget', [1, 3, 5, 8])
def test_table_respects_budget_and_keeps_open_leg_space(budget):
    mesh = table_mesh()
    geometry = MeshApproximator(max_parts=budget, max_edges=None).approximate(mesh)
    assert 1 <= len(geometry['parts']) <= budget
    for part in geometry['parts']:
        vertices = np.array(part['vertices'])
        assert len(vertices) <= 16
        assert np.isfinite(vertices).all()
        center = vertices.mean(axis=0)
        edge_counts = {}
        for face in part['faces']:
            assert min(face) >= 1 and max(face) <= len(vertices)
            polygon = vertices[np.array(face) - 1]
            normal = np.cross(polygon[1] - polygon[0], polygon[2] - polygon[1])
            assert normal @ (polygon.mean(axis=0) - center) > 0
            for a, b in zip(face, face[1:] + face[:1]):
                key = tuple(sorted((a, b)))
                edge_counts[key] = edge_counts.get(key, 0) + 1
        assert set(edge_counts.values()) == {2}
    if budget >= 5:
        assert len(geometry['parts']) == 5
        gap = (np.array([0, 0, .5]) - geometry['modelCenter']) / geometry['dimensions']
        assert not any(np.all(ConvexHull(np.array(p['vertices'])).equations[:, :3] @ gap
                             + ConvexHull(np.array(p['vertices'])).equations[:, 3] <= 1e-8)
                       for p in geometry['parts'])



def test_slanted_open_surfaces_remain_thin():
    mesh = trimesh.Trimesh(vertices=[[-1, -1, -1], [1, -1, 1], [1, 1, 1], [-1, 1, -1]],
                           faces=[[0, 1, 2], [0, 2, 3]], process=False)
    geometry = MeshApproximator().approximate(mesh)
    assert len(geometry['parts']) == 1
    vertices = np.array(geometry['parts'][0]['vertices'])
    assert np.max(np.abs(vertices[:, 0] - vertices[:, 2])) < 1e-4



@pytest.mark.parametrize('budget', [12, 24, 32])
def test_total_edge_budget_is_a_ceiling(budget):
    geometry = MeshApproximator(max_edges=budget).approximate(table_mesh())
    assert sum(approximation.edge_count(part) for part in geometry['parts']) == geometry['edgeCount']
    assert geometry['edgeCount'] <= budget
    assert geometry['budgetLimited']
    box = MeshApproximator(max_edges=32).approximate(trimesh.creation.box((2, 3, .4)))
    assert box['edgeCount'] == 12



def test_chair_like_profile_uses_two_boxes_without_filling_above_the_seat():
    seat_and_legs = trimesh.creation.box((2, 2, 1), transform=trimesh.transformations.translation_matrix((0, 0, .5)))
    back = trimesh.creation.box((.3, 2, 2), transform=trimesh.transformations.translation_matrix((-.85, 0, 2)))
    geometry = MeshApproximator().approximate(trimesh.util.concatenate([seat_and_legs, back]))
    assert [part['kind'] for part in geometry['parts']] == ['box', 'box']
    assert geometry['edgeCount'] == 24
    gap = (np.array([.6, 0, 2]) - geometry['modelCenter']) / geometry['dimensions']
    for part in geometry['parts']:
        vertices = np.array(part['vertices'])
        for point in vertices * [1, -1, 1]:
            assert np.linalg.norm(vertices - point, axis=1).min() < 1e-8
        planes = ConvexHull(np.array(part['vertices'])).equations
        assert not np.all(planes[:, :3] @ gap + planes[:, 3] <= 1e-8)



@pytest.mark.parametrize('angle', [0, 27])
def test_detected_mirror_planes_are_preserved_exactly(angle):
    mesh = trimesh.creation.box((2, 3, .6))
    mesh.apply_transform(trimesh.transformations.rotation_matrix(np.radians(angle), [0, 0, 1]))
    geometry = MeshApproximator().approximate(mesh)
    assert len(geometry['symmetryPlanes']) == 3
    vertices = np.vstack([np.array(part['vertices']) for part in geometry['parts']]) * geometry['dimensions']
    for plane in geometry['symmetryPlanes']:
        normal = np.array(plane['normal'])
        reflected = vertices - 2 * (vertices @ normal - plane['offset'])[:, None] * normal
        for point in reflected:
            assert np.linalg.norm(vertices - point, axis=1).min() < 1e-7



@pytest.mark.parametrize('vertices', [[[.2, .3, .4]], [[.2, .3, .4], [.4, .3, .4]]])
def test_collapsed_primitive_candidates_get_a_finite_thickness(vertices):
    part = approximation.simple_hull(np.array(vertices), 16)
    assert np.isfinite(part['vertices']).all()
    assert ConvexHull(np.array(part['vertices'])).volume > 0

