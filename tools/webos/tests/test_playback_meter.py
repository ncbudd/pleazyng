import importlib.util
import json
from pathlib import Path
import subprocess
import unittest

spec = importlib.util.spec_from_file_location('meter', Path(__file__).resolve().parents[1] / 'playback_meter.py')
meter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(meter)

STATUS = """decoder=00000004
codec=hevc(10)
frame_decoded=170
frame_dropped=0
error_frames=0
width_container=1920
height_container=1080
current_decoded.error_blocks=0
current_decoded.framerate_num=24000
current_decoded.framerate_den=1001
current_decoded.crop_bottom=8
cpb_data=161404 bytes
[14]disp0: in_win:0,0,1920,1080,out_win:0,0,3840,2160,af:0
{"returnValue":false,"errorKey":["truMotionMode"],"settings":{"pictureMode":"cinema","truMotionBlur":3,"unknown":"hidden"}}
current_decoded.addr_y=hidden
title=hidden
"""


class MeterTests(unittest.TestCase):
    def setUp(self):
        self.row = meter.parse(STATUS.splitlines() + ['uptime=41654.37'])

    def test_c6_status_and_partial_picture_response(self):
        row = self.row
        self.assertEqual(row['output_rect'], [0, 0, 3840, 2160])
        self.assertEqual(row['input_rect'], [0, 0, 1920, 1080])
        self.assertEqual(row['picture'], {'pictureMode': 'cinema', 'truMotionBlur': 3})
        self.assertEqual(row['codec'], 'hevc')
        self.assertEqual(row['framerate_den'], 1001)
        self.assertEqual(row['crop_bottom'], 8)
        self.assertEqual(row['cpb_data'], 161404)
        self.assertNotIn('hidden', json.dumps(row))

    def test_counter_resets_and_sampling_gaps_do_not_cross_runs(self):
        for change in (dict(decoder='00000005'), dict(frame_decoded=5), dict(uptime=41670),
                       dict(state='idle'), dict(codec='h264'), dict(uptime=2)):
            other = dict(self.row, uptime=41655.37)
            other.update(change)
            self.assertEqual(meter.intervals(self.row, other), {})

    def test_missing_is_not_zero(self):
        other = dict(self.row, uptime=41655.37, frame_decoded=194)
        del other['frame_dropped']
        delta = meter.intervals(self.row, other)
        self.assertNotIn('frame_dropped', delta)
        self.assertEqual(delta['error_frames'], 0)
        self.assertEqual(delta['decoded_per_second'], 24)

    def test_pause_and_new_clip(self):
        rows = []
        for i, count in enumerate([170, 194, 194, 5]):
            row = dict(self.row, time=str(i), uptime=100 + i, frame_decoded=count)
            delta = meter.intervals(rows[-1] if rows else None, row)
            if delta:
                row['interval'] = delta
            rows.append(row)
        a, b = meter.report(map(json.dumps, rows))
        self.assertEqual(a['zero_progress_intervals'], 1)
        self.assertEqual(a['increases']['frame_decoded'], 24)
        self.assertEqual(a['decoded_per_second'], 12)
        self.assertNotIn('decoded_per_second', b)

    def test_no_partial_sample_after_disconnect(self):
        stream = ['idle', 'begin', 'multiple', 'end', 'begin', 'decoder=42']
        self.assertEqual(list(meter.samples(stream)), [{'state': 'idle'}, {'state': 'multiple_decoders'}])

    def test_probe_shell(self):
        subprocess.run(['sh', '-n', '-c', meter.PROBE], check=True)

    def test_probe_with_simulated_c6_files(self):
        from tempfile import TemporaryDirectory
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            decoder = root / 'proc/lxvdec/00000004_000000009297d3e2'
            decoder.mkdir(parents=True)
            (decoder / 'status').write_text(STATUS)
            (root / 'uptime').write_text('41654.37 153325.39\n')
            (root / 'pe-status').write_text(STATUS)
            probe = meter.PROBE.replace('/proc/lxvdec', './proc/lxvdec').replace('/proc/uptime', './uptime')
            probe = probe.replace('/proc/lg/pe/pe-status', './pe-status')
            stub = """luna-send() {
                case "$*" in
                    *getForegroundAppInfo*) echo '{"appId":"org.snapetech.pleazyng"}' ;;
                    *) echo '{"settings":{"pictureMode":"cinema"}}' ;;
                esac
            }
            sleep() { exit 0; }
            """
            output = subprocess.check_output(['bash', '-c', stub + probe], cwd=root, text=True, timeout=3)
            row, = meter.samples(output.splitlines())
            self.assertEqual(row['decoder'], '00000004')
            self.assertEqual(row['frame_decoded'], 170)
            self.assertEqual(row['picture']['pictureMode'], 'cinema')
            self.assertEqual(row['uptime'], 41654.37)
