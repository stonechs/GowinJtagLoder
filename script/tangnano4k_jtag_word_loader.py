#!/usr/bin/env python3
"""Load and verify a raw .bin image in the Tang Nano 4K SERV RAM over USER1."""

from __future__ import annotations

import argparse
import datetime as dt
from dataclasses import dataclass
from pathlib import Path
import sys
import time

from tangnano4k_d2xx_user1_scan import (
    configure,
    scan_user1,
    send,
    tap_reset,
)
from tangnano4k_gpio_jtag_loopback import DEFAULT_DLL, FTDI, ROOT, Tee

IR_USER1 = 0x42
IR_USER2 = 0x43
RAM_BYTES = 16 * 1024
MAX_COMMAND_BYTES = 3500
INTER_SCAN_IDLE_TCKS = 32

OP_SET_ADDR = 0x01
OP_WRITE = 0x02
OP_READ = 0x03
OP_HOLD_SERV = 0x04
OP_RESUME_SERV = 0x05
OP_READ_DATA_END = 0x06

STATUS_OVERFLOW = 1 << 0
STATUS_ADDRESS_ERROR = 1 << 1
STATUS_WB_ERROR = 1 << 2
STATUS_BUSY = 1 << 3
STATUS_SERV_HOLD = 1 << 4
STATUS_WRITE_MODE = 1 << 5
STATUS_READ_MODE = 1 << 6


@dataclass(frozen=True)
class User1Format:
    protocol: int = 2
    width: int = 33

    def __post_init__(self) -> None:
        if self.protocol not in (1, 2) or (self.protocol == 1 and self.width != 33):
            raise ValueError("ver1 requires a 33-bit scan; supported protocols are ver1 and ver2")
        if self.width < 33:
            raise ValueError("a complete USER1 word needs at least 33 bits")

    def wire_token(self, token: int) -> int:
        """Convert the CLI's logical token (ver1 layout) to the physical TDI frame."""
        if not 0 <= token < 1 << 33:
            raise ValueError("logical token must fit in 33 bits")
        if self.protocol == 1:
            return token
        if token < 1 << 32:
            return token << 1
        opcode = (token >> 24) & 0xFF
        if opcode > 0x7F:
            raise ValueError("ver2 opcode must fit in 7 bits")
        command = 0x03 if opcode == OP_SET_ADDR else (opcode << 2) | 1
        return ((token & 0xFFFFFF) << 9) | command


VER1 = User1Format(1)
VER2 = User1Format(2)


def add_protocol_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--config", choices=("ver1", "ver2"), default="ver2",
                        help="USER1 protocol matching the active bitstream (default: ver2)")
    parser.add_argument("--user1-scan-width", type=int, default=33,
                        help="USER1 scan length in bits, matching the active bitstream")


class LoaderDevice(FTDI):
    def __init__(self, args: argparse.Namespace) -> None:
        self.user1 = User1Format(int(args.config[-1]), args.user1_scan_width)
        print(f"USER1 {args.config}, {self.user1.width} bits")
        super().__init__(args.ftd2xx, args.channel)


def load_image(path: Path) -> tuple[bytes, int]:
    """Load a 1..16 KiB raw image and pad only to a whole 32-bit word."""
    image_path = path.expanduser().resolve(strict=True)
    if not image_path.is_file():
        raise ValueError(f"image is not a regular file: {image_path}")
    data = image_path.read_bytes()
    if not data:
        raise ValueError("input .bin is empty")
    if len(data) > RAM_BYTES:
        raise ValueError(f"input is {len(data)} bytes; SERV RAM limit is {RAM_BYTES}")
    aligned = (len(data) + 3) & ~3
    return data.ljust(aligned, b"\0"), len(data)


def control_token(opcode: int, parameter: int = 0) -> int:
    if not 0 <= opcode <= 0xFF:
        raise ValueError("opcode must fit in 8 bits")
    if not 0 <= parameter < (1 << 24):
        raise ValueError("control parameter must fit in 24 bits")
    return (1 << 32) | (opcode << 24) | parameter


def data_token(word: int = 0) -> int:
    if not 0 <= word <= 0xFFFFFFFF:
        raise ValueError("data word must fit in 32 bits")
    return word


def encode_scan(token: int, sample_word: bool = False, fmt: User1Format = VER2) -> tuple[bytes, int]:
    """Build one independent DR scan; returns MPSSE bytes and expected RX size.

    BL702 accepts the already board-used TMS+read command (0x6B), but not the
    TMS output-only variant. Therefore the final token bit is shifted with
    0x6B and its one sampled TDO bit is drained for every scan.
    """
    token = fmt.wire_token(token)
    low = token & 0xFFFFFFFF
    final_bit = (token >> (fmt.width - 1)) & 1
    command = bytearray(b"\x4B\x02\x01")  # Idle -> Capture-DR -> Shift-DR
    for index in range(4):
        value = (low >> (index * 8)) & 0xFF
        if sample_word:
            # Seven data bits per operation match the known BL702 packing:
            # sampled TDO is returned in bits 1..7 of its response byte.
            command.extend((0x3B, 0x06, value & 0x7F))
            command.extend((0x3B, 0x00, value >> 7))
        else:
            command.extend((0x1B, 0x07, value))
    if fmt.width > 33:
        # Read bit 32 separately, then clock out zero padding up to the exit bit.
        command.extend((0x3B if sample_word else 0x1B, 0x00, token >> 32))
        padding = fmt.width - 34
        while padding:
            count = min(8, padding)
            command.extend((0x1B, count - 1, 0))
            padding -= count
    command.extend((0x6B, 0x00, (final_bit << 7) | 1))
    command.extend(b"\x4B\x01\x01")  # Exit1-DR -> Update-DR -> Idle
    # Preserve the open-loop Run-Test/Idle interval between requests.
    remaining_idle = INTER_SCAN_IDLE_TCKS
    while remaining_idle:
        clocks = min(remaining_idle, 8)  # MPSSE TMS commands support at most 8 bits
        command.extend((0x4B, clocks - 1, 0x00))
        remaining_idle -= clocks
    return bytes(command), (9 + int(fmt.width > 33) if sample_word else 1)


def decode_scan_word(response: bytes, fmt: User1Format = VER2) -> int:
    """Decode a complete RAM word, including ver2 TDO bit 32."""
    expected = 9 + int(fmt.width > 33)
    if len(response) != expected:
        raise ValueError(f"sampled scan needs {expected} MPSSE response bytes, got {len(response)}")
    word = 0
    response_index = 0
    for byte_index in range(4):
        seven = (response[response_index] >> 1) & 0x7F
        response_index += 1
        one = (response[response_index] >> 7) & 0x01
        response_index += 1
        value = seven | (one << 7)
        word |= value << (byte_index * 8)
    if fmt.protocol == 2:
        if word & 1:
            raise ValueError("ver2 TDO bit 0 must be zero; check USER1 framing")
        return (word >> 1) | ((response[8] >> 7) << 31)
    return word


def scan_batch(tokens: list[tuple[int, bool]], max_command_bytes: int = MAX_COMMAND_BYTES,
               fmt: User1Format = VER2):
    """Yield batches of complete scans with their response layout."""
    commands = bytearray()
    rx_sizes: list[int] = []
    descriptors: list[bool] = []
    for token, sample in tokens:
        encoded, rx_size = encode_scan(token, sample, fmt)
        if commands and len(commands) + len(encoded) + 1 > max_command_bytes:
            commands.append(0x87)  # SEND_IMMEDIATE at each USB batch boundary
            yield bytes(commands), tuple(rx_sizes), tuple(descriptors)
            commands.clear()
            rx_sizes.clear()
            descriptors.clear()
        commands.extend(encoded)
        rx_sizes.append(rx_size)
        descriptors.append(sample)
    if commands:
        commands.append(0x87)
        yield bytes(commands), tuple(rx_sizes), tuple(descriptors)


def read_responses(dev: FTDI, expected: int, timeout: float = 3.0) -> bytes:
    deadline = time.monotonic() + timeout
    response = bytearray()
    while len(response) < expected and time.monotonic() < deadline:
        queued = dev.queue_size()
        if queued:
            response.extend(dev.read_exact_queued(min(queued, expected - len(response))))
        else:
            time.sleep(0.001)
    if len(response) != expected:
        raise TimeoutError(f"MPSSE response timeout: expected {expected}, got {len(response)}")
    return bytes(response)


def transfer_scans(dev: FTDI, tokens: list[tuple[int, bool]]) -> list[int | None]:
    results: list[int | None] = []
    fmt = getattr(dev, "user1", VER2)
    for command, rx_sizes, sampled in scan_batch(tokens, fmt=fmt):
        dev.write(command)
        raw = read_responses(dev, sum(rx_sizes))
        cursor = 0
        for size, decode in zip(rx_sizes, sampled, strict=True):
            chunk = raw[cursor:cursor + size]
            cursor += size
            results.append(decode_scan_word(chunk, fmt) if decode else None)
    return results


def read_status(dev: FTDI) -> int:
    select_ir(dev, IR_USER2)
    values = [scan_user1(dev, 0) for _ in range(8)]
    return int.from_bytes(bytes(values), "little") & 0xFF


def select_ir(dev: FTDI, instruction: int) -> None:
    send(dev, b"\x4B\x03\x03")
    send(dev, bytes((0x1B, 0x06, instruction & 0x7F, 0x4B, 0x00, 0x01)))
    send(dev, b"\x4B\x01\x01")


def status_errors(status: int) -> list[str]:
    errors = []
    if status & STATUS_OVERFLOW:
        errors.append("OVERFLOW")
    if status & STATUS_ADDRESS_ERROR:
        errors.append("ADDRESS_ERROR")
    if status & STATUS_WB_ERROR:
        errors.append("WB_ERROR")
    if status & STATUS_BUSY:
        errors.append("BUSY")
    return errors


def check_status(dev: FTDI, expected_hold: bool, where: str) -> int:
    status = read_status(dev)
    print(f"{where}_USER2=0x{status:02X}")
    errors = status_errors(status)
    if errors:
        raise RuntimeError(f"{where}: FPGA status error(s): {', '.join(errors)}")
    if bool(status & STATUS_SERV_HOLD) != expected_hold:
        raise RuntimeError(f"{where}: unexpected SERV_HOLD state (USER2=0x{status:02X})")
    return status


def send_tokens(dev: FTDI, tokens: list[int]) -> None:
    transfer_scans(dev, [(token, False) for token in tokens])


def read_words(dev: FTDI, count: int) -> list[int]:
    if count < 1:
        raise ValueError("at least one word is required")
    tokens = [(data_token(), True) for _ in range(count - 1)]
    tokens.append((control_token(OP_READ_DATA_END), True))
    values = transfer_scans(dev, tokens)
    return [int(value) for value in values if value is not None]


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    add_protocol_args(parser)
    parser.add_argument("image", type=Path, help="raw .bin image, 1..16384 bytes")
    parser.add_argument("--ftd2xx", type=Path, default=DEFAULT_DLL,
                        help=f"D2XX DLL path (default: {DEFAULT_DLL})")
    parser.add_argument("--channel", type=int, choices=(0, 1), default=0,
                        help="onboard USB Debugger channel (default: 0)")
    parser.add_argument("--log", type=Path, help="log path (default: build/jtag_word_loader_cli_logs)")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if not args.ftd2xx.is_file():
        raise FileNotFoundError(f"D2XX DLL not found: {args.ftd2xx}")
    image, input_bytes = load_image(args.image)
    words = [int.from_bytes(image[i:i + 4], "little") for i in range(0, len(image), 4)]
    log_path = args.log
    if log_path is None:
        log_dir = ROOT / "build" / "jtag_word_loader_cli_logs"
        log_dir.mkdir(parents=True, exist_ok=True)
        log_path = log_dir / f"load-{dt.datetime.now():%Y%m%d-%H%M%S}.log"
    else:
        log_path = log_path.expanduser().resolve()
        log_path.parent.mkdir(parents=True, exist_ok=True)
    stream = log_path.open("w", encoding="utf-8", buffering=1)
    sys.stdout = Tee(sys.__stdout__, stream)  # type: ignore[assignment]
    print(f"Log: {log_path}")
    print(f"Image: {args.image.resolve()}; bytes={input_bytes}; aligned={len(image)}; words={len(words)}")
    print("FPGA configuration and Flash are not modified; loading only the active SERV RAM.")
    dev: FTDI | None = None
    resumed = False
    started = time.perf_counter()
    try:
        dev = LoaderDevice(args)
        configure(dev)
        tap_reset(dev)
        select_ir(dev, IR_USER1)

        send_tokens(dev, [control_token(OP_HOLD_SERV)])
        check_status(dev, expected_hold=True, where="HOLD")

        # USER2 is a separate JTAG instruction; status polling leaves it
        # selected, so explicitly return to USER1 before sending loader tokens.
        select_ir(dev, IR_USER1)
        send_tokens(dev, [control_token(OP_SET_ADDR, 0), control_token(OP_WRITE)])
        write_tokens = [data_token(word) for word in words]
        transfer_scans(dev, [(token, False) for token in write_tokens])
        check_status(dev, expected_hold=True, where="WRITE")

        select_ir(dev, IR_USER1)
        send_tokens(dev, [control_token(OP_SET_ADDR, 0), control_token(OP_READ)])
        actual = read_words(dev, len(words))
        expected = words
        if len(actual) != len(expected):
            raise RuntimeError(f"readback length mismatch: got {len(actual)} words, expected {len(expected)}")
        if actual != expected:
            mismatch = next(i for i, (got, want) in enumerate(zip(actual, expected)) if got != want)
            raise RuntimeError(
                f"readback mismatch at byte 0x{mismatch * 4:04X}: "
                f"got 0x{actual[mismatch]:08X}, expected 0x{expected[mismatch]:08X}"
            )
        check_status(dev, expected_hold=True, where="READBACK")

        select_ir(dev, IR_USER1)
        send_tokens(dev, [control_token(OP_RESUME_SERV)])
        check_status(dev, expected_hold=False, where="RESUME")
        resumed = True
        elapsed = time.perf_counter() - started
        print(f"READBACK: PASS ({len(words)} words, byte-for-byte match)")
        print(f"TOTAL_SECONDS={elapsed:.3f}")
        print("RESULT: PASS" if elapsed <= 5.0 else "RESULT: PASS (functional); 5-second target not met")
        return 0
    finally:
        if dev is not None:
            dev.close()
        sys.stdout = sys.__stdout__
        stream.close()
        if not resumed:
            print("SERV resume was not confirmed; FPGA is expected to remain held if HOLD was accepted.", file=sys.stderr)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
