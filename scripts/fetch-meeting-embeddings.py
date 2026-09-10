#!/usr/bin/env python3
"""Build-time resource fetch only. Peach never downloads the embedding model at runtime."""
import hashlib
import json
import os
from pathlib import Path
import tempfile
import urllib.request

REVISION = "1110a243fdf4706b3f48f1d95db1a4f5529b4d41"
REPOSITORY = "sentence-transformers/all-MiniLM-L6-v2"
FILES = ["config.json", "model.safetensors", "tokenizer.json", "tokenizer_config.json",
         "special_tokens_map.json", "vocab.txt", "1_Pooling/config.json", "README.md"]
root = Path(__file__).resolve().parent.parent / "Resources" / "MeetingEmbeddings"
root.mkdir(parents=True, exist_ok=True)
manifest = {"repository": REPOSITORY, "revision": REVISION, "files": []}
for name in FILES:
    destination = root / name
    destination.parent.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(f"https://huggingface.co/{REPOSITORY}/resolve/{REVISION}/{name}") as source:
        with tempfile.NamedTemporaryFile(dir=destination.parent, delete=False) as output:
            temporary = Path(output.name)
            digest = hashlib.sha256()
            size = 0
            while block := source.read(1024 * 1024):
                output.write(block)
                digest.update(block)
                size += len(block)
    os.replace(temporary, destination)
    manifest["files"].append({"path": name, "bytes": size, "sha256": digest.hexdigest()})
    print(f"Saved {name}: {size} bytes", flush=True)
(root / "installation.json").write_text(json.dumps(manifest, indent=2) + "\n")
