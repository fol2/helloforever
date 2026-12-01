-- luacheck configuration for the HelloForever addon and its test harness.
std = "lua51"
max_line_length = false
codes = true
exclude_files = { "tests/*_SV.lua", "tests/vectors/*" } -- a vector is a file as the game loads it

files["HelloForever/*.lua"] = {
    ignore = { "211/addonName" }, -- every file opens with `local addonName, ns = ...`
    globals = {
        "HelloForeverDB", "SlashCmdList", "SLASH_HELLOFOREVER1",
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
        "CreateFrame", "C_Timer", "C_AuctionHouse", "C_Item", "C_Container", "C_Mail", "GetMoney", "GetTime", "date",
        "GetInboxNumItems", "GetInboxHeaderInfo", "AutoLootMailItem", "ERR_VENDOR_DOESNT_BUY",
    },
}

-- Temporary: the trade strip's measuring addon (docs/plans/414-S.md), deleted after the measurements.
files["tools/probes/HelloStripProbe/*.lua"] = {
    globals = { "HelloStripProbeDB", "SlashCmdList", "SLASH_HELLOSTRIPPROBE1" },
    read_globals = { "CreateFrame", "UIParent", "time", "debugprofilestop" },
}

files["tests/*.lua"] = {
    ignore = { "111", "112", "113", "121", "122", "131", "211", "212", "213", "311", "411", "421", "431", "432", "542", "611", "612", "631" },
}
