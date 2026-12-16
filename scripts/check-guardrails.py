#!/usr/bin/env python3
"""Fail when a network's constitution script hash disagrees with its bundled
guardrails script.

A Plutus script hash is blake2b-224 over the language tag byte followed by the
script bytes. The text envelope's cborHex wraps those bytes in a second CBOR
byte string, so the outer wrapper is removed before hashing.
"""
import hashlib
import json
import pathlib
import sys

TAG_PLUTUS_V3 = b"\x03"

# Networks whose published files disagree today. Each entry names the issue
# that tracks the repair. The check fails if a listed network starts agreeing,
# so an entry cannot outlive its fix.
KNOWN_MISMATCH = {
    "dijkstra": "https://github.com/blinklabs-io/docker-cardano-configs/issues/96",
}


def unwrap(data: bytes) -> bytes:
    header = data[0]
    if header == 0x58:
        return data[2:]
    if header == 0x59:
        return data[3:]
    if header == 0x5A:
        return data[5:]
    raise ValueError(f"unexpected CBOR byte string header {header:#x}")


def script_hash(path: pathlib.Path) -> str:
    wrapped = bytes.fromhex(json.loads(path.read_text())["cborHex"])
    return hashlib.blake2b(TAG_PLUTUS_V3 + unwrap(wrapped), digest_size=28).hexdigest()


def main(root: str) -> int:
    failures = []
    for network in sorted(p for p in pathlib.Path(root).iterdir() if p.is_dir()):
        genesis = network / "conway-genesis.json"
        script = network / "guardrails-script.plutus"
        if not (genesis.exists() and script.exists()):
            continue
        want = json.loads(genesis.read_text())["constitution"]["script"]
        got = script_hash(script)
        agrees = want == got
        tracked = KNOWN_MISMATCH.get(network.name)
        if agrees and tracked:
            failures.append(f"{network.name}: hashes now agree; remove it from KNOWN_MISMATCH ({tracked})")
        elif not agrees and not tracked:
            failures.append(f"{network.name}: constitution script {want} but guardrails-script.plutus hashes to {got}")
        elif not agrees:
            print(f"{network.name}: known mismatch, tracked at {tracked}")
        else:
            print(f"{network.name}: ok")
    for line in failures:
        print(f"FAIL {line}", file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "config"))
