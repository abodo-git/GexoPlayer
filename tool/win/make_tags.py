"""Write the ID3 tags the product screenshots need, cover art included.

Why this exists rather than `ffmpeg -i cover.jpg -map 1:v`: an attached picture
that ffmpeg muxes becomes a real video stream, and mpv on the runner builds an
audio filter graph that fails on it - the track is marked as one that could not
be played. The picture belongs in the ID3 tag, not in the stream list: an APIC
frame is what every other player reads anyway, and it leaves a file with one
audio stream in it.

Usage: python make_tags.py <library dir> <covers dir> <tracks.json>
"""

import json
import os
import struct
import sys

# The Windows console is not UTF-8 by default, and these file names are Arabic.
sys.stdout.reconfigure(encoding='utf-8', errors='replace')

FRAMES = {
    'TIT2': 1,  # title
    'TPE1': 2,  # artist
    'TALB': 3,  # album
    'TRCK': 4,  # track
    'TCON': 5,  # genre
}


def _text_frame(frame_id, text):
    # ID3v2.3 text encodings: 0 is ISO-8859-1 and 1 is UTF-16 with a BOM.
    # 3 is UTF-8, which only exists from v2.4 on - a tag written with it under
    # a v2.3 header is not readable, and the track falls back to its file name.
    payload = b'\x01' + text.encode('utf-16')
    return frame_id.encode('ascii') + struct.pack('>I', len(payload)) + b'\x00\x00' + payload


def _apic_frame(jpeg):
    payload = (
        b'\x00'          # ISO-8859-1 for the description that follows
        + b'image/jpeg\x00'
        + b'\x03'        # picture type 3: cover (front)
        + b'\x00'        # empty description
        + jpeg
    )
    return b'APIC' + struct.pack('>I', len(payload)) + b'\x00\x00' + payload


def build_tag(track, cover_bytes):
    frames = b''
    frames += _text_frame('TIT2', track['title'])
    frames += _text_frame('TPE1', track['artist'])
    frames += _text_frame('TALB', track['album'])
    frames += _text_frame('TRCK', str(track['track']))
    frames += _text_frame('TCON', 'Arabic')
    frames += _apic_frame(cover_bytes)
    size = len(frames)
    # ID3v2.3 sizes are syncsafe: seven bits per byte.
    syncsafe = bytes([(size >> 21) & 0x7F, (size >> 14) & 0x7F, (size >> 7) & 0x7F, size & 0x7F])
    return b'ID3\x03\x00\x00' + syncsafe + frames


def strip_id3(data):
    if data[:3] != b'ID3':
        return data
    size = ((data[6] & 0x7F) << 21) | ((data[7] & 0x7F) << 14) | ((data[8] & 0x7F) << 7) | (data[9] & 0x7F)
    return data[10 + size:]


def main():
    library, covers, manifest = sys.argv[1], sys.argv[2], sys.argv[3]
    tracks = json.load(open(manifest, encoding='utf-8'))
    for track in tracks:
        path = os.path.join(library, track['file'])
        cover_path = os.path.join(covers, track['cover'])
        with open(cover_path, 'rb') as f:
            cover = f.read()
        with open(path, 'rb') as f:
            audio = strip_id3(f.read())
        with open(path, 'wb') as f:
            f.write(build_tag(track, cover))
            f.write(audio)
        print('TAGS', os.path.basename(path), len(cover), 'bytes of cover')


if __name__ == '__main__':
    main()
