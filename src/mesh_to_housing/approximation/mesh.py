from dataclasses import dataclass
import itertools

import numpy as np
from scipy.spatial import ConvexHull, QhullError
import trimesh


CORNERS = np.array(list(itertools.product((-0.5, 0.5), repeat=3)))


def cell_hull(points):
    if len(points) >= 4:
        try:
            points = points[ConvexHull(points).vertices]
        except QhullError:
            pass
    expanded = (points[:, None, :] + CORNERS).reshape(-1, 3)
    return ConvexHull(expanded)


@dataclass(eq=False)
class Region:
    points: np.ndarray
    lower: np.ndarray
    upper: np.ndarray
    volume: float
    children: object = None
    gain: float = 0
    symmetry_axes: tuple = ()


def best_split(region, minimum_gain):
    if region.volume - len(region.points) <= minimum_gain:
        return
    candidates = []
    for axis in range(3):
        if axis in region.symmetry_axes:
            continue
        values = region.points[:, axis]
        for cut in range(int(values.min()), int(values.max())):
            left = values <= cut
            a, b = region.points[left], region.points[~left]
            cost = np.prod(np.ptp(a, axis=0) + 1) + np.prod(np.ptp(b, axis=0) + 1)
            candidates.append((cost, axis, cut))
    # Box costs cheaply shortlist cuts before the more expensive hull comparison.
    for _, axis, cut in sorted(candidates)[:4]:
        left = region.points[:, axis] <= cut
        a, b = region.points[left], region.points[~left]
        av, bv = cell_hull(a).volume, cell_hull(b).volume
        gain = region.volume - av - bv
        if gain > max(minimum_gain, region.gain):
            upper, lower = region.upper.copy(), region.lower.copy()
            upper[axis], lower[axis] = cut + 0.5, cut + 0.5
            region.children = (Region(a, region.lower.copy(), upper, av, symmetry_axes=region.symmetry_axes),
                               Region(b, lower, region.upper.copy(), bv, symmetry_axes=region.symmetry_axes))
            region.gain = gain


def partition(mesh, resolution, max_parts, min_gain, symmetry_axes=(), voxels=None):
    pitch = mesh.extents.max() / resolution
    if voxels is None:
        voxels = mesh.voxelized(pitch).fill()
    points = voxels.sparse_indices
    root = Region(points, np.full(3, -0.5), np.array(voxels.shape) - 0.5, cell_hull(points).volume,
                  symmetry_axes=tuple(symmetry_axes))
    leaves = [root]
    threshold = max(2, min_gain * len(points))
    best_split(root, threshold)
    while len(leaves) < max_parts:
        chosen = max(leaves, key=lambda r: r.gain)
        if chosen.children is None:
            break
        leaves.remove(chosen)
        leaves.extend(chosen.children)
        for child in chosen.children:
            best_split(child, threshold)
    return leaves, voxels, pitch, root


def clipped_vertices(mesh, region, voxels):
    vertices, faces = mesh.vertices, mesh.faces
    lower = trimesh.transform_points([region.lower], voxels.transform)[0]
    upper = trimesh.transform_points([region.upper], voxels.transform)[0]
    for axis in range(3):
        normal = np.eye(3)[axis]
        if lower[axis] > mesh.bounds[0, axis]:
            vertices, faces, _ = trimesh.intersections.slice_faces_plane(vertices, faces, normal, lower)
        if upper[axis] < mesh.bounds[1, axis]:
            vertices, faces, _ = trimesh.intersections.slice_faces_plane(vertices, faces, -normal, upper)
    return vertices[np.unique(faces)]


def polygon_faces(hull):
    groups = {}
    for triangle, equation in zip(hull.simplices, hull.equations):
        groups.setdefault(tuple(np.round(equation, 7)), set()).update(triangle.tolist())
    faces = []
    for equation, indices in groups.items():
        indices = sorted(indices)
        points = hull.points[indices]
        normal = np.array(equation[:3])
        u = points[0] - points.mean(axis=0)
        u /= np.linalg.norm(u)
        v = np.cross(normal, u)
        centered = points - points.mean(axis=0)
        order = np.argsort(np.arctan2(centered @ v, centered @ u))
        faces.append([indices[i] + 1 for i in order])
    return faces


def simple_hull(vertices, max_vertices):
    vertices = np.unique(vertices, axis=0)
    try:
        full = ConvexHull(vertices)
    except QhullError:
        _, singular, basis = np.linalg.svd(vertices - vertices.mean(axis=0), full_matrices=True)
        rank = np.count_nonzero(singular > max(1e-12, singular[0] * 1e-10))
        for normal in basis[rank:]:
            vertices = np.vstack([vertices + normal * 1e-6, vertices - normal * 1e-6])
        full = ConvexHull(vertices)
    candidates = vertices[full.vertices]
    if len(candidates) > max_vertices:
        # Keep the widest features first; the box is stored separately for exact bounds.
        selected = [int(np.argmax(np.linalg.norm(candidates - candidates.mean(axis=0), axis=1)))]
        selected.append(int(np.argmax(np.sum((candidates - candidates[selected[0]]) ** 2, axis=1))))
        line = candidates[selected[1]] - candidates[selected[0]]
        selected.append(int(np.argmax(np.linalg.norm(np.cross(candidates - candidates[selected[0]], line), axis=1))))
        normal = np.cross(line, candidates[selected[2]] - candidates[selected[0]])
        selected.append(int(np.argmax(np.abs((candidates - candidates[selected[0]]) @ normal))))
        distances = np.min(np.sum((candidates[:, None, :] - candidates[selected]) ** 2, axis=2), axis=1)
        for _ in range(max_vertices - 4):
            distances = np.minimum(distances, np.sum((candidates - candidates[selected[-1]]) ** 2, axis=1))
            distances[selected] = -1
            selected.append(int(np.argmax(distances)))
        candidates = candidates[selected]
    hull = ConvexHull(candidates)
    vertices = candidates[hull.vertices]
    hull = ConvexHull(vertices)
    return {'kind': 'convex', 'vertices': vertices.tolist(), 'faces': polygon_faces(hull)}


def edge_count(part):
    return len({tuple(sorted((a, b))) for face in part['faces']
                for a, b in zip(face, face[1:] + face[:1])})


def mirrored_points(vertices, axes):
    for axis in axes:
        mirrored = vertices.copy()
        mirrored[:, axis] *= -1
        vertices = np.vstack([vertices, mirrored])
    return np.unique(np.round(vertices, 10), axis=0)


def primitive_choices(vertices):
    bounds = np.array([vertices.min(axis=0), vertices.max(axis=0)])
    size = np.maximum(np.ptp(bounds, axis=0), 1e-6)
    yield 'box', bounds.mean(axis=0) + CORNERS * size
    for axis in range(3):
        radial = [i for i in range(3) if i != axis]
        bands = [vertices[vertices[:, axis] <= bounds[0, axis] + size[axis] * .2],
                 vertices[vertices[:, axis] >= bounds[1, axis] - size[axis] * .2]]
        for sides in (4, 6, 8):
            rings = []
            for end, band in enumerate(bands):
                low, high = band[:, radial].min(axis=0), band[:, radial].max(axis=0)
                center, radii = (low + high) / 2, (high - low) / 2
                if sides == 4:
                    circle = np.array([[-1, -1], [1, -1], [1, 1], [-1, 1]])
                else:
                    angles = np.arange(sides) * (2 * np.pi / sides)
                    circle = np.column_stack([np.cos(angles), np.sin(angles)])
                ring = np.zeros((sides, 3))
                ring[:, axis] = bounds[end, axis]
                ring[:, radial] = center + circle * radii
                rings.append(ring)
            yield 'frustum', np.vstack(rings)


def shape_choices(vertices, max_vertices, max_edges, symmetry_axes=()):
    vertices = mirrored_points(vertices, symmetry_axes)
    full = simple_hull(vertices, max(len(vertices), 8))
    choices = list(primitive_choices(vertices))
    for count in (4, 6, 8, 10, 12, 16):
        if count <= max_vertices:
            part = simple_hull(np.array(full['vertices']), count)
            choices.append(('convex', mirrored_points(np.array(part['vertices']), symmetry_axes)))
    seen = set()
    for kind, points in choices:
        part = simple_hull(points, max(len(points), 8))
        edges = edge_count(part)
        key = tuple(sorted(tuple(np.round(p, 7)) for p in part['vertices']))
        if edges > max_edges or len(part['vertices']) > max_vertices or key in seen:
            continue
        seen.add(key)
        part['kind'] = kind
        yield edges, part


def bounded_parts(mesh, leaves, voxels, root, dimensions, max_vertices, max_edges):
    terminal = {id(region) for region in leaves}
    matrix = voxels.matrix
    occupied = matrix.sum()
    projected = [max(1, matrix.any(axis=axis).sum()) for axis in range(3)]
    pitch = voxels.pitch[0]

    def solve(region):
        vertices = clipped_vertices(mesh, region, voxels)
        if not len(vertices):
            raise ValueError('Partition has no source surface')
        start = np.maximum(0, np.ceil(region.lower).astype(int))
        stop = np.minimum(matrix.shape, np.ceil(region.upper).astype(int))
        target = matrix[tuple(slice(a, b) for a, b in zip(start, stop))]
        indices = np.indices(target.shape).reshape(3, -1).T + start
        points = trimesh.transform_points(indices, voxels.transform) / dimensions
        options = {}
        for edges, part in shape_choices(vertices / dimensions, max_vertices, max_edges, root.symmetry_axes):
            equations = ConvexHull(np.array(part['vertices'])).equations
            margin = .55 * np.sum(np.abs(equations[:, :3]) * pitch / dimensions, axis=1)
            inside = np.all(points @ equations[:, :3].T + equations[:, 3] <= margin, axis=1).reshape(target.shape)
            missing, extra = np.count_nonzero(target & ~inside), np.count_nonzero(inside & ~target)
            silhouettes = sum(np.count_nonzero(inside.any(axis=axis) ^ target.any(axis=axis)) / projected[axis]
                              for axis in range(3)) / 3
            error = 1.5 * missing / occupied + .06 * extra / occupied + .8 * silhouettes
            error += 0 if part['kind'] == 'box' else .08
            if edges not in options or error < options[edges][0]:
                options[edges] = (float(error), [part])
        if id(region) not in terminal and region.children:
            a, b = map(solve, region.children)
            for ae, (ac, ap) in a.items():
                for be, (bc, bp) in b.items():
                    edges = ae + be
                    if edges <= max_edges and (edges not in options or ac + bc < options[edges][0]):
                        options[edges] = (ac + bc, ap + bp)
        return options

    options = solve(root)
    if not options:
        raise ValueError('The edge budget is too small to preserve the detected symmetry')
    edges = min(options, key=lambda e: (options[e][0] + .005 * e, e))
    error, parts = options[edges]
    return parts, edges, error


def symmetry_frame(mesh, resolution):
    def inspect(basis):
        fitted = mesh.copy()
        fitted.vertices = mesh.vertices @ basis
        offset = fitted.bounds.mean(axis=0)
        fitted.apply_translation(-offset)
        voxels = fitted.voxelized(fitted.extents.max() / resolution).fill()
        matrix = voxels.matrix
        scores = [float(np.count_nonzero(matrix & np.flip(matrix, axis=axis)) / matrix.sum()) for axis in range(3)]
        axes = tuple(axis for axis, score in enumerate(scores) if score >= .9)
        return fitted, voxels, axes, scores, basis, offset

    original = inspect(np.eye(3))
    if len(original[2]) >= 2:
        return original
    _, basis = np.linalg.eigh(np.cov(mesh.vertices.T))
    if np.linalg.det(basis) < 0:
        basis[:, 0] *= -1
    alternative = inspect(basis)
    return alternative if len(alternative[2]) > len(original[2]) else original


def approximate(mesh, max_parts=8, resolution=24, max_vertices=16, min_gain=0.015, max_edges=32):
    bounds = mesh.bounds.copy()
    center, dimensions = bounds.mean(axis=0), np.maximum(mesh.extents, mesh.extents.max() * 1e-5)
    centered = mesh.copy()
    centered.apply_translation(-center)
    centered.merge_vertices()
    if max_edges is None:
        fitted, basis, offset, axes = centered, np.eye(3), np.zeros(3), ()
        voxels = None
    else:
        fitted, voxels, axes, scores, basis, offset = symmetry_frame(centered, resolution)
    fit_dimensions = np.maximum(fitted.extents, fitted.extents.max() * 1e-5)
    regions, voxels, pitch, root = partition(fitted, resolution, max_parts, min_gain, axes, voxels)
    if max_edges is None:
        parts = [simple_hull(clipped_vertices(fitted, r, voxels) / fit_dimensions, max_vertices) for r in regions]
        edges, error = sum(map(edge_count, parts)), 0
    else:
        parts, edges, error = bounded_parts(fitted, regions, voxels, root, fit_dimensions, max_vertices, max_edges)
    for part in parts:
        vertices = (np.array(part['vertices']) * fit_dimensions + offset) @ basis.T
        part['vertices'] = (vertices / dimensions).tolist()
    planes = [{'normal': basis[:, axis].tolist(), 'offset': float(offset[axis])} for axis in axes]
    return {'dimensions': dimensions.tolist(), 'modelBounds': bounds.tolist(),
            'modelCenter': center.tolist(), 'parts': parts, 'symmetryPlanes': planes,
            'edgeCount': edges, 'budgetLimited': error > .35, 'approximationError': float(error),
            'voxelPitch': float(pitch),
            'excessVoxels': float(max(0, sum(r.volume - len(r.points) for r in regions)))}


class MeshApproximator:
    """Builds small preview shapes while keeping the main outline and symmetry."""

    version = 6

    def __init__(self, max_edges=32, max_parts=8, max_vertices=16, resolution=24, min_gain=.015):
        if max_edges is not None and max_edges < 12:
            raise ValueError("max_edges must be at least 12")
        if max_parts < 1 or max_vertices < 8 or not 8 <= resolution <= 64 or not 0 <= min_gain <= 1:
            raise ValueError("Need max_parts >= 1, max_vertices >= 8, resolution 8..64 and min_gain in 0..1")
        self.max_edges = max_edges
        self.max_parts = max_parts
        self.max_vertices = max_vertices
        self.resolution = resolution
        self.min_gain = min_gain

    def approximate(self, mesh):
        if mesh.is_empty or not np.isfinite(mesh.vertices).all() or mesh.extents.max() <= 0:
            raise ValueError("Mesh must contain finite triangle geometry")
        return approximate(mesh, self.max_parts, self.resolution, self.max_vertices, self.min_gain, self.max_edges)
