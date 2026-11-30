"""Build the range-readable archives for the in-app Urimalsaem lookup."""

import argparse
import gzip
import json
import re
import struct
import unicodedata
from pathlib import Path
from xml.etree import ElementTree


ARCHIVE_COUNT = 8
BUCKETS_PER_ARCHIVE = 256


def lookup_key(word):
    return re.sub(r"[\s^-]+", "", unicodedata.normalize("NFC", word)).lower()


def word_hash(key):
    value = 2166136261
    for byte in key.encode("utf-8"):
        value = ((value ^ byte) * 16777619) & 0xFFFFFFFF
    return value


def records(xml_file):
    events = ElementTree.iterparse(xml_file, events=("start", "end"))
    _, root = next(events)
    for event, item in events:
        if event != "end" or item.tag != "item":
            continue
        word = (item.findtext("wordInfo/word") or "").strip()
        meaning = (item.findtext("senseInfo/definition") or "").strip()
        sense_id = (item.findtext("target_code") or "").strip()
        key = lookup_key(word)
        if key and meaning and re.fullmatch(r"[0-9]{1,10}", sense_id):
            part = (item.findtext("senseInfo/pos") or "").strip()
            yield [key, word, part, meaning, int(sense_id)]
        root.clear()


def write_archive(buckets, destination):
    index = bytearray(BUCKETS_PER_ARCHIVE * 8)
    with destination.open("wb") as output:
        output.write(index)
        for bucket, rows in enumerate(buckets):
            if not rows:
                continue
            payload = gzip.compress(b"[" + b",".join(rows) + b"]", compresslevel=6, mtime=0)
            struct.pack_into("<II", index, bucket * 8, output.tell(), len(payload))
            output.write(payload)
        output.seek(0)
        output.write(index)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Directory with the Urimalsaem XML export files")
    parser.add_argument("output", type=Path)
    parser.add_argument("version", help="Snapshot date in YYYYMMDD format")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]{8}", args.version):
        parser.error("version must be a YYYYMMDD date")

    files = sorted(args.source.glob("*.xml"))
    if not files:
        parser.error("source contains no XML files")
    args.output.mkdir(parents=True, exist_ok=True)
    buckets = [[[] for _ in range(BUCKETS_PER_ARCHIVE)] for _ in range(ARCHIVE_COUNT)]
    count = 0
    for xml_file in files:
        for row in records(xml_file):
            code = word_hash(row[0])
            archive = code & (ARCHIVE_COUNT - 1)
            bucket = (code // ARCHIVE_COUNT) & (BUCKETS_PER_ARCHIVE - 1)
            buckets[archive][bucket].append(
                json.dumps(row, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
            )
            count += 1
        print(f"{xml_file.name}: {count:,} senses", flush=True)

    for i, archive in enumerate(buckets):
        destination = args.output / f"{args.version}-{i}.dat"
        write_archive(archive, destination)
        print(f"{destination.name}: {destination.stat().st_size:,} bytes", flush=True)


if __name__ == "__main__":
    main()
