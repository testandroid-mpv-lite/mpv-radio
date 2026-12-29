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

echo "=== 5. Патчинг mpv (встроенный DLL-регулятор дрейфа клока) ==="
cd "$WORKDIR/mpv-${MPV_VER}"
awk '
/update_demuxer_properties\(mpctx\);/ && !done {
    print
    print "        /* Built-in DLL buffer controller for 24/7 internet radio */"
    print "        {"
    print "            static double last_dll_time = 0.0;"
    print "            static double ema_cache = -1.0;"
    print "            static double applied_speed = 1.0;"
    print "            double now = mp_time_sec();"
    print ""
    print "            if (!mpctx->playback_initialized || mpctx->paused) {"
    print "                ema_cache = -1.0;"
    print "            } else if (now - last_dll_time >= 0.5) {"
    print "                last_dll_time = now;"
    print "                double cache_dur = 0.0;"
    print ""
    print "                if (mp_property_do(\"demuxer-cache-duration\", M_PROPERTY_GET,"
    print "                                   &cache_dur, mpctx) == M_PROPERTY_OK) {"
    print "                    if (ema_cache < 0.0) {"
    print "                        ema_cache = cache_dur;"
    print "                    } else {"
    print "                        ema_cache = 0.15 * cache_dur + 0.85 * ema_cache;"
    print "                    }"
    print ""
    print "                    const double target = 5.0;"
    print "                    const double base   = 0.99945;"
    print "                    double new_speed    = 1.0;"
    print ""
    print "                    if (ema_cache < target) {"
    print "                        double err = ema_cache - target;"
    print "                        double adj = err * 0.001;"
    print "                        if (adj < -0.002)"
    print "                            adj = -0.002;"
    print "                        new_speed = base + adj;"
    print "                    }"
    print ""
    print "                    if (fabs(new_speed - applied_speed) > 1e-5) {"
    print "                        mp_property_do(\"speed\", M_PROPERTY_SET, &new_speed, mpctx);"
    print "                        applied_speed = new_speed;"
    print "                    }"
    print "                }"
    print "            }"
    print "        }"
    done = 1
    next
}
{ print }
END { if (!done) exit 1 }
' player/playloop.c > player/playloop.c.tmp && mv player/playloop.c.tmp player/playloop.c

echo "=== 6. Сборка минимального mpv-radio (ALSA-only, без видео и Lua) ==="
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

echo "=== 7. Очистка временных файлов ==="
cd /
rm -rf "$WORKDIR"

echo "=== Готово! ==="
echo "Бинарник сохранен: $OUT_BIN"
ls -lh "$OUT_BIN"
sha256sum "$OUT_BIN"
echo "Динамические зависимости:"
ldd "$OUT_BIN"
