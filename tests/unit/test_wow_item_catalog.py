import importlib.util
import csv
import json
from pathlib import Path
import subprocess
import sys

from lupa.lua51 import LuaRuntime, lua_type
import numpy as np
import pytest
import trimesh

from mesh_to_housing.approximation import MeshApproximator


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / 'integrations/wow/build_item_catalog.py'
ADDON = ROOT / 'integrations/wow/MouseHousingTools'
spec = importlib.util.spec_from_file_location('wow_item_catalog', SCRIPT)
builder = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = builder
spec.loader.exec_module(builder)


def load_catalog():
    runtime = LuaRuntime(unpack_returned_tuples=True)
    state = runtime.table()
    for name in ('Util.lua', 'Items/ItemProfiles.lua', 'Items/RotationAxes.lua',
                 'Items/BuildingBlocks.lua', 'Items/ResizeModes.lua', 'Items/ItemCatalog.lua'):
        runtime.execute((ADDON / name).read_text(), 'MouseHousingTools', state)
    return runtime, state


def profile_code(runtime, state):
    for name in ('Util.lua', 'Items/ItemProfiles.lua'):
        runtime.execute((ADDON / name).read_text(), 'MHT', state)


def test_generated_catalog_keeps_every_logged_calibration_value():
    runtime, state = load_catalog()
    profile = state['ItemCatalog'][23553]
    expected = {'x': {'x': .8, 'y': 0, 'z': .17}, 'y': {'x': 0, 'y': .8, 'z': .17},
                'z': {'x': .8, 'y': .8, 'z': 0}}
    for ring, coordinates in expected.items():
        assert dict(profile['pivots'][ring].items()) == coordinates
    assert dict(profile['resizePivot'].items()) == {'x': -1, 'y': -1, 'z': -.2}
    assert dict(profile['rotationAxes']['x'].items()) == {'axis': 'y', 'sign': -1}
    assert dict(profile['rotationAxes']['y'].items()) == {'axis': 'x', 'sign': 1}
    assert dict(profile['rotationAxes']['z'].items()) == {'axis': 'z', 'sign': 1}
    assert list(profile['dimensions'].values()) == [2.0073, 2.0073, .4348]
    assert list(state['ItemCatalog'][23559]['dimensions'].values()) == [.8, .8, 1.8]
    assert profile['geometry']['dimensions'][1] != 2
    assert len(list(state['ItemGeometry']['items'].keys())) == 2551
    assert state['ItemCatalog'][494]['name'] is None
    assert state['ItemCatalog'][23553]['name'] == 'Small Wooden Floor Tile'
    assert len(list(state['BuildingBlocks'].keys())) == 12
    calibrated = {key for key, block in state['BuildingBlocks'].items() if block['pivots']}
    assert calibrated == set(state['BuildingBlocks'].keys())
    assert state['ItemCatalog'][494]['pivots'] is None
    assert len(state['ItemCatalog'][494]['geometry']['parts']) == 2
    assert runtime.eval('function(m) return m.ItemCatalog[23553] == m.BuildingBlocks[23553] end')(state)


def test_unlogged_items_resize_from_the_side_they_hang_or_stand_on():
    _, state = load_catalog()
    profiles = state['ItemProfiles']
    pivot = lambda decor_id: dict(profiles.ResizePivot(decor_id).items())
    size = lambda decor_id: list(state['ItemCatalog'][decor_id]['dimensions'].values())
    modes = {494: 'floor', 388: 'wall', 5131: 'wall', 726: 'ceiling', 1455: 'ceiling', 26939: 'ceiling', 26937: 'side', 7700: 'middle', 1462: 'top-left', 1488: 'wall', 389: 'floor', 1748: 'floor', 10778: 'floor'}
    assert {decor_id: profiles.ResizeMode(decor_id) for decor_id in modes} == modes
    assert pivot(494) == {'x': 0, 'y': 0, 'z': -size(494)[2] / 2}
    assert pivot(388) == {'x': 0, 'y': size(388)[1] / 2, 'z': 0}
    assert pivot(726) == {'x': 0, 'y': 0, 'z': size(726)[2] / 2}
    assert pivot(26937) == {'x': -size(26937)[0] / 2, 'y': 0, 'z': 0}
    assert pivot(1462) == {'x': -size(1462)[0] / 2, 'y': 0, 'z': size(1462)[2] / 2}
    assert pivot(7700) == {'x': 0, 'y': 0, 'z': 0}
    assert pivot(11892) == {'x': 0, 'y': 0, 'z': pytest.approx(-.55 * size(11892)[2])}
    assert pivot(8917) == {'x': 0, 'y': 0, 'z': pytest.approx(.33 * size(8917)[2])}
    assert pivot(23553) == {'x': -1, 'y': -1, 'z': -.2}
    assert dict(profiles.Calibration(388)['resizePivot'].items()) == pivot(388)
    assert pivot(999999) == {'x': 0, 'y': 0, 'z': 0}
    assert all(state['ItemGeometry']['items'][decor_id] for decor_id in state['ResizeModes'].keys())
    named = {mode for mode in state['ResizeModes'].values() if lua_type(mode) != 'table'}
    assert named == {'wall', 'ceiling', 'side', 'middle', 'top-left'}


def test_building_blocks_are_grouped_before_furniture():
    _, state = load_catalog()
    groups = list(state['BuildingBlockGroups'].values())
    assert [group['name'] for group in groups] == ['Wooden tiles', 'Columns', 'Stairs', 'Half-tiles']
    source = (ADDON / 'Items/ItemCatalog.lua').read_text()
    ids = [decor_id for group in groups for decor_id in group['items'].values()]
    furniture = source.index('-- Furniture')
    locations = [source.index(f'items[{decor_id}] =') for decor_id in ids]
    assert locations == sorted(locations)
    assert max(locations) < furniture
    manifest = (ADDON / 'MouseHousingTools.toc').read_text()
    assert manifest.index('Items\\BuildingBlocks.lua') < manifest.index('Items\\ItemCatalog.lua')


def test_regeneration_keeps_calibration_source_and_uses_updated_measurements(tmp_path):
    blocks = tmp_path / 'BuildingBlocks.lua'
    blocks.write_text('local _, m = ...; m.BuildingBlockGroups = {{id="test",name="Test",items={42}}}; '
                      'm.BuildingBlocks = {[42]={dimensions={8,6,4},pivots={x={x=7,y=8,z=9}}}}')
    original = blocks.read_bytes()
    review = tmp_path / 'review'
    (review / 'items').mkdir(parents=True)
    entry = {'name': 'Test box', **MeshApproximator().approximate(trimesh.creation.box((4, 3, 2)))}
    (review / 'items/42.json').write_text(json.dumps(entry))
    (review / 'index.json').write_text(json.dumps({'settings': {'maxEdges': 32}, 'items': [{'id': 42}]}))
    output = tmp_path / 'ItemCatalog.lua'
    command = [sys.executable, str(SCRIPT), '--from-review', str(review), '--building-blocks', str(blocks),
               '--out', str(output), '--report', str(tmp_path / 'report.json')]
    result = subprocess.run(command, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert blocks.read_bytes() == original
    runtime = LuaRuntime()
    state = runtime.table()
    profile_code(runtime, state)
    runtime.execute(blocks.read_text(), 'MHT', state)
    runtime.execute(output.read_text(), 'MHT', state)
    assert state['ItemCatalog'][42]['pivots']['x']['x'] == 7
    assert list(state['ItemCatalog'][42]['dimensions'].values()) == [8, 6, 4]
    blocks.write_text(blocks.read_text().replace('x=7', 'x=17'))
    result = subprocess.run(command, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    state = runtime.table()
    profile_code(runtime, state)
    runtime.execute(blocks.read_text(), 'MHT', state)
    runtime.execute(output.read_text(), 'MHT', state)
    assert state['ItemCatalog'][42]['pivots']['x']['x'] == 17


def test_export_cannot_replace_calibration_or_publish_a_partial_default_catalog(tmp_path):
    original = builder.DEFAULT_BLOCKS.read_bytes()
    result = subprocess.run([sys.executable, str(SCRIPT), '--out', str(builder.DEFAULT_BLOCKS)],
                            capture_output=True, text=True)
    assert result.returncode != 0
    assert 'cannot replace' in result.stderr
    assert builder.DEFAULT_BLOCKS.read_bytes() == original
    catalog = builder.DEFAULT_OUTPUT.read_bytes()
    result = subprocess.run([sys.executable, str(SCRIPT), '--ids', '23553'], capture_output=True, text=True)
    assert result.returncode != 0
    assert 'partial catalog' in result.stderr
    assert builder.DEFAULT_OUTPUT.read_bytes() == catalog


def test_missing_review_item_keeps_the_previous_catalog(tmp_path):
    review = tmp_path / 'review'
    review.mkdir()
    (review / 'index.json').write_text('{"settings":{},"items":[{"id":42}]}')
    output = tmp_path / 'ItemCatalog.lua'
    output.write_text('previous catalog')
    result = subprocess.run([sys.executable, str(SCRIPT), '--from-review', str(review), '--out', str(output),
                             '--report', str(tmp_path / 'report.json')], capture_output=True, text=True)
    assert result.returncode != 0
    assert output.read_text() == 'previous catalog'


@pytest.mark.parametrize('source', ['review', 'export'])
def test_dnt_items_are_excluded_from_both_catalog_inputs(tmp_path, source):
    names = {42: 'Public box', 43: '[DNT] Hidden box', 44: '{dNt] Hidden variant'}
    if source == 'review':
        review = tmp_path / 'review'
        (review / 'items').mkdir(parents=True)
        entry = {'name': names[42], **MeshApproximator().approximate(trimesh.creation.box())}
        for decor_id, name in names.items():
            (review / 'items' / f'{decor_id}.json').write_text(json.dumps(entry if decor_id == 42 else {'name': name}))
        (review / 'index.json').write_text(json.dumps({'settings': {'maxEdges': 32},
                                                      'items': [{'id': key} for key in names]}))
        arguments = ['--from-review', str(review)]
    else:
        decor = tmp_path / 'export/decor'
        decor.mkdir(parents=True)
        (decor / 'box.obj').write_text(trimesh.creation.box().export(file_type='obj'))
        (decor / 'box.json').write_text('{"fileDataID":42}')
        table = tmp_path / 'decor.csv'
        rows = [dict(ID=key, Name_lang=name, ModelFileDataID=key, InitialScale=1,
                     InitialRotation_0=0, InitialRotation_1=0, InitialRotation_2=0) for key, name in names.items()]
        with table.open('w', newline='') as stream:
            writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
        arguments = ['--export', str(decor.parent), '--decor-table', str(table),
                     '--cache', str(tmp_path / 'cache'), '--review-dir', str(tmp_path / 'review')]
    output, report = tmp_path / 'ItemCatalog.lua', tmp_path / 'report.json'
    result = subprocess.run([sys.executable, str(SCRIPT), *arguments, '--out', str(output), '--report', str(report)],
                            capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    runtime = LuaRuntime()
    state = runtime.table()
    profile_code(runtime, state)
    runtime.execute(builder.DEFAULT_BLOCKS.read_text(), 'MHT', state)
    runtime.execute(output.read_text(), 'MHT', state)
    assert list(state['ItemGeometry']['items'].keys()) == [42]
    data = json.loads(report.read_text())
    assert data['items'] == 1 and data['missingExportIDs'] == [] and data['failures'] == []


def test_failed_asset_batch_preserves_previous_catalog_and_calibration(tmp_path):
    decor = tmp_path / 'export/decor'
    decor.mkdir(parents=True)
    (decor / 'bad.obj').write_text('v nan 0 0\nf 1 1 1\n')
    (decor / 'bad.json').write_text('{"fileDataID":123}')
    table = tmp_path / 'decor.csv'
    row = dict(ID=42, Name_lang='Bad', ModelFileDataID=123, InitialScale=1,
               InitialRotation_0=0, InitialRotation_1=0, InitialRotation_2=0)
    with table.open('w', newline='') as stream:
        writer = csv.DictWriter(stream, fieldnames=list(row))
        writer.writeheader()
        writer.writerow(row)
    output = tmp_path / 'ItemCatalog.lua'
    output.write_text('previous catalog')
    original = builder.DEFAULT_BLOCKS.read_bytes()
    result = subprocess.run([sys.executable, str(SCRIPT), '--export', str(decor.parent), '--decor-table', str(table),
                             '--out', str(output), '--cache', str(tmp_path / 'cache'),
                             '--review-dir', str(tmp_path / 'review'), '--report', str(tmp_path / 'report.json')],
                            capture_output=True, text=True)
    assert result.returncode != 0
    assert '1 failed items' in result.stderr
    assert output.read_text() == 'previous catalog'
    assert builder.DEFAULT_BLOCKS.read_bytes() == original


def test_obj_frame_scale_pose_and_unused_vertices(tmp_path):
    path = tmp_path / 'mesh.obj'
    path.write_text('v 0 0 0\nv 2 0 0\nv 2 0 -3\nv 0 0 -3\nv 999 999 999\nf -5 -4 -3 -2\n')
    mesh = builder.load_obj(path, scale=2, rotation=(90, 0, 0))
    np.testing.assert_allclose(mesh.bounds, [[-6, 0, 0], [0, 4, 0]], atol=1e-12)
    assert len(mesh.faces) == 2
    geometry = MeshApproximator().approximate(mesh)
    assert len(geometry['parts']) == 1
    assert np.isfinite(geometry['parts'][0]['vertices']).all()



def effect_fixture(tmp_path):
    path = tmp_path / 'lamp.obj'
    path.write_text('v 0 0 0\nv 1 0 0\nv 0 1 0\nv 0 0 1\n'
                    'v 20 0 0\nv 21 0 0\nv 20 1 0\nv 20 0 1\n'
                    'g Geoset0\nusemtl shared_texture\nf 1 3 2\nf 1 2 4\nf 2 3 4\nf 3 1 4\n'
                    'g Geoset1\nusemtl shared_texture\nf 5 7 6\nf 5 6 8\nf 6 7 8\nf 7 5 8\n')
    metadata = {'fileType': 'm2', 'fileDataID': 123, 'materials': [{'blendingMode': 0}, {'blendingMode': 4}],
                'skin': {'textureUnits': [{'skinSectionIndex': 0, 'materialIndex': 0},
                                           {'skinSectionIndex': 1, 'materialIndex': 1}]}}
    path.with_suffix('.json').write_text(json.dumps(metadata))
    return path, metadata



def test_effects_are_filtered_by_geoset_even_with_a_shared_texture(tmp_path):
    path, _ = effect_fixture(tmp_path)
    mesh = builder.load_obj(path)
    assert len(mesh.faces) == 4
    assert mesh.bounds[1, 0] == 1
    assert len(builder.load_obj(path, excluded_geosets=set()).faces) == 8



@pytest.mark.parametrize('mode', [0, 1, 2])
def test_effect_overlay_does_not_remove_solid_or_glass_geometry(tmp_path, mode):
    path, metadata = effect_fixture(tmp_path)
    metadata['materials'].append({'blendingMode': mode})
    metadata['skin']['textureUnits'].append({'skinSectionIndex': 1, 'materialIndex': 2})
    path.with_suffix('.json').write_text(json.dumps(metadata))
    assert len(builder.load_obj(path).faces) == 8



def test_pure_holographic_objects_keep_their_geometry(tmp_path):
    path, metadata = effect_fixture(tmp_path)
    metadata['materials'][0]['blendingMode'] = 4
    path.with_suffix('.json').write_text(json.dumps(metadata))
    assert len(builder.load_obj(path).faces) == 8



def test_effect_filter_changes_invalidate_cache_and_restore_matching_source_mesh(tmp_path):
    path, metadata = effect_fixture(tmp_path)
    cache, review = tmp_path / 'cache', tmp_path / 'review'
    cache.mkdir()
    for directory in ('items', 'models'):
        (review / directory).mkdir(parents=True, exist_ok=True)
    row = dict(ID='42', Name_lang='Lamp', ModelFileDataID='123', InitialScale='1',
               InitialRotation_0='0', InitialRotation_1='0', InitialRotation_2='0')
    settings = dict(maxParts=8, maxVertices=16, resolution=24, minGain=.015,
                    rotationOrder='ZYX', maxEdges=32, excludeLightEffects=True)
    first = builder.process_item((row, path, settings, cache, review))
    assert first[4] is None
    assert first[1]['dimensions'][0] == 1
    metadata['skin']['textureUnits'][1]['materialIndex'] = 0
    path.with_suffix('.json').write_text(json.dumps(metadata))
    second = builder.process_item((row, path, settings, cache, review))
    assert second[4] is None and not second[3]
    assert second[1]['dimensions'][0] == 21
    metadata['skin']['textureUnits'][1]['materialIndex'] = 1
    path.with_suffix('.json').write_text(json.dumps(metadata))
    third = builder.process_item((row, path, settings, cache, review))
    assert third[4] is None and third[3]
    with np.load(review / 'models/42.npz') as source:
        assert np.ptp(source['vertices'][:, 0]) == 1



def test_lua_output_keeps_only_what_the_addon_reads_and_writes_boxes_as_corners():
    entry = {'name': 'Test box', **MeshApproximator().approximate(trimesh.creation.box((4, 3, 2)))}
    written = builder.lua_entry(entry)
    assert set(written) == {'dimensions', 'parts'}
    assert builder.lua_entry({**entry, 'dimensions': [4.074892, 4.184e-05, 1]})['dimensions'] == [4.184e-05, 4.075, 1]
    assert written['parts'] == [{'box': [-.5, -.5, -.5, .5, .5, .5]}]
    turned = np.asarray(entry['parts'][0]['vertices']) @ trimesh.transformations.rotation_matrix(.3, [0, 0, 1])[:3, :3].T
    part = builder.lua_part({'vertices': (turned / 3).tolist(), 'faces': entry['parts'][0]['faces']})
    assert set(part) == {'vertices', 'faces'}
    assert all(value == round(value, 4) for vertex in part['vertices'] for value in vertex)


def test_items_turn_from_facing_plus_x_to_facing_minus_y():
    # A wide, shallow item whose front half is a low step along +X, the way WoW models face.
    entry = {'dimensions': [1, 2, 3], 'parts': [
        {'vertices': [[x, y, z] for x in (-.5, .5) for y in (-.5, .5) for z in (-.5, .5)],
         'faces': [[1, 2, 4, 3]]},
        {'vertices': [[x, y, z] for x in (.25, .5) for y in (-.5, .5) for z in (-.5, 0)],
         'faces': [[1, 2, 4, 3]]}]}
    written = builder.lua_entry(entry)
    assert written['dimensions'] == [2, 1, 3], 'Width and depth swap'
    assert written['parts'][0] == {'box': [-.5, -.5, -.5, .5, .5, .5]}
    assert written['parts'][1] == {'box': [-.5, -.5, -.5, .5, -.25, 0]}, 'The front ends up toward -Y'


def test_box_parts_outline_like_the_same_box_written_out():
    runtime, state = load_catalog()
    outlines = state['ItemProfiles']['Outlines']
    box = runtime.eval('{ dimensions = { 2, 4, 6 }, geometry = { parts = { { box = { -.5, -.5, -.5, .5, .25, .5 } } } } }')
    corners = [[x, y, z] for x in (-.5, .5) for y in (-.5, .25) for z in (-.5, .5)]
    faces = [[5, 1, 3, 7], [6, 2, 1, 5], [8, 6, 5, 7], [3, 1, 2, 4], [7, 3, 4, 8], [4, 2, 6, 8]]
    full = runtime.eval('function(v, f) return { dimensions = { 2, 4, 6 }, geometry = { parts = { { vertices = v, faces = f } } } } end')(
        runtime.table_from([runtime.table_from(c) for c in corners]), runtime.table_from([runtime.table_from(f) for f in faces]))
    a, b = outlines(box)[1], outlines(full)[1]
    assert [dict(v.items()) for v in a['vertices'].values()] == [dict(v.items()) for v in b['vertices'].values()]
    assert len(a['edges']) == len(b['edges']) == 12


def test_packed_items_unpack_to_the_same_size_and_parts():
    _, state = load_catalog()
    box = MeshApproximator().approximate(trimesh.creation.box((4, 3, 2)))['parts'][0]
    turned = np.asarray(box['vertices']) @ trimesh.transformations.rotation_matrix(.3, [0, 0, 1])[:3, :3].T / 3
    turned_part = builder.lua_part({'vertices': turned.tolist(), 'faces': box['faces']})
    expected = {'dimensions': [4.075, 4.184e-05, 1], 'parts': [turned_part, {'box': [-.5, -.5, -.5, .5, .25, .5]}]}
    geometry = state['ItemProfiles']['Unpack'](builder.packed(expected))

    def plain(value):
        if lua_type(value) == 'table':
            return [plain(item) for item in value.values()] if 1 in value else {k: plain(v) for k, v in value.items()}
        return value
    assert plain(geometry) == expected
