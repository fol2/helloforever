-- The client's documentation of the other calls and events HelloTrade uses (#414): mail, bags,
-- merchant, the secure mail-money dialog, UI errors, timers, money and time. Same shape as
-- auction_api_16001.lua, which tests/hellotrade_test.lua merges with this file.
--
-- HAND-ENTERED FROM THE CLIENT DOCUMENTATION, PENDING REGENERATION. The in-game dump of 30 Nov 2026
-- holds only the auction-house system. Section `documented` was copied by hand from
-- Blizzard_APIDocumentationGenerated as published in the public forever-branch UI source mirror
-- (Ketho/wow-ui-source-forever at d9c22e3, "1.60.1 (71139)", the same build as the dump):
-- ContainerDocumentation, MailInfoDocumentation, UITimerDocumentation, SystemTimeDocumentation,
-- PlayerScriptDocumentation, ScreenDocumentation, ItemDocumentation, RestrictedActionsDocumentation, MerchantFrameDocumentation, SecureTransferDocumentation,
-- SystemDocumentation, CurrencyInfoDocumentation, AddOnsDocumentation, ClientDocumentation (GetFramerate), GossipInfoDocumentation (0.4.26).
-- Replace it with a jq run on a new in-game dump of those systems.
-- Section `undocumented`: four mail globals and two bag globals (HelloTrade 0.4.0), four more mail globals (0.4.3) one more bag global (0.4.12) and EquipPendingItem (0.4.19, from the EQUIP_BIND dialog) GetInboxItem (0.4.21), nine send-mail globals (0.4.26) and CheckInbox (0.4.35) the generated documentation does not hold. Their
-- names, arguments and returns are as the client's own UI (same mirror) calls them: Blizzard_MailFrame/MailFrame.lua
-- for the mail globals, Blizzard_MainMenuBarBagButtons for the bag globals, Blizzard_StaticPopup_Game's EQUIP_BIND
-- dialog for EquipPendingItem; the types and nilable flags are inferred from that use, not documented.
return {
build = { "1.60.1", "71139", "Nov 24 2026", 16001 },
functions = {
  -- documented
  ["C_Container.CalculateTotalNumberOfFreeBagSlots"] = {
    args = {  },
    returns = { { "totalFreeSlots", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["C_Container.GetContainerNumSlots"] = {
    args = { { "containerIndex", "BagIndex", false } },
    returns = { { "numSlots", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Container.GetContainerItemInfo"] = {
    args = { { "containerIndex", "BagIndex", false }, { "slotIndex", "luaIndex", false } },
    returns = { { "containerInfo", "ContainerItemInfo", false } },
    mayReturnNothing = true, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Container.UseContainerItem"] = {
    args = { { "containerIndex", "BagIndex", false }, { "slotIndex", "luaIndex", false }, { "unitToken", "UnitToken", true }, { "bankType", "BankType", true }, { "reagentBankOpen", "bool", false, false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Mail.IsCommandPending"] = {
    args = {  },
    returns = { { "isCommandPending", "bool", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["C_Mail.CanCheckInbox"] = {   -- HelloTrade 0.4.35
    args = {  },
    returns = { { "canCheckInbox", "bool", false }, { "secondsUntilAllowed", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["C_Timer.After"] = {
    args = { { "seconds", "number", false }, { "callback", "TimerCallback", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Timer.NewTicker"] = {
    args = { { "seconds", "number", false }, { "callback", "TickerCallback", false }, { "iterations", "number", true } },
    returns = { { "cbObject", "TickerCallback", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["GetTime"] = {
    args = {  },
    returns = { { "time", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["GetMoney"] = {
    args = {  },
    returns = { { "result", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["GetFramerate"] = {
    args = {  },
    returns = { { "framerate", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["GetPhysicalScreenSize"] = {
    args = {  },
    returns = { { "sizeX", "number", false }, { "sizeY", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  -- HelloTrade 0.4.0 (`bag`, 414 section 15.2): ContainerDocumentation, ItemDocumentation, RestrictedActionsDocumentation
  ["C_Container.ContainerIDToInventoryID"] = {
    args = { { "containerID", "BagIndex", false } },
    returns = { { "inventoryID", "luaIndex", false } },
    mayReturnNothing = true, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Container.PickupContainerItem"] = {
    args = { { "containerIndex", "BagIndex", false }, { "slotIndex", "luaIndex", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  -- HelloTrade 0.4.12 (`empty SLOT`, 414 section 15.9): ContainerDocumentation at the mirror commit (d9c22e3).
  ["C_Container.GetContainerNumFreeSlots"] = {
    args = { { "bagIndex", "BagIndex", false } },
    returns = { { "numFreeSlots", "number", false }, { "bagFamily", "number", true } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Item.GetItemInfoInstant"] = {
    args = { { "itemInfo", "ItemInfo", false } },
    returns = { { "itemID", "number", false }, { "itemType", "cstring", false }, { "itemSubType", "cstring", false }, { "itemEquipLoc", "cstring", false }, { "icon", "fileID", false }, { "classID", "number", false }, { "subClassID", "number", false } },
    mayReturnNothing = true, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Item.IsItemDataCachedByID"] = {
    args = { { "itemInfo", "ItemInfo", false } },
    returns = { { "isCached", "bool", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["InCombatLockdown"] = {
    args = {  },
    returns = { { "inCombatLockdown", "bool", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  -- undocumented
  ["GetInboxNumItems"] = {
    args = {  },
    returns = { { "numItems", "number", false }, { "totalItems", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["GetInboxHeaderInfo"] = {
    args = { { "index", "luaIndex", false } },
    returns = { { "packageIcon", "fileID", true }, { "stationeryIcon", "fileID", false }, { "sender", "string", true }, { "subject", "string", false }, { "money", "number", false }, { "CODAmount", "number", false }, { "daysLeft", "number", false }, { "itemCount", "number", true }, { "wasRead", "bool", false }, { "wasReturned", "bool", false }, { "textCreated", "bool", false }, { "canReply", "bool", false }, { "isGM", "bool", false }, { "firstItemQuantity", "number", true }, { "firstItemLink", "string", true } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["GetInboxInvoiceInfo"] = {
    args = { { "index", "luaIndex", false } },
    returns = { { "invoiceType", "string", true }, { "itemName", "string", true }, { "playerName", "string", true }, { "bid", "number", true }, { "buyout", "number", true }, { "deposit", "number", true }, { "consignment", "number", true }, { "moneyDelay", "number", true }, { "etaHour", "number", true }, { "etaMin", "number", true }, { "count", "number", true }, { "commerceAuction", "bool", true } },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["GetInboxItem"] = {
    args = { { "index", "luaIndex", false }, { "itemIndex", "luaIndex", false } },
    returns = { { "name", "string", true }, { "itemID", "number", true }, { "itemTexture", "fileID", true }, { "count", "number", true }, { "quality", "ItemQuality", true }, { "canUse", "bool", true }, { "isCurrency", "bool", true } },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["AutoLootMailItem"] = {
    args = { { "index", "luaIndex", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["CheckInbox"] = {   -- HelloTrade 0.4.35: as Blizzard_MailFrame/MailFrame.lua calls it (no arguments, no returns used)
    args = {  },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  -- HelloTrade 0.4.3: SecureTransferDocumentation (TakeMailMoney: no arguments, no returns, HasRestrictions), the call
  -- of the mail-money dialog's Accept button (Blizzard_SecureTransferUI.lua L147-158).
  ["C_SecureTransfer.TakeMailMoney"] = {
    args = {  },
    returns = {  },
    mayReturnNothing = false, restricted = true, secretArguments = nil,
  },
  -- HelloTrade 0.4.3: four mail globals the generated documentation does not hold, as the client's own
  -- Blizzard_MailFrame/MailFrame.lua calls them (L585 and L1122 DeleteInboxItem(InboxFrame.openMailID), L1125
  -- ReturnInboxItem(InboxFrame.openMailID), L1650 TakeInboxMoney(self.mailIndex), L1653 TakeInboxItem(self.mailIndex,
  -- self.attachmentIndex)). Their returns are not used there.
  ["DeleteInboxItem"] = {
    args = { { "index", "luaIndex", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["ReturnInboxItem"] = {
    args = { { "index", "luaIndex", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["TakeInboxMoney"] = {
    args = { { "index", "luaIndex", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["TakeInboxItem"] = {
    args = { { "index", "luaIndex", false }, { "attachIndex", "luaIndex", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  -- HelloTrade 0.4.2: two item searches of the client's own house frame, which HelloTrade post-hooks (414 section 15.1).
  -- AuctionHouseDocumentation at the mirror commit; auction_api_16001.lua (generated, not edited by hand) names them only.
  ["C_AuctionHouse.SendSellSearchQuery"] = {
    args = { { "itemKey", "ItemKey", false }, { "sorts", "table", false }, { "separateOwnerItems", "bool", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.RefreshItemSearchResults"] = {
    args = { { "itemKey", "ItemKey", false }, { "minLevelFilter", "number", true }, { "maxLevelFilter", "number", true } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  -- HelloTrade 0.4.4: the client's commodity results, which `buy ... upto` counts (414 section 6). The same source.
  ["C_AuctionHouse.HasSearchResults"] = {
    args = { { "itemKey", "ItemKey", false } },
    returns = { { "hasSearchResults", "bool", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.GetNumCommoditySearchResults"] = {
    args = { { "itemID", "number", false } },
    returns = { { "numSearchResults", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.GetCommoditySearchResultInfo"] = {
    args = { { "itemID", "number", false }, { "commoditySearchResultIndex", "luaIndex", false } },
    returns = { { "result", "CommoditySearchResultInfo", true } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  -- HelloTrade 0.4.7 (`price ITEM`, 414 section 15.7): AuctionHouseDocumentation at the mirror commit (d9c22e3);
  -- the in-game dump of 30 Nov names it (names) but its entry was not taken.
  ["C_AuctionHouse.GetCommoditySearchResultsQuantity"] = {
    args = { { "itemID", "number", false } },
    returns = { { "totalQuantity", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  -- HelloTrade 0.4.13 (`post` of an item, 414 section 15.10): AuctionHouseDocumentation at the mirror commit
  -- (d9c22e3); the in-game dump of 30 Nov names them (names) but their entries were not taken.
  ["C_AuctionHouse.CalculateItemDeposit"] = {
    args = { { "item", "ItemLocation", false }, { "duration", "luaIndex", false }, { "quantity", "number", false } },
    returns = { { "depositCost", "number", true } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.ConfirmPostItem"] = {
    args = { { "item", "ItemLocation", false }, { "duration", "luaIndex", false }, { "quantity", "number", false },
      { "bid", "BigUInteger", true }, { "buyout", "BigUInteger", true } },
    returns = {  },
    mayReturnNothing = false, restricted = true, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.GetItemKeyFromItem"] = {
    args = { { "item", "ItemLocation", false } },
    returns = { { "itemKey", "ItemKey", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.PostItem"] = {
    args = { { "item", "ItemLocation", false }, { "duration", "luaIndex", false }, { "quantity", "number", false },
      { "bid", "BigUInteger", true }, { "buyout", "BigUInteger", true } },
    returns = { { "needsConfirmation", "bool", false } },
    mayReturnNothing = false, restricted = true, secretArguments = "AllowedWhenUntainted",
  },
  -- HelloTrade 0.4.0: two globals the generated documentation does not hold, as the client's own UI calls them
  -- (Blizzard_MainMenuBarBagButtons: PutItemInBag(self:GetID()) on a bag slot button; PaperDollFrame:
  -- GetInventoryItemID("player", slot)). PutItemInBag's return (BankFrame: hadItem) is not used.
  -- HelloTrade 0.4.6 (`hover`, 414 section 15.3): UnitExists from UnitDocumentation and
  -- issecretvalue from FrameScriptDocumentation, both at the mirror commit.
  ["UnitExists"] = {
    args = { { "unit", "UnitToken", true } },
    returns = { { "result", "bool", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["issecretvalue"] = {
    args = { { "value", "LuaValueReference", false } },
    returns = { { "isSecret", "bool", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["PutItemInBag"] = {
    args = { { "inventoryID", "luaIndex", false } },
    returns = { { "hadItem", "bool", true } },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  -- HelloTrade 0.4.12 (`empty SLOT`, 414 section 15.9): a global the generated documentation does not hold, as the
  -- client calls it (Blizzard_MainMenuBarBagButtons at the mirror commit: PickupBagFromSlot(self:GetID()) on a bag
  -- slot button's drag). It returns nothing the UI uses.
  ["PickupBagFromSlot"] = {
    args = { { "inventoryID", "luaIndex", false } },
    returns = {  },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  -- HelloTrade 0.4.19 (`bag ... bind`, 414 section 15.15): a global the generated documentation does not hold, as the
  -- client calls it (Blizzard_StaticPopup_Game/Mainline/GameDialogDefs.lua at the mirror commit: the EQUIP_BIND
  -- dialog's OnAccept, EquipPendingItem(data.slot)). It returns nothing the UI uses.
  ["EquipPendingItem"] = {
    args = { { "slot", "luaIndex", false } },
    returns = {  },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["GetInventoryItemID"] = {
    args = { { "unit", "UnitToken", false }, { "invSlot", "luaIndex", false } },
    returns = { { "itemID", "number", true } },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  -- HelloTrade 0.4.0: GameCursorDocumentation, CursorDocumentation and ItemDocumentation (GetItemGUID) at the same mirror commit.
  ["CursorHasItem"] = {
    args = {  },
    returns = { { "result", "bool", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["ClearCursor"] = {
    args = {  },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["C_Cursor.GetCursorItem"] = {
    args = {  },
    returns = { { "item", "ItemLocation", false } },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["C_Item.GetItemGUID"] = {
    args = { { "itemLocation", "ItemLocation", false } },
    returns = { { "itemGUID", "WOWGUID", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  -- HelloTrade 0.4.26 (`send`, `vendor`, 414 section 15.19): ItemDocumentation (IsBound) and GossipInfoDocumentation
  -- (GetOptions, SelectOption) at the mirror commit (d9c22e3).
  -- HelloTrade 0.4.32 (`destroy`, 414 section 15.20): ItemDocumentation (DeleteItem) at the forever branch of the
  -- public UI source mirror (Gethe/wow-ui-source, read 6 Dec 2026): restricted, its GUID argument AllowedWhenUntainted.
  ["C_Item.DeleteItem"] = {
    args = { { "itemGUID", "WOWGUID", false } },
    returns = {  },
    mayReturnNothing = false, restricted = true, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Item.IsBound"] = {
    args = { { "itemLocation", "ItemLocation", false } },
    returns = { { "isBound", "bool", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_GossipInfo.GetOptions"] = {
    args = {  },
    returns = { { "info", "table", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["C_GossipInfo.SelectOption"] = {
    args = { { "optionID", "number", false }, { "text", "cstring", true }, { "confirmed", "bool", true } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  -- HelloTrade 0.4.26: five send-mail globals the generated documentation does not hold, as the client's own
  -- Blizzard_MailFrame/MailFrame.lua calls them at the mirror commit (SetSendMailMoney(copper),
  -- SendMail(name, subject, body, replyMailID), ClickSendMailItemButton(self:GetID(), button == "RightButton"),
  -- GetSendMailPrice() against GetMoney()); ClearSendMail() as its name says. Their returns are not used there.
  ["SendMail"] = {
    args = { { "recipient", "string", false }, { "subject", "string", false }, { "body", "string", false },
      { "replyMailID", "number", true } },
    returns = {  },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["ClickSendMailItemButton"] = {
    args = { { "itemIndex", "luaIndex", true }, { "clearItem", "bool", true } },
    returns = {  },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["SetSendMailMoney"] = {
    args = { { "copper", "number", false } },
    returns = {  },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["ClearSendMail"] = {
    args = {  },
    returns = {  },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["GetSendMailPrice"] = {
    args = {  },
    returns = { { "price", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  -- HelloTrade 0.4.26 (round 1 of #575's review): the send form's draft, as the client's UI reads and sets it at the
  -- mirror commit: MailFrame.lua (GetSendMailItem(i): itemName, itemID, itemTexture, stackCount, quality; SetSendMailCOD(0)
  -- before each send) and Blizzard_MoneyFrame/Shared/MoneyFrame.lua (GetSendMailMoney(), GetSendMailCOD()).
  ["GetSendMailItem"] = {
    args = { { "itemIndex", "luaIndex", false } },
    returns = { { "itemName", "string", true }, { "itemID", "number", true }, { "itemTexture", "fileID", true },
      { "stackCount", "number", true }, { "quality", "ItemQuality", true } },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
  ["GetSendMailMoney"] = {
    args = {  },
    returns = { { "money", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["GetSendMailCOD"] = {
    args = {  },
    returns = { { "cod", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["SetSendMailCOD"] = {
    args = { { "copper", "number", false } },
    returns = {  },
    mayReturnNothing = true, restricted = false, secretArguments = nil,
  },
},
events = {
  ADDON_LOADED = { { "addOnName", "cstring", false }, { "containsBindings", "bool", false } },
  MAIL_SHOW = {  },
  MAIL_INBOX_UPDATE = {  },   -- 0.4.23 (MailInfoDocumentation: MailInboxUpdate, no payload)
  MAIL_CLOSED = {  },
  MERCHANT_SHOW = {  },
  MERCHANT_CLOSED = {  },
  SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY = {  },
  SECURE_TRANSFER_CANCEL = {  },
  PLAYER_MONEY = {  },
  UI_ERROR_MESSAGE = { { "errorType", "luaIndex", false }, { "message", "string", false } },
  -- AuctionHouseDocumentation at the same mirror commit (d9c22e3); the in-game dump of 30 Nov lacks it.
  ITEM_SEARCH_RESULTS_ADDED = { { "itemKey", "ItemKey", false } },
  COMMODITY_SEARCH_RESULTS_UPDATED = { { "itemID", "number", false } },   -- HelloTrade 0.4.7 (`price`)
  -- ContainerDocumentation at the same mirror commit (HelloTrade 0.4.0, `bag`)
  BAG_UPDATE_DELAYED = {  },
  -- PaperDollInfoDocumentation at the same mirror commit (HelloTrade 0.4.19): equipping an item that binds asks first
  EQUIP_BIND_CONFIRM = { { "slot", "number", false }, { "itemLocation", "ItemLocation", false } },
  -- HelloTrade 0.4.26 (414 section 15.19): MailInfoDocumentation, SecureTransferDocumentation (all three synchronous)
  -- and GossipInfoDocumentation (both synchronous) at the same mirror commit
  MAIL_SEND_SUCCESS = {  },
  MAIL_FAILED = { { "itemID", "number", true } },
  SECURE_TRANSFER_CONFIRM_SEND_MAIL = {  },
  GOSSIP_SHOW = { { "uiTextureKit", "textureKit", true } },
  GOSSIP_CLOSED = { { "interactionIsContinuing", "bool", false } },
},
tables = {
  ContainerItemInfo = { { "iconFileID", "fileID", false }, { "stackCount", "number", false }, { "isLocked", "bool", false }, { "quality", "ItemQuality", true }, { "isReadable", "bool", false }, { "hasLoot", "bool", false }, { "hyperlink", "string", false }, { "isFiltered", "bool", false }, { "hasNoValue", "bool", false }, { "itemID", "number", false }, { "isBound", "bool", false }, { "itemName", "string", false } },
  CommoditySearchResultInfo = { { "itemID", "number", false }, { "quantity", "number", false }, { "unitPrice", "BigUInteger", false }, { "auctionID", "number", false }, { "owners", "table", false }, { "totalNumberOfOwners", "number", false }, { "timeLeftSeconds", "number", true }, { "numOwnerItems", "number", false }, { "containsOwnerItem", "bool", false }, { "containsAccountItem", "bool", false } },
},
}
