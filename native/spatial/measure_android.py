"""Read-only sampling of an installed Nova release. No install, force-stop or battery reset.

Run from a QA workstation with wireless ADB and a long stereo file playing on the
Spatial Audio page. See docs/nova-spatial-audio.md. Python 3.10+, standard library.
"""

import argparse
import hashlib
import json
import re
import shlex
import subprocess
import time
from pathlib import Path
from statistics import median
from xml.etree import ElementTree

PACKAGE = 'app.kumaanime'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def charge(text):
    r"""Discharging only. An unreported or simulated reading is not zero usage.

    >>> base = 'AC powered: false\nUSB powered: false\nWireless powered: false\nstatus: 3\nCharge counter: 3445200'
    >>> charge(base)
    3445200
    >>> charge(base.replace('USB powered: false', 'USB powered: true')) is None
    True
    >>> charge('UPDATES STOPPED\n' + base) is None and charge(base.replace('3445200','0')) is None
    True
    """
    fields = dict(re.findall(r'^\s*([\w ]+?):[ \t]*(\S+)', text, re.M))
    if 'UPDATES STOPPED' in text or fields.get('status') != '3':
        return None
    if any(fields.get(key + ' powered') != 'false' for key in ('USB', 'AC', 'Wireless')):
        return None
    if fields.get('Dock powered', 'false') != 'false':
        return None
    counter = fields.get('Charge counter', '')
    return int(counter) if counter.isdigit() and int(counter) > 0 else None


def route_label(devices):
    labels = set()
    for name in re.findall(r'AUDIO_DEVICE_OUT_([A-Z0-9_]+)', devices):
        if name.startswith(('BLUETOOTH_', 'BLE_', 'HEARING_AID')):
            labels.add('bluetooth')
        elif name.startswith('WIRED_'):
            labels.add('wired')
        elif name.startswith('USB_'):
            labels.add('usb')
        elif name in ('SPEAKER', 'SPEAKER_SAFE'):
            labels.add('speaker')
        else:
            labels.add('other')
    return next(iter(labels)) if len(labels) == 1 else 'unknown'


def playback(dump, pid):
    r"""Decode AOSP playback rows only, never connected-device or recording lists.

    >>> head = 'Output thread 0x1, name Mixer\n Output devices: 0x2 (AUDIO_DEVICE_OUT_SPEAKER)\n Type Id Active Client Session Port Id S Flags Format Chn mask SRate ST Usg CT G db L dB R dB VS dB Server FrmCnt FrmRdy F Underruns Flushed Latency\n'
    >>> row = '    37 yes 123 191 51 A 0x000 00000001 00000003 48000 3 1 2 0 0 0 0 0002EE00 4096 912 A 63* 0 35.70 t\n'
    >>> playback(head + row + 'Input thread 0x2\n' + row, 123)
    (37, 191, 'speaker', 48000, 192000, 63, 35.7, 't')
    >>> modern = head.replace('SPEAKER','BLUETOOTH_A2DP').replace('Client','Client(pid/uid)').replace('Server','PortVol dB PortMuted Server').replace('Flushed','Flushed BitPerfect InternalMute')
    >>> fast = row.replace('    37','F1   37').replace('123 ', '123/  10223 ').replace('0002EE00','0 false 0002EE00').replace('35.70 t','false false 122.00 k')
    >>> playback(modern + fast, 123)
    (37, 191, 'bluetooth', 48000, 192000, 63, 122.0, 'k')
    >>> playback(head.replace('SPEAKER','WIRED_HEADSET') + row.replace('35.70 t','unavail'), 123)[-2:]
    (None, None)
    >>> playback(head + row.replace('yes', 'no'), 123)
    Traceback (most recent call last):
    ...
    ValueError: expected a single active Nova stereo PCM track
    >>> playback(head + row + row.replace('37 yes', '42 yes'), 123)
    Traceback (most recent call last):
    ...
    ValueError: expected a single active Nova stereo PCM track
    """
    found = []
    output = table = False
    route = 'unknown'
    for line in dump.splitlines():
        if line.startswith(('Output thread ', 'Input thread ')):
            output, table, route = line.startswith('Output'), False, 'unknown'
        if not output:
            continue
        if 'Output devices:' in line:
            route = route_label(line)
        if 'Active' in line and 'Client' in line:
            table = 'SRate' in line and 'Underruns' in line and 'FrmRdy' in line
            continue
        if not table:
            continue
        # Android 13–15: pid. Newer versions: pid/uid with padded uid and port volume.
        m = re.search(r'\b(\d+)\s+yes\s+(\d+)(?:/\s*\d+)?\s+(\d+)\s+\d+\s+A\s+0x[\da-f]+\s+'
                      r'([\da-f]{8})\s+([\da-f]{8})\s+(\d+)\s+3\s+', line, re.I)
        if not m or int(m[2]) != pid or int(m[4], 16) not in (1, 5) or int(m[5], 16) != 3:
            continue
        tail = re.search(r'\b([\da-f]{8})\s+\d+[re]?\s+\d+\s+A\s+(\d+)[*<?]?\s+\d+'
                         r'(?:\s+(?:true|false)){0,2}(?:\s+(?:(\d+(?:\.\d+)?)\s+([tk])|new|unavail))?\s*$',
                         line[m.end():], re.I)
        if tail:
            found.append((int(m[1]), int(m[3]), route, int(m[6]), int(tail[1], 16),
                          int(tail[2]), float(tail[3]) if tail[3] else None, tail[4]))
    require(len(found) == 1, 'expected a single active Nova stereo PCM track')
    return found[0]


def verify_screen(xml, mode):
    """A preset selection alone isn't evidence of rendered PCM.

    >>> page = '<hierarchy><node package="app.kumaanime" content-desc="Aktif&#10;Audio lokal"/></hierarchy>'
    >>> verify_screen(page, 'spatial')
    >>> verify_screen(page.replace('Aktif', 'Tidak aktif'), 'spatial')
    Traceback (most recent call last):
    ...
    ValueError: expected spatial playback of a local file on the Spatial Audio screen
    """
    start, end = xml.find('<hierarchy'), xml.rfind('</hierarchy>')
    require(0 <= start < end, 'cannot read the foreground screen via uiautomator')
    tree = ElementTree.fromstring(xml[start:end + len('</hierarchy>')])
    lines = {line.strip() for node in tree.iter('node') if node.get('package') == PACKAGE
             for key in ('content-desc', 'text') for line in node.get(key, '').splitlines()}
    labels = {'Active', 'Aktif'} if mode == 'spatial' else {'Inactive', 'Tidak aktif'}
    require(bool(lines & labels) and any('Audio lokal' in line or 'Local audio' in line for line in lines),
            f'expected {mode} playback of a local file on the Spatial Audio screen')


def summarize(samples, hz):
    """Reject lost focus/track changes rather than combining incompatible counters.

    >>> a = dict(track=(1, 3, 'wired', 48000), start=100, frames=90000, underruns=2, clock=10., ticks=70, pss=80000, latency=17.2, origin='t', charge=10000)
    >>> b = dict(a, clock=70., ticks=100, frames=2970000, underruns=5, charge=9950)
    >>> s = summarize([a,b],100); (s['cpu_core_percent'], s['underrun_frames'], s['device_charge_uAh'])
    (0.5, 3, 50)
    >>> summarize([a,dict(b,charge=10000)],100)['device_charge_uAh'] is None
    True
    >>> summarize([a,dict(b,track=(1,3,'speaker',48000))],100)
    Traceback (most recent call last):
    ...
    ValueError: process, track, sample rate or route changed
    >>> summarize([a,dict(b,frames=90000)],100)
    Traceback (most recent call last):
    ...
    ValueError: playback stalled, skipped or restarted during sampling
    """
    first, last = samples[0], samples[-1]
    for a,b in zip(samples,samples[1:]):
        require(a['track'] == b['track'] and a['start'] == b['start'], 'process, track, sample rate or route changed')
        expected = (b['clock'] - a['clock']) * a['track'][3]
        require(0 < expected and .8 * expected <= b['frames'] - a['frames'] <= 1.2 * expected,
                'playback stalled, skipped or restarted during sampling')
        require(b['underruns'] >= a['underruns'] and b['ticks'] >= a['ticks'], 'counter reset')
    seconds = last['clock'] - first['clock']
    charges = [s['charge'] for s in samples]
    valid = (None not in charges and all(x >= y for x, y in zip(charges, charges[1:]))
             and charges[0] > charges[-1])
    latencies = [s['latency'] for s in samples if s['origin'] == 't']
    return dict(seconds=round(seconds, 2), rate_hz=first['track'][3], route=first['track'][2],
                cpu_core_percent=round(100*(last['ticks']-first['ticks'])/(hz*seconds), 3),
                median_pss_KiB=median(s['pss'] for s in samples),
                underrun_frames=last['underruns']-first['underruns'],
                track_latency_ms=median(latencies) if latencies else None,
                device_charge_uAh=charges[0]-charges[-1] if valid else None)


def measure(args):
    def shell(command, *, tty=False):
        result = subprocess.run(['adb', '-s', args.serial, 'shell', '-tt' if tty else '-T', command], capture_output=True,
                                text=True, errors='replace', timeout=20)
        require(result.returncode == 0, 'ADB query failed; check device authorization and OS access')
        return result.stdout.strip()

    require(not args.serial.startswith('emulator-') and shell('getprop ro.kernel.qemu') != '1'
            and shell('getprop ro.boot.qemu') != '1', 'physical Android device required')
    installed = shell('pm path ' + PACKAGE).splitlines()
    require(len(installed) == 1 and installed[0].startswith('package:/'), 'expected one installed Nova APK')
    apk_path = installed[0].removeprefix('package:')
    digest = hashlib.sha256()
    with args.apk.open('rb') as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b''):
            digest.update(chunk)
    require(shell('sha256sum ' + shlex.quote(apk_path)).startswith(digest.hexdigest() + ' '),
            'installed APK differs from the selected artifact')
    pid = shell('pidof ' + PACKAGE)
    require(pid.isdigit(), 'open Nova and start local playback first')
    hz = int(shell('getconf CLK_TCK'))
    require(hz > 0, 'invalid CPU clock frequency')

    def screen():
        verify_screen(shell('uiautomator dump /dev/tty', tty=True), args.mode)

    def sample():
        dump = shell('dumpsys media.audio_flinger')
        track, session, route, rate, frames, underruns, latency, origin = playback(dump, int(pid))
        require(route == args.route, 'active output does not match the requested route')
        timestamp, stat = shell(f'cat /proc/uptime; cat /proc/{pid}/stat').splitlines()
        fields = stat.rpartition(') ')[2].split()
        require(len(fields) >= 20, 'process counters unavailable')
        ram = re.search(r'^\s*TOTAL(?: PSS:)?\s+(\d+)\b', shell(f'dumpsys meminfo {pid}'), re.M)
        require(ram and int(ram[1]) > 0, 'Nova PSS not reported')
        require(shell('pidof ' + PACKAGE) == pid, 'Nova process changed')
        return dict(track=(track, session, route, rate), frames=frames, underruns=underruns,
                    latency=latency, origin=origin, clock=float(timestamp.split()[0]),
                    start=int(fields[19]), ticks=int(fields[11]) + int(fields[12]),
                    pss=int(ram[1]), charge=charge(shell('dumpsys battery')))

    screen()
    samples = [sample()]
    # Sampling interval, not a build or device-readiness polling loop.
    for _ in range(args.seconds // 15):
        time.sleep(15)
        samples.append(sample())
    screen()
    return dict(apk_sha256=digest.hexdigest(), mode=args.mode, summary=summarize(samples,hz), samples=samples)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial', required=True)
    parser.add_argument('--apk', required=True, type=Path)
    parser.add_argument('--mode', required=True, choices=('original','spatial'))
    parser.add_argument('--route', required=True, choices=('wired','speaker','bluetooth','usb'))
    parser.add_argument('--seconds', type=int, default=180, help='60–900, multiple of 15')
    args = parser.parse_args()
    if not (60 <= args.seconds <= 900 and args.seconds % 15 == 0):
        parser.error('duration must be a multiple of 15 in 60..900 seconds')
    try:
        print(json.dumps(measure(args), indent=2))
    except (ValueError, OSError, ElementTree.ParseError, subprocess.TimeoutExpired) as exc:
        parser.exit(1, f'No valid measurement: {exc}\n')
