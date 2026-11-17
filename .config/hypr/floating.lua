-- Keep floating windows (dialogs, file pickers) inside the usable screen.
-- Hyprland centers a floating window on the workarea, but when the app opens it
-- larger than the workarea the top is pushed off-screen and behind the bar.
-- Clamp oversized windows to the workarea and center them there instead.
local function place_in_workarea(window)
  if not window or not window.floating or not window.monitor then return end
  if window.fullscreen ~= nil and window.fullscreen ~= 0 then return end

  local monitor = window.monitor
  local scale = monitor.scale or 1
  local monitor_width = monitor.width / scale
  local monitor_height = monitor.height / scale
  if monitor.transform == 1 or monitor.transform == 3 then
    monitor_width, monitor_height = monitor_height, monitor_width
  end

  local reserved = monitor.reserved or {}
  local gaps = hl.get_config("general.gaps_out") or {}
  local left = (reserved.left or 0) + (gaps.left or 0)
  local top = (reserved.top or 0) + (gaps.top or 0)
  local right = (reserved.right or 0) + (gaps.right or 0)
  local bottom = (reserved.bottom or 0) + (gaps.bottom or 0)
  local available_width = monitor_width - left - right
  local available_height = monitor_height - top - bottom

  local width = window.size.x
  local height = window.size.y
  local resized = width > available_width or height > available_height
  if resized then
    width = math.min(width, available_width)
    height = math.min(height, available_height)
    hl.dispatch(hl.dsp.window.resize({ window = window, x = width, y = height }))
  end

  local min_x = (monitor.x or 0) + left
  local min_y = (monitor.y or 0) + top
  local x = window.at.x
  local y = window.at.y
  if resized then
    -- An oversized window is centered in the usable area.
    x = math.floor(min_x + (available_width - width) / 2)
    y = math.floor(min_y + (available_height - height) / 2)
  else
    -- A window that fits keeps its place, unless it pokes past the workarea.
    x = math.max(min_x, math.min(x, min_x + available_width - width))
    y = math.max(min_y, math.min(y, min_y + available_height - height))
  end
  if x ~= window.at.x or y ~= window.at.y then
    hl.dispatch(hl.dsp.window.move({ window = window, x = x, y = y }))
  end
end

-- Some apps (notably JetBrains IDEs) reapply their own size a few times while
-- the window initializes, so check again after they have had time to settle.
local checks = { 60, 300, 1000, 2500, 4000 }
hl.on("window.open", function(window)
  for _, delay in ipairs(checks) do
    hl.timer(function()
      pcall(place_in_workarea, window)
    end, { timeout = delay, type = "oneshot" })
  end
end)
