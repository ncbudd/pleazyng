# Pleazyng for Xbox Series S and Series X

Use the x64 MSIX bundle and dependency ZIP from the same build. In Xbox
Developer Mode, open Device Portal, choose Add, select the bundle and
add the included Microsoft VCLibs x64 package if requested. The .cer is
the public certificate for this development build. Each CI build uses a
fresh development key. No private key is distributed. This is a test
package, not Microsoft Store distribution.

Select Link Plex with a code and enter the code on plex.tv/link, then
select the secure server endpoint. For Jellyfin, enter your server URL
and select Jellyfin Quick Connect to approve the login from another device.

For manual connections, enter your server address including the scheme and optional base path.
Use your Plex token, Jellyfin or Emby user token, or a username and
password for Jellyfin or Emby. Credentials are held in memory for this
session. Prefer HTTPS. Use plain HTTP only on a trusted local network.
Use the D-pad to move, A to select and B to return. The system playback
controls handle seeking, volume, captions and supported audio tracks.

For identified 4K and PQ sources the app requests a compatible HDMI mode up to 60 Hz. It restores the default after playback. The native player negotiates with the operating system. A reported
capability is not a measurement of the HDMI signal. When the client cannot
establish a compatible base it requests server conversion. Direct URLs and
local files have no server fallback. No enhancement plane or native Dolby
Vision HDMI output is claimed. The console guide in the source tree records
the hardware checks still needed.
