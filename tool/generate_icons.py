#!/usr/bin/env python3
"""Generate launcher icons (binary PNGs are not pushed via snapshot sync).

Draws a simple teal rounded square with a white medical cross using only
the Python standard library, at every size Android/iOS expect.
"""
import os
import struct
import zlib

TEAL = (0, 128, 128)
WHITE = (255, 255, 255)


def png_bytes(size):
    rows = []
    m = size // 8  # margin
    arm = max(2, size // 5)  # cross arm thickness
    c0 = size // 2 - arm // 2
    c1 = c0 + arm
    for y in range(size):
        row = bytearray()
        for x in range(size):
            in_bg = m <= x < size - m and m <= y < size - m
            in_cross = in_bg and ((c0 <= x < c1 and m * 2 <= y < size - m * 2)
                                  or (c0 <= y < c1 and m * 2 <= x < size - m * 2))
            r, g, b = WHITE if in_cross else TEAL
            a = 255 if in_bg else 0
            row += bytes((r, g, b, a))
        rows.append(b"\x00" + bytes(row))
    raw = b"".join(rows)

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


ANDROID = {
    "android/app/src/main/res/mipmap-mdpi/ic_launcher.png": 48,
    "android/app/src/main/res/mipmap-hdpi/ic_launcher.png": 72,
    "android/app/src/main/res/mipmap-xhdpi/ic_launcher.png": 96,
    "android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png": 144,
    "android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png": 192,
}
IOS_NAMES = {
    "Icon-App-20x20@1x.png": 20, "Icon-App-20x20@2x.png": 40,
    "Icon-App-20x20@3x.png": 60, "Icon-App-29x29@1x.png": 29,
    "Icon-App-29x29@2x.png": 58, "Icon-App-29x29@3x.png": 87,
    "Icon-App-40x40@1x.png": 40, "Icon-App-40x40@2x.png": 80,
    "Icon-App-40x40@3x.png": 120, "Icon-App-60x60@2x.png": 120,
    "Icon-App-60x60@3x.png": 180, "Icon-App-76x76@1x.png": 76,
    "Icon-App-76x76@2x.png": 152, "Icon-App-83.5x83.5@2x.png": 167,
    "Icon-App-1024x1024@1x.png": 1024,
}


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    targets = dict(ANDROID)
    for name, size in IOS_NAMES.items():
        targets[f"ios/Runner/Assets.xcassets/AppIcon.appiconset/{name}"] = size
    for rel, size in targets.items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(png_bytes(size))
    # Launch images are 1x1 placeholders in the template.
    for name in ("LaunchImage.png", "LaunchImage@2x.png", "LaunchImage@3x.png"):
        path = os.path.join(
            root, "ios/Runner/Assets.xcassets/LaunchImage.imageset", name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(png_bytes(1))
    print(f"generated {len(targets) + 3} icons")


if __name__ == "__main__":
    main()

# --- CI bootstrap: gradle-wrapper.jar is binary and cannot be pushed via
# snapshot sync, so fetch it from the official Gradle repo if missing.
def _ensure_gradle_wrapper():
    import urllib.request
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    jar = os.path.join(root, "android/gradle/wrapper/gradle-wrapper.jar")
    if os.path.exists(jar) and os.path.getsize(jar) > 10000:
        return
    url = ("https://raw.githubusercontent.com/gradle/gradle/"
           "v8.14.0/gradle/wrapper/gradle-wrapper.jar")
    os.makedirs(os.path.dirname(jar), exist_ok=True)
    urllib.request.urlretrieve(url, jar)
    print("fetched gradle-wrapper.jar", os.path.getsize(jar))

_ensure_gradle_wrapper()
