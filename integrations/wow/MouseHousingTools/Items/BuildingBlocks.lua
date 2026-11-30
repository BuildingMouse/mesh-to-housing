local _, MHT = ...

MHT.BuildingBlockGroups = {
    { id = "tiles", name = "Wooden tiles", items = { 23553, 23554, 23707, 23708 } },
    { id = "columns", name = "Columns", items = { 23557, 23558, 23559, 23560 } },
    { id = "stairs", name = "Stairs", items = { 23709, 23710 } },
    { id = "half_tiles", name = "Half-tiles", items = { 23555, 23556 } },
}

-- Calibration is kept here when the geometry catalog is regenerated.
MHT.BuildingBlocks = {
    -- Wooden tiles
    [23553] = {
        name = "Small Wooden Floor Tile",
        dimensions = { 2, 2, 0.43322 },
        pivots = {
            x = { x = 0.8, y = 0, z = 0.17 },
            y = { x = 0, y = 0.8, z = 0.17 },
            z = { x = 0.79, y = 0.79, z = 0 },
        },
        resizePivot = { x = -1, y = -1, z = -0.2 },
        rotationAxes = { x = { axis = "y", sign = -1 }, y = { axis = "x", sign = 1 }, z = { axis = "z", sign = 1 } },
    },
    [23554] = { name = "Large Wooden Floor Tile" },
    [23707] = { name = "Small Wooden Wall Tile" },
    [23708] = { name = "Large Wooden Wall Tile" },

    -- Columns
    [23557] = { name = "Tall Round Wooden Column" },
    [23558] = { name = "Short Round Wooden Column" },
    [23559] = {
        name = "Short Square Wooden Column",
        dimensions = { 0.8, 0.8, 1.8 },
    },
    [23560] = { name = "Tall Square Wooden Column" },

    -- Stairs
    [23709] = { name = "Wide Wooden Staircase" },
    [23710] = { name = "Spiral Wooden Stairs" },

    -- Half-tiles
    [23555] = { name = "Small Triangular Wooden Tile" },
    [23556] = { name = "Large Triangular Wooden Tile" },
}
