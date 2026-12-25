import struct
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

from scripts.macos.install import pcm_blocks, unpack_library


class SoundInstallerTests(unittest.TestCase):
    def test_apple_wave_padding_and_truncation(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'sound.wav'
            raw = (b'RIFF' + struct.pack('<I', 26) + b'WAVEJUNK' +
                   struct.pack('<I', 3) + b'abc\x00' + b'data' + struct.pack('<I', 2) + b'ab')
            path.write_bytes(raw)
            self.assertEqual(b''.join(pcm_blocks(path)), b'ab')
            path.write_bytes(raw[:-1])
            with self.assertRaises(ValueError):
                list(pcm_blocks(path))

    def test_reject_path_escape_and_incomplete_bank(self):
        with tempfile.TemporaryDirectory() as folder:
            bank = Path(folder) / 'sounds.hsbank'
            with ZipFile(bank, 'w') as archive:
                archive.writestr('hashes.json', '{}')
            with self.assertRaisesRegex(ValueError, 'Incomplete'):
                unpack_library(bank, Path(folder))
            with ZipFile(bank, 'a') as archive:
                archive.writestr('../outside', 'invalid')
            with self.assertRaisesRegex(ValueError, 'path'):
                unpack_library(bank, Path(folder))
