package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local function widget()
    return {
        children = {},
        AddChild = function(self, child)
            self.children[#self.children + 1] = child
            return child
        end,
        SetPosition = function(self, x, y)
            self.position = type(x) == "table" and x or { x = x, y = y }
        end,
        SetSize = function() end,
        SetColour = function() end,
        SetClickable = function() end,
        SetHAnchor = function() end,
        SetVAnchor = function() end,
    }
end

for _, name in ipairs({ "widgets/image", "widgets/text", "widgets/widget" }) do
    package.loaded[name] = widget
end
Vector3 = function(x, y, z)
    return { x = x, y = y, z = z }
end

local width, height, offset, zoom = 1600, 900, 0, 1
TheSim = {
    GetScreenSize = function()
        return width, height
    end,
}
TheWorld, ThePlayer = {}, {}

local Map = require("randomforge/presentation/meteor_survey_map")
local rows = { { x = 96, z = -40 }, { x = -24, z = 120 } }
Map.Store({ local_map = true, rows = rows })
local minimap = widget()
minimap.WorldPosToMapPos = function(_, x, z, unused)
    assert(unused == 0)
    return x / (200 * zoom) + offset, z / (200 * zoom)
end
local screen = {
    minimap = minimap,
    MapPosToWidgetPos = function(_, point)
        return Vector3(point.x * 640, point.y * 360, 0)
    end,
    OnUpdate = function()
        width, height, offset, zoom = 1920, 1080, 0.125, 2
    end,
}
Map.Attach(screen)
local markers = minimap.children[1].children
assert(#markers == #rows)
local function check_positions()
    for index, rock in ipairs(rows) do
        local expected_x, expected_y = minimap:WorldPosToMapPos(rock.x, rock.z, 0)
        local marker = markers[index].position
        assert(math.abs(marker.x - expected_x * width / 2) < 0.001, "marker x must use current screen width")
        assert(math.abs(marker.y - expected_y * height / 2) < 0.001, "marker y must use current screen height")
    end
end
check_positions()
screen:OnUpdate(0.1)
check_positions()

Map.Store({ local_map = false, rows = rows })
local cave = widget()
Map.Attach({ minimap = cave })
assert(#cave.children == 0, "coordinates from a different shard must not draw on the local map")
print("Meteor survey map projection passed.")
