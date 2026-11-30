# 06 — HelloTrade in the game (#414)

The mock client (`tests/hellotrade_test.lua`) checks HelloTrade's logic. These need the game, at the auction house, with HelloTrade installed (the Trader lane installs it; `docs/specs/414.md`, section 8):

- [ ] F7 shows HelloTrade's binding (Key Bindings, AddOns: "HelloTrade") when F7 was free.
- [ ] After HelloForever's scan, the chat shows `HelloTrade scan of ...` and the top candidates.
- [ ] A commodity: press 1 starts, the chat shows `priced`, press 2 confirms and `bought` follows. Or the client refuses a call from a binding: write down the error.
- [ ] Gear: press 1 searches, the chat shows the listings under the NPC price, each press buys out one. Note which event follows a buyout.
- [ ] A gear item with several item levels: does the search by item id find them all?
