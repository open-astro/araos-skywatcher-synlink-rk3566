#!/usr/bin/env python3
"""Copy or hash with a percentage and the time left. Used by lib/synlink.sh.

  progress.py copy [options] SRC DST   copy, print the sha256 of the data
  progress.py hash [options] SRC       read only, print the sha256
  progress.py cat  [options] SRC       send the data to stdout

  --label TEXT   what the progress line calls it
  --skip BYTES   start this far into SRC
  --count BYTES  how much (default: the rest of SRC)
  --seek BYTES   start this far into DST (block devices only)
  --direct       read SRC past the page cache, or fail (to verify a write)

The percentage counts data that has reached the disk, not the page cache:
block devices are written with O_DIRECT, files are flushed as they grow. So
100% means done, with no long silent flush after it.

Progress goes to stderr: one live line on a terminal, a line every 10%
otherwise.
"""
import argparse
import errno
import fcntl
import hashlib
import mmap
import os
import stat
import sys
import threading
import time
from collections import deque

CHUNK = 4 << 20
FLUSH_EVERY = 64 << 20
STALL_SECS = 15


def duration(secs):
    secs = int(secs + 0.5)
    if secs < 1:
        return "under 1 s"
    if secs < 60:
        return f"{secs} s"
    if secs < 3600:
        return f"{secs // 60} min {secs % 60} s"
    return f"{secs // 3600} h {secs % 3600 // 60} min"


def time_left(secs):
    if secs < 60:
        return "under 1 min left"
    mins = int(secs / 60 + 0.5)
    if mins < 60:
        return f"about {mins} min left"
    return f"about {mins // 60} h {mins % 60} min left"


def size(n):
    return f"{n / 1e9:.1f} GB" if n >= 1e9 else f"{n / 1e6:.0f} MB"


class Progress:
    def __init__(self, label, total):
        self.label, self.total, self.done = label, total, 0
        self.start = self.moved = time.monotonic()
        self.samples = deque([(self.start, 0)])
        self.tty = sys.stderr.isatty()
        self.next_pct = 10
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    # No lock: only the copy loop writes these, and the drawing thread only
    # displays them, so a value one step old does no harm.
    def add(self, n):
        self.done += n
        self.moved = time.monotonic()

    def _run(self):
        # Own thread, so the line stays alive while a read or write blocks.
        while True:
            self._draw()
            if self.stop.wait(0.5):
                return

    def _draw(self):
        now, done = time.monotonic(), self.done
        self.samples.append((now, done))
        while now - self.samples[0][0] > 30:
            self.samples.popleft()
        t0, d0 = self.samples[0]
        rate = (done - d0) / (now - t0) if now > t0 else 0
        # 100% is only for finish(), after the last flush.
        pct = min(99, done * 100 // self.total) if self.total else 99
        if now - self.moved >= STALL_SECS:
            note = f"no data for {duration(now - self.moved)}"
        elif now - self.start < 3 or not rate:
            note = "estimating time..."
        else:
            note = f"{rate / 1e6:.0f} MB/s  {time_left((self.total - done) / rate)}"
        if self.total >= 1e9:
            amount = f"{done / 1e9:.1f} of {size(self.total)}"
        else:
            amount = f"{done / 1e6:.0f} of {size(self.total)}"
        if self.tty:
            bar = "#" * (pct * 12 // 100)
            self._line(f"    {self.label}  [{bar:-<12}] {pct:3d}%  {amount}  {note}")
        elif pct >= self.next_pct:
            print(f"    {self.label}  {pct}%  {amount}  {note}", file=sys.stderr, flush=True)
            self.next_pct = pct // 10 * 10 + 10

    def _line(self, text):
        try:
            cols = os.get_terminal_size(2).columns
        except OSError:
            cols = 80
        # A wrapped line can't be redrawn in place.
        sys.stderr.write("\r\x1b[K" + (text[:cols - 1] if cols > 1 else text))
        sys.stderr.flush()

    def _halt(self):
        self.stop.set()
        self.thread.join()

    def finish(self):
        self._halt()
        text = (f"    {self.label}  100%  {size(self.total)} "
                f"in {duration(time.monotonic() - self.start)}")
        if self.tty:
            self._line(text)
            sys.stderr.write("\n")
        else:
            print(text, file=sys.stderr)
        sys.stderr.flush()

    def abort(self):
        self._halt()
        if self.tty:
            sys.stderr.write("\n")
            sys.stderr.flush()


def write_all(fd, view, offset=None):
    while len(view):
        n = os.write(fd, view) if offset is None else os.pwrite(fd, view, offset)
        view = view[n:]
        if offset is not None:
            offset += n


def open_dst(path, seek):
    """Returns (fd, needs_periodic_flush)."""
    try:
        is_block = stat.S_ISBLK(os.stat(path).st_mode)
    except FileNotFoundError:
        is_block = False
    if not is_block:
        if seek:
            raise ValueError("--seek needs a block device")
        return os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644), True
    try:
        return os.open(path, os.O_WRONLY | os.O_DIRECT), False
    except OSError:
        return os.open(path, os.O_WRONLY), True


def run(args):
    src = os.open(args.src, os.O_RDONLY | (os.O_DIRECT if args.direct else 0))
    total = args.count
    if total is None:
        total = os.lseek(src, 0, os.SEEK_END) - args.skip
    if total < 0:
        raise ValueError(f"{args.src} is shorter than expected")
    dst, flush = None, False
    if args.mode == "copy":
        dst, flush = open_dst(args.dst, args.seek)

    # mmap memory is page-aligned, which O_DIRECT requires.
    buf = memoryview(mmap.mmap(-1, CHUNK))
    sha = hashlib.sha256()
    progress = Progress(args.label, total)
    try:
        pos = unflushed = 0
        while pos < total:
            n = os.preadv(src, [buf[:min(CHUNK, total - pos)]], args.skip + pos)
            if n == 0:
                raise OSError(f"{args.src} ended early, at {pos} of {total} bytes")
            data = buf[:n]
            if args.mode == "cat":
                write_all(1, data)
            else:
                sha.update(data)
            if dst is not None:
                try:
                    write_all(dst, data, args.seek + pos)
                except OSError as e:
                    # Some disks open with O_DIRECT but refuse the writes.
                    if flush or e.errno != errno.EINVAL:
                        raise
                    flags = fcntl.fcntl(dst, fcntl.F_GETFL)
                    fcntl.fcntl(dst, fcntl.F_SETFL, flags & ~os.O_DIRECT)
                    flush = True
                    write_all(dst, data, args.seek + pos)
                unflushed += n
                if flush and unflushed >= FLUSH_EVERY:
                    os.fdatasync(dst)
                    unflushed = 0
            pos += n
            progress.add(n)
        if dst is not None:
            os.fsync(dst)
            # Drop the cached copy, so checking the file later reads the disk.
            os.posix_fadvise(dst, 0, 0, os.POSIX_FADV_DONTNEED)
            os.close(dst)
    except BaseException:
        progress.abort()
        raise
    progress.finish()
    if args.mode != "cat":
        print(sha.hexdigest())


def main():
    p = argparse.ArgumentParser()
    p.add_argument("mode", choices=["copy", "hash", "cat"])
    p.add_argument("--label", default="Copying")
    p.add_argument("--skip", type=int, default=0)
    p.add_argument("--count", type=int)
    p.add_argument("--seek", type=int, default=0)
    p.add_argument("--direct", action="store_true")
    p.add_argument("src")
    p.add_argument("dst", nargs="?")
    args = p.parse_args()
    if (args.mode == "copy") != (args.dst is not None):
        p.error("copy needs SRC and DST; hash and cat need only SRC")
    try:
        run(args)
    except KeyboardInterrupt:
        sys.exit(130)
    except (OSError, ValueError) as e:
        print(f"    {args.label} failed: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
