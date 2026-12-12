# Language, settings, stats, start-at-login and signed auto-updates. No GTK here, so the
# command-line checks (--render-frames, --verify) run on machines without a desktop.
import base64
import datetime
import hashlib
import hmac
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import threading
import urllib.request
import uuid

from strings import CODES, TABLE
from version import VERSION

APP_ID = 'io.github.divyanshurai27.owlbreak'
APP_DIR = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.expanduser('~')
CONF = os.path.join(os.environ.get('XDG_CONFIG_HOME') or os.path.join(HOME, '.config'), 'OwlBreak')
DATA = os.environ.get('XDG_DATA_HOME') or os.path.join(HOME, '.local', 'share')
ICON = os.path.join(CONF, 'owlbreak.png')


def _load(name):
    try:
        with open(os.path.join(CONF, name), encoding='utf-8') as f:
            d = json.load(f)
            return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def _save(name, d):
    os.makedirs(CONF, exist_ok=True)
    path = os.path.join(CONF, name)
    tmp = path + '.tmp'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
    os.replace(tmp, path)


# ------------------------------------------------------------------ calls
def in_call():
    """True while an app records from a microphone: a call, even a muted one (the call app keeps
    the microphone open). Asks PulseAudio / PipeWire through pactl; recording what the speakers
    play (a .monitor source) does not count."""
    try:
        def pactl(*a):
            return subprocess.run(['pactl', 'list', 'short'] + list(a), capture_output=True,
                                  text=True, timeout=3).stdout.splitlines()
        monitors = {f[0] for f in (l.split('\t') for l in pactl('sources'))
                    if len(f) > 1 and f[1].endswith('.monitor')}
        return any(len(f) > 1 and f[1] not in monitors
                   for f in (l.split('\t') for l in pactl('source-outputs')))
    except (OSError, subprocess.SubprocessError):
        return False


# ------------------------------------------------------------------ settings
class _Settings:
    DEFAULTS = {'interval': 20, 'compact': None, 'workhours': False, 'workstart': 9, 'workend': 19,
                'sound': False, 'calls': True, 'autoupdate': True, 'water': True, 'waterevery': 60, 'watergoal': 8, 'updatecheck': 0, 'lang': 'en', 'setupdone': False}

    def __init__(self):
        self._d = _load('settings.json')

    def __getattr__(self, k):
        if k.startswith('_'):
            raise AttributeError(k)
        return self._d.get(k, self.DEFAULTS.get(k))

    def __setattr__(self, k, v):
        if k.startswith('_'):
            object.__setattr__(self, k, v)
            return
        self._d[k] = v
        _save('settings.json', self._d)

    def in_work_hours(self, t):
        s, e, h = self.workstart, self.workend, t.hour
        if s == e:
            return True   # same hour = all day
        return s <= h < e if s < e else (h >= s or h < e)

    def next_work_start(self, t):
        start = t.replace(hour=self.workstart, minute=0, second=0, microsecond=0)
        return start if t < start else start + datetime.timedelta(days=1)


Settings = _Settings()


def hour_label(h):
    return '%d %s' % (h % 12 or 12, 'AM' if h < 12 else 'PM')


# ------------------------------------------------------------------ language
class L:
    _override = None

    @staticmethod
    def code():
        c = L._override or Settings.lang
        return c if c in TABLE else 'en'

    @staticmethod
    def use(c):
        """Switch language for this run only, without saving (used to render check frames)."""
        if c in TABLE:
            L._override = c

    @staticmethod
    def t(k):
        row = TABLE[L.code()]
        return row[k] if k < len(row) else TABLE['en'][k]

    @staticmethod
    def f(k, *args):
        s = L.t(k)
        for i, a in enumerate(args):
            s = s.replace('{%d}' % i, str(a))
        return s


assert CODES


# ------------------------------------------------------------------ break counts
class Stats:
    @staticmethod
    def _key(d):
        return d.strftime('%Y-%m-%d')

    @staticmethod
    def _on(d):
        return _load('stats.json').get('history', {}).get(Stats._key(d), 0)

    @staticmethod
    def today():
        return Stats._on(datetime.date.today())

    @staticmethod
    def total():
        return _load('stats.json').get('total', 0)

    @staticmethod
    def week():
        t = datetime.date.today()
        return sum(Stats._on(t - datetime.timedelta(days=i)) for i in range(7))

    @staticmethod
    def streak():
        t = datetime.date.today()
        i = -1 if Stats._on(t) == 0 else 0
        s = 0
        while Stats._on(t + datetime.timedelta(days=i)) > 0:
            s += 1
            i -= 1
        return s

    @staticmethod
    def add():
        d = _load('stats.json')
        h = d.setdefault('history', {})
        k = Stats._key(datetime.date.today())
        h[k] = h.get(k, 0) + 1
        d['total'] = d.get('total', 0) + 1
        _save('stats.json', d)


# ------------------------------------------------------------------ desktop files
def _exec_line():
    q = lambda s: '"%s"' % s.replace('\\', '\\\\').replace('"', '\\"').replace('`', '\\`').replace('$', '\\$')
    return '%s %s' % (q(sys.executable), q(os.path.join(APP_DIR, 'owlbreak.py')))


def _desktop(extra=''):
    return ('[Desktop Entry]\nType=Application\nName=OwlBreak\nComment=20-20-20 eye breaks with a friendly owl\n'
            'Exec=%s\nIcon=%s\nTerminal=false\nCategories=Utility;\n%s' % (_exec_line(), ICON, extra))


def write_launcher():
    """App-menu entry, so OwlBreak can be opened (and its window shown) without a tray icon."""
    path = os.path.join(DATA, 'applications', 'owlbreak.desktop')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(_desktop('StartupNotify=false\n'))


class LoginItem:
    PATH = os.path.join(os.environ.get('XDG_CONFIG_HOME') or os.path.join(HOME, '.config'),
                        'autostart', 'owlbreak.desktop')

    @staticmethod
    def enabled():
        return os.path.exists(LoginItem.PATH)

    @staticmethod
    def set(on):
        if not on:
            try:
                os.remove(LoginItem.PATH)
            except OSError:
                pass
            return
        os.makedirs(os.path.dirname(LoginItem.PATH), exist_ok=True)
        with open(LoginItem.PATH, 'w', encoding='utf-8') as f:
            f.write(_desktop('X-GNOME-Autostart-enabled=true\n'))


# ------------------------------------------------------------------ the owl's "hoo"
def hoot():
    for cmd in (['canberra-gtk-play', '-i', 'message-new-instant'],
                ['paplay', '/usr/share/sounds/freedesktop/stereo/message-new-instant.oga'],
                ['pw-play', '/usr/share/sounds/freedesktop/stereo/message-new-instant.oga']):
        if shutil.which(cmd[0]):
            try:
                subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return
            except OSError:
                pass


# ------------------------------------------------------------------ signed updates from GitHub Releases
# Same scheme as Windows and Mac: the release carries OwlBreak-linux.tar.gz plus a .sig made on the
# owner's PC with a private key that never goes to GitHub. Only a matching signature is installed.
# RSA-3072 PKCS#1 v1.5 + SHA-256, checked here in plain Python (no extra packages needed).
_MODULUS = ('nQ9Ox+UD34podFqD65RLst010F6d7OMcJYsKp0DmP1ihEWR9GfSl5ORRMGjI4tl9EP6EvAWencmUR+ADRqO2ogeZZa+5klejJfn9'
            'b3TEjM8VMCLOpH0pzDUgfAsAt0RVKVgT5UrxY22Ouj83SPwyUSkcH3jGVlrXorGWsR0Jfl90TLN6MYWz3V0Wu3g8C/8Y3TdlnYMQN//o'
            't/SvKVJOQbl2T8MiCy46vflVnjN1QXXywEfO4K96tCbWu5e/w1jSOktNToF5HuIx0q6TgmRYwwEYi/LtFdUJGqizy80JwZsxADmETvBZ'
            'MsJIoANK5wolUUlxi88rahDwAB9suFBdMysBWNx3rQQKnwNOeR1iYLtpwwDorXAey54/kt62vfil3I5Tl6f/DvpcX/Gib4IT2L44UCwd'
            'KdXEuiVHQqsD7lAq8AgSIIfqrctH5k04F6n74GJ4hgpvGLVdMDOyYU5I/S5o2p051Df82DI5dcGqMWayD2vEfMhPPzl4hyEnTISZ')
_SHA256_PREFIX = bytes.fromhex('3031300d060960864801650304020105000420')


def verify(data, sig_b64):
    try:
        sig = base64.b64decode(''.join(sig_b64.split()), validate=True)
    except ValueError:
        return False
    nb = base64.b64decode(_MODULUS)
    n, k = int.from_bytes(nb, 'big'), len(nb)
    s = int.from_bytes(sig, 'big')
    if len(sig) != k or s >= n:
        return False
    em = pow(s, 65537, n).to_bytes(k, 'big')
    t = _SHA256_PREFIX + hashlib.sha256(data).digest()
    expected = b'\x00\x01' + b'\xff' * (k - len(t) - 3) + b'\x00' + t
    return hmac.compare_digest(em, expected)


class Updater:
    REPO = 'divyanshurai27/OwlBreak'
    PAGE = 'https://github.com/%s/releases/latest' % REPO
    ASSET = 'OwlBreak-linux.tar.gz'
    PARENT = os.path.dirname(APP_DIR)
    BACKUP = os.path.join(PARENT, '.OwlBreak-old')

    @staticmethod
    def parts(s):
        return [int(x) if x.isdigit() else 0 for x in s.split('.')]

    @staticmethod
    def is_newer(a, b):
        x, y = Updater.parts(a), Updater.parts(b)
        n = max(len(x), len(y))
        return x + [0] * (n - len(x)) > y + [0] * (n - len(y))

    @staticmethod
    def _get(url):
        req = urllib.request.Request(url, headers={'User-Agent': 'OwlBreak'})
        with urllib.request.urlopen(req, timeout=60) as r:
            if r.status != 200:
                raise OSError('HTTP %d' % r.status)
            return r.read(20 * 1024 * 1024)

    @staticmethod
    def check(download, done):
        """Runs in a thread. Calls done(version, ready_dir_or_None) on the GTK main loop."""
        if os.path.basename(APP_DIR) != 'OwlBreak':
            download = False   # running from a source checkout: only report, never swap folders

        def work():
            try:
                js = json.loads(Updater._get('https://api.github.com/repos/%s/releases/latest' % Updater.REPO))
                tag = str(js.get('tag_name', '')).lstrip('v')
                if not Updater.is_newer(tag, VERSION):
                    return
                prefix = 'https://github.com/%s/releases/download/' % Updater.REPO
                urls = {a.get('name'): a.get('browser_download_url') for a in js.get('assets', [])
                        if str(a.get('browser_download_url', '')).startswith(prefix)}
                if Updater.ASSET not in urls:
                    return   # a release without a Linux build
                ready = None
                if download and Updater.ASSET + '.sig' in urls:
                    blob = Updater._get(urls[Updater.ASSET])
                    sig = Updater._get(urls[Updater.ASSET + '.sig']).decode('ascii', 'replace')
                    if verify(blob, sig):
                        ready = Updater._unpack(blob, tag)
                from gi.repository import GLib
                GLib.idle_add(lambda: (done(tag, ready), False)[1])
            except Exception:
                pass   # offline or GitHub hiccup: try again tomorrow
        threading.Thread(target=work, daemon=True).start()

    @staticmethod
    def _unpack(blob, expect):
        """Extract next to the install folder (same disk, so the swap is a rename)."""
        import io
        tmp = os.path.join(Updater.PARENT, '.OwlBreak-new-' + uuid.uuid4().hex[:8])
        try:
            os.makedirs(tmp)
            with tarfile.open(fileobj=io.BytesIO(blob), mode='r:gz') as tf:
                for m in tf.getmembers():
                    name = m.name
                    if not (m.isfile() or m.isdir()) or name.startswith('/') or '..' in name.split('/'):
                        raise ValueError('unsafe archive entry')
                    if not (name == 'OwlBreak' or name.startswith('OwlBreak/')):
                        raise ValueError('unexpected archive entry')
                if hasattr(tarfile, 'data_filter'):
                    tf.extractall(tmp, filter='data')
                else:
                    tf.extractall(tmp)
            new = os.path.join(tmp, 'OwlBreak')
            with open(os.path.join(new, 'version.py'), encoding='utf-8') as f:
                m = re.search(r"VERSION = '([0-9.]+)'", f.read())
            if not m or Updater.is_newer(expect, m.group(1)) or not os.path.isfile(os.path.join(new, 'owlbreak.py')):
                raise ValueError('wrong version')
            return new
        except Exception:
            shutil.rmtree(tmp, ignore_errors=True)
            return None

    @staticmethod
    def apply_and_restart(new):
        """Swap the verified new copy into place and restart into it. Leaves everything as it was on failure."""
        cur = APP_DIR
        try:
            shutil.rmtree(Updater.BACKUP, ignore_errors=True)
            os.rename(cur, Updater.BACKUP)
        except OSError:
            return False
        try:
            os.rename(new, cur)
        except OSError:
            os.rename(Updater.BACKUP, cur)
            return False
        shutil.rmtree(os.path.dirname(new), ignore_errors=True)
        try:
            os.execv(sys.executable, [sys.executable, os.path.join(cur, 'owlbreak.py'), '--updated'])
        except OSError:
            shutil.rmtree(cur, ignore_errors=True)
            os.rename(Updater.BACKUP, cur)
            return False

    @staticmethod
    def cleanup():
        """Start of every run: remove the previous version kept during an update and stray downloads."""
        shutil.rmtree(Updater.BACKUP, ignore_errors=True)
        try:
            for n in os.listdir(Updater.PARENT):
                if n.startswith('.OwlBreak-new-'):
                    shutil.rmtree(os.path.join(Updater.PARENT, n), ignore_errors=True)
        except OSError:
            pass
