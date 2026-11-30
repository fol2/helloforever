# 06 — HelloTrade in the game (#414)

The mock client (`tests/hellotrade_test.lua`) checks HelloTrade's logic. These need the game, at the auction house, with HelloTrade installed (the Trader lane installs it; `docs/specs/414.md`, section 8):

- [ ] F7 shows HelloTrade's binding (Key Bindings, AddOns: "HelloTrade") when F7 was free.
- [ ] After HelloForever's scan, the chat shows `HelloTrade scan of ...` and the top candidates.
- [ ] A commodity: press 1 starts, the chat shows `priced`, press 2 confirms and `bought` follows. Or the client refuses a call from a binding: write down the error.
- [ ] Gear: press 1 searches, the chat shows the listings under the NPC price, each press buys out one. Note which event follows a buyout.
- [ ] A gear item with several item levels: does the search by item id find them all?
- [ ] Taint: does a call from HelloTrade's binding get through? `StartCommoditiesPurchase` and `PlaceBid` are `HasRestrictions` in the client's documentation, and the purchase, search and item-key calls take arguments `AllowedWhenUntainted`. Write down any "blocked" or "action forbidden" message, per call. Seen on 30 Nov 2026 (the MacBook Pro's banker, supervised): addon code (Auctionator's Shopping tab) may start and confirm a commodity purchase inside a mouse click; a key binding and `PlaceBid` are still to see.
- [ ] Does a start ever go unanswered? HelloTrade then logs `commodities locked until the house closes` (a cancel is sent only after a start's answer, so a cancelled request has no late price to send).
- [ ] `/dump Enum.AuctionHouseSortOrder` (is `Price` there, and its value).
- [ ] An item on the ban list (5530) under its old sell price is never listed by HelloTrade.
