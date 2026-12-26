#!/bin/sh
set -e

WORKDIR="${WORKDIR:-/tmp/mpv-radio-build}"
PREFIX="$WORKDIR/ff-prefix"
OUT_BIN="${OUT_BIN:-$PWD/mpv-radio}"

FF_VER="6.1.6"
MPV_VER="0.36.0"

echo "=== 1. Проверка ОС и установка зависимостей ==="
if command -v xbps-install >/dev/null 2>&1; then
  echo "Обнаружен Void Linux (xbps)"
  sudo xbps-install -Sy base-devel meson ninja pkg-config nasm curl tar git \
    alsa-lib-devel openssl-devel zlib-devel libass-devel
elif command -v apt-get >/dev/null 2>&1; then
  echo "Обнаружен Debian/Ubuntu (apt)"
  sudo apt-get update
  sudo apt-get install -y build-essential meson ninja-build pkg-config nasm curl tar git \
    libasound2-dev libssl-dev zlib1g-dev libass-dev
else
  echo "Неизвестный пакетный менеджер. Установите вручную: gcc, make, meson, ninja, pkg-config, nasm, curl, tar, git и -dev пакеты для alsa, openssl, zlib, libass."
  exit 1
fi

echo "=== 2. Подготовка рабочей директории ($WORKDIR) ==="
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR" "$PREFIX"
cd "$WORKDIR"

H="https:/"
S="/"
FF_URL="${H}${S}ffmpeg.org${S}releases${S}ffmpeg-${FF_VER}.tar.xz"
MPV_URL="${H}${S}github.com${S}mpv-player${S}mpv.git"

echo "=== 3. Загрузка исходников FFmpeg $FF_VER и mpv $MPV_VER ==="
curl -fL "$FF_URL" -o ffmpeg.tar.xz
tar -xf ffmpeg.tar.xz
git clone --depth 1 --branch "v${MPV_VER}" "$MPV_URL" "mpv-${MPV_VER}"

echo "=== 4. Сборка минимального статического аудио-FFmpeg ==="
cd "$WORKDIR/ffmpeg-${FF_VER}"
./configure \
  --prefix="$PREFIX" \
  --enable-static --disable-shared \
  --disable-programs --disable-doc --disable-debug \
  --disable-autodetect \
  --disable-everything \
  --enable-avdevice \
  --enable-openssl --enable-zlib \
  --enable-protocol=file,http,https,tcp,tls,hls,crypto,data \
  --enable-demuxer=mp3,aac,ogg,flac,wav,mpegts,hls,matroska,mov \
  --enable-parser=mpegaudio,aac,aac_latm,vorbis,opus,flac \
  --enable-decoder=mp3,mp3float,aac,aac_latm,vorbis,opus,flac,pcm_s16le,pcm_s24le,pcm_s32le,pcm_f32le \
  --enable-filter=aresample,anull,volume \
  --enable-swresample

make -j"$(nproc)"
make install

echo "=== 5. Сборка минимального mpv-radio (ALSA-only, без видео и Lua) ==="
cd "$WORKDIR/mpv-${MPV_VER}"
PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" meson setup build \
  --buildtype=release \
  -Dlibmpv=false \
  -Dcplayer=true \
  -Dlua=disabled \
  -Djavascript=disabled \
  -Dlibplacebo=disabled \
  -Djpeg=disabled \
  -Dshaderc=disabled \
  -Dx11=disabled \
  -Dwayland=disabled \
  -Dgl=disabled \
  -Dvulkan=disabled \
  -Dalsa=enabled \
  -Dpulse=disabled \
  -Dpipewire=disabled \
  -Djack=disabled \
  -Doss-audio=disabled \
  -Dcdda=disabled \
  -Ddvdnav=disabled \
  -Dlibbluray=disabled \
  -Duchardet=disabled \
  -Drubberband=disabled \
  -Dlcms2=disabled \
  -Dlibarchive=disabled

ninja -C build
strip build/mpv
cp build/mpv "$OUT_BIN"
chmod 755 "$OUT_BIN"

echo "=== 6. Очистка временных файлов ==="
cd /
rm -rf "$WORKDIR"

echo "=== Готово! ==="
echo "Бинарник сохранен: $OUT_BIN"
ls -lh "$OUT_BIN"
sha256sum "$OUT_BIN"
echo "Динамические зависимости:"
ldd "$OUT_BIN"
