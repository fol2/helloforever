# Makes tests/fixtures/auction_api_16001.lua from the client's read-only dump of its API documentation
# (HelloLinkDB.apiDoc, written out as JSON: the C_AuctionHouse system, C_Item.GetItemInfo, the auction events):
#   jq -r -f tests/fixtures/auction_api_16001.jq auction-api-doc.json > tests/fixtures/auction_api_16001.lua
# The dump holds no names or paths; it is not kept in this repository. An event that the dump's event list
# (.e) does not hold is taken from the C_AuctionHouse system's own events (.ah.Events); one in neither is an error.
def q: if . == null then "nil" elif type=="string" then @json elif type=="boolean" then tostring else tostring end;
def arg: "{ \(.Name|q), \(.Type|q), \(.Nilable|q)\(if .Default != null then ", " + (.Default|q) else "" end) }";
def fn($ns): "  [\"\($ns).\(.Name)\"] = {\n    args = { \([.Arguments[]? | arg] | join(", ")) },\n    returns = { \([.Returns[]? | arg] | join(", ")) },\n    mayReturnNothing = \((.MayReturnNothing // false)|q), restricted = \((.HasRestrictions // false)|q), secretArguments = \(.SecretArguments|q),\n  },";
def tbl: "  \(.Name) = { \([.Fields[] | arg] | join(", ")) },";
def ev: "  \(.LiteralName) = { \([.Payload[]? | arg] | join(", ")) },";
["MakeItemKey","GetItemKeyInfo","StartCommoditiesPurchase","ConfirmCommoditiesPurchase","CancelCommoditiesPurchase","GetQuoteDurationRemaining","SendSearchQuery","GetNumItemSearchResults","GetItemSearchResultInfo","PlaceBid",
 "PostCommodity","ConfirmPostCommodity","CalculateCommodityDeposit","GetAvailablePostCount","IsSellItemValid","GetItemCommodityStatus","SupportsCopperValues","IsThrottledMessageSystemReady",
 "QueryOwnedAuctions","GetNumOwnedAuctions","GetOwnedAuctionInfo","HasFullOwnedAuctionResults","CancelAuction","CanCancelAuction","GetCancelCost",
 "GetNumCommoditySearchResults","GetCommoditySearchResultInfo","GetCommoditySearchResultsQuantity","HasFullCommoditySearchResults"] as $fns |
["AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","COMMODITY_PRICE_UPDATED","COMMODITY_PRICE_UNAVAILABLE","COMMODITY_PURCHASE_SUCCEEDED","COMMODITY_PURCHASE_FAILED","ITEM_SEARCH_RESULTS_UPDATED","COMMODITY_SEARCH_RESULTS_UPDATED","AUCTION_HOUSE_PURCHASE_COMPLETED","AUCTION_HOUSE_SHOW_ERROR",
 "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT","AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED","AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED","AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED","AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
 "AUCTION_HOUSE_AUCTION_CREATED","AUCTION_HOUSE_POST_WARNING","AUCTION_HOUSE_POST_ERROR","OWNED_AUCTIONS_UPDATED","AUCTION_CANCELED","AUCTION_HOUSE_AUCTIONS_EXPIRED","AUCTION_HOUSE_ITEM_DELIVERY_DELAY_UPDATE","AUCTION_HOUSE_SHOW_NOTIFICATION"] as $evs |
["ItemKey","ItemKeyInfo","ItemSearchResultInfo","AuctionHouseSortType","OwnedAuctionInfo","CommoditySearchResultInfo"] as $tbls |
"-- The client's own documentation of the auction-house calls and events HelloTrade uses (#414).\n-- Taken read-only from the game client \(.build[0]).\(.build[1]) (\(.build[2]), Interface \(.build[3])): the\n-- C_AuctionHouse system of Blizzard_APIDocumentationGenerated, C_Item.GetItemInfo, and the event\n-- documentation. Each entry is { name, type, nilable[, default] }. tests/hellotrade_test.lua checks\n-- its test double against this file. Generated with jq from the dump (tests/fixtures/auction_api_16001.jq);\n-- checked against the mirror Ketho/wow-ui-source-forever at d9c22e3. Do not edit by hand.\nreturn {\nbuild = { \(.build[0]|q), \(.build[1]|q), \(.build[2]|q), \(.build[3]) },\nfunctions = {\n" +
([.ah.Functions[] | select(.Name as $n | $fns | index($n)) | fn("C_AuctionHouse")] + [.f | fn("C_Item")] | join("\n")) +
"\n},\nevents = {\n" + ([$evs[] as $x | (.e[$x] // first(.ah.Events[] | select(.LiteralName == $x)) // error("the dump lacks the event \($x)"))] | map(ev) | join("\n")) +
"\n},\ntables = {\n" + ([.ah.Tables[] | select(.Name as $n | $tbls | index($n)) | tbl] | join("\n")) +
"\n},\n-- every C_AuctionHouse name the client has (type() of each): a mocked name must be one of them\nnames = { " + ([.t | keys[] | select(startswith("C_Item.") | not) | @json] | join(", ")) + " },\n}"
