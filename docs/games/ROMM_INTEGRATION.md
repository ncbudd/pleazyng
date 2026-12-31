# Stream games from RomM

Open **Games → Connect RomM**, enter your server address including its reverse proxy prefix, and approve the code or QR in RomM. A personal client token also works. Each Pleazyng profile has its own server connections and library cache. If secure credential storage is unavailable, sign in again after restarting the app.

RomM runs the game on the server. Pleazyng displays the WebRTC stream and sends input to the session. The server must enable streaming for the selected platform, have the game files available and have a free compatible container. The device needs the embedded WebRTC receiver. Browsing the library alone does not establish that a game can stream.

## Browse and play

Search queries page the server. Select a source to filter its platforms and
normal/smart/virtual collections. Details show files, sibling copies, metadata,
manuals, screenshots and RetroAchievements information. Favorites synchronize
with the caller's favorite collection. Backlog, now-playing and completion
status update the exact ROM's user properties.

Cached rows still obey platform and collection filters when a refresh fails.

Choose **Stream from server** for a matching game. A stale library must refresh before playback. If no matching stream is offered, check the server’s streaming configuration, platform mapping and the selected game copy.

Streaming uses RomM's own session claim/status/heartbeat APIs and WebRTC room.
It does not reuse Steam's receiver. Launch options offer server-approved states,
saves, memory cards and multiplayer. Existing container memory cards require an
explicit keep/erase decision. Only the session owner can save/release/change
discs; joining another player's game grants no owner controls. Every owner
command includes the container and original claim timestamp. Save-and-exit
requires both `saved` and `released` acknowledgments.

Ended heartbeats retire the claim and its player surface. Cancellation during
startup releases a late successful claim, and old polls cannot revive a retired
session. Disc controls exclude playlist files and descriptor companion tracks.

## Session privacy

The player opens a separate loopback origin for each profile, server and room origin. The room only receives its session cookies. The library API token stays in the catalog client. Origin reservations persist across restarts and port collisions. Closing a session releases its receiver and its input focus.

## Ecosystem handoff

Canonical format:

```text
pleazyng://game?source=romm&server=https%3A%2F%2Fromm.example%2F&rom=42&copy=sha1%3A<40-hex>&platform=snes
```

The `server` must match an already connected source. `rom` identifies an indexed
copy; `copy` optionally strengthens it with SHA-1/MD5. An acquisition handoff may
supply `igdb` and `platform` before it has an indexed ROM ID. Pleazyng resolves the
metadata provider endpoint, checks sibling copies and asks the viewer to choose
when more than one matches. It never fuzzy-matches a title, fetches a link's
arbitrary content URL, silently switches accounts or auto-starts a game.
Unknown fields, duplicate query keys, credentials and malformed hashes are
rejected. A missing item remains an indexing state; SeerrNG and ROMarrNG retain
request/acquisition ownership.
