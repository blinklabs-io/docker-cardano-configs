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

# Networks whose Conway genesis names a constitution script but that bundle no
# guardrails script to compare it with. The check fails if one gains a script,
# so an entry cannot outlive its reason.
NO_BUNDLED_SCRIPT = {"devnet", "sanchonet"}

# Networks whose published files disagree today: the tracking issue, the
# genesis hash and the hash the bundled script produces. The check fails on any
# other pair, and when the network starts agreeing, so an entry cannot outlive
# its fix.
KNOWN_MISMATCH = {
    "dijkstra": (
        "https://github.com/blinklabs-io/docker-cardano-configs/issues/96",
        "e3172285605e502bde008a7efe2b2eec516958b7bae911947a5c9373",
        "ce3f4e70d90167d18d2434da538cf5f2c53b3b3147bc8c0976302f2e",
    ),
    "musashi": (
        "https://github.com/blinklabs-io/docker-cardano-configs/issues/102",
        "e623a8691d4dbff81fac6c1c231d0482f1f20a9e6afe4d021b104977",
        "ebee5d7bd4fb66759aadcc52c832842df2f89dcc6a49f65c0f90d96d",
    ),
    "preview": (
        "https://github.com/blinklabs-io/docker-cardano-configs/issues/105",
        "fa24fb305126805cf2164c161d852a0e7330cf988f1fe558cf7d4a64",
        "2c641bcd73a54fd6e0031b88b4e72950074d3f0f526c73fdc82c91ff",
    ),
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
    compared = 0
    for network in sorted(p for p in pathlib.Path(root).iterdir() if p.is_dir()):
        genesis = network / "conway-genesis.json"
        script = network / "guardrails-script.plutus"
        name = network.name
        want = json.loads(genesis.read_text()).get("constitution", {}).get("script") if genesis.exists() else None
        if not want:
            continue
        if not script.exists():
            if name not in NO_BUNDLED_SCRIPT:
                failures.append(f"{name}: genesis names constitution script {want} but there is no guardrails-script.plutus")
            continue
        if name in NO_BUNDLED_SCRIPT:
            failures.append(f"{name}: now bundles a guardrails script; remove it from NO_BUNDLED_SCRIPT")
            continue
        got = script_hash(script)
        compared += 1
        tracked = KNOWN_MISMATCH.get(name)
        if want == got:
            if tracked:
                failures.append(f"{name}: hashes now agree; remove it from KNOWN_MISMATCH ({tracked[0]})")
            else:
                print(f"{name}: ok")
        elif not tracked:
            failures.append(f"{name}: constitution script {want} but guardrails-script.plutus hashes to {got}")
        elif (want, got) != tracked[1:]:
            failures.append(f"{name}: mismatch changed to {want} / {got}; tracked mismatch is {tracked[1]} / {tracked[2]} ({tracked[0]})")
        else:
            print(f"{name}: known mismatch, tracked at {tracked[0]}")
    if compared == 0:
        failures.append("no network had both a constitution script and a bundled guardrails script to compare")
    for line in failures:
        print(f"FAIL {line}", file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "config"))
