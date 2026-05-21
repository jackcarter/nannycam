# nannycam

A tiny, LAN-only multi-camera dashboard for a Raspberry Pi (or any Linux box).

- Browser-native playback of any RTSP/RTMP/HLS source via [go2rtc](https://github.com/AlexxIT/go2rtc) — no plugins.
- Dynamic tile grid: edit `streams:` in the config, refresh the page, done.
- Auto-reconnect, loading placeholders, Picture-in-Picture on iOS and Android.
- One unprivileged systemd service. ~5 MB of go2rtc binary, ~5 KB of HTML.

```
┌──────────────────────────────────────────────────────────┐
│ http://cameras.local/                                    │
├─────────────────────────────┬────────────────────────────┤
│                             │                            │
│         living-room         │          nursery           │
│                             │                            │
└─────────────────────────────┴────────────────────────────┘
```

## How it works

1. **go2rtc** pulls each RTSP stream once and re-publishes it over HTTP as
   fragmented MP4 (`/api/stream.mp4?src=<name>`). The H.264 + AAC pass through
   untouched — no transcoding, so a Pi 2 handles several cameras with the CPU
   nearly idle.
2. A static `index.html` calls `/api/streams`, builds one `<video>` tile per
   stream, and points each tile at the fMP4 endpoint.
3. Avahi advertises the host as `<name>.local`, so the dashboard is reachable
   at e.g. `http://cameras.local/` on any LAN device with Bonjour/mDNS (macOS,
   iOS, Android, modern Windows, most Linux).

It's local only because the Pi has an RFC1918 address behind your router's
NAT — nothing here intentionally exposes it to the internet.

## Requirements

- A Linux host (Raspberry Pi OS, Debian, Ubuntu, etc.) with `systemd`, `curl`,
  and `avahi-daemon`.
- One or more cameras with an RTSP feed (most IP cameras, UniFi Protect,
  Reolink, Hikvision, Amcrest, etc.).
- All viewers on the same LAN as the Pi.

## Install

On the Pi:

```bash
git clone https://github.com/<you>/nannycam.git
cd nannycam
cp config/go2rtc.yaml.example config/go2rtc.yaml
$EDITOR config/go2rtc.yaml   # add your streams
sudo bash scripts/install.sh
```

Then open `http://cameras.local/` from any device on your LAN.

### Installing from another machine (no editor on the Pi)

```bash
# On your laptop:
cp .env.example .env
$EDITOR .env                                            # fill in RPI_HOST/USER/PASSWORD
cp config/go2rtc.yaml.example config/go2rtc.yaml
$EDITOR config/go2rtc.yaml

brew install hudochenkov/sshpass/sshpass                # macOS — needed for non-interactive ssh
sshpass -p "$RPI_PASSWORD" ssh "$RPI_USER@$RPI_HOST" 'sudo bash -s' < scripts/install.sh
```

## Configure

Edit `/etc/go2rtc/go2rtc.yaml` on the Pi (or `config/go2rtc.yaml` locally and
re-run `scripts/install.sh`, or use `scripts/deploy.sh --restart`).

```yaml
streams:
  living-room: rtsp://192.168.1.50:554/h264_main
  nursery:     rtsp://user:pass@192.168.1.51:554/Streaming/Channels/101
  garage:      rtsp://192.168.1.52:554/cam/realmonitor?channel=1&subtype=0
```

Stream names become tile labels. Add/remove freely — the HTML reads them at
page load. After editing the config:

```bash
sudo systemctl restart go2rtc
```

### Getting an RTSP URL from your camera

Every camera exposes RTSP differently. A couple of common ones:

**UniFi Protect** (tested with a G3 Instant on a UDM/Cloud Key)

1. Open the camera in Protect → **Settings** (gear icon).
2. Scroll to **Share Livestream** → check **Enable Secure RTSPS Output** and
   pick a resolution.
3. Copy the `rtsps://` URL. It looks like:
   ```
   rtsps://<NVR_IP>:7441/<STREAM_KEY>?enableSrtp
   ```
4. Convert it to a plain RTSP URL go2rtc can use:
   - change the scheme from `rtsps://` to `rtsp://`
   - change the port from `7441` to `7447`
   - drop the `?enableSrtp` query string

   Result:
   ```
   rtsp://<NVR_IP>:7447/<STREAM_KEY>
   ```

   UniFi Protect listens on both ports — `7441` serves the encrypted SRTP/RTSPS
   stream the browser can't speak natively, `7447` serves the same stream as
   plain RTSP, which go2rtc proxies straight to the browser.

**Other cameras**

Most ONVIF cameras (Reolink, Hikvision, Amcrest, Dahua, Axis, etc.) expose RTSP
directly. The exact path varies by vendor; check the camera's documentation or
the [iSpy camera connection database](https://www.ispyconnect.com/cameras).
Typical shapes:

```yaml
streams:
  reolink:    rtsp://user:pass@192.168.1.50:554/h264Preview_01_main
  hikvision:  rtsp://user:pass@192.168.1.51:554/Streaming/Channels/101
  dahua:      rtsp://user:pass@192.168.1.52:554/cam/realmonitor?channel=1&subtype=0
```

### Choosing the port

Default is `80` so the URL is bare (`http://cameras.local/`). The systemd
unit grants `CAP_NET_BIND_SERVICE` so the unprivileged `go2rtc` user can bind
it. If you'd rather use a high port, change `api.listen` in
`config/go2rtc.yaml` and remove the `AmbientCapabilities=` line from
`systemd/go2rtc.service`.

## Iterating on the dashboard

`scripts/deploy.sh` ships your local `www/index.html` and `config/go2rtc.yaml`
to the Pi without re-running the full installer:

```bash
bash scripts/deploy.sh            # just push files
bash scripts/deploy.sh --restart  # push files and restart go2rtc
```

## Repo layout

```
config/
  go2rtc.yaml.example   # template — copy to go2rtc.yaml and edit
www/
  index.html            # the dashboard (single file, no build step)
systemd/
  go2rtc.service        # systemd unit, hardened, unprivileged user
scripts/
  install.sh            # one-shot setup (download binary, write configs, enable service)
  deploy.sh             # push local edits to an already-installed Pi
.env.example            # template for deploy.sh / remote install
```

## Notes and limitations

- **One PiP at a time** — browser spec. Tapping PiP on a second tile swaps.
- **iOS PiP needs a user tap** to start (browser policy). The button supplies it.
- **No authentication.** Anyone on your LAN can view the dashboard. If that
  matters, put it behind a reverse proxy with HTTP basic auth, or restrict
  access via `iptables`/`nftables` to specific source IPs.
- **Older Bullseye Raspberry Pi OS** has archived APT mirrors; the installer
  doesn't `apt install` anything, but if you want extras (e.g. `ffmpeg` for
  snapshots), point `/etc/apt/sources.list` at `archive.debian.org` first.

## License

MIT. See [LICENSE](LICENSE).
