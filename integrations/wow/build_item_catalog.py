import argparse
from concurrent.futures import ProcessPoolExecutor
import csv
import hashlib
import json
from pathlib import Path
import re
import shutil
import time

import numpy as np
from scipy.spatial.transform import Rotation
import trimesh

from mesh_to_housing.approximation import MeshApproximator


ROOT = Path(__file__).resolve().parents[2]
WORKSPACE = ROOT.parent
DEFAULT_OUTPUT = ROOT / 'integrations/wow/MouseHousingTools/Items/ItemCatalog.lua'
DEFAULT_BLOCKS = DEFAULT_OUTPUT.with_name('BuildingBlocks.lua')
ALGORITHM_VERSION = MeshApproximator.version

PILE_ASIDE = {
    4562,  # Lovely Elven Shelf
}


def is_dnt(name):
    return 'dnt' in name.casefold()


def exported_models(folder):
    models = {}
    for sidecar in sorted(folder.glob('*.json')):
        obj = sidecar.with_suffix('.obj')
        if not obj.exists():
            continue
        with sidecar.open(encoding='utf-8') as stream:
            header = stream.read(1024)
        match = re.search(r'"fileDataID"\s*:\s*(\d+)', header)
        if match is None:
            raise ValueError(f'No model ID in {sidecar}')
        models.setdefault(int(match[1]), obj)
    return models


def light_effect_geosets(path):
    sidecar = path.with_suffix('.json')
    if not sidecar.exists():
        return set()
    data = json.loads(sidecar.read_text(encoding='utf-8'))
    if data.get('fileType') != 'm2':
        return set()
    sections = {}
    for unit in data.get('skin', {}).get('textureUnits', []):
        mode = data['materials'][unit['materialIndex']]['blendingMode']
        sections.setdefault(unit['skinSectionIndex'], set()).add(mode)
    # Holographic objects can consist entirely of additive surfaces.
    if not any(modes & {0, 1, 2} for modes in sections.values()):
        return set()
    return {f'Geoset{index}' for index, modes in sections.items() if modes <= {3, 4}}


def load_obj(path, scale=1, rotation=(0, 0, 0), rotation_order='ZYX', excluded_geosets=None):
    excluded_geosets = light_effect_geosets(path) if excluded_geosets is None else excluded_geosets
    vertices, faces = [], []
    groups = set()
    for line in path.read_text(encoding='utf-8-sig').splitlines():
        fields = line.split()
        if not fields:
            continue
        if fields[0] == 'v':
            vertices.append([float(v) for v in fields[1:4]])
        elif fields[0] == 'g':
            groups = set(fields[1:])
        elif fields[0] == 'f' and not groups & excluded_geosets:
            indices = [int(v.split('/')[0]) for v in fields[1:]]
            indices = [v - 1 if v > 0 else len(vertices) + v for v in indices]
            faces.extend((indices[0], indices[i], indices[i + 1]) for i in range(1, len(indices) - 1))
    if not vertices or not faces:
        raise ValueError('OBJ has no triangle geometry')
    vertices, faces = np.asarray(vertices), np.asarray(faces)
    if not np.isfinite(vertices).all() or faces.min() < 0 or faces.max() >= len(vertices):
        raise ValueError('OBJ has invalid vertices or face indices')
    if not np.isfinite(scale) or scale <= 0 or not np.isfinite(rotation).all():
        raise ValueError('Invalid initial scale or rotation')
    # Undo wow.export's (x, z, -y) conversion before applying the decor pose.
    vertices = vertices[:, [0, 2, 1]] * [1, -1, 1]
    vertices = Rotation.from_euler(rotation_order, rotation, degrees=True).apply(vertices) * scale
    mesh = trimesh.Trimesh(vertices, faces, process=False)
    mesh.remove_unreferenced_vertices()
    mesh.update_faces(mesh.nondegenerate_faces())
    mesh.remove_unreferenced_vertices()
    if mesh.is_empty:
        raise ValueError('OBJ has no nondegenerate triangles')
    return mesh


def lua(value):
    if isinstance(value, bool):
        return 'true' if value else 'false'
    if isinstance(value, str):
        return '"' + value.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r', '\\r') + '"'
    if isinstance(value, (list, tuple)):
        return '{' + ','.join(lua(v) for v in value) + '}'
    if isinstance(value, dict):
        return '{' + ','.join(f'{k}={lua(v)}' for k, v in value.items()) + '}'
    if isinstance(value, (int, np.integer)):
        return str(value)
    if not np.isfinite(value):
        raise ValueError('Nonfinite output')
    return format(float(value), '.7g')


def process_item(job):
    row, path, settings, cache, review = job
    started = time.perf_counter()
    try:
        content = path.read_bytes()
        excluded = light_effect_geosets(path) if settings['excludeLightEffects'] else set()
        key = hashlib.sha256(content + json.dumps([row, settings, ALGORITHM_VERSION, sorted(excluded)], sort_keys=True).encode()).hexdigest()
        cached = cache / f'{key}.json'
        cached_model = cache / f'{key}.npz'
        model_path = review / 'models' / f'{row["ID"]}.npz'
        item_path = review / 'items' / f'{row["ID"]}.json'
        if cached.exists() and cached_model.exists():
            entry = json.loads(cached.read_text())
            temporary = model_path.with_suffix('.npz.tmp')
            shutil.copyfile(cached_model, temporary)
            temporary.replace(model_path)
            item_path.write_text(json.dumps(entry, separators=(',', ':')))
            return int(row['ID']), entry, time.perf_counter() - started, True, None
        rotation = [float(row[f'InitialRotation_{i}']) for i in range(3)]
        mesh = load_obj(path, float(row['InitialScale']), rotation, settings['rotationOrder'], excluded)
        geometry = MeshApproximator(max_parts=settings['maxParts'], resolution=settings['resolution'],
                                    max_vertices=settings['maxVertices'], min_gain=settings['minGain'],
                                    max_edges=settings['maxEdges']).approximate(mesh)
        entry = {'name': row['Name_lang'], 'modelFileDataID': int(row['ModelFileDataID']),
                 'initialScale': float(row['InitialScale']), 'initialRotation': rotation,
                 'excludedEffectGeosets': sorted(excluded), **geometry}
        temporary = cached.with_suffix('.json.tmp')
        temporary.write_text(json.dumps(entry, separators=(',', ':')))
        temporary.replace(cached)
        temporary = cached_model.with_suffix('.npz.tmp')
        with temporary.open('wb') as stream:
            np.savez_compressed(stream, vertices=(mesh.vertices - geometry['modelCenter']).astype(np.float32),
                                faces=mesh.faces.astype(np.uint32))
        temporary.replace(cached_model)
        temporary = model_path.with_suffix('.npz.tmp')
        shutil.copyfile(cached_model, temporary)
        temporary.replace(model_path)
        item_path.write_text(json.dumps(entry, separators=(',', ':')))
        return int(row['ID']), entry, time.perf_counter() - started, False, None
    except Exception as error:
        return int(row['ID']), None, time.perf_counter() - started, False, f'{type(error).__name__}: {error}'


def read_building_blocks(path):
    from lupa.lua51 import LuaRuntime, lua_type

    def convert(value):
        if lua_type(value) != 'table':
            return value
        fields = {key: convert(field) for key, field in value.items()}
        if set(fields) == set(range(1, len(fields) + 1)):
            return [fields[i] for i in range(1, len(fields) + 1)]
        return fields

    runtime = LuaRuntime()
    state = runtime.table()
    runtime.execute(path.read_text(encoding='utf-8'), 'MouseHousingTools', state)
    groups, profiles = convert(state['BuildingBlockGroups']), convert(state['BuildingBlocks'])
    if not groups or not profiles:
        raise ValueError('BuildingBlocks.lua must define groups and item profiles')
    ids = [decor_id for group in groups for decor_id in group['items']]
    if len(ids) != len(set(ids)) or set(ids) != set(profiles):
        raise ValueError('Building block groups must list each profile exactly once')
    return groups, profiles


def validate_entries(entries):
    for decor_id, entry in entries.items():
        if not entry.get('name') or not entry.get('parts') or len(entry['dimensions']) != 3:
            raise ValueError(f'Incomplete geometry for decor {decor_id}')
        edges = 0
        for part in entry['parts']:
            vertices = np.asarray(part['vertices'], dtype=float)
            if vertices.ndim != 2 or vertices.shape[1] != 3 or not np.isfinite(vertices).all():
                raise ValueError(f'Invalid vertices for decor {decor_id}')
            for face in part['faces']:
                if len(face) < 3 or min(face) < 1 or max(face) > len(vertices):
                    raise ValueError(f'Invalid face for decor {decor_id}')
            edges += len({tuple(sorted((a, b))) for face in part['faces']
                          for a, b in zip(face, face[1:] + face[:1])})
        if edges != entry['edgeCount'] or not np.all(np.isfinite(entry['dimensions'])) or min(entry['dimensions']) <= 0:
            raise ValueError(f'Invalid dimensions or edge count for decor {decor_id}')


BOX_CORNERS = np.array([[x, y, z] for x in (0, 1) for y in (0, 1) for z in (0, 1)])


def short(value):
    return round(float(value), 4) + 0.0


def lua_part(part):
    vertices = np.asarray(part['vertices'], dtype=float)
    low, high = vertices.min(axis=0), vertices.max(axis=0)
    corners = low + BOX_CORNERS * (high - low)
    if len(vertices) == 8 and all(np.abs(vertices - corner).sum(axis=1).min() < 1e-6 for corner in corners):
        return {'box': [short(v) for v in (*low, *high)]}
    return {'vertices': [[short(v) for v in vertex] for vertex in vertices], 'faces': part['faces']}


# The addon only reads these, so the rest stays in the review data. Names come from the game.
def lua_entry(entry):
    width, depth, height = entry['dimensions']
    dimensions = [float(format(v, '.4g')) for v in (depth, width, height)]
    parts = [{'vertices': [[y, -x, z] for x, y, z in part['vertices']], 'faces': part['faces']}
             for part in entry['parts']]
    # The game resizes an item around its model's origin. It's stored from the middle of the box.
    x, y, z = entry['modelCenter']
    origin = [short(-y), short(x), short(-z)]
    return {'dimensions': dimensions, 'origin': origin, 'parts': [lua_part(p) for p in parts]}

def packed(entry):
    fields = [' '.join(lua(v) for v in [*entry['dimensions'], *entry['origin']])]
    for part in entry['parts']:
        if 'box' in part:
            fields.append(' '.join(lua(v) for v in part['box']))
        else:
            corners = ' '.join(lua(v) for vertex in part['vertices'] for v in vertex)
            fields.append(';'.join([corners, *(' '.join(map(str, face)) for face in part['faces'])]))
    return '|'.join(fields)


def write_lua(path, entries, settings, groups):
    entries = {decor_id: entry for decor_id, entry in entries.items() if not is_dnt(entry['name'])}
    validate_entries(entries)
    block_ids = [decor_id for group in groups for decor_id in group['items']]
    sections = [(group['name'], [(decor_id, entries[decor_id]) for decor_id in group['items'] if decor_id in entries])
                for group in groups]
    sections.append(('Furniture', sorted((decor_id, entry) for decor_id, entry in entries.items() if decor_id not in block_ids)))
    lines = ['local _, MHT = ...', '', '-- Generated by integrations/wow/build_item_catalog.py.',
             'local blocks = assert(MHT.BuildingBlocks, "Load BuildingBlocks.lua before ItemCatalog.lua")',
             'MHT.ItemGeometry = {', f'    version = {ALGORITHM_VERSION},',
             f'    settings = {lua(settings)},', '    items = {},', '}', 'local items = MHT.ItemGeometry.items', '']
    for name, section in sections:
        lines.extend([f'-- {name}', ''])
        lines.extend(f'items[{decor_id}] = {lua(packed(lua_entry(entry)))}' for decor_id, entry in section)
        lines.append('')
    pile_aside = ','.join(f'[{decor_id}]=true' for decor_id in sorted(PILE_ASIDE) if decor_id in entries)
    lines.extend(['-- Piles of these items always move copies aside.', f'local pileAside = {{{pile_aside}}}', '',
                  'local unpackItem = assert(MHT.ItemProfiles, "Load ItemProfiles.lua before ItemCatalog.lua").Unpack',
                  'local catalog = {}', 'MHT.ItemCatalog = catalog', '',
                  'local function withGeometry(profile, decorID)',
                  '    local geometry = unpackItem(items[decorID])',
                  '    profile.dimensions = profile.dimensions or geometry.dimensions',
                  '    profile.geometry = geometry', '    profile.pileAside = pileAside[decorID]', '    return profile',
                  'end', '',
                  'for _, group in ipairs(MHT.BuildingBlockGroups) do',
                  '    for _, decorID in ipairs(group.items) do',
                  '        local profile = assert(blocks[decorID], "Missing building block profile")',
                  '        profile.buildingBlock = group.id',
                  '        catalog[decorID] = items[decorID] and withGeometry(profile, decorID) or profile',
                  '    end', 'end', '',
                  '-- Other items are unpacked the first time they are looked up.',
                  'setmetatable(catalog, { __index = function(_, decorID)',
                  '    if not items[decorID] then return end',
                  '    local profile = withGeometry({}, decorID)',
                  '    catalog[decorID] = profile', '    return profile', 'end })', ''])
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + '.tmp')
    temporary.write_text('\n'.join(lines), encoding='utf-8')
    temporary.replace(path)


def prepared_entries(folder):
    index = json.loads((folder / 'index.json').read_text())
    if not index['items']:
        raise ValueError('Prepared catalog has no items')
    entries = {int(item['id']): json.loads((folder / 'items' / f'{item["id"]}.json').read_text())
               for item in index['items']}
    entries = {decor_id: entry for decor_id, entry in entries.items() if not is_dnt(entry['name'])}
    validate_entries(entries)
    return entries, index['settings']


def main():
    parser = argparse.ArgumentParser(description='Build the WoW item geometry catalog while keeping building block calibration.',
                                     epilog='Install the wow-catalog extra for scipy and Lua support. '
                                     'BuildingBlocks.lua is read-only input. Generated geometry fills missing dimensions; '
                                     'measured dimensions, pivots and rotation axes take precedence.')
    parser.add_argument('--export', type=Path, help='wow.export build folder containing decor/*.obj and *.json')
    parser.add_argument('--decor-table', type=Path, help='HouseDecor CSV from the same game build')
    parser.add_argument('--from-review', type=Path, help='Reuse previously computed review data without fitting again')
    parser.add_argument('--building-blocks', type=Path, default=DEFAULT_BLOCKS)
    parser.add_argument('--out', type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument('--cache', type=Path, default=WORKSPACE / 'fitting-cache/item-geometry')
    parser.add_argument('--review-dir', type=Path, default=WORKSPACE / 'output/item-geometry-review')
    parser.add_argument('--report', type=Path, default=WORKSPACE / 'output/item-catalog.report.json')
    parser.add_argument('--max-edges', type=int, default=32)
    parser.add_argument('--max-parts', type=int, default=8)
    parser.add_argument('--max-vertices', type=int, default=16)
    parser.add_argument('--resolution', type=int, default=24)
    parser.add_argument('--min-gain', type=float, default=.015)
    parser.add_argument('--include-light-effects', action='store_true')
    parser.add_argument('--rotation-order', choices=['ZYX', 'xyz'], default='ZYX',
                        help='Assumed InitialRotation convention; verify rotated items in game')
    parser.add_argument('--workers', type=int, default=1)
    parser.add_argument('--ids', type=int, nargs='+')
    parser.add_argument('--limit', type=int)
    args = parser.parse_args()
    if args.out.resolve() == args.building_blocks.resolve():
        parser.error('Output cannot replace the building block calibration file')
    if (args.ids or args.limit) and args.out.resolve() == DEFAULT_OUTPUT.resolve():
        parser.error('Use --out for a partial catalog')
    if args.workers < 1 or args.limit is not None and args.limit < 1:
        parser.error('Workers and limit must be positive')
    MeshApproximator(args.max_edges, args.max_parts, args.max_vertices, args.resolution, args.min_gain)
    groups, profiles = read_building_blocks(args.building_blocks)
    started = time.perf_counter()
    missing, failures, timings = [], [], []
    if args.from_review:
        if args.ids or args.limit or args.export or args.decor_table:
            parser.error('--from-review exports the prepared catalog as a whole')
        entries, settings = prepared_entries(args.from_review)
    else:
        if not args.export or not args.decor_table:
            parser.error('Provide --export and --decor-table, or --from-review')
        models = exported_models(args.export / 'decor')
        with args.decor_table.open(newline='', encoding='utf-8-sig') as stream:
            rows = sorted(csv.DictReader(stream), key=lambda row: int(row['ID']))
        if args.ids:
            unknown = set(args.ids) - {int(row['ID']) for row in rows}
            if unknown:
                parser.error(f'Unknown decor IDs: {sorted(unknown)}')
            rows = [row for row in rows if int(row['ID']) in args.ids]
        rows = [row for row in rows if not is_dnt(row['Name_lang'])]
        missing = [int(row['ID']) for row in rows if int(row['ModelFileDataID']) not in models]
        rows = [row for row in rows if int(row['ModelFileDataID']) in models]
        if args.limit:
            rows = rows[:args.limit]
        if not rows:
            parser.error('No exported models matched the decor table')
        settings = {'maxParts': args.max_parts, 'maxVertices': args.max_vertices, 'resolution': args.resolution,
                    'minGain': args.min_gain, 'rotationOrder': args.rotation_order, 'maxEdges': args.max_edges,
                    'excludeLightEffects': not args.include_light_effects}
        args.cache.mkdir(parents=True, exist_ok=True)
        for directory in ('items', 'models'):
            (args.review_dir / directory).mkdir(parents=True, exist_ok=True)
        jobs = [(row, models[int(row['ModelFileDataID'])], settings, args.cache, args.review_dir) for row in rows]
        print(f'Matched {len(rows)} decor; {len(missing)} missing exports; {args.workers} workers.', flush=True)
        entries = {}
        pool = ProcessPoolExecutor(args.workers) if args.workers > 1 else None
        try:
            results = pool.map(process_item, jobs) if pool else map(process_item, jobs)
            for index, (decor_id, entry, seconds, cached, error) in enumerate(results, 1):
                timings.append(seconds)
                if error:
                    failures.append({'decorID': decor_id, 'error': error})
                    print(f'FAILED {decor_id}: {error.splitlines()[0]}', flush=True)
                else:
                    entries[decor_id] = entry
                if index % 25 == 0 or index == len(jobs):
                    elapsed = time.perf_counter() - started
                    eta = elapsed / index * (len(jobs) - index)
                    print(f'{index}/{len(jobs)}; {elapsed:.1f}s elapsed; ETA {eta / 60:.1f} min', flush=True)
        finally:
            if pool:
                pool.shutdown()
    report = {'settings': settings, 'items': len(entries), 'missingExportIDs': missing, 'failures': failures,
              'buildingBlocks': str(args.building_blocks), 'buildingBlockIDs': list(profiles),
              'elapsedSeconds': time.perf_counter() - started, 'itemSeconds': timings}
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + '\n')
    if failures:
        raise SystemExit(f'{len(failures)} failed items; kept previous Lua file. See {args.report}')
    write_lua(args.out, entries, settings, groups)
    if not args.from_review:
        index = [{'id': key, 'name': entry['name'], 'edges': entry['edgeCount'],
                  'parts': len(entry['parts']), 'budgetLimited': entry['budgetLimited']} for key, entry in entries.items()]
        temporary = args.review_dir / 'index.json.tmp'
        temporary.write_text(json.dumps({'settings': settings, 'items': index}, separators=(',', ':')))
        temporary.replace(args.review_dir / 'index.json')
    print(f'Wrote {args.out}: {len(entries)} items; calibration kept in {args.building_blocks}', flush=True)


if __name__ == '__main__':
    main()

