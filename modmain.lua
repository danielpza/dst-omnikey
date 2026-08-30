-- for debugging
-- GLOBAL.CHEATS_ENABLED = true
-- GLOBAL.require("debugkeys")
--

local Widget = require("widgets/widget")

local values = require("omnikey/values")
local OmnikeyWidgets = require("omnikey/widgets")

local DEFAULT_IMAGE = "cutgrass"

local CONFIG_BIND_KEYS = GetModConfigData("BIND_KEYS")
local CONFIG_SHOW_KEYBINDING = GetModConfigData("SHOW_KEYBINDING")
local CONFIG_USE_HAMBAT = GetModConfigData("USE_HAMBAT")
local CONFIG_SHOW_EQUIP = GetModConfigData("SHOW_EQUIP")

local EQUIP_KEYS = {
   {
      key = GetModConfigData("WEAPON"),
      comparator = function(item)
         if GLOBAL.ThePlayer:HasTag("slingshot_sharpshooter") and item:HasTag("slingshot") then
            return values.SLINGSHOT_PRIORITY
         end

         if CONFIG_USE_HAMBAT and item.prefab == "hambat" then return values.HAMBAT_PRIORITY end

         return values.weapon(item)
      end,
      image = "spear",
   },
   {
      key = GetModConfigData("HELMET"),
      comparator = values.slot_armor(GLOBAL.EQUIPSLOTS.HEAD),
      image = "footballhat",
   },
   {
      key = GetModConfigData("ARMOR"),
      comparator = values.slot_armor(GLOBAL.EQUIPSLOTS.BODY),
      image = "armorwood",
   },
   {
      key = GetModConfigData("LIGHT"),
      comparator = values.light,
      image = "torch",
   },
}

local SLOT_FALLBACK = {
   [GLOBAL.EQUIPSLOTS.HANDS] = values.cane,
   [GLOBAL.EQUIPSLOTS.HEAD] = values.slot_cloth(GLOBAL.EQUIPSLOTS.HEAD),
   [GLOBAL.EQUIPSLOTS.BODY] = values.slot_cloth(GLOBAL.EQUIPSLOTS.BODY),
}

---@generic T
---@param arr T[]
---@param get_item_value fun(item: T): number | nil
---@param initial_value number
local function max_by(arr, get_item_value, initial_value)
   local best_value = initial_value
   local best_item = nil

   for _, item in ipairs(arr) do
      local currentValue = get_item_value(item)
      if currentValue ~= nil and currentValue > best_value then
         best_value = currentValue
         best_item = item
      end
   end

   return best_item
end

---@generic T
---@param prefab string
---@param fn fun(item: ds.entityscript): T
---@return T
local function simulate_mastersim_prefab(prefab, fn)
   local isMasterSim = GLOBAL.TheWorld.ismastersim
   GLOBAL.TheWorld.ismastersim = true
   local entity = GLOBAL.SpawnPrefab(prefab)
   local result = fn(entity)
   entity:Remove()
   GLOBAL.TheWorld.ismastersim = isMasterSim
   return result
end

---@param fn fun(item: ds.entityscript): number
local function with_mastersim_prefab(fn)
   ---@param item ds.entityscript
   return function(item) return simulate_mastersim_prefab(item.prefab, fn) end
end

---@return ds.entityscript[]
local function get_all_items_in_player_inventory()
   ---@type ds.entityscript[]
   local items = {}
   for _, item in pairs(GLOBAL.ThePlayer.replica.inventory:GetItems()) do
      items[#items + 1] = item
   end

   for _, item in pairs(GLOBAL.ThePlayer.replica.inventory:GetEquips()) do
      items[#items + 1] = item
   end

   local activeitem = GLOBAL.ThePlayer.replica.inventory:GetActiveItem()
   if activeitem then items[#items + 1] = activeitem end

   local backpack = GLOBAL.ThePlayer.replica.inventory:GetOverflowContainer()
   if backpack and backpack.inst.replica.container then
      for _, item in pairs(backpack.inst.replica.container:GetItems()) do
         items[#items + 1] = item
      end
   end

   return items
end

---@param items ds.entityscript[]
---@param cmp fun(item: ds.entityscript): number | nil
---@return (nil | ds.entityscript)
local function get_best_item(items, cmp) return max_by(items, with_mastersim_prefab(cmp), 0) end

---@param comparator fun(item: ds.entityscript): number|nil
local function equip_unquip_item(comparator)
   local all_inventory_items = get_all_items_in_player_inventory()

   local best_item = get_best_item(all_inventory_items, comparator)

   if best_item == nil or not best_item.replica.equippable then return end

   if not best_item.replica.equippable:IsEquipped() then
      GLOBAL.ThePlayer.replica.inventory:UseItemFromInvTile(best_item)
      return
   end

   local equipslot = best_item.replica.equippable:EquipSlot()

   local fallback_cmp = SLOT_FALLBACK[equipslot]
   if fallback_cmp == nil then
      GLOBAL.ThePlayer.replica.inventory:UseItemFromInvTile(best_item)
      return
   end

   local fallback = get_best_item(all_inventory_items, fallback_cmp)
   if fallback == nil then
      GLOBAL.ThePlayer.replica.inventory:UseItemFromInvTile(best_item)
      return
   end

   GLOBAL.ThePlayer.replica.inventory:UseItemFromInvTile(fallback)
end

-- register keybindings
if CONFIG_BIND_KEYS then
   for _, action in ipairs(EQUIP_KEYS) do
      GLOBAL.TheInput:AddKeyUpHandler(action.key, function()
         -- abort if player is typing/on another screen
         if GLOBAL.ThePlayer == nil or GLOBAL.TheFrontEnd:GetActiveScreen() ~= GLOBAL.ThePlayer.HUD then return end
         equip_unquip_item(action.comparator)
      end)
   end
end

---@param root ds.widgets.widget
local function build_action_buttons(root)
   for index, action in ipairs(EQUIP_KEYS) do
      root:AddChild(
         OmnikeyWidgets.InventoryButton(
            action.image or DEFAULT_IMAGE,
            CONFIG_SHOW_KEYBINDING and string.upper(string.char(action.key)) or nil,
            function() equip_unquip_item(action.comparator) end,
            index - 1
         )
      )
   end
end

---@param self ds.widgets.inventorybar.inv
AddClassPostConstruct("widgets/inventorybar", function(self)
   if not CONFIG_SHOW_EQUIP then return end

   local inventorybar = self

   local root = Widget("omnikkey_root")

   build_action_buttons(root)

   local X_OFFSET = -750
   local Y_OFFSET = 160
   local INTEGRATED_BACKPACK_OFFSET = 74

   root:SetPosition(X_OFFSET, Y_OFFSET, 0)
   root:MoveToBack()
   inventorybar:AddChild(root)

   local Refresh = inventorybar.Refresh
   ---@param self ds.widgets.inventorybar.inv
   inventorybar.Refresh = function(self)
      -- monkey patch the Refresh function to update the position when a backpack is added in integrated mode
      Refresh(self)

      -- code taken directly from dst scripts
      local inventory = self.owner.replica.inventory
      local overflow = inventory and inventory:GetOverflowContainer()
      overflow = (overflow ~= nil and overflow:IsOpenedBy(self.owner)) and overflow or nil
      local do_integrated_backpack = overflow ~= nil and self.integrated_backpack
      ---

      root:SetPosition(X_OFFSET, Y_OFFSET + (do_integrated_backpack and INTEGRATED_BACKPACK_OFFSET or 0), 0)
   end
end)
