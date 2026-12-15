# RingView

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

## Run

```sh
swift run                     # debug, from the terminal
scripts/bundle.sh --install   # release build to ~/Applications/RingView.app
```

Needs macOS 14+ and Xcode/Swift 5.9+.

## Configuration

- **HA URL:** Settings (⌘,). Default `http://homeassistant.local:8123`.
- **Token:** read from the Keychain item the `ha` CLI saves (`ha token`),
  `ha_token`. The item name can be changed in Settings.
  `HA_TOKEN` in the environment overrides it.

The camera list comes from the entity registry: cameras whose platform is
`ring`, or every camera when none are found.

## Keys

| Key | Action |
| --- | --- |
| ⌘1 … ⌘9 | Switch camera |
| ⌘] / ⌘[ | Next / previous camera |
| ⌘R | Reconnect |
| ⇧⌘M | Mute / unmute (starts muted) |
| ⌥⌘T | Float window on top |

Status, reconnects and frame stats are logged to stderr.

## Note

Live view keeps the camera streaming. On battery Ring cameras that drains the
battery much faster than event recording does.
