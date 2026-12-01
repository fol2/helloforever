-- The client's own documentation of the auction-house calls and events HelloTrade uses (#414).
-- Taken read-only from the game client 1.60.1.71139 (Nov 24 2026, Interface 16001): the
-- C_AuctionHouse system of Blizzard_APIDocumentationGenerated, C_Item.GetItemInfo, and the event
-- documentation. Each entry is { name, type, nilable[, default] }. tests/hellotrade_test.lua checks
-- its test double against this file. Generated with jq from the dump; do not edit by hand.
return {
build = { "1.60.1", "71139", "Nov 24 2026", 16001 },
functions = {
  ["C_AuctionHouse.CancelCommoditiesPurchase"] = {
    args = {  },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["C_AuctionHouse.ConfirmCommoditiesPurchase"] = {
    args = { { "itemID", "number", false }, { "quantity", "number", false } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.GetItemKeyInfo"] = {
    args = { { "itemKey", "ItemKey", false }, { "restrictQualityToFilter", "bool", false, false } },
    returns = { { "itemKeyInfo", "ItemKeyInfo", true } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.GetItemSearchResultInfo"] = {
    args = { { "itemKey", "ItemKey", false }, { "itemSearchResultIndex", "luaIndex", false } },
    returns = { { "result", "ItemSearchResultInfo", true } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.GetNumItemSearchResults"] = {
    args = { { "itemKey", "ItemKey", false } },
    returns = { { "numItemSearchResults", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.GetQuoteDurationRemaining"] = {
    args = {  },
    returns = { { "quoteDurationSeconds", "number", false } },
    mayReturnNothing = false, restricted = false, secretArguments = nil,
  },
  ["C_AuctionHouse.MakeItemKey"] = {
    args = { { "itemID", "number", false }, { "itemLevel", "number", false, 0 }, { "itemSuffix", "number", false, 0 }, { "battlePetSpeciesID", "number", false, 0 } },
    returns = { { "itemKey", "ItemKey", false } },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.PlaceBid"] = {
    args = { { "auctionID", "number", false }, { "bidAmount", "BigUInteger", false } },
    returns = {  },
    mayReturnNothing = false, restricted = true, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.SendSearchQuery"] = {
    args = { { "itemKey", "ItemKey", false }, { "sorts", "table", false }, { "separateOwnerItems", "bool", false }, { "minLevelFilter", "number", false, 0 }, { "maxLevelFilter", "number", false, 0 } },
    returns = {  },
    mayReturnNothing = false, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
  ["C_AuctionHouse.StartCommoditiesPurchase"] = {
    args = { { "itemID", "number", false }, { "quantity", "number", false } },
    returns = {  },
    mayReturnNothing = false, restricted = true, secretArguments = "AllowedWhenUntainted",
  },
  ["C_Item.GetItemInfo"] = {
    args = { { "itemInfo", "ItemInfo", false } },
    returns = { { "itemName", "cstring", false }, { "itemLink", "cstring", false }, { "itemQuality", "ItemQuality", false }, { "itemLevel", "number", false }, { "itemMinLevel", "number", false }, { "itemType", "cstring", false }, { "itemSubType", "cstring", false }, { "itemStackCount", "number", false }, { "itemEquipLoc", "cstring", false }, { "itemTexture", "fileID", false }, { "sellPrice", "number", false }, { "classID", "number", false }, { "subclassID", "number", false }, { "bindType", "number", false }, { "expansionID", "number", false }, { "setID", "number", true }, { "isCraftingReagent", "bool", false }, { "itemDescription", "cstring", false } },
    mayReturnNothing = true, restricted = false, secretArguments = "AllowedWhenUntainted",
  },
},
events = {
  AUCTION_HOUSE_SHOW = {  },
  AUCTION_HOUSE_CLOSED = {  },
  COMMODITY_PRICE_UPDATED = { { "updatedUnitPrice", "BigUInteger", false }, { "updatedTotalPrice", "BigUInteger", false } },
  COMMODITY_PRICE_UNAVAILABLE = {  },
  COMMODITY_PURCHASE_SUCCEEDED = {  },
  COMMODITY_PURCHASE_FAILED = {  },
  ITEM_SEARCH_RESULTS_UPDATED = { { "itemKey", "ItemKey", false }, { "newAuctionID", "number", true } },
  AUCTION_HOUSE_PURCHASE_COMPLETED = { { "auctionID", "number", false } },
  AUCTION_HOUSE_SHOW_ERROR = { { "error", "AuctionHouseError", false } },
  AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = {  },
  AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = {  },
  AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = {  },
  AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = {  },
  AUCTION_HOUSE_THROTTLED_SYSTEM_READY = {  },
},
tables = {
  AuctionHouseSortType = { { "sortOrder", "AuctionHouseSortOrder", false }, { "reverseSort", "bool", false } },
  ItemKey = { { "itemID", "number", false }, { "itemLevel", "number", false, 0 }, { "itemSuffix", "number", false, 0 }, { "battlePetSpeciesID", "number", false, 0 } },
  ItemKeyInfo = { { "itemID", "number", false }, { "battlePetSpeciesID", "number", false }, { "itemName", "string", false }, { "battlePetLink", "string", true }, { "appearanceLink", "string", true }, { "quality", "ItemQuality", false }, { "iconFileID", "number", false }, { "isPet", "bool", false }, { "isCommodity", "bool", false }, { "isEquipment", "bool", false } },
  ItemSearchResultInfo = { { "itemKey", "ItemKey", false }, { "owners", "table", false }, { "totalNumberOfOwners", "number", false }, { "timeLeft", "AuctionHouseTimeLeftBand", false }, { "auctionID", "number", false }, { "quantity", "number", false }, { "itemLink", "string", true }, { "containsOwnerItem", "bool", false }, { "containsAccountItem", "bool", false }, { "containsSocketedItem", "bool", false }, { "bidder", "WOWGUID", true }, { "minBid", "BigUInteger", true }, { "bidAmount", "BigUInteger", true }, { "buyoutAmount", "BigUInteger", true }, { "timeLeftSeconds", "number", true } },
},
-- every C_AuctionHouse name the client has (type() of each): a mocked name must be one of them
names = { "CalculateCommodityDeposit", "CalculateItemDeposit", "CanCancelAuction", "CancelAuction", "CancelCommoditiesPurchase", "CancelSell", "CloseAuctionHouse", "ConfirmCommoditiesPurchase", "ConfirmPostCommodity", "ConfirmPostItem", "FavoritesAreAvailable", "GetAuctionInfoByID", "GetAuctionItemSubClasses", "GetAvailablePostCount", "GetBidInfo", "GetBidType", "GetBids", "GetBrowseResults", "GetCancelCost", "GetCommoditySearchResultInfo", "GetCommoditySearchResultsQuantity", "GetExtraBrowseInfo", "GetFilterGroups", "GetItemCommodityStatus", "GetItemKeyFromItem", "GetItemKeyInfo", "GetItemKeyRequiredLevel", "GetItemKeySampleLink", "GetItemSearchResultInfo", "GetItemSearchResultsQuantity", "GetMaxBidItemBid", "GetMaxBidItemBuyout", "GetMaxCommoditySearchResultPrice", "GetMaxItemSearchResultBid", "GetMaxItemSearchResultBuyout", "GetMaxOwnedAuctionBid", "GetMaxOwnedAuctionBuyout", "GetNumBidTypes", "GetNumBids", "GetNumCommoditySearchResults", "GetNumItemSearchResults", "GetNumOwnedAuctionTypes", "GetNumOwnedAuctions", "GetNumReplicateItems", "GetOwnedAuctionInfo", "GetOwnedAuctionType", "GetOwnedAuctions", "GetQuoteDurationRemaining", "GetReplicateItemBattlePetInfo", "GetReplicateItemInfo", "GetReplicateItemLink", "GetReplicateItemTimeLeft", "GetTimeLeftBandInfo", "HasFavorites", "HasFullBidResults", "HasFullBrowseResults", "HasFullCommoditySearchResults", "HasFullItemSearchResults", "HasFullOwnedAuctionResults", "HasMaxFavorites", "HasSearchResults", "IsFavoriteItem", "IsSellItemValid", "IsThrottledMessageSystemReady", "MakeItemKey", "PlaceBid", "PostCommodity", "PostItem", "QueryBids", "QueryOwnedAuctions", "RefreshCommoditySearchResults", "RefreshItemSearchResults", "ReplicateItems", "RequestMoreBrowseResults", "RequestMoreCommoditySearchResults", "RequestMoreItemSearchResults", "RequestOwnedAuctionBidderInfo", "SearchForFavorites", "SearchForItemKeys", "SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "SetFavoriteItem", "ShouldAutoPopulatePrice", "StartCommoditiesPurchase", "SupportsCopperValues" },
}
