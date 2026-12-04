local _, MHT = ...

-- Unlisted items resize around the middle of their bottom. An item can also
-- get its own point, as shares of its size.
MHT.ResizeModes = {
    -- Paintings and murals
    [388] = "wall", -- "Sunrise Canyon" Painting
    [752] = "wall", -- "Night on the Jeweled Estate" Painting
    [753] = "wall", -- "The Final Study" Painting
    [754] = "wall", -- "The Fallen Archmage" Painting
    [757] = "wall", -- "Aspects in the Clouds" Painting
    [758] = "wall", -- "Water Falls Home" Painting
    [769] = "wall", -- "Edge of Val'sharah" Painting
    [2515] = "wall", -- "Welcoming Pantry" Painting
    [2516] = "wall", -- "Fruit of the Arcan'dor" Painting
    [2517] = "wall", -- "Raising Your Eyes" Painting
    [2518] = "wall", -- "Healthy Conjuration" Painting
    [2519] = "wall", -- "The Water Lilies" Painting
    [2520] = "wall", -- "Broken Steps" Painting
    [2521] = "wall", -- "Through the Portal" Painting
    [2522] = "wall", -- "Smiling Suns" Painting
    [2523] = "wall", -- "Shu'halo Perspective" Painting
    [2524] = "wall", -- "Tidesage's Omen" Painting
    [2525] = "wall", -- "Fate of All Life" Painting
    [2527] = "wall", -- "Tea and Sin" Painting
    [2528] = "wall", -- "Light's Vengeance" Painting
    [5883] = "wall", -- "Autumn's Eternal Bliss" Painting
    [5884] = "wall", -- "Heart of Quel'Thalas" Painting
    [5885] = "wall", -- "Citadel of Unending Void" Painting
    [5886] = "wall", -- "Forest's Bulwark" Painting
    [5887] = "wall", -- "The Verdant Underwild" Painting
    [9149] = "wall", -- "The High Exarch" Painting
    [9150] = "wall", -- "The Ranger of the Void" Painting
    [9151] = "wall", -- "The Harbinger" Painting
    [9152] = "wall", -- "The Redeemer" Painting
    [9479] = "wall", -- "Silvermoon in Summer" Painting
    [9480] = "wall", -- "The Last Day of the Semester" Painting
    [9481] = "wall", -- "A Bridge Over Calm Waters" Painting
    [9482] = "wall", -- "Family Portrait" Painting
    [9483] = "wall", -- "Brunch and a Book" Unframed Painting
    [9484] = "wall", -- "Eversong in Bloom" Painting
    [9485] = "wall", -- "Nature's Strength" Painting
    [9486] = "wall", -- "River's Protectors" Unframed Painting
    [9487] = "wall", -- "Isolation" Unframed Painting
    [9488] = "wall", -- "The Fallen Protectors" Unframed Painting
    [9489] = "wall", -- "Autumnal Eversong" Unframed Painting
    [9490] = "wall", -- "Reclamation" Unframed Painting
    [9491] = "wall", -- "Brunch and a Book" Painting
    [9492] = "wall", -- "Autumnal Eversong" Painting
    [9493] = "wall", -- "Isolation" Painting
    [9494] = "wall", -- "Reclamation" Painting
    [9495] = "wall", -- "The Light Blooms" Painting
    [9496] = "wall", -- "The Fallen Protectors" Painting
    [9497] = "wall", -- "River's Protectors" Painting
    [9629] = "wall", -- "The Light Blooms" Unframed Painting
    [10542] = "wall", -- "Eversong Lantern" Painting
    [11488] = "wall", -- "Portrait of the Artist as a Young Goblin" Painting
    [14638] = "wall", -- Replica Haranir Mural
    [22399] = "wall", -- "Gnoma Lisa" Painting
    [24193] = "wall", -- Framed Horde Pride
    [24194] = "wall", -- Framed Alliance Pride
    [25765] = "wall", -- Framed Moonbrook Quilt
    [26384] = "wall", -- "Cursed Gaze of Ula'tek" Mural
    [27041] = "wall", -- "Summoning of Ula'tek" Mural
    [27042] = "wall", -- "The Hunger Awakens" Mural
    [27043] = "wall", -- "Rage of the Shackled" Mural
    [27458] = "wall", -- Ancient Amani Mural

    -- Masks
    [1161] = "wall", -- Small Mask of Bwonsamdi, Loa of Graves
    [1183] = "wall", -- Grand Mask of Bwonsamdi, Loa of Graves
    [5129] = "wall", -- Furious Tiki Mask
    [5130] = "wall", -- Mysterious Voodoo Mask
    [5131] = "wall", -- Spirit-Touched Amani Mask
    [26379] = "wall", -- Keen Hex Mask

    -- Tapestries and drapes
    [1310] = "wall", -- Akunda the Tapestry
    [1311] = "wall", -- Zanchuli Tapestry
    [7688] = "wall", -- Tusked Leather Tapestry
    [9442] = "wall", -- Sandy Vulpera Tapestry
    [11322] = "wall", -- Pentagonal Valdrakken Tapestry
    [11388] = "wall", -- Tapestry of the Five Flights
    [11492] = "wall", -- "Unity of Thorns" Tapestry
    [14626] = "wall", -- Wild Hanging Scroll
    [15743] = "wall", -- Skyweave Amani Tapestry
    [15744] = "wall", -- Greenvine Amani Tapestry
    [15745] = "wall", -- Earthhide Amani Tapestry
    [15748] = "wall", -- Blue Amani Tapestry
    [15749] = "wall", -- Green Amani Tapestry
    [15750] = "wall", -- Brown Amani Tapestry

    -- Wall lights
    [941] = "wall", -- Lordaeron Sconce
    [942] = "wall", -- Blightfire Sconce
    [1199] = "wall", -- Zandalari Sconce
    [1323] = "wall", -- Orgrimmar Sconce
    [2000] = "wall", -- Filigree Moon Sconce
    [2001] = "wall", -- Shadowforge Sconce
    [2545] = "wall", -- Tusked Hanging Sconce
    [4024] = "wall", -- Suramar Sconce
    [4161] = "wall", -- Valdrakken Sconce
    [5342] = "wall", -- Smoke Sconce
    [7842] = "wall", -- Horned Hanging Sconce
    [8241] = "wall", -- Draenethyst Sconce
    [8911] = "wall", -- Tusked Sconce
    [9142] = "wall", -- Copper Tidesage's Sconce
    [9187] = "wall", -- Dornogal Hanging Sconce
    [9443] = "wall", -- Lush Garden Butterfly Sconce
    [10853] = "wall", -- Undermine Alleyway Sconce
    [10962] = "wall", -- Draconic Sconce
    [11499] = "wall", -- Ornate Sin'dorei Sconce
    [11888] = "wall", -- Shattrath Sconce
    [14965] = "wall", -- Harandar Glowvine Sconce
    [16087] = "wall", -- Dalaran Sun Sconce
    [19218] = "wall", -- Mounted Founder's Point Lantern
    [19219] = "wall", -- Mounted Tavern Lantern
    [23881] = "wall", -- Soulcoiler Sconce
    [25129] = "wall", -- Corroded Amani Sconce
    [28431] = "wall", -- Argunite Sconce
    [28540] = "wall", -- Fae Anima Wall Lantern
    [29508] = "wall", -- Grimtide Sconce

    -- Shelves, racks and mirrors
    [1142] = "wall", -- Leather-Bound Haranir Wall Shelf
    [1269] = "wall", -- Undermine Wall Shelf
    [1418] = "wall", -- Zandalari Wall Shelf
    [1434] = "wall", -- Sturdy Wall Rack
    [1831] = "wall", -- Gilnean Wall Shelf
    [1886] = "wall", -- Kaldorei Wall Shelf
    [2535] = "wall", -- Razorwind Wall Mirror
    [4035] = "wall", -- Nightborne Wall Shelf
    [8189] = "wall", -- Draenic Wooden Wall Shelf
    [8907] = "wall", -- Hide-Covered Wall Shelf
    [9236] = "wall", -- Earthen Chain Wall Shelf
    [14621] = "wall", -- Homely Wall Shelves
    [16015] = "wall", -- Valdrakken Wall Shelf

    -- Trophies
    [4839] = "wall", -- Nesingwary Mounted Shoveltusk Head
    [4841] = "wall", -- Nesingwary Mounted Elk Head
    [15491] = "wall", -- Wall-Mounted Amani Animal Trophy

    -- Windows. The Goldshire, ochre and root-woven ones aren't wall items.
    [1488] = "wall", -- Elven Floral Window
    [1700] = "wall", -- Iron-Studded Wooden Window
    [1746] = "wall", -- Shaded Suramar Window
    [1747] = "wall", -- Elaborate Suramar Window
    [1900] = "wall", -- Sagehold Window
    [4040] = "wall", -- Suramar Window
    [11480] = "wall", -- Iron-Reinforced Wooden Window
    [12172] = "wall", -- Spring Blossom Window
    [12210] = "wall", -- Hull'n'Home Window
    [16039] = "wall", -- Lush Garden Window
    [26877] = "wall", -- Old Moonbrook Daylight Window
    [27973] = "wall", -- Old Moonbrook Nighttime Window
    [28341] = "wall", -- Small Darkhaven Window
    [28343] = "wall", -- Nathrian Window
    [30834] = "wall", -- Nighttime Grimtide Window
    [30835] = "wall", -- Daytime Grimtide Window

    -- Other wall decor
    [5687] = "wall", -- Founder's Point Street Sign
    [5688] = "wall", -- Founder's Point Navigation Sign
    [10339] = "wall", -- Triple-Tested Steam Valve

    -- Chandeliers
    [377] = "ceiling", -- Three-Candle Wrought Iron Chandelier
    [726] = "ceiling", -- Wrought Iron Chandelier
    [1437] = "ceiling", -- Iron Chain Chandelier
    [2246] = "ceiling", -- Dark Iron Chandelier
    [2331] = "ceiling", -- Ironforge Chandelier
    [4172] = "ceiling", -- Valdrakken Chandelier
    [8910] = "ceiling", -- Tusked Chandelier
    [9041] = "ceiling", -- Admiral's Chandelier
    [9054] = "ceiling", -- Admiral's Low-Hanging Chandelier
    [10890] = "ceiling", -- Razorwind Iron Chandelier
    [10891] = "ceiling", -- Low-Hanging Razorwind Iron Chandelier
    [11319] = "ceiling", -- Zandalari War Chandelier
    [11502] = "ceiling", -- Bejeweled Silvermoon Chandelier
    [11896] = "ceiling", -- Kirin Tor Sun Chandelier
    [14553] = "ceiling", -- Draenei Crystal Chandelier
    [17609] = "ceiling", -- High-Mounted Razorwind Bowl Chandelier
    [17610] = "ceiling", -- Razorwind Bowl Chandelier
    [17611] = "ceiling", -- Low-Hanging Razorwind Bowl Chandelier
    [18615] = "ceiling", -- Amani Blueflame Chandelier
    [29525] = "ceiling", -- Grimtide Chandelier

    -- Hanging lights
    [928] = "ceiling", -- Hanging Draenethyst Light
    [936] = "ceiling", -- Lordaeron Hanging Lantern
    [940] = "ceiling", -- Blightfire Hanging Lantern
    [1320] = "ceiling", -- Durotar Hanging Brazier
    [2239] = "ceiling", -- Thelsamar Hanging Lantern
    [2327] = "ceiling", -- Mechagon Hanging Floodlight
    [2503] = "ceiling", -- Hanging Mana Brazier
    [3871] = "ceiling", -- Hanging Paper Lanterns
    [3872] = "ceiling", -- Lucky Hanging Lantern
    [5136] = "ceiling", -- Tauren Hanging Brazier
    [7829] = "ceiling", -- Spring Blossom Ceiling Light
    [9186] = "ceiling", -- Dornogal Hanging Lantern
    [9428] = "ceiling", -- Iskaaran Hanging Lampfish
    [9429] = "ceiling", -- Iskaaran Hanging Lantern
    [10852] = "ceiling", -- Undermine Mechanic's Hanging Lamp
    [11163] = "ceiling", -- Valdrakken Hanging Lamp
    [15568] = "ceiling", -- Amani Hanging Brazier
    [17862] = "ceiling", -- Short Hanging Tavern Lantern
    [17879] = "ceiling", -- Hanging Tavern Lantern
    [17880] = "ceiling", -- Long Hanging Tavern Lantern
    [23868] = "ceiling", -- Seaside Hanging Lantern
    [26651] = "ceiling", -- Stormstout Hanging Lantern
    [28430] = "ceiling", -- Hanging Argunite Lamp

    -- Curtains and drapes
    [1136] = "ceiling", -- Bound Silvermoon Drapes
    [1283] = "ceiling", -- Bound-Left Silvermoon Drapes
    [1284] = "ceiling", -- Bound-Right Silvermoon Drapes
    [1451] = "ceiling", -- Tied-Left Leather Curtains
    [1452] = "ceiling", -- Closed Leather Curtains
    [1454] = "ceiling", -- Tied-Open Folk Curtains
    [1455] = "ceiling", -- Closed Folk Curtains
    [1487] = "ceiling", -- Elegant Wall Drape
    [2254] = "ceiling", -- Elegant Tied Curtain
    [2458] = "ceiling", -- Grand Elven Wall Curtain
    [9141] = "ceiling", -- Proudmoore Green Drape
    [9143] = "ceiling", -- Tied-Right Leather Curtains
    [11890] = "ceiling", -- Grand Drape of the Exiles
    [14624] = "ceiling", -- Silvermoon Curtains
    [14985] = "ceiling", -- Gilded Sky-Blue Drapery
    [19691] = "ceiling", -- Zephras Drapery
    [28564] = "ceiling", -- Narrow Kyrian Drapes

    -- Other hanging decor
    [721] = "ceiling", -- Ceiling Cobweb
    [7875] = "ceiling", -- Maelstrom Chimes
    [11909] = "ceiling", -- Murloc's Wind Chimes
    [11924] = "ceiling", -- Ardenweald Hanging Baskets
    [11942] = "ceiling", -- Hanging Felsteel Cage
    [12143] = "ceiling", -- Barebone Rope Charm
    [14822] = "ceiling", -- Hanging Dawnflower
    [19689] = "ceiling", -- Windshaper's Chimes
    [28539] = "ceiling", -- Hanging Wildseed

    -- Vertical ropes and chains
    [7658] = "ceiling", -- Vertical Felsteel Chain
    [26939] = "ceiling", -- Hanging Longwick Rope

    -- Cobblestones and paths
    [1864] = "ceiling", -- Elwynn Cobblestone Round
    [1865] = "ceiling", -- Elwynn Cobblestone
    [1866] = "ceiling", -- Elwynn Cobblestone Pair
    [1867] = "ceiling", -- Elwynn Cobblestone Cluster
    [11373] = "ceiling", -- Draenei Holo-Path
    [11461] = "ceiling", -- Slate Cobblestone Pair
    [11479] = "ceiling", -- Slate Cobblestone
    [11481] = "ceiling", -- Slate Cobblestone Path
    [11482] = "ceiling", -- Slate Cobblestone Trio
    [11483] = "ceiling", -- Suramar Stepping Stone
    [11708] = "ceiling", -- Suramar Stepping Stone Set
    [16974] = "ceiling", -- Spring Blossom Stepping Stone
    [16976] = "ceiling", -- Spring Blossom Stepping Stone Duo
    [16977] = "ceiling", -- Spring Blossom Stepping Stone Trio
    [16978] = "ceiling", -- Spring Blossom Stepping Stone Collection
    [17873] = "ceiling", -- Granite Cobblestone Path Corner
    [17874] = "ceiling", -- Granite Cobblestone Path Arc
    [17918] = "ceiling", -- Granite Cobblestone Long Path
    [17919] = "ceiling", -- Granite Cobblestone Path

    -- String lights hang from their left end
    [1459] = "top-left", -- Tiny String of Schmancy Goblin Lights
    [1460] = "top-left", -- Small String of Schmancy Goblin Lights
    [1461] = "top-left", -- Drooping String of Schmancy Goblin Lights
    [1462] = "top-left", -- Very Long String of Schmancy Goblin Lights
    [1463] = "top-left", -- Long String of Schmancy Goblin Lights
    [1984] = "top-left", -- Schmancy Goblin String Lights
    [2091] = "top-left", -- Boralus String Lights
    [8787] = "top-left", -- Draenethyst String Lights

    -- Ropes and chains that span sideways
    [7622] = "side", -- Hanging Felsteel Chain
    [12454] = "side", -- Low-Hanging Razorwind Ropes
    [12455] = "side", -- Knotted Hanging Razorwind Ropes
    [12456] = "side", -- Tusked Hanging Razorwind Ropes
    [12457] = "side", -- Plain Hanging Razorwind Ropes
    [12458] = "side", -- Adorned Hanging Razorwind Ropes
    [12459] = "side", -- Lightly Adorned Hanging Razorwind Ropes
    [21953] = "side", -- Venombound Ropes
    [21956] = "side", -- Hanging Coiled Isle Ropes
    [26936] = "side", -- Droopy Longwick Rope
    [26937] = "side", -- Longwick Rope

    -- Crystals
    [2299] = "middle", -- Grand Aethercharged Crystal
    [2301] = "middle", -- Ambient Aethercharged Crystal
    [3890] = "middle", -- Deephaul Crystal
    [3901] = "middle", -- Enigmatic Purple Crystal
    [7700] = "middle", -- War Creche Teaching Crystal
    [7832] = "middle", -- Crimson Crystal Column
    [7833] = "middle", -- Crimson Crystal Core
    [7834] = "middle", -- Crimson Crystal Fragment
    [11451] = "middle", -- Naaru Crystal Icon
    [15578] = "middle", -- Cosmic Void Summoning Crystal
    [15761] = "middle", -- Imperator's Torment Crystal
    [28442] = "middle", -- Golden Argunite Crystal
    [28443] = "middle", -- Celadon Argunite Crystal
    [28444] = "middle", -- Amethyst Argunite Crystal
    [28559] = "middle", -- Maldraxxi Anima Crystal

    -- Measured in game
    [8917] = { 0, 0, 0.33 }, -- Elegant Elven Chandelier
    [11892] = { 0, 0, -0.55 }, -- Dalaran Post
}
