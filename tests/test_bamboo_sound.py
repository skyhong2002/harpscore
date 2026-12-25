import json
from pathlib import Path
import tempfile
import unittest
from zipfile import ZipFile

from plugins.HarpScore import bamboo_sound as sound


class BambooTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "音色 #1.mscz"
        self.score = b"""<museScore><Score>
          <Part id="1"><Instrument id="harmonica-c16c"/></Part>
          <Part id="5"><Instrument id="bass-harmonica"/></Part>
          <Part id="6"><trackName>Chord</trackName><Instrument id="concertina"/></Part>
          <Part id="7"><Instrument id="concertina"/></Part>
          <Part id="9"><Instrument id="piano"/></Part>
          </Score></museScore>"""
        with ZipFile(self.path, "w") as z:
            z.writestr("main.mscx", self.score)
            z.writestr(sound.MANIFEST, "<container><rootfiles/></container>")

    def test_new_audio_and_repeat(self):
        original = self.path.read_bytes()
        check = lambda names: self.assertEqual(names, {sound.PLAIN, sound.CHORD, sound.BASS})
        first = sound.apply(self.path, check)
        second = sound.apply(self.path, check)
        self.assertNotEqual(first, second)
        self.assertEqual(self.path.read_bytes(), original)
        with ZipFile(first) as z:
            self.assertEqual(z.read("main.mscx"), self.score)
            self.assertIn(b"audiosettings.json", z.read(sound.MANIFEST))
            tracks = json.loads(z.read(sound.AUDIO))["tracks"]
            self.assertEqual([t["in"]["resourceMeta"]["id"] for t in tracks],
                             [r"Bamboo Plain\0\0", sound.BASS, sound.CHORD])

    def test_only_replace_instrument_inputs(self):
        mix = {"volumeDb": -13, "balance": 0.3, "fxChain": {"0": "fx"}}
        tracks = [{"partId": "5", "instrumentId": "bass-harmonica", "out": mix,
                   "soloMuteState": {"mute": True}, "in": {}},
                  {"partId": "6", "instrumentId": "chord_symbols", "in": {}},
                  {"partId": "9", "instrumentId": "piano", "in": {}}]
        with ZipFile(self.path, "a") as z:
            z.writestr(sound.AUDIO, json.dumps({"tracks": tracks, "master": mix}))
        with ZipFile(sound.apply(self.path, lambda _: None)) as z:
            audio = json.loads(z.read(sound.AUDIO))
        self.assertEqual(audio["master"], mix)
        tracks[0]["in"] = sound.source(sound.BASS)
        self.assertEqual(audio["tracks"][:3], tracks)

    def test_missing_sources_leave_no_copy(self):
        def missing(names):
            raise ValueError("missing")
        with self.assertRaisesRegex(ValueError, "missing"):
            sound.apply(self.path, missing)
        self.assertEqual(list(self.path.parent.iterdir()), [self.path])
