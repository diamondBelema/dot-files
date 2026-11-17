-- Keep floating windows (dialogs, file pickers) inside the usable screen.
-- Hyprland centers a floating window on the workarea, but if the app opens it
-- bigger than that area, the top half is pushed off-screen and behind the bar.
-- Clamp oversized windows to the workarea and center them there instead.
local function clamp_floating(window)
  if not window or not window.floating or not window.monitor then return end
  if window.fullscreen ~= nil and window.fullscreen ~= 0 then return end

  local monitor = window.monitor
  local scale = monitor.scale or 1
  local monitor_width = monitor.width / scale
  local monitor_height = monitor.height / scale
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
  if width <= available_width and height <= available_height then return end

  width = math.min(width, available_width)
  height = math.min(height, available_height)
  hl.dispatch(hl.dsp.window.resize({ window = window, x = width, y = height }))

  local x = math.floor((monitor.x or 0) + left + (available_width - width) / 2)
  local y = math.floor((monitor.y or 0) + top + (available_height - height) / 2)
  hl.dispatch(hl.dsp.window.move({ window = window, x = x, y = y }))
end

hl.on("window.open", function(window)
  -- Apps often set their final size shortly after the window maps.
  hl.timer(function()
    pcall(clamp_floating, window)
  end, { timeout = 60, type = "oneshot" })
end)
