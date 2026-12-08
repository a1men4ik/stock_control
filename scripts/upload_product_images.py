#!/usr/bin/env python3
"""
Генерирует 30 уникальных PNG-изображений товаров, загружает их в bucket 'product-images'
и обновляет products.image_url на публичные URL в Supabase Storage.
"""
import os
import zlib
import struct
import getpass
import urllib.request
import urllib.error
import json

def make_png(width, height, bg_rgb, accent_rgb):
    def chunk(tag, data):
        return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw_rows = []
    for y in range(height):
        row = bytearray([0])  # filter type 0
        for x in range(width):
            border = x < 8 or x >= width - 8 or y < 8 or y >= height - 8
            center_box = 48 <= x < width - 48 and 48 <= y < height - 48
            r, g, b = accent_rgb if (border or center_box) else bg_rgb
            row.extend((r, g, b))
        raw_rows.append(bytes(row))
    compressed = zlib.compress(b"".join(raw_rows), 9)
    ihdr = struct.pack("!IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", compressed) + chunk(b"IEND", b"")

def main():
    supabase_url = os.environ.get("SUPABASE_URL") or input("SUPABASE_URL: ").strip().rstrip("/")
    service_key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY") or getpass.getpass("SUPABASE_SERVICE_ROLE_KEY: ").strip()

    palette = [
        ((242, 247, 246), (0, 109, 101)),
        ((240, 244, 248), (51, 92, 129)),
        ((248, 244, 238), (180, 101, 45)),
        ((243, 241, 248), (94, 75, 139)),
    ]

    for idx in range(1, 31):
        bg, fg = palette[idx % len(palette)]
        png_bytes = make_png(160, 160, bg, fg)
        file_name = f"product_{idx:03d}.png"
        upload_url = f"{supabase_url}/storage/v1/object/product-images/{file_name}"
        req = urllib.request.Request(
            upload_url,
            data=png_bytes,
            headers={
                "apikey": service_key,
                "Authorization": f"Bearer {service_key}",
                "Content-Type": "image/png",
                "x-upsert": "true",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=20) as resp:
            if resp.status not in (200, 201):
                print(f"[ERR] {file_name}: {resp.status}")
                continue

        public_url = f"{supabase_url}/storage/v1/object/public/product-images/{file_name}"
        sku = f"SC-{idx:03d}"
        patch_req = urllib.request.Request(
            f"{supabase_url}/rest/v1/products?sku=eq.{sku}",
            data=json.dumps({"image_url": public_url}).encode("utf-8"),
            headers={
                "apikey": service_key,
                "Authorization": f"Bearer {service_key}",
                "Content-Type": "application/json",
            },
            method="PATCH",
        )
        with urllib.request.urlopen(patch_req, timeout=20):
            print(f"[OK] {sku} -> {public_url}")

if __name__ == "__main__":
    main()
