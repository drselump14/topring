# TopRing

Native macOS app that plays Ring camera live view continuously, through Home
Assistant. It uses the same path as the HA dashboard's camera card:
WebRTC signaling over HA's websocket (`camera/webrtc/offer`), with video
rendered natively by Google's WebRTC (Metal view).

## Continuous playback

Ring ends live sessions after a few minutes, and networks hiccup. A watchdog
rebuilds the session when:

- the peer connection fails or closes
- it stays `disconnected` longer than 4 s
- no frame arrives for 8 s while live (frozen stream)
- connecting takes longer than 25 s

Retries back off from 0.5 s up to 15 s. The last frame stays on screen while it
reconnects. The HA websocket reconnects on its own as well, and after the Mac
wakes from sleep.

## Window

One borderless video window, always on top: it floats over other apps, on
every Space and over full-screen apps, and keeps the video's shape when
resized. Drag it by the video. Hover to see the camera name and controls;
status shows only while not live. Closing the window ends the connection and
quits the app.

## Run

```sh
swift run                     # debug, from the terminal
scripts/bundle.sh --install   # release build to ~/Applications/TopRing.app
```

Needs macOS 15+ and Swift 6 toolchain (Xcode 16+).

## Configuration

- **HA URL:** Settings (⌘,). Default `http://homeassistant.local:8123`.
- **Token:** a Home Assistant long-lived access token, read from a Keychain
  generic password (service `ha_token` by default; change it in Settings).
  Store one with:

  ```sh
  security add-generic-password -s ha_token -a token -w   # prompts for the token
  ```

  `HA_TOKEN` in the environment overrides the Keychain.

Both settings can also be set from the shell:

```sh
defaults write local.ringview haURL https://homeassistant.example:8123
defaults write local.ringview keychainService my_ha_token
```

The camera list comes from the entity registry: cameras whose platform is
`ring`, or every camera when none are found.

## Alfred

`alfred/install.sh` installs the workflow (keyword `ring`): pick a camera or
Show/Hide, Next, Previous, Mute, Reconnect, Hide and stop, Quit. The camera
list comes from `~/Library/Application Support/TopRing/cameras.json`, which the
app writes, so the list needs one launch first. After editing
`alfred/build_info.py`, run it to regenerate `workflow/info.json`.

`install.sh` also gives each camera from that cache its own keyword, so the
cameras appear in Alfred's main search without `ring` (type "front" for
"Front Door"). These keywords exist only in the installed copy, not in the
committed `info.json`; re-run `install.sh` when the camera list changes.

## URL control

The workflow drives the app with `open -g ringview://…` (launches it if needed):

| URL | Action |
| --- | --- |
| `ringview://show[/<camera>]` | Show the window, optionally switching camera |
| `ringview://camera/<camera>` | Switch camera (entity_id or name, prefix ok) |
| `ringview://toggle` | Show / hide |
| `ringview://hide` | Hide and stop streaming |
| `ringview://next`, `prev` | Next / previous camera |
| `ringview://mute`, `reconnect`, `quit` | Mute toggle, fresh session, quit |

The scheme is registered by `scripts/bundle.sh --install`.

## Keys

| Key | Action |
| --- | --- |
| ⌘1 … ⌘9 | Switch camera |
| ⌘] / ⌘[ | Next / previous camera |
| ⌘R | Reconnect |
| ⇧⌘M | Mute / unmute (starts unmuted) |
| ⇧⌘H | Hide and stop streaming |

Status, reconnects and frame stats are logged to stderr.

## Note

Live view keeps the camera streaming. On battery Ring cameras that drains the
battery much faster than event recording does.
