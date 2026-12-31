# RomM streaming acceptance

Use [the RomM setup guide](ROMM_INTEGRATION.md) with a streaming-enabled server and a client that supports the embedded WebRTC receiver.

1. Pair a profile, browse platforms and collections, and verify that similar titles on different servers remain distinct.
2. Check a title with no matching server container, a missing file, an occupied host and an expired session. Only current, compatible server routes should start.
3. Launch a game, exercise controller and touch input, save and exit, then resume the same server save from another device.
4. Join a multiplayer room and verify that only the owner can change discs, save or release it.
5. Test cancellation during startup, interrupted heartbeats, loss of connectivity and switching profiles. Confirm that a retired session cannot reclaim focus or expose another account’s room.

RomM manages the catalog, game files, permissions and running sessions. Requests and acquisition remain in SeerrNG and ROMarrNG or QuestarrNG. A RomM connection works independently of those services.
