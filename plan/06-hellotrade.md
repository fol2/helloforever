# 06 — HelloTrade in the game (#414)

The mock client (`tests/hellotrade_test.lua`) checks HelloTrade's logic. These need the game, at the auction house, with HelloTrade installed (the Trader lane installs it; `docs/specs/414.md`, section 8):

- [ ] F7 shows HelloTrade's binding (Key Bindings, AddOns: "HelloTrade") when F7 was free.
- [ ] After HelloForever's scan, the chat shows `HelloTrade scan of ...` and the top candidates.
- [ ] A commodity: press 1 starts, the chat shows `priced`, press 2 confirms and `bought` follows. Or the client refuses a call from a binding: write down the error.
- [ ] Gear: press 1 searches, the chat shows the listings under the NPC price, each press buys out one. Note which event follows a buyout.
- [ ] A gear item with several item levels: does the search by item id find them all?
- [ ] Taint: does a call from HelloTrade's binding get through? `StartCommoditiesPurchase` and `PlaceBid` are `HasRestrictions` in the client's documentation, and the purchase, search and item-key calls take arguments `AllowedWhenUntainted`. Write down any "blocked" or "action forbidden" message, per call. Seen on 30 Nov 2026 (the MacBook Pro's banker, supervised): addon code (Auctionator's Shopping tab) may start and confirm a commodity purchase inside a mouse click; a key binding and `PlaceBid` are still to see.
- [ ] Does a start ever go unanswered? HelloTrade then logs `commodities locked until the house closes`.
- [ ] The price assumption (`docs/specs/414.md`, 4.1, unverified): does a cancelled or a done request ever get a later `COMMODITY_PRICE_UPDATED`, and does a start ever get more than one? HelloTrade's own log cannot settle it, so the check records the raw events: with `/etrace` (or an event-logging frame of the checker's own, not part of HelloTrade), note every `COMMODITY_PRICE_UPDATED` with its two values and its time, after each cancel and each buy, until the next start. What HelloTrade's log can and cannot identify:
  - **Can:** a price that comes while idle or during gear (`a price with no start of its own`, then the lock); a second price while priced or confirming (`the quote changed`, then the lock); a total that is not unit price times quantity (the cancel, then the lock).
  - **Cannot:** a late price of an earlier request that comes after the next start has begun, with the same quantity, before that start's own price: HelloTrade takes it as the new start's price (`priced`). Only the raw record shows it: two prices after one start, or a price after a cancel or a buy that came after the next start. Within one visit this needs a done request followed by a new start (a cancel or a failure locks commodities, so no start follows one).
- [ ] `/dump Enum.AuctionHouseSortOrder` (is `Price` there, and its value).
- [ ] An item on the ban list (5530) under its old sell price is never listed by HelloTrade.
