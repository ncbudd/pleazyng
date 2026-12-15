"""Record LG playback counters on the workstation over an existing developer SSH connection."""

import argparse
import json
import os
from pathlib import Path
import re
import shlex
import signal
import subprocess
import time
from datetime import datetime, timezone

# Gate collection on the TV. No source URLs, titles, pixels, audio or other app IDs.
PROBE = r"""
while :; do
  app=$(luna-send -n 1 -w 1500 luna://com.webos.applicationManager/getForegroundAppInfo '{}' </dev/null)
  case "$app" in
    *'"appId":"org.snapetech.pleazyng"'*) ;;
    *'"appId":'*) tick=; echo idle; sleep 3; continue ;;
    *) echo unknown; sleep 3; continue ;;
  esac
  echo begin
  read uptime rest </proc/uptime
  echo uptime=$uptime
  set -- /proc/lxvdec/0*/status
  if [ "$#" -eq 1 ] && [ -r "$1" ]; then
    echo decoder=$(echo "$1" | cut -d/ -f4 | cut -d_ -f1)
    grep -E '^(codec|frame_decoded|frame_dropped|error_frames|width_container|height_container|cpb_data|current_decoded\.(framerate_num|framerate_den|error_blocks|crop_left|crop_right|crop_top|crop_bottom))=' "$1"
  elif [ "$#" -gt 1 ]; then
    echo multiple
  fi
  grep 'disp0: in_win:' /proc/lg/pe/pe-status
  if [ "$tick" = "" ] || [ "$tick" -ge 10 ]; then
    luna-send -n 1 -w 1500 luna://com.webos.settingsservice/getSystemSettings '{"category":"picture","keys":["pictureMode","truMotionMode","truMotionJudder","truMotionBlur","noiseReduction","mpegNoiseReduction","superResolution","smoothGradation","realCinema","sharpness","motionProOLED"]}' </dev/null
    tick=0
  fi
  tick=$((tick+1))
  echo end
  sleep 1
done
"""

COUNTERS = ('frame_decoded', 'frame_dropped', 'error_frames')
NUMERIC = (*COUNTERS, 'width_container', 'height_container', 'cpb_data', 'framerate_num',
           'framerate_den', 'error_blocks', 'crop_left', 'crop_right', 'crop_top', 'crop_bottom')
PICTURE = ('pictureMode', 'truMotionMode', 'truMotionJudder', 'truMotionBlur', 'noiseReduction',
           'mpegNoiseReduction', 'superResolution', 'smoothGradation', 'realCinema', 'sharpness',
           'motionProOLED')


def parse(lines):
    row = {'state': 'no_decoder'}
    for line in lines:
        key, _, value = line.partition('=')
        key = key.removeprefix('current_decoded.')
        if key in NUMERIC and re.fullmatch(r'[0-9]+( bytes)?', value):
            row[key] = int(value.split()[0])
        elif key == 'uptime' and re.fullmatch(r'[0-9]+\.[0-9]+', value):
            row[key] = float(value)
        elif key == 'decoder' and re.fullmatch('[0-9]+', value):
            row[key] = value
        elif key == 'codec' and re.fullmatch(r'[a-zA-Z0-9_-]+\([0-9]+\)', value):
            row[key] = value.split('(')[0]
        elif line == 'multiple':
            row['state'] = 'multiple_decoders'
        elif 'disp0: in_win:' in line:
            match = re.search(r'in_win:(\d+,\d+,\d+,\d+),out_win:(\d+,\d+,\d+,\d+)', line)
            if match:
                row['input_rect'], row['output_rect'] = [list(map(int, v.split(','))) for v in match.groups()]
        elif line.startswith('{'):
            try:
                settings = json.loads(line).get('settings') or {}
            except json.JSONDecodeError:
                continue
            row['picture'] = {k: settings[k] for k in PICTURE if k in settings
                              and re.fullmatch('[a-zA-Z0-9_-]{1,32}', str(settings[k]))}
    if 'decoder' in row:
        row['state'] = 'decoding' if 'frame_decoded' in row else 'unavailable'
    return row


def intervals(previous, row):
    """Use the TV clock. A seek, pause or buffering can also cause low throughput."""
    if not previous or row['state'] != 'decoding' or previous['state'] != 'decoding':
        return {}
    if any(previous.get(k) != row.get(k) for k in ('decoder', 'codec', 'width_container', 'height_container')):
        return {}
    if 'uptime' not in row or 'uptime' not in previous:
        return {}
    elapsed = round(row['uptime'] - previous['uptime'], 3)
    changes = {k: row[k] - previous[k] for k in COUNTERS if k in row and k in previous}
    if not 0 < elapsed <= 4 or min(changes.values()) < 0:
        return {}
    return dict(seconds=elapsed, decoded_per_second=round(changes['frame_decoded'] / elapsed, 2), **changes)


def samples(stream):
    block = None
    for line in stream:
        line = line.strip()
        if line == 'begin':
            block = []
        elif line in ('idle', 'unknown'):
            block = None
            yield {'state': line}
        elif line == 'end' and block is not None:
            yield parse(block)
            block = None
        elif block is not None:
            block.append(line)


def record(args):
    cmd = ['ssh', '-oBatchMode=yes', '-oStrictHostKeyChecking=yes', '-oConnectTimeout=6',
           '-oServerAliveInterval=5', '-oServerAliveCountMax=2']
    if args.host_alias:
        cmd.append('-oHostKeyAlias=' + args.host_alias)
    cmd += ['--', args.target, 'sh -c ' + shlex.quote(PROBE)]
    # Bound the session even if an SSH channel stays connected but stops producing data.
    def finish(*_):
        raise SystemExit(0)

    signal.signal(signal.SIGALRM, finish)
    signal.signal(signal.SIGTERM, finish)
    signal.alarm(args.minutes * 60)
    deadline = time.monotonic() + args.minutes * 60
    with args.output.open('x', encoding='utf-8') as log:
        def emit(row):
            row['time'] = datetime.now(timezone.utc).isoformat(timespec='seconds')
            print(json.dumps(row, separators=(',', ':')), file=log, flush=True)

        while time.monotonic() < deadline:
            previous = None
            last_write = 0
            with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True) as proc:
                try:
                    for row in samples(proc.stdout):
                        delta = intervals(previous, row)
                        if delta:
                            row['interval'] = delta
                        if (row['state'] != 'idle' or not previous or previous['state'] != 'idle'
                                or time.monotonic() - last_write >= 60):
                            emit(row)
                            last_write = time.monotonic()
                        previous = row
                        if time.monotonic() >= deadline:
                            return
                finally:
                    proc.terminate()
            emit({'state': 'disconnected'})
            time.sleep(15)


def report(lines):
    runs = []
    picture = None
    for line in lines:
        row = json.loads(line)
        if row['state'] in ('idle', 'unknown', 'disconnected'):
            picture = None
        picture = row.get('picture', picture)
        if row['state'] != 'decoding':
            continue
        if not runs or 'interval' not in row:
            runs.append(dict(start=row['time'], codec=row.get('codec'), picture=picture,
                             source=[row.get('width_container'), row.get('height_container')],
                             nominal_rate=[row.get('framerate_num'), row.get('framerate_den')],
                             samples=0, seconds=0, zero_progress_intervals=0, increases={}))
        run = runs[-1]
        run.update(end=row['time'], samples=run['samples'] + 1, picture=picture,
                   input_rect=row.get('input_rect'), output_rect=row.get('output_rect'))
        for key in COUNTERS:
            if key in row:
                run['last_' + key] = row[key]
        if 'interval' in row:
            delta = row['interval']
            run['seconds'] = round(run['seconds'] + delta['seconds'], 3)
            run['zero_progress_intervals'] += int(delta['frame_decoded'] == 0)
            for key in COUNTERS:
                if key in delta:
                    run['increases'][key] = run['increases'].get(key, 0) + delta[key]
            run['decoded_per_second'] = round(run['increases']['frame_decoded'] / run['seconds'], 2)
    return runs


if __name__ == '__main__':
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    parser.add_argument('--target', help='Existing SSH developer target. Omit to summarize a recording.')
    parser.add_argument('--host-alias', help='Previously verified SSH host key alias')
    parser.add_argument('--minutes', type=int, default=60)
    args = parser.parse_args()
    if args.target:
        if not 1 <= args.minutes <= 1440:
            parser.error('choose 1 to 1440 minutes')
        record(args)
    else:
        with args.output.open(encoding='utf-8') as log:
            print(json.dumps(report(log), indent=2))
