# When a measured cause points at our own design, propose the fix; test the spec's stated reason

Moved from `LESSONS.md` on 2026-12-02, when the live log passed fifteen entries.

- Cause: on 23 Nov 2026 the stops with no new frame came as another app came in front of the game; a window over the row is the likely cause (the capture reads the display). The lead wrote "the stops are not format 3's: the row must be on the screen" and a side note advised the owner to move windows away. The fix was ours: capture the game's window. Spec 232 had ruled window capture out because "the owner plays full screen", but a full-screen game is a window too. The owner: "are we not agreed to get window not screen?", "think smartly next time".
- Fix: the owner decision of 2026-11-23 ("The reader captures the game's window, not the display"); the window-capture PR
- Done right: when a cause is found, ask what in our own design lets it happen and propose that change before advice to the owner. When a spec rules an option out, check its reason against the facts (here: what a window is) before relying on it.
- Seen: 1× (2026-11-23)
