#!/usr/bin/env python3
"""Run the production MLX embedder on macOS with real, bundled weights. Not an iPhone benchmark."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

repo = Path(__file__).resolve().parent.parent
root = Path(tempfile.mkdtemp(prefix="peach-embedding-check-"))
source = root / "Sources" / "EmbeddingProbe"
source.mkdir(parents=True)
for file in [repo / "Peach/Services/Chat/BundledMeetingEmbedder.swift", repo / "Peach/Services/AI/PeachTokenizer.swift", repo / "scripts/EmbeddingProbe.swift"]:
    shutil.copy2(file, source / file.name)
pins = json.loads((repo / "Peach.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved").read_text())["pins"]
by_id = {p["identity"]: p for p in pins}
dependencies = []
for identity in ["mlx-swift-lm", "mlx-swift", "swift-transformers"]:
    pin = by_id[identity]
    dependencies.append(f'.package(url: "{pin["location"]}", revision: "{pin["state"]["revision"]}")')
(root / "Package.swift").write_text('''// swift-tools-version: 6.1
import PackageDescription
let package = Package(name: "EmbeddingProbe", platforms: [.macOS(.v15)], dependencies: [
''' + ",\n".join(dependencies) + '''], targets: [.executableTarget(name: "EmbeddingProbe", dependencies: [
.product(name: "MLXEmbedders", package: "mlx-swift-lm"),
.product(name: "MLXLMCommon", package: "mlx-swift-lm"),
.product(name: "MLX", package: "mlx-swift"),
.product(name: "Tokenizers", package: "swift-transformers")])])
''')
env = os.environ.copy()
env.setdefault("DEVELOPER_DIR", "/Applications/Xcode-beta 2.app/Contents/Developer")
print(f"Probe workspace: {root}", flush=True)
subprocess.run(["xcrun", "swift", "run", "--package-path", str(root), "EmbeddingProbe", str(repo / "Resources/MeetingEmbeddings")], env=env, check=True)
