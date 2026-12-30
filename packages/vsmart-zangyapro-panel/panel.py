#!/usr/bin/python3
"""Display mode "panel": show the pictures a computer serves, full screen, view only.

The computer renders the whole screen and serves it as PNG at one address (docs/panel.md). This
program only asks for the newest picture and draws it, so the phone runs no browser. Each request
carries the phone's own numbers (battery, temperatures, CPU, memory, disk, uptime) in the header
X-Phone-Stats, so the computer can show them too. The panel is
dark until a picture arrives, and goes dark again when the computer answers 204 (turned off there)
or has not answered for DARK_AFTER seconds (computer off, asleep, or no network).
"""
import glob
import http.client
import io
import json
import os
import select
import signal
import struct
import sys
import time
import urllib.error
import urllib.request

os.environ.setdefault("PYGAME_HIDE_SUPPORT_PROMPT", "1")
import pygame  # noqa: E402

URL_FILE = os.environ.get("PANEL_URL_FILE", "/home/vpanel/panel.url")
STATUS_FILE = os.environ.get("PANEL_STATUS", "/run/vsmart-zangyapro-panel/status")
BACKLIGHT = os.environ.get("PANEL_BACKLIGHT", "/sys/class/backlight/backlight")
FB = "/dev/fb0"


def env_int(name, default):
    try:
        return int(os.environ.get(name, default))
    except ValueError:
        return default


LIT_EVERY = max(1, env_int("PANEL_EVERY", 3))  # seconds between requests while lit
DARK_EVERY = 5  # ... while dark
DARK_AFTER = 15  # seconds without an answer before the panel goes dark
# The backlight is most of what a lit panel costs in heat and battery, so it stays low.
BRIGHTNESS = env_int("PANEL_BRIGHTNESS", 35)              # percent of the maximum
NIGHT = os.environ.get("PANEL_NIGHT", "")                 # "22-6": night hours, local time
NIGHT_BRIGHTNESS = env_int("PANEL_NIGHT_BRIGHTNESS", 8)   # percent, during NIGHT
ROTATE = os.environ.get("PANEL_ROTATE", "auto")           # auto (accelerometer), right or left
ROTATE_EVERY = 1  # seconds between looks at the accelerometer while lit
SENSOR_RETRY = 30  # seconds before looking again for an accelerometer that is missing or failed


def log(msg):
    print(msg, flush=True)


def read_url():
    """First line of the address file that is not empty or a comment; None if there is none (yet)."""
    try:
        with open(URL_FILE, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#"):
                    return line
    except (OSError, UnicodeDecodeError):
        pass
    return None


def read(path):
    try:
        with open(path, encoding="ascii") as f:
            return f.read().strip()
    except OSError:
        return None


class Stats:
    """The phone's own numbers, read from /proc and /sys (no privileges needed)."""

    def __init__(self):
        self.prev_cpu = None

    def cpu_percent(self):
        with open("/proc/stat", encoding="ascii") as f:
            v = [int(x) for x in f.readline().split()[1:9]]
        idle, total = v[3] + v[4], sum(v)
        prev, self.prev_cpu = self.prev_cpu, (idle, total)
        if not prev or total == prev[1]:
            return None
        return round(100 * (1 - (idle - prev[0]) / (total - prev[1])), 1)

    def collect(self):
        s = {}
        for d in glob.glob("/sys/class/power_supply/*"):
            kind = read(f"{d}/type")
            if kind == "Battery":
                cap, temp = read(f"{d}/capacity"), read(f"{d}/temp")
                if cap and cap.isdigit():
                    s["bat"] = int(cap)
                if temp and temp.lstrip("-").isdigit():
                    s["bat_temp"] = int(temp) / 10
                s["charging"] = read(f"{d}/status") == "Charging"
            elif read(f"{d}/online") == "1":
                s["plugged"] = True
        temps = []
        for z in glob.glob("/sys/class/thermal/thermal_zone*"):
            t = read(f"{z}/temp")
            if (read(f"{z}/type") or "").startswith("cpu") and t and t.isdigit():
                temps.append(int(t) / 1000)
        if temps:
            s["cpu_temp"] = round(max(temps), 1)
        cpu = self.cpu_percent()
        if cpu is not None:
            s["cpu"] = cpu
        mem = {}
        with open("/proc/meminfo", encoding="ascii") as f:
            for line in f:
                k, v = line.split(":", 1)
                mem[k] = int(v.split()[0]) * 1024
        if "MemTotal" in mem and "MemAvailable" in mem:
            s["mem_total"], s["mem_used"] = mem["MemTotal"], mem["MemTotal"] - mem["MemAvailable"]
        fs = os.statvfs("/")
        s["disk_total"] = fs.f_blocks * fs.f_frsize
        s["disk_used"] = (fs.f_blocks - fs.f_bfree) * fs.f_frsize
        s["uptime"] = int(float(read("/proc/uptime").split()[0]))
        s["load"] = float(read("/proc/loadavg").split()[0])
        return json.dumps(s, separators=(",", ":"))


unwritable = set()


def write(path, value):
    """True when it worked. Callers try again later, so a file that keeps failing is logged once."""
    try:
        with open(path, "w", encoding="ascii") as f:
            f.write(str(value))
        unwritable.discard(path)
        return True
    except OSError as e:
        if path not in unwritable:
            unwritable.add(path)
            log(f"cannot write {path}: {e}")
        return False


def night_hours(spec):
    """ "22-6" -> (22, 6). None when empty or not two different hours 0..23."""
    try:
        start, end = (int(x) for x in spec.split("-"))
    except ValueError:
        return None
    if start == end or not (0 <= start < 24 and 0 <= end < 24):
        return None
    return start, end


def is_night(hours, hour):
    if not hours:
        return False
    start, end = hours
    return start <= hour < end if start < end else hour >= start or hour < end


def level(maximum, percent):
    """Backlight value for a percentage, never 0 (0 can switch some panels off)."""
    return max(1, round(maximum * min(100, max(1, percent)) / 100))


class Brightness:
    """Day and night brightness. Writes only when the value changes."""

    def __init__(self):
        self.max = int(read(f"{BACKLIGHT}/max_brightness") or 0)
        self.night = night_hours(NIGHT)
        self.value = None
        if NIGHT and not self.night:
            log(f"PANEL_NIGHT={NIGHT!r} is not like 22-6; no night brightness")

    def update(self):
        if not self.max:
            return
        night = is_night(self.night, time.localtime().tm_hour)
        value = level(self.max, NIGHT_BRIGHTNESS if night else BRIGHTNESS)
        if value != self.value and write(f"{BACKLIGHT}/brightness", value):
            self.value = value


class Tilt:
    """Which side is up, from the accelerometer, so a landscape picture is the right way round.

    "right" means the top of the phone points right (picture turned 90 degrees counterclockwise),
    "left" the other way. Upright or flat changes nothing. The sensor runs at about 200 Hz whatever
    it is asked, so each look switches it on for WINDOW seconds and off again, only while lit.
    """

    WINDOW = 0.25
    NEED = 6.0  # m/s^2 along the long side, about 40 degrees from upright

    def __init__(self):
        self.turn = -90 if ROTATE == "left" else 90
        self.auto = ROTATE == "auto"
        self.dir, self.pending = None, None
        self.next_look, self.trouble = 0.0, None

    def find(self):
        """Look for the sensor and set it up. It hangs on the sensor hub, which can start late."""
        for d in sorted(glob.glob("/sys/bus/iio/devices/iio:device*")):
            if (read(f"{d}/name") or "").endswith("-accel"):
                break
        else:
            raise OSError("not there")
        self.scale = float(read(f"{d}/in_accel_scale"))
        self.matrix = [[float(v) for v in row.split(",")]
                       for row in read(f"{d}/in_mount_matrix").split(";")]
        self.dev = "/dev/" + os.path.basename(d)
        os.close(os.open(self.dev, os.O_RDONLY | os.O_NONBLOCK))
        ok = write(f"{d}/buffer0/enable", 0)
        for p in glob.glob(f"{d}/scan_elements/*_en"):
            ok = write(p, 1 if "_accel_" in p else 0) and ok
        if not (ok and write(f"{d}/buffer0/length", 64)):
            raise OSError("cannot set it up")
        self.dir = d

    def look(self):
        """'right', 'left', or None (upright, flat, moving, no samples)."""
        sums, n = [0, 0, 0], 0
        fd = os.open(self.dev, os.O_RDONLY | os.O_NONBLOCK)
        try:
            if not write(f"{self.dir}/buffer0/enable", 1):
                raise OSError("cannot switch it on")
            end = time.monotonic() + self.WINDOW
            while (left := end - time.monotonic()) > 0:
                if not select.select([fd], [], [], left)[0]:
                    continue
                data = os.read(fd, 12 * 64)
                for k in range(0, len(data) - 11, 12):
                    for i, v in enumerate(struct.unpack_from("<3i", data, k)):
                        sums[i] += v
                    n += 1
        finally:
            write(f"{self.dir}/buffer0/enable", 0)
            os.close(fd)
        if not n:
            return None
        raw = [v / n * self.scale for v in sums]
        x, y = (sum(m * r for m, r in zip(row, raw)) for row in self.matrix[:2])
        if abs(x) < self.NEED or abs(x) < 2 * abs(y):
            return None
        return "right" if x < 0 else "left"

    def update(self):
        """Look, if it is time to. True when the turn changed; two looks in a row must agree."""
        if not self.auto or time.monotonic() < self.next_look:
            return False
        try:
            if not self.dir:
                self.find()
            side = self.look()
        except (OSError, ValueError, TypeError, AttributeError) as e:
            self.dir, self.pending = None, None
            self.next_look = time.monotonic() + SENSOR_RETRY
            if str(e) != self.trouble:
                self.trouble = str(e)
                log(f"accelerometer not usable ({e}); the picture stays as it is, trying again")
            return False
        self.trouble = None
        self.next_look = time.monotonic() + ROTATE_EVERY
        turn = {"right": 90, "left": -90}.get(side)
        if turn is None or turn == self.turn:
            self.pending = None
            return False
        if self.pending != turn:
            self.pending = turn
            return False
        self.turn, self.pending = turn, None
        log(f"turned {side}")
        return True


class Light:
    """The backlight switch. Call it as often as you like: it writes on a change, and again after a
    write that failed (at boot the udev rule may not have opened the file to group video yet)."""

    def __init__(self):
        self.on = None

    def set(self, on):
        # bl_power: 0 = on, 4 = powered down (FB_BLANK_POWERDOWN)
        if on != self.on and write(f"{BACKLIGHT}/bl_power", 0 if on else 4):
            self.on = on


class KmsScreen:
    """Draw through SDL's KMS/DRM driver (the normal way)."""

    def __init__(self):
        os.environ["SDL_VIDEODRIVER"] = "kmsdrm"
        pygame.display.init()
        self.surface = pygame.display.set_mode((0, 0), pygame.FULLSCREEN)
        pygame.mouse.set_visible(False)
        self.size = self.surface.get_size()

    def show(self, img):
        self.surface.blit(img, (0, 0))
        pygame.display.flip()

    def pump(self):
        pygame.event.pump()


class FbScreen:
    """Fallback: write 32-bit pixels straight into the framebuffer device."""

    def __init__(self):
        base = "/sys/class/graphics/fb0"
        bpp = int(open(f"{base}/bits_per_pixel").read())
        if bpp != 32:
            raise RuntimeError(f"framebuffer has {bpp} bits per pixel, only 32 is handled")
        self.stride = int(open(f"{base}/stride").read())
        # virtual_size holds two pages (1080,4320); the visible mode is in `modes`, e.g. "U:1080x2160p-0".
        mode = open(f"{base}/modes").readline().split(":")[-1]
        w, h = mode.split("p")[0].split("x")
        self.size = (int(w), int(h))
        write(f"{base}/blank", 0)
        self.fb = open(FB, "r+b", buffering=0)

    def show(self, img):
        raw = pygame.image.tobytes(img, "BGRA")
        w, h = self.size
        row = w * 4
        self.fb.seek(0)
        if row == self.stride:
            self.fb.write(raw)
        else:
            for y in range(h):
                self.fb.seek(y * self.stride)
                self.fb.write(raw[y * row:(y + 1) * row])

    def pump(self):
        pass


def open_screen():
    try:
        return KmsScreen()
    except Exception as e:  # noqa: BLE001 - any SDL failure means: try the framebuffer
        log(f"KMS/DRM not available ({e}); using {FB}")
        pygame.display.quit()
        return FbScreen()


def fit(img, size, turn=90):
    """Turn a landscape picture for a portrait panel (and back), then scale to the panel."""
    w, h = size
    if (img.get_width() > img.get_height()) != (w > h):
        img = pygame.transform.rotate(img, turn)
    if img.get_size() != (w, h):
        img = pygame.transform.smoothscale(img, (w, h))
    return img


def fetch(url, etag, stats):
    """Returns (status, body or None, etag). status 0 = no answer."""
    headers = {"User-Agent": "vsmart-panel", "X-Phone-Stats": stats}
    if etag:
        headers["If-None-Match"] = etag
    try:
        req = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(req, timeout=8) as r:
            body = r.read() if r.status == 200 else None
            return r.status, body, r.headers.get("ETag")
    except urllib.error.HTTPError as e:
        return e.code, None, etag
    except (OSError, http.client.HTTPException, ValueError):
        # No connection, an answer cut off half way (the computer went to sleep), not HTTP at all,
        # or an address that is none.
        return 0, None, etag


def main():
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    light = Light()
    light.set(False)  # first of all: nothing else darkens the panel in this display mode
    # Only the display: pygame.init() would also start audio (and try to spawn pulseaudio).
    screen = open_screen()
    black = pygame.Surface(screen.size)
    screen.show(black)
    log(f"panel {screen.size[0]}x{screen.size[1]}")

    lit, etag, last_answer, frames, picture = False, None, 0, 0, None
    dark_at = 0.0  # monotonic, so a clock that is set at boot does not matter
    url, code = "", None
    tilt = Tilt()
    stats = Stats()
    stats.collect()  # first CPU sample
    brightness = Brightness()
    try:
        while True:
            screen.pump()
            old_url, url = url, read_url()  # read each time: a new address needs no restart
            if url != old_url:
                etag = None
                log(f"asking {url.split('?')[0]}" if url else f"no address in {URL_FILE}, waiting for one")
            old_code, code, body = code, 0, None
            if url:
                try:
                    report = stats.collect()
                except (OSError, ValueError) as e:
                    log(f"cannot read the phone's numbers: {e}")
                    report = "{}"
                code, body, new_etag = fetch(url, etag, report)
            if code in (200, 304, 503):
                last_answer, dark_at = int(time.time()), time.monotonic() + DARK_AFTER
            if code == 200 and body:
                try:
                    picture = pygame.image.load(io.BytesIO(body), "frame.png")
                    screen.show(fit(picture, screen.size, tilt.turn))
                    etag, frames = new_etag, frames + 1
                    if not lit:
                        lit = True
                        log("lit")
                except pygame.error as e:
                    log(f"bad picture: {e}")
            if lit and (not url or code in (204, 403, 404) or time.monotonic() > dark_at):
                screen.show(black)
                lit, etag, picture = False, None, None
                log(f"dark (answer {code})")
            if lit:
                brightness.update()  # also for a picture that stays the same (304)
            light.set(lit)
            if code in (403, 404) and code != old_code:
                log(f"the computer refused the address ({code}); check {URL_FILE}")
            write(STATUS_FILE, json.dumps(
                {"lit": lit, "code": code, "frames": frames, "last_answer": last_answer, "at": int(time.time())}))
            next_ask = time.monotonic() + (LIT_EVERY if lit else DARK_EVERY)
            while (left := next_ask - time.monotonic()) > 0:
                if lit and tilt.update():
                    screen.show(fit(picture, screen.size, tilt.turn))
                if lit and tilt.auto:
                    left = min(left, max(0.05, tilt.next_look - time.monotonic()))
                time.sleep(left)
    finally:
        light.set(False)


if __name__ == "__main__":
    main()
