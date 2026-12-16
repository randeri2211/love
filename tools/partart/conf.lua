-- The placeholder art maker only writes images, so it runs without a window(see main.lua)
function love.conf(t)
    t.window = false
    t.modules.graphics = false
end
