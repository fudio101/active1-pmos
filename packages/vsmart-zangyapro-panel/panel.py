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
DARK_AFTER = 15 # seconds without an answer before the panel goes dark
# The backlight is most of what a lit panel costs in heat and battery, so it stays low.
BRIGHTNESS = env_int("PANEL_BRIGHTNESS", 35)              # percent of the maximum
NIGHT = os.environ.get("PANEL_NIGHT", "")                 # "22-6": night hours, local time
NIGHT_BRIGHTNESS = env_int("PANEL_NIGHT_BRIGHTNESS", 8)   # percent, during NIGHT
ROTATE = os.environ.get("PANEL_ROTATE", "auto")           # auto (accelerometer), right or left
ROTATE_EVERY = 1  # seconds between looks at the accelerometer while lit


def log(msg):
    print(msg, flush=True)


def read_url():
    """First line of the address file that is not empty or a comment."""
    with open(URL_FILE, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                return line
    raise SystemExit(f"no address in {URL_FILE}")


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


def write(path, value):
    try:
        with open(path, "w", encoding="ascii") as f:
            f.write(str(value))
        return True
    except OSError as e:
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
        self.dir, self.pending = None, None
        if ROTATE != "auto":
            return
        for d in sorted(glob.glob("/sys/bus/iio/devices/iio:device*")):
            if (read(f"{d}/name") or "").endswith("-accel"):
                self.dir = d
        if not self.dir:
            log("no accelerometer; the picture stays turned right")
            return
        try:
            self.scale = float(read(f"{self.dir}/in_accel_scale"))
            self.matrix = [[float(v) for v in row.split(",")]
                           for row in read(f"{self.dir}/in_mount_matrix").split(";")]
            self.dev = "/dev/" + os.path.basename(self.dir)
            os.close(os.open(self.dev, os.O_RDONLY | os.O_NONBLOCK))
            ok = write(f"{self.dir}/buffer0/enable", 0)
            for p in glob.glob(f"{self.dir}/scan_elements/*_en"):
                ok = write(p, 1 if "_accel_" in p else 0) and ok
            if not (ok and write(f"{self.dir}/buffer0/length", 64)):
                raise OSError("cannot set it up")
        except (OSError, ValueError, TypeError, AttributeError) as e:
            log(f"accelerometer not usable ({e}); the picture stays turned right")
            self.dir = None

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
        """Look once. True when the turn changed; two looks in a row must agree."""
        if not self.dir:
            return False
        try:
            side = self.look()
        except OSError as e:
            log(f"accelerometer failed ({e}); the picture stays as it is")
            self.dir = None
            return False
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


def set_light(on):
    # bl_power: 0 = on, 4 = powered down (FB_BLANK_POWERDOWN). The udev rule lets group video write it.
    write(f"{BACKLIGHT}/bl_power", 0 if on else 4)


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
    req = urllib.request.Request(url, headers={"User-Agent": "vsmart-panel", "X-Phone-Stats": stats})
    if etag:
        req.add_header("If-None-Match", etag)
    try:
        with urllib.request.urlopen(req, timeout=8) as r:
            body = r.read() if r.status == 200 else None
            return r.status, body, r.headers.get("ETag")
    except urllib.error.HTTPError as e:
        return e.code, None, etag
    except (urllib.error.URLError, OSError):
        return 0, None, etag


def main():
    url = read_url()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    # Only the display: pygame.init() would also start audio (and try to spawn pulseaudio).
    screen = open_screen()
    black = pygame.Surface(screen.size)
    screen.show(black)
    set_light(False)
    log(f"panel {screen.size[0]}x{screen.size[1]}, asking {url.split('?')[0]}")

    lit, etag, last_answer, frames, picture = False, None, 0.0, 0, None
    tilt = Tilt()
    stats = Stats()
    stats.collect()  # first CPU sample
    status = {}
    brightness = Brightness()
    try:
        while True:
            screen.pump()
            try:
                report = stats.collect()
            except (OSError, ValueError) as e:
                log(f"cannot read the phone's numbers: {e}")
                report = "{}"
            code, body, new_etag = fetch(url, etag, report)
            now = time.time()
            if code in (200, 304, 503):
                last_answer = now
            if code == 200 and body:
                try:
                    picture = pygame.image.load(io.BytesIO(body), "frame.png")
                    screen.show(fit(picture, screen.size, tilt.turn))
                    etag, frames = new_etag, frames + 1
                    brightness.update()
                    if not lit:
                        set_light(True)
                        lit = True
                        log("lit")
                except pygame.error as e:
                    log(f"bad picture: {e}")
            go_dark = code in (204, 403, 404) or (now - last_answer > DARK_AFTER)
            if lit and go_dark:
                screen.show(black)
                set_light(False)
                lit, etag, picture = False, None, None
                log(f"dark (answer {code})")
            if code in (403, 404) and status.get("code") != code:
                log(f"the computer refused the address ({code}); check {URL_FILE}")
            status = {"lit": lit, "code": code, "frames": frames, "last_answer": int(last_answer), "at": int(now)}
            write(STATUS_FILE, json.dumps(status))
            next_ask = time.monotonic() + (LIT_EVERY if lit else DARK_EVERY)
            while lit and tilt.dir and next_ask - time.monotonic() > ROTATE_EVERY:
                if tilt.update() and picture is not None:
                    screen.show(fit(picture, screen.size, tilt.turn))
                time.sleep(ROTATE_EVERY)
            time.sleep(max(0, next_ask - time.monotonic()))
    finally:
        set_light(False)


if __name__ == "__main__":
    main()
