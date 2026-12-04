from pathlib import Path

from lupa.lua51 import LuaRuntime
import pytest


ADDON = Path(__file__).resolve().parents[2] / 'integrations/wow/MouseHousingTools'


@pytest.fixture
def harness():
    lua = LuaRuntime(unpack_returned_tuples=True)
    state = lua.table()
    for path in ('Util.lua', 'Geometry/Rotation.lua', 'Geometry/Plan.lua', 'Geometry/HiddenLines.lua',
                 'Shapes/Layout.lua', 'Shapes/Stairs.lua', 'Shapes/Arch.lua', 'Shapes/Circle.lua',
                 'Shapes/Dome.lua', 'Shapes/Cone.lua', 'Shapes/Tree.lua', 'Items/ItemProfiles.lua',
                 'Items/RotationAxes.lua', 'Items/BuildingBlocks.lua', 'Items/ResizeModes.lua', 'Items/ItemCatalog.lua',
                 'UI/Tabs/ShapePanel.lua', 'UI/Window.lua', 'UI/Preview.lua'):
        lua.execute((ADDON / path).read_text(), 'MHT', state)
    h = lua.execute('''
        local m = ...
        local h = { m = m, active = true }
        m.Housing = { Active = function() return h.active end, Selected = function() return h.selected end }
        local w = { settings = m.Layout.Load({}), uiState = {}, refreshes = 0, locked = false }
        function w:Locked() return self.locked end
        function w:SetStatus(message) self.status = message end
        function w:Refresh()
            self.refreshes = self.refreshes + 1
            self.plan, self.reason = self.panel:Plan()
        end
        w.panel = setmetatable({ window = w }, m.ShapePanel)
        h.window, h.panel = w, w.panel
        function h:Select(id) self.selected = id and { decorID = id } or nil end
        return h
    ''', state)
    return lua, h


def test_toggle_uses_the_selected_item_for_every_shape_and_restores_defaults(harness):
    _, h = harness
    panel, window, state = h['panel'], h['window'], h['m']
    h['Select'](h, 11160)
    panel['ToggleSelectedItem'](panel)
    assert window['uiState']['shapeItemID'] == 11160
    dimensions = list(state['ItemProfiles']['Dimensions'](11160).values())
    for shape in state['Layout']['ShapeOrder'].values():
        window['settings']['shape'] = shape
        result = panel['Plan'](panel)
        plan = result[0] if isinstance(result, tuple) else result
        assert list(plan['dimensions'].values()) == dimensions
        assert plan['decorID'] == plan['requires'] == 11160
        assert len(plan['items']) > 0
    panel['ToggleSelectedItem'](panel)
    assert window['uiState']['shapeItemID'] is None
    for shape in state['Layout']['ShapeOrder'].values():
        window['settings']['shape'] = shape
        result = panel['Plan'](panel)
        plan = result[0] if isinstance(result, tuple) else result
        expected = state['Layout']['Shapes'][shape]['Item'] or 23553
        assert plan['decorID'] == expected
        assert plan['requires'] is None


def test_deselecting_keeps_the_captured_item_and_new_selection_updates_it(harness):
    _, h = harness
    panel, window = h['panel'], h['window']
    h['Select'](h, 494)
    panel['ToggleSelectedItem'](panel)
    h['Select'](h, None)
    panel['WatchSelection'](panel)
    assert window['uiState']['shapeItemID'] == 494
    assert window['plan']['requires'] == 494
    h['Select'](h, 23557)
    panel['WatchSelection'](panel)
    assert window['uiState']['shapeItemID'] == 23557
    count = window['refreshes']
    panel['WatchSelection'](panel)
    assert window['refreshes'] == count


def test_missing_selection_unknown_items_and_locked_builds_keep_the_current_preview(harness):
    _, h = harness
    panel, window = h['panel'], h['window']
    panel['ToggleSelectedItem'](panel)
    assert window['uiState']['shapeItemID'] is None
    assert 'Select an item' in window['status']
    h['Select'](h, 494)
    panel['ToggleSelectedItem'](panel)
    h['Select'](h, 99999999)
    panel['WatchSelection'](panel)
    assert window['uiState']['shapeItemID'] == 494
    assert 'no known preview size' in window['status']
    window['locked'] = True
    panel['ToggleSelectedItem'](panel)
    assert window['uiState']['shapeItemID'] == 494
    window['locked'] = False
    panel['ToggleSelectedItem'](panel)
    h['active'] = False
    panel['ToggleSelectedItem'](panel)
    assert window['uiState']['shapeItemID'] is None


def test_computed_outlines_keep_parts_separate_and_scale_to_calibrated_dimensions(harness):
    lua, h = harness
    profiles = h['m']['ItemProfiles']
    chair = h['m']['ItemCatalog'][11160]
    parts = profiles['Outlines'](chair)
    assert len(parts) == 2
    assert sum(len(part['edges']) for part in parts.values()) == 24
    tile = h['m']['ItemCatalog'][23553]
    parts = profiles['Outlines'](tile)
    vertices = parts[1]['vertices']
    size = tile['dimensions']
    assert max(v['x'] for v in vertices.values()) == size[1] / 2
    assert max(v['z'] for v in vertices.values()) == size[3] / 2
    assert size[3] != tile['geometry']['dimensions'][3]
    fallback = profiles['Outlines'](lua.table(dimensions=lua.table_from([2, 3, 4])))
    assert len(fallback) == 1
    assert len(fallback[1]['edges']) == 12


def test_preview_passes_each_convex_part_to_the_hidden_line_renderer(harness):
    lua, h = harness
    h['Select'](h, 11160)
    h['panel']['ToggleSelectedItem'](h['panel'])
    lua.execute('''
        local h = ...
        local m = h.m
        local function node()
            return setmetatable({}, { __index = function() return function() end end })
        end
        local frame = node()
        function frame:GetWidth() return 600 end
        function frame:GetHeight() return 500 end
        function frame:CreateLine() return node() end
        m.Theme = { Colors = { preview = { 1, 1, 1, 1 } } }
        debugprofilestop = function() return 0 end
        GetTime = function() return 0 end
        local visible = m.HiddenLines.Visible
        m.HiddenLines.Visible = function(shapes, ...)
            h.drawn = shapes
            return visible(shapes, ...)
        end
        local preview = setmetatable({ plan = h.window.plan, frame = frame, compact = true,
            lines = {}, points = {}, originDot = node(), offText = node(), detailNote = node(), quality = "full", yaw = -.6, pitch = .55, zoom = 1, panX = 0, panY = 0 }, m.Preview)
        preview:Draw()
        h.lines = #preview.lines
    ''', h)
    assert len(h['drawn']) == 2 * len(h['window']['plan']['items'])
    assert all(len(part['vertices']) == 8 for part in h['drawn'].values())
    assert h['lines'] > 0


def test_switching_items_refits_the_preview_without_resetting_the_camera(harness):
    lua, h = harness
    lua.execute('''
        local h = ...
        local preview = setmetatable({ plan = { decorID = 23553 }, framing = {}, yaw = 1.2 }, h.m.Preview)
        function preview:Draw() self.drawn = true end
        preview:SetPlan({ decorID = 11160 })
        assert(preview.framing == nil and preview.drawn and preview.yaw == 1.2)
        local framing = {}
        preview.framing = framing
        preview:SetPlan({ decorID = 11160 })
        assert(preview.framing == framing)
    ''', h)


@pytest.mark.parametrize('decor_id, count, detail', [
    (23553, 30, 'hidden'), (11160, 30, 'outlines'), (23553, 80, 'outlines'), (11160, 80, 'points')])
def test_preview_detail_follows_outline_edges_not_item_count(harness, decor_id, count, detail):
    _, h = harness
    window, panel, state = h['window'], h['panel'], h['m']
    window['settings']['shape'] = 'circle'
    window['settings']['circle']['count'] = count
    h['Select'](h, decor_id)
    panel['ToggleSelectedItem'](panel)
    plan = window['plan']
    preview = state['Preview']
    shown = harness[0].eval('function(Preview, plan) return setmetatable({ plan = plan, quality = "full" }, Preview) end')(
        preview, plan)
    assert len(plan['items']) == count
    assert shown['Detail'](shown) == detail
