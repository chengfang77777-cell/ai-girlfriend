"""Offline VRM (GLB 2.0) embedded texture optimizer.

Resizes embedded PNG/JPEG textures whose longer edge exceeds max_dim (default 1024px)
and converts opaque/fully-opaque-alpha PNG textures into quality=85 JPEG while
keeping true-alpha textures as optimized PNG. Rebuilds 4-byte aligned BIN/JSON chunks
and verifies every bufferView and GLB invariant.
"""

from __future__ import annotations

import argparse
import io
import json
import os
import shutil
import struct
from pathlib import Path
from typing import Any

from PIL import Image

GLB_MAGIC = 0x46546C67  # b"glTF"
CHUNK_JSON = 0x4E4F534A  # b"JSON"
CHUNK_BIN = 0x004E4942  # b"BIN\0"


def pad4(data: bytes, fill: bytes = b"\x00") -> bytes:
    rem = len(data) % 4
    return data if rem == 0 else data + fill * (4 - rem)


def parse_glb(raw: bytes) -> tuple[int, dict[str, Any], bytes]:
    magic, version, total_len = struct.unpack_from("<III", raw, 0)
    if magic != GLB_MAGIC or version != 2 or total_len != len(raw):
        raise ValueError("Invalid GLB 2.0 container")

    offset = 12
    gltf: dict[str, Any] | None = None
    bin_blob = b""
    while offset < len(raw):
        chunk_len, chunk_type = struct.unpack_from("<II", raw, offset)
        offset += 8
        chunk_data = raw[offset : offset + chunk_len]
        offset += chunk_len
        if chunk_type == CHUNK_JSON:
            gltf = json.loads(chunk_data.decode("utf-8").rstrip(" \t\r\n\x00"))
        elif chunk_type == CHUNK_BIN:
            bin_blob = chunk_data
    if gltf is None:
        raise ValueError("Missing JSON chunk")
    return version, gltf, bin_blob


def has_real_transparency(img: Image.Image) -> bool:
    if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
        rgba = img.convert("RGBA")
        min_alpha, max_alpha = rgba.getextrema()[3]
        return min_alpha < 250
    return False


def optimize_image_bytes(
    raw_bytes: bytes, mime_type: str, max_dim: int, jpeg_quality: int
) -> tuple[bytes, str, bool]:
    with Image.open(io.BytesIO(raw_bytes)) as img:
        w, h = img.size
        transparent = has_real_transparency(img)
        need_resize = max(w, h) > max_dim
        if need_resize:
            scale = max_dim / float(max(w, h))
            nw = max(1, int(round(w * scale)))
            nh = max(1, int(round(h * scale)))
            work = img.convert("RGBA" if transparent else "RGB").resize(
                (nw, nh), Image.Resampling.LANCZOS
            )
        else:
            work = img.convert("RGBA" if transparent else "RGB")

        out = io.BytesIO()
        if transparent:
            work.save(out, format="PNG", optimize=True, compress_level=9)
            new_mime = "image/png"
        else:
            work.save(out, format="JPEG", quality=jpeg_quality, optimize=True)
            new_mime = "image/jpeg"

        candidate = out.getvalue()
        # Keep original if candidate ended up larger and mime didn't need resizing.
        if len(candidate) >= len(raw_bytes) and not need_resize:
            return raw_bytes, mime_type, False
        return candidate, new_mime, True


def rebuild_glb(gltf: dict[str, Any], bin_blob: bytes, max_dim: int, jpeg_quality: int) -> tuple[bytes, int, int]:
    buffer_views: list[dict[str, Any]] = gltf.get("bufferViews", [])
    images: list[dict[str, Any]] = gltf.get("images", [])

    # Map bufferView index -> image indices referencing it.
    bv_to_images: dict[int, list[int]] = {}
    for idx, img_def in enumerate(images):
        bv = img_def.get("bufferView")
        if bv is not None:
            bv_to_images.setdefault(bv, []).append(idx)

    # Extract each bufferView slice and rebuild BIN with clean 4-byte alignment.
    new_bin = bytearray()
    optimized_count = 0
    total_images = len(images)

    for bv_idx, bv in enumerate(buffer_views):
        if bv.get("buffer", 0) != 0:
            raise ValueError(f"Unsupported multi-buffer index in bufferView {bv_idx}")
        byte_offset = bv.get("byteOffset", 0)
        byte_length = bv["byteLength"]
        slice_data = bin_blob[byte_offset : byte_offset + byte_length]

        # Only optimize if exclusively referenced by exactly one image.
        img_indices = bv_to_images.get(bv_idx, [])
        if len(img_indices) == 1:
            img_def = images[img_indices[0]]
            mime = img_def.get("mimeType", "image/png")
            new_bytes, new_mime, changed = optimize_image_bytes(
                slice_data, mime, max_dim=max_dim, jpeg_quality=jpeg_quality
            )
            if changed:
                slice_data = new_bytes
                img_def["mimeType"] = new_mime
                optimized_count += 1

        # Pad current BIN to 4-byte boundary before placing the bufferView.
        while len(new_bin) % 4 != 0:
            new_bin.append(0)
        bv["byteOffset"] = len(new_bin)
        bv["byteLength"] = len(slice_data)
        new_bin.extend(slice_data)

    while len(new_bin) % 4 != 0:
        new_bin.append(0)

    if gltf.get("buffers"):
        gltf["buffers"][0]["byteLength"] = len(new_bin)

    json_bytes = pad4(
        json.dumps(gltf, ensure_ascii=False, separators=(",", ":")).encode("utf-8"),
        fill=b" ",
    )
    total_len = 12 + 8 + len(json_bytes) + 8 + len(new_bin)
    out = bytearray()
    out.extend(struct.pack("<III", GLB_MAGIC, 2, total_len))
    out.extend(struct.pack("<II", len(json_bytes), CHUNK_JSON))
    out.extend(json_bytes)
    out.extend(struct.pack("<II", len(new_bin), CHUNK_BIN))
    out.extend(new_bin)
    return bytes(out), optimized_count, total_images


def verify_glb(raw: bytes) -> None:
    _, gltf, bin_blob = parse_glb(raw)
    ext = gltf.get("extensions", {})
    if "VRM" not in ext and "VRMC_vrm" not in ext:
        raise ValueError("Missing VRM/VRMC_vrm extension")
    buf_len = gltf["buffers"][0]["byteLength"]
    if buf_len != len(bin_blob):
        raise ValueError(f"Buffer length mismatch: {buf_len} vs {len(bin_blob)}")
    for idx, bv in enumerate(gltf.get("bufferViews", [])):
        off = bv.get("byteOffset", 0)
        ln = bv["byteLength"]
        if off < 0 or ln < 0 or off + ln > len(bin_blob):
            raise ValueError(f"bufferView {idx} out of bounds")


def main() -> None:
    parser = argparse.ArgumentParser(description="Optimize VRM embedded textures")
    parser.add_argument("models_dir", type=Path)
    parser.add_argument("--backup-dir", type=Path, required=True)
    parser.add_argument("--max-dim", type=int, default=1024)
    parser.add_argument("--quality", type=int, default=85)
    args = parser.parse_args()

    args.backup_dir.mkdir(parents=True, exist_ok=True)
    total_before = 0
    total_after = 0

    for vrm_path in sorted(args.models_dir.glob("*.vrm")):
        raw = vrm_path.read_bytes()
        before = len(raw)
        total_before += before

        backup_file = args.backup_dir / vrm_path.name
        if not backup_file.exists():
            shutil.copy2(vrm_path, backup_file)

        _, gltf, bin_blob = parse_glb(raw)
        optimized_bytes, opt_cnt, total_cnt = rebuild_glb(
            gltf, bin_blob, max_dim=args.max_dim, jpeg_quality=args.quality
        )
        verify_glb(optimized_bytes)

        if len(optimized_bytes) < before:
            vrm_path.write_bytes(optimized_bytes)
            after = len(optimized_bytes)
        else:
            after = before
        total_after += after
        print(
            f"{vrm_path.name:14s}: {before/1024/1024:6.2f} MB -> {after/1024/1024:6.2f} MB "
            f"(-{(before-after)/before*100:5.1f}%, {opt_cnt}/{total_cnt} textures optimized)"
        )

    print(
        f"TOTAL         : {total_before/1024/1024:6.2f} MB -> {total_after/1024/1024:6.2f} MB "
        f"(-{(total_before-total_after)/total_before*100:5.1f}%)"
    )


if __name__ == "__main__":
    main()
