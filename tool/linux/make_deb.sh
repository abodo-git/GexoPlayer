#!/usr/bin/env bash
# The Debian package for the Linux build.
#
# A .deb and not an AppImage, deliberately: media_kit plays through the system
# libmpv on Linux, so a single-file AppImage would have to carry libmpv and its
# own rpath to be honest, and that is a separate piece of work. A .deb can say
# what it needs and let apt resolve it, which is the smaller lie.
#
# Usage: make_deb.sh <version> <bundle-dir> <out-dir>
set -euo pipefail

VERSION="${1:?usage: make_deb.sh <version> <bundle-dir> <out-dir>}"
BUNDLE="${2:?usage: make_deb.sh <version> <bundle-dir> <out-dir>}"
OUT="${3:?usage: make_deb.sh <version> <bundle-dir> <out-dir>}"

here="$(cd "$(dirname "$0")/../.." && pwd)"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT

mkdir -p "$root/DEBIAN" \
         "$root/usr/lib/gexoplayer" \
         "$root/usr/bin" \
         "$root/usr/share/applications" \
         "$root/usr/share/icons/hicolor/256x256/apps"

cp -a "$BUNDLE/." "$root/usr/lib/gexoplayer/"
chmod +x "$root/usr/lib/gexoplayer/gexoplayer"
ln -s /usr/lib/gexoplayer/gexoplayer "$root/usr/bin/gexoplayer"
cp "$here/docs/screenshots/app_icon.png" \
   "$root/usr/share/icons/hicolor/256x256/apps/gexoplayer.png"

cat > "$root/usr/share/applications/gexoplayer.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=GexoPlayer
Comment=A fast, keyboard-first music player
Exec=gexoplayer %F
Icon=gexoplayer
Terminal=false
Categories=AudioVideo;Audio;Player;
MimeType=audio/mpeg;audio/flac;audio/ogg;audio/x-wav;audio/mp4;audio/x-m4a;
StartupWMClass=com.gexotech.gexoplayer
DESKTOP

installed="$(du -sk "$root/usr" | cut -f1)"
cat > "$root/DEBIAN/control" <<CONTROL
Package: gexoplayer
Version: ${VERSION}
Section: sound
Priority: optional
Architecture: amd64
Installed-Size: ${installed}
Maintainer: Abdalla Gamil <abodo.git@gmail.com>
Homepage: https://github.com/abodo-git/GexoPlayer
Depends: libgtk-3-0, libmpv2 | libmpv1, libayatana-appindicator3-1
Description: GexoPlayer - a fast, keyboard-first music player
 A music player for the files you already have: a queue you can reorder by
 hand and that survives any sort, A-B repeat, speed and a sleep timer, resume
 where you left off, Arabic right to left with the transport pinned the right
 way round, a tray icon, and synced lyrics from an .lrc beside the track.
CONTROL

mkdir -p "$OUT"
pkg="$OUT/gexoplayer_${VERSION}_amd64.deb"
dpkg-deb --root-owner-group --build "$root" "$pkg" >/dev/null
echo "DEB $pkg"
dpkg-deb --info "$pkg" | sed -n '1,20p'
