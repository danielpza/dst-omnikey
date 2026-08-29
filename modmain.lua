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

         if CONFIG_USE_HAMBAT and item.prefab == "hambat" then
            return values.HAMBAT_PRIORITY
         end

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
   [GLOBAL.EQUIPSLOTS.HEAD] = values.slot_cloth(EQUIPSLOTS.HEAD),
   [GLOBAL.EQUIPSLOTS.BODY] = values.slot_cloth(EQUIPSLOTS.BODY),
}

---@generic T
---@param prefab string
---@param fn fun(item: ds.entity): T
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

---@param fn fun(item: ds.entity): number
local function with_mastersim_prefab(fn)
   ---@param item ds.entity
   return function(item)
      return simulate_mastersim_prefab(item.prefab, fn)
   end
end

---@param fn fun(item: ds.entity)
local function for_each_item_in_player_inventory(fn)
   for _, item in pairs(GLOBAL.ThePlayer.replica.inventory:GetItems()) do
      fn(item)
   end

   for _, item in pairs(GLOBAL.ThePlayer.replica.inventory:GetEquips()) do
      fn(item)
   end

   local activeitem = GLOBAL.ThePlayer.replica.inventory:GetActiveItem()
   if activeitem then
      fn(activeitem)
   end

   local backpack = GLOBAL.ThePlayer.replica.inventory:GetOverflowContainer()
   if backpack and backpack.inst.replica.container then
      for _, item in pairs(backpack.inst.replica.container:GetItems()) do
         fn(item)
      end
   end
end

---@param comp fun(item: ds.entity): number | nil
---@return (nil | ds.entity)
local function get_best_item_in_inventory(comp)
   local bestValue = 0
   local bestItem = nil
   for_each_item_in_player_inventory(function(item)
      local currentValue = comp(item)
      if currentValue ~= nil and currentValue > bestValue then
         bestValue = currentValue
         bestItem = item
      end
   end)
   return bestItem
end

---@param comparator fun(item: ds.entity): number|nil
local function equip_unquip_item(comparator)
   local item = get_best_item_in_inventory(with_mastersim_prefab(comparator))

   if item == nil or not item.replica.equippable then
      return
   end

   if not item.replica.equippable:IsEquipped() then
      GLOBAL.ThePlayer.replica.inventory:UseItemFromInvTile(item)
      return
   end

   local equipslot = item.replica.equippable:EquipSlot()

   local fallback_cmp = SLOT_FALLBACK[equipslot]
   if fallback_cmp == nil then
      GLOBAL.ThePlayer.replica.inventory:UseItemFromInvTile(item)
      return
   end

   local fallback = get_best_item_in_inventory(with_mastersim_prefab(fallback_cmp))
   if fallback == nil then
      GLOBAL.ThePlayer.replica.inventory:UseItemFromInvTile(item)
      return
   end

   GLOBAL.ThePlayer.replica.inventory:UseItemFromInvTile(fallback)
end

if CONFIG_BIND_KEYS then
   for _, action in ipairs(EQUIP_KEYS) do
      GLOBAL.TheInput:AddKeyUpHandler(action.key, function()
         if not GLOBAL.ThePlayer then
            return
         end
         equip_unquip_item(action.comparator)
      end)
   end
end

---@param self ds.widgets.inventorybar
AddClassPostConstruct("widgets/inventorybar", function(self)
   if not CONFIG_SHOW_EQUIP then
      return
   end

   local inventorybar = self

   local root = Widget("omnikkey_root")

   for index, action in ipairs(EQUIP_KEYS) do
      root:AddChild(
         OmnikeyWidgets.InventoryButton(
            action.image or DEFAULT_IMAGE,
            CONFIG_SHOW_KEYBINDING and string.upper(string.char(action.key)) or nil,
            function()
               equip_unquip_item(action.comparator)
            end,
            index - 1
         )
      )
   end

   local X_OFFSET = -750
   local Y_OFFSET = 160
   local INTEGRATED_BACKPACK_OFFSET = 74

   root:SetPosition(X_OFFSET, Y_OFFSET, 0)
   root:MoveToBack()
   inventorybar:AddChild(root)

   local Refresh = inventorybar.Refresh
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
