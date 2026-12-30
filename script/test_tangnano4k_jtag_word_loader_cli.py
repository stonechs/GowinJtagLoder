#!/usr/bin/env python3
"""Offline protocol and input-validation tests for the Tang Nano 4K CLI."""

from __future__ import annotations

import argparse
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tangnano4k_jtag_word_loader as loader  # noqa: E402


class LoaderCliTests(unittest.TestCase):
    def shift_dr(self, command: bytes, tdo: int) -> tuple[int, int, bytes]:
        """Replay MPSSE bit operations independently of the frame packer."""
        self.assertEqual(command[:3], b"\x4B\x02\x01")
        bits = tdi = 0
        rx = bytearray()
        for offset in range(3, len(command), 3):
            op, length, data = command[offset:offset + 3]
            self.assertIn(op, (0x1B, 0x3B, 0x6B))
            self.assertLess(length, 8)
            count = length + 1
            mask = (1 << count) - 1
            if op == 0x6B:
                self.assertEqual((count, data & 0x7F), (1, 1))
                data >>= 7
            tdi |= (data & mask) << bits
            if op != 0x1B:
                rx.append(((tdo >> bits) & mask) << (8 - count))
            bits += count
            if op == 0x6B:
                self.assertEqual(command[offset+3:offset+6], b"\x4B\x01\x01")
                return bits, tdi, bytes(rx)
        self.fail("no Exit1-DR bit")

    def test_default_protocol(self) -> None:
        parser = argparse.ArgumentParser()
        loader.add_protocol_args(parser)
        args = parser.parse_args([])
        self.assertEqual((args.config, args.user1_scan_width), ("ver2", 33))
        self.assertEqual(parser.parse_args(["--config", "ver1"]).config, "ver1")
        self.assertEqual(loader.User1Format(), loader.VER2)
        token = loader.control_token(loader.OP_SET_ADDR, 0x123456)
        command, size = loader.encode_scan(token, sample_word=True)
        bits, tdi, rx = self.shift_dr(command, 0xA5C39E71 << 1)
        self.assertEqual((bits, tdi, len(rx)), (33, 0x2468AC03, size))
        self.assertEqual(loader.decode_scan_word(rx), 0xA5C39E71)
        # Each USB batch appends MPSSE SEND_IMMEDIATE after the scan.
        self.assertEqual(next(loader.scan_batch([(token, True)])), (command + b"\x87", (size,), (True,)))

    def test_ver2_wire_format(self) -> None:
        vectors = [(loader.control_token(op), raw)
                   for op, raw in enumerate((3, 9, 13, 17, 21, 25), start=1)]
        vectors += [(loader.control_token(1, 0x123456), 0x2468AC03),
                    (loader.control_token(1, 0x800000), 0x100000003),
                    (loader.data_token(1), 2), (loader.data_token(0xFFFFFFFF), 0x1FFFFFFFE)]
        for width in (33, 34, 40, 65):
            fmt = loader.User1Format(2, width)
            for token, expected in vectors:
                for sample in (False, True):
                    command, size = loader.encode_scan(token, sample, fmt)
                    for word in (0, 1, 0xA5C39E71, 0x80000000, 0xFFFFFFFF):
                        bits, tdi, rx = self.shift_dr(command, word << 1)
                        self.assertEqual((bits, tdi, len(rx)), (width, expected, size))
                        if sample:
                            self.assertEqual(loader.decode_scan_word(rx, fmt), word)

    def test_ver2_mixed_batch(self) -> None:
        for width in (33, 40):
            dev = Mock(user1=loader.User1Format(2, width))
            tokens = [(loader.control_token(3), False), (0, True), (loader.control_token(6), True)]
            commands, sizes, sampled = next(loader.scan_batch(tokens, fmt=dev.user1))
            self.assertEqual(sampled, (False, True, True))
            responses = bytearray()
            for (token, sample), word in zip(tokens, (0, 0x80000001, 0x7FFFFFFF)):
                command, _ = loader.encode_scan(token, sample, dev.user1)
                responses.extend(self.shift_dr(command, word << 1)[2])
            self.assertEqual(len(responses), sum(sizes))
            dev.queue_size.return_value = len(responses)
            dev.read_exact_queued.return_value = bytes(responses)
            self.assertEqual(loader.transfer_scans(dev, tokens), [None, 0x80000001, 0x7FFFFFFF])
            dev.write.assert_called_once_with(commands)

    def test_invalid_framing(self) -> None:
        for version, width in ((1, 34), (2, 32), (2, 17), (3, 33)):
            with self.assertRaises(ValueError):
                loader.User1Format(version, width)
        with self.assertRaisesRegex(ValueError, "bit 0"):
            loader.decode_scan_word(bytes([2]) + bytes(8), loader.User1Format(2))

    def test_image_alignment_and_limits(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "program.bin"
            path.write_bytes(b"\x11\x22\x33\x44\x55")
            image, original_len = loader.load_image(path)
            self.assertEqual(original_len, 5)
            self.assertEqual(image, b"\x11\x22\x33\x44\x55\x00\x00\x00")
            path.write_bytes(b"")
            with self.assertRaisesRegex(ValueError, "empty"):
                loader.load_image(path)
            path.write_bytes(bytes(loader.RAM_BYTES + 1))
            with self.assertRaisesRegex(ValueError, "limit"):
                loader.load_image(path)

    def test_token_layout_and_scan_bit_order(self) -> None:
        token = loader.control_token(loader.OP_SET_ADDR, 0x123456)
        self.assertEqual(token, 0x101123456)
        command, rx_size = loader.encode_scan(token, fmt=loader.VER1)
        self.assertEqual(rx_size, 1)
        self.assertTrue(command.startswith(b"\x4B\x02\x01"))
        self.assertEqual(command[3:15], b"\x1B\x07\x56\x1B\x07\x34\x1B\x07\x12\x1B\x07\x01")
        self.assertTrue(command.endswith(
            b"\x6B\x00\x81\x4B\x01\x01" + b"\x4B\x07\x00" * 4
        ))

    def test_read_sample_encoding_and_decode(self) -> None:
        value = 0xA5C39E71
        responses = bytearray()
        for shift in range(0, 32, 8):
            byte = (value >> shift) & 0xFF
            responses.append((byte & 0x7F) << 1)
            responses.append(0x80 if byte & 0x80 else 0x00)
        responses.append(0x00)  # the sampled 33rd TDO bit is not part of the word
        self.assertEqual(loader.decode_scan_word(bytes(responses), loader.VER1), value)
        command, rx_size = loader.encode_scan(loader.data_token(), sample_word=True, fmt=loader.VER1)
        self.assertEqual(rx_size, 9)
        self.assertEqual(command.count(0x3B), 8)

    def test_read_word_termination(self) -> None:
        self.assertEqual(loader.read_words.__name__, "read_words")
        self.assertEqual(loader.control_token(loader.OP_READ_DATA_END), 0x106000000)
        with self.assertRaisesRegex(ValueError, "at least one"):
            loader.read_words(None, 0)  # count rejected before the device is used

    def test_status_error_bits(self) -> None:
        self.assertEqual(loader.status_errors(loader.STATUS_SERV_HOLD), [])
        self.assertEqual(
            loader.status_errors(loader.STATUS_OVERFLOW | loader.STATUS_WB_ERROR),
            ["OVERFLOW", "WB_ERROR"],
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
