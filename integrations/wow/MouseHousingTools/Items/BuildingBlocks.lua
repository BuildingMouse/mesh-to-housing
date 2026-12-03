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
        dimensions = { 2.0073, 2.0073, 0.4348 },
        pivots = {
            x = { x = 0.8, y = 0, z = 0.17 },
            y = { x = 0, y = 0.8, z = 0.17 },
            z = { x = 0.8, y = 0.8, z = 0 },
        },
        resizePivot = { x = -1, y = -1, z = -0.2 },
        rotationAxes = { x = { axis = "y", sign = -1 }, y = { axis = "x", sign = 1 }, z = { axis = "z", sign = 1 } },
    },
    [23554] = {
        name = "Large Wooden Floor Tile",
        dimensions = { 4.0147, 4.0147, 0.4348 },
        pivots = {
            x = { x = 1.6, y = 0, z = 0.17 },
            y = { x = 0, y = 1.6, z = 0.17 },
            z = { x = 1.6, y = 1.6, z = 0 },
        },
        resizePivot = { x = -2, y = -2, z = -0.2 },
    },
    [23707] = {
        name = "Small Wooden Wall Tile",
        pivots = {
            x = { x = 0.8, y = 0, z = 0.8 },
            y = { x = 0, y = 0.155, z = 0.8 },
            z = { x = 0.8, y = 0.155, z = 0 },
        },
        resizePivot = { x = -0.9923, y = -0.2511, z = -0.9748 },
    },
    [23708] = {
        name = "Large Wooden Wall Tile",
        pivots = {
            x = { x = 1.6, y = 0, z = 1.6 },
            y = { x = 0, y = 0.155, z = 1.6 },
            z = { x = 1.6, y = 0.2, z = 0 },
        },
        resizePivot = { x = -1.9845, y = -0.2511, z = -1.9499 },
    },

    -- Columns
    [23557] = {
        name = "Tall Round Wooden Column",
        pivots = {
            x = { x = 0, y = 0, z = 1.4333 },
            y = { x = 0, y = 0, z = 1.4333 },
            z = { x = 0, y = 0, z = 0 },
        },
        resizePivot = { x = 0, y = 0, z = -1.8 },
    },
    [23558] = {
        name = "Short Round Wooden Column",
        pivots = {
            x = { x = 0, y = 0, z = 0.7167 },
            y = { x = 0, y = 0, z = 0.7167 },
            z = { x = 0, y = 0, z = 0 },
        },
        resizePivot = { x = 0, y = 0, z = -0.9 },
    },
    [23559] = {
        name = "Short Square Wooden Column",
        dimensions = { 0.8, 0.8, 1.8 },
        pivots = {
            x = { x = 0, y = 0, z = 0.7167 },
            y = { x = 0, y = 0, z = 0.7167 },
            z = { x = 0, y = 0, z = 0 },
        },
        resizePivot = { x = 0, y = 0, z = -0.9 },
    },
    [23560] = {
        name = "Tall Square Wooden Column",
        pivots = {
            x = { x = 0, y = 0, z = 1.4333 },
            y = { x = 0, y = 0, z = 1.4333 },
            z = { x = 0, y = 0, z = 0 },
        },
        resizePivot = { x = 0, y = 0, z = -1.8 },
    },

    -- Stairs
    [23709] = {
        name = "Wide Wooden Staircase",
        pivots = {
            x = { x = 0, y = 0, z = 0.9576 },
            y = { x = 0, y = 1.2755, z = 0.9576 },
            z = { x = 0, y = 1.2755, z = 0 },
        },
        resizePivot = { x = 0, y = -0.6425, z = -1.0168 },
    },
    -- The counterspiral stairs (not in the addon yet) turn and resize like these. Only their steps differ.
    [23710] = {
        name = "Spiral Wooden Stairs",
        pivots = {
            x = { x = 1.125, y = 0, z = 1.853 },
            y = { x = 0, y = 0, z = 1.853 },
            z = { x = 1.125, y = 0, z = 0 },
        },
        resizePivot = { x = -1.9677, y = 0.0216, z = -1.8485 },
    },

    -- Half-tiles
    [23555] = {
        name = "Small Triangular Wooden Tile",
        dimensions = { 2.0073, 2.0073, 0.4348 },
        pivots = {
            x = { x = 0.8, y = 0, z = 0.17 },
            y = { x = 0, y = 0.8, z = 0.17 },
            z = { x = 0.8, y = 0.8, z = 0 },
        },
        resizePivot = { x = -1, y = -1, z = -0.2 },
    },
    [23556] = {
        name = "Large Triangular Wooden Tile",
        dimensions = { 4.0147, 4.0147, 0.4348 },
        pivots = {
            x = { x = 1.6, y = 0, z = 0.17 },
            y = { x = 0, y = 1.6, z = 0.17 },
            z = { x = 1.6, y = 1.6, z = 0 },
        },
        resizePivot = { x = -2, y = -2, z = -0.2 },
    },
}
