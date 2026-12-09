#!/usr/bin/env python3
"""Extract common Unity serialized asset types with UnityPy.

This intentionally exports assets, not Unity gameplay logic or scripts.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

import UnityPy


def safe_name(value: str) -> str:
    value = re.sub(r"[^A-Za-z0-9._-]+", "_", value.strip())
    return value.strip("._")[:100] or "unnamed"


def write_bytes(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    if not args.input.exists():
        print(f"Input does not exist: {args.input}", file=sys.stderr)
        return 2

    args.output.mkdir(parents=True, exist_ok=True)
    env = UnityPy.load(str(args.input))
    counts: dict[str, int] = {}
    failures: list[dict[str, str | int]] = []
    manifest: list[dict[str, str | int | bool]] = []

    for obj in env.objects:
        type_name = obj.type.name
        path_id = int(obj.path_id)
        try:
            data = obj.parse_as_object()
            raw_name = getattr(data, "m_Name", None) or getattr(data, "name", None) or type_name
            stem = f"{safe_name(str(raw_name))}_{path_id}"
            exported = False
            relative = ""

            if type_name in ("Texture2D", "Sprite"):
                target = args.output / "textures" / f"{stem}.png"
                data.image.save(target)
                relative = str(target.relative_to(args.output))
                exported = True
            elif type_name == "AudioClip":
                samples = data.samples
                for sample_name, sample_data in samples.items():
                    target = args.output / "audio" / f"{stem}_{safe_name(sample_name)}.wav"
                    write_bytes(target, sample_data)
                    manifest.append({"type": type_name, "name": str(raw_name), "path_id": path_id, "file": str(target.relative_to(args.output)), "exported": True})
                exported = bool(samples)
            elif type_name == "Mesh":
                target = args.output / "models_obj" / f"{stem}.obj"
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(data.export(), encoding="utf-8", newline="")
                relative = str(target.relative_to(args.output))
                exported = True
            elif type_name == "Font":
                font_data = getattr(data, "m_FontData", b"") or b""
                if font_data:
                    ext = ".otf" if font_data[:4] == b"OTTO" else ".ttf"
                    target = args.output / "fonts" / f"{stem}{ext}"
                    write_bytes(target, font_data)
                    relative = str(target.relative_to(args.output))
                    exported = True
            elif type_name == "TextAsset":
                payload = getattr(data, "m_Script", "")
                if isinstance(payload, str):
                    payload = payload.encode("utf-8", "surrogateescape")
                target = args.output / "text_assets" / f"{stem}.bin"
                write_bytes(target, payload)
                relative = str(target.relative_to(args.output))
                exported = True
            elif type_name == "Material":
                target = args.output / "materials_json" / f"{stem}.json"
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(json.dumps(obj.parse_as_dict(), indent=2, ensure_ascii=False, default=str), encoding="utf-8")
                relative = str(target.relative_to(args.output))
                exported = True
            elif type_name == "VideoClip":
                payload = getattr(data, "m_VideoData", b"") or b""
                if payload:
                    target = args.output / "video" / f"{stem}.bin"
                    write_bytes(target, payload)
                    relative = str(target.relative_to(args.output))
                    exported = True

            counts[type_name] = counts.get(type_name, 0) + 1
            manifest.append({"type": type_name, "name": str(raw_name), "path_id": path_id, "file": relative, "exported": exported})
        except Exception as exc:  # retain partial extraction and record per-object failures
            failures.append({"type": type_name, "path_id": path_id, "error": str(exc)[:500]})

    report = {
        "input": str(args.input),
        "object_count": len(env.objects),
        "type_counts": dict(sorted(counts.items())),
        "exported_file_count": sum(1 for item in manifest if item.get("exported")),
        "failure_count": len(failures),
        "manifest": manifest,
        "failures": failures,
        "notes": [
            "This is an asset-only extraction pass; it does not convert Unity gameplay logic.",
            "Meshes are exported as OBJ. A later Blender pass may convert them to GLB.",
            "Unity material shader graphs are represented as JSON; they are not guaranteed to map exactly to Godot materials.",
        ],
    }
    (args.output / "extraction_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({key: report[key] for key in ("object_count", "type_counts", "exported_file_count", "failure_count")}, indent=2))
    return 0 if not failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
