local wezterm = require('wezterm')
local colors = require('colors.custom')

-- Seeding random numbers before generating for use
-- Known issue with lua math library
-- see: https://stackoverflow.com/questions/20154991/generating-uniform-random-numbers-in-lua
math.randomseed(os.time())
math.random()
math.random()
math.random()

local GLOB_PATTERN = '*.{jpg,jpeg,png,gif,bmp,ico,tiff,pnm,dds,tga}'

-- Corner art: an image pinned to the top-right, drawn on top of every backdrop.
-- Drop your file in `<config_dir>/art/` and set the name here.
local CORNER_ART = {
   path = wezterm.config_dir .. '/art/corner.gif',
   -- Size in pixels. Set img_w / img_h to your GIF's real dimensions
   -- (run: file art/corner.gif) so the shape is never stretched.
   img_w = 480,
   img_h = 480,
   height_px = 450, -- how tall it appears; width is worked out from the shape
   brightness = 0.5, -- lower = darker, easier to read text over it
   opacity = 0.6, -- lower = more see-through
   offset_x = '-1.5%', -- small gap from the right edge
   offset_y = '3%', -- small gap from the top edge
}

---Returns the corner art layer, or nil if the file doesn't exist
---@return BackgroundLayer|nil
local function corner_art_layer()
   local f = io.open(CORNER_ART.path, 'r')
   if not f then
      return nil
   end
   f:close()

   return {
      source = { File = CORNER_ART.path },
      width = math.floor(CORNER_ART.height_px * CORNER_ART.img_w / CORNER_ART.img_h),
      height = CORNER_ART.height_px,
      horizontal_align = 'Right',
      vertical_align = 'Top',
      horizontal_offset = CORNER_ART.offset_x,
      vertical_offset = CORNER_ART.offset_y,
      repeat_x = 'NoRepeat',
      repeat_y = 'NoRepeat',
      opacity = CORNER_ART.opacity,
      hsb = { brightness = CORNER_ART.brightness },
   }
end

---@class BackDrops
---@field current_idx number index of current image
---@field images string[] background images
---@field images_dir string directory of background images. Default is `wezterm.config_dir .. '/backdrops/'`
---@field no_img boolean focus mode on or off
local BackDrops = {}
BackDrops.__index = BackDrops

--- Initialise backdrop controller
---@private
function BackDrops:init()
   local backdrops = {
      current_idx = 1,
      images = {},
      images_dir = wezterm.config_dir .. '/backdrops/',
      no_bg = false,
   }
   return setmetatable(backdrops, self)
end

---Override the default `images_dir`
---Default `images_dir` is `wezterm.config_dir .. '/backdrops/'`
---
--- INFO:
---  This function must be invoked before `scan_images_dir()`
---
---@param path string directory of background images
function BackDrops:set_images_dir(path)
   self.images_dir = path
   if not path:match('/$') then
      self.images_dir = path .. '/'
   end
   return self
end

---**MUST BE RUN BEFORE ALL OTHER `BackDrops` methods**
---Sets the `images` after instantiating `BackDrops`.
---
--- INFO:
---   During the initial load of the config, this function can only invoked in `wezterm.lua`.
---   WezTerm's fs utility `glob` (used in this function) works by running on a spawned child process.
---   This throws a coroutine error if the function is invoked in outside of `wezterm.lua` in the -
---   initial load of the Terminal config.
function BackDrops:scan_images_dir()
   self.images = wezterm.glob(self.images_dir .. GLOB_PATTERN)
   return self
end

---Create the `background` options with the current image
---@private
---@return BackgroundLayer[]
function BackDrops:_gen_opts()
   local bg_opts = {}

   if #self.images > 0 then
      table.insert(bg_opts, {
         source = { File = self.images[self.current_idx] },
         horizontal_align = 'Center',
      })
   end

   table.insert(bg_opts, {
      source = { Color = colors.background },
      height = '120%',
      width = '120%',
      vertical_offset = '-10%',
      horizontal_offset = '-10%',
      opacity = 0.84,
   })

   local art = corner_art_layer()
   if art then
      table.insert(bg_opts, art)
   end

   return bg_opts
end

---Create the `background` options for focus mode
---@private
---@return BackgroundLayer[]
function BackDrops:_gen_no_img_opts()
   local bg_opts = {
      {
         source = { Color = colors.background },
         height = '120%',
         width = '120%',
         vertical_offset = '-10%',
         horizontal_offset = '-10%',
         opacity = 1,
      },
   }

   local art = corner_art_layer()
   if art then
      table.insert(bg_opts, art)
   end

   return bg_opts
end

---Set the initial options for `background`
---@param opts {no_img?: boolean} initial options for `background`
function BackDrops:initial_options(opts)
   opts.no_img = opts.no_img or false
   assert(type(opts.no_img) == 'boolean', 'BackDrops:initial_options - Expected a boolean')

   self.no_img = opts.no_img
   if opts.no_img then
      return self:_gen_no_img_opts()
   end

   return self:_gen_opts()
end

---Override the current window options for background
---@private
---@param window Window WezTerm Window see: https://wezfurlong.org/wezterm/config/lua/window/index.html
---@param background_opts BackgroundLayer[] background option
function BackDrops:_set_opt(window, background_opts)
   window:set_config_overrides({
      background = background_opts,
      enable_tab_bar = window:effective_config().enable_tab_bar,
   })
end

---Convert the `images` array to a table of `InputSelector` choices
---see: https://wezfurlong.org/wezterm/config/lua/keyassignment/InputSelector.html
function BackDrops:choices()
   local choices = {}
   for idx, file in ipairs(self.images) do
      table.insert(choices, {
         id = tostring(idx),
         label = file:match('([^/]+)$'),
      })
   end
   return choices
end

---Select a random background from the loaded `files`
---Pass in `Window` object to override the current window options
---@param window Window? WezTerm `Window` see: https://wezfurlong.org/wezterm/config/lua/window/index.html
function BackDrops:random(window)
   -- On config load (no window), reuse the wallpaper already picked this session.
   -- WezTerm re-reads the config often; without this every reload picked a new one.
   local saved = tonumber(wezterm.GLOBAL.backdrop_idx)
   if window == nil and saved and saved >= 1 and saved <= #self.images then
      self.current_idx = saved
      return
   end

   self.current_idx = math.random(#self.images)
   wezterm.GLOBAL.backdrop_idx = self.current_idx

   if window ~= nil then
      self:_set_opt(window, self:_gen_opts())
   end
end

---Cycle the loaded `files` and select the next background
---@param window Window WezTerm `Window` see: https://wezfurlong.org/wezterm/config/lua/window/index.html
function BackDrops:cycle_forward(window)
   if self.current_idx == #self.images then
      self.current_idx = 1
   else
      self.current_idx = self.current_idx + 1
   end
   wezterm.GLOBAL.backdrop_idx = self.current_idx
   self:_set_opt(window, self:_gen_opts())
end

---Cycle the loaded `files` and select the previous background
---@param window Window WezTerm `Window` see: https://wezfurlong.org/wezterm/config/lua/window/index.html
function BackDrops:cycle_back(window)
   if self.current_idx == 1 then
      self.current_idx = #self.images
   else
      self.current_idx = self.current_idx - 1
   end
   wezterm.GLOBAL.backdrop_idx = self.current_idx
   self:_set_opt(window, self:_gen_opts())
end

---Set a specific background from the `files` array
---@param window Window WezTerm `Window` see: https://wezfurlong.org/wezterm/config/lua/window/index.html
---@param idx number index of the `files` array
function BackDrops:set_img(window, idx)
   if idx > #self.images or idx < 0 then
      wezterm.log_error('Index out of range')
      return
   end

   self.current_idx = idx
   wezterm.GLOBAL.backdrop_idx = self.current_idx
   self:_set_opt(window, self:_gen_opts())
end

---Toggle the focus mode
---@param window Window WezTerm `Window` see: https://wezfurlong.org/wezterm/config/lua/window/index.html
function BackDrops:toggle_focus(window)
   local background_opts = self.no_img and self:_gen_opts() or self:_gen_no_img_opts()
   self.no_img = not self.no_img

   self:_set_opt(window, background_opts)
end

return BackDrops:init()
