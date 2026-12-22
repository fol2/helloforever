-- luacheck configuration for the HelloForever addon and its test harness.
std = "lua51"
max_line_length = false
codes = true
exclude_files = { "tests/*_SV.lua", "tests/vectors/*" } -- a vector is a file as the game loads it

files["HelloForever/*.lua"] = {
    ignore = { "211/addonName" }, -- every file opens with `local addonName, ns = ...`
    globals = {
        "HelloForeverDB", "SlashCmdList", "SLASH_HELLOFOREVER1", "HelloForeverLive",
        "HelloForever_OnAddonCompartmentClick", "HelloForever_OnAddonCompartmentEnter",
        "HelloForever_OnAddonCompartmentLeave",
    },
    read_globals = {
        "CreateFrame", "UIParent", "GetTime", "time", "date", "C_Timer",
        "UnitName", "GetRealmName", "UnitLevel", "UnitXP", "UnitXPMax", "UnitClass", "UnitRace",
        "UnitFactionGroup", "UnitStat", "UnitAttackPower", "UnitRangedAttackPower", "UnitArmor",
        "GetMoney", "GetXPExhaustion", "GetRealZoneText", "GetZoneText", "GetSubZoneText",
        "GetCritChance", "GetRangedCritChance", "GetHitModifier", "GetSpellHitModifier",
        "GetDodgeChance", "GetParryChance", "GetBlockChance",
        "GetInventoryItemLink", "GetInventoryItemID",
    },
}

files["HelloLink/*.lua"] = {
    globals = { "SlashCmdList", "SLASH_HELLOLINK1", "HelloLink_Inbox" },
    read_globals = { "CreateFrame", "UIParent" },
}

files["HelloTrade/*.lua"] = {
    globals = { "HelloTrade", "HelloTradeDB", "HelloTrade_Mode", "SlashCmdList", "SLASH_HELLOTRADE1",
        "BINDING_HEADER_HELLOTRADE", "BINDING_NAME_HELLOTRADE_MODE" },
    read_globals = {
        "CreateFrame", "C_Timer", "C_AuctionHouse", "C_Item", "C_Container", "C_Mail", "C_Cursor", "C_SecureTransfer", "hooksecurefunc", "_G", "GetMoney", "GetTime", "GetFramerate", "date",
        "GetInboxNumItems", "GetInboxHeaderInfo", "GetInboxInvoiceInfo", "GetInboxItem", "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT", "AutoLootMailItem", "CheckInbox", "ERR_VENDOR_DOESNT_BUY",
        "HelloForeverDB", "HelloLinkDB", "GetPhysicalScreenSize", "UIParent", "ItemLocation",
        "AUCTION_DURATION_ONE", "AUCTION_DURATION_TWO", "AUCTION_DURATION_THREE",
        "InCombatLockdown", "PutItemInBag", "PickupBagFromSlot", "EquipPendingItem", "GetInventoryItemID", "CursorHasItem", "ClearCursor", "NUM_BAG_SLOTS",
        "UnitExists", "issecretvalue", "GameTooltip", "GameTooltipTextLeft1",
        "SendMail", "ClickSendMailItemButton", "SetSendMailMoney", "ClearSendMail", "GetSendMailPrice", "GetSendMailItem",
        "GetSendMailMoney", "GetSendMailCOD", "SetSendMailCOD", "C_GossipInfo", "GameMenuFrame",
    },
}

files["HelloCast/*.lua"] = {
    globals = { "HelloCast", "HelloCastDB", "SlashCmdList", "SLASH_HELLOCAST1" },
    read_globals = {
        "CreateFrame", "UIParent", "C_Timer", "C_Spell", "C_SpellBook", "Enum", "InCombatLockdown", "issecretvalue",
        "SetOverrideBindingClick", "ClearOverrideBindings", "DEFAULT_CHAT_FRAME", "GetTime",
    },
}

files["tests/*.lua"] = {
    ignore = { "111", "112", "113", "121", "122", "131", "211", "212", "213", "311", "411", "421", "431", "432", "542", "611", "612", "631" },
}
