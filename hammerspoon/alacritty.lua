-- Every time Alacritty becomes the front app, hide the other apps, like ⌥⌘H, so
-- its transparent window shows the wallpaper and not the windows behind it.
-- Switching to another app shows that app again.
local M = {}

local function hideOthers(except)
  local apps = {}
  -- Apps with a Dock icon (kind 1), like ⌥⌘H hides.
  for _, app in ipairs(hs.application.runningApplications()) do
    if app:kind() == 1 then apps[app:pid()] = app end
  end
  -- And menu bar apps with a window open, like Zscaler. macOS's list of
  -- on-screen windows says who owns each, so the apps needn't be asked one by
  -- one, which takes over a second. Layer 0 is normal windows, not the menu bar
  -- or the Dock.
  for _, w in ipairs(hs.window.list(false) or {}) do
    local pid = w.kCGWindowOwnerPID
    if w.kCGWindowLayer == 0 and not apps[pid] then
      apps[pid] = hs.application.applicationForPID(pid)
    end
  end
  for pid, app in pairs(apps) do
    if pid ~= except:pid() and not app:isHidden() then
      app:hide()
    end
  end
end

-- Kept in the module, which require keeps loaded, so the watcher isn't garbage
-- collected and stopped.
M.watcher = hs.application.watcher.new(function(_, event, app)
  if event == hs.application.watcher.activated and app:bundleID() == 'org.alacritty' then
    hideOthers(app)
  end
end)
M.watcher:start()

return M
