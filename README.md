# mpv-radio

Минималистичная сборка **mpv 0.36.0** со статически вшитым аудиоядром **FFmpeg 6.1.6** для круглосуточного (24/7) воспроизведения интернет-радио на headless-серверах и одноплатных ПК с прямым выводом в ALSA.

## Особенности сборки

- **Только аудио (ALSA-only):** полностью вырезаны видеовыходы (`X11`, `Wayland`, `OpenGL`, `Vulkan`, `DRM`), скриптовые движки (`Lua`, `JavaScript`) и лишние звуковые серверы (`PulseAudio`, `PipeWire`, `JACK`, `OSS`).
- **Статический аудио-FFmpeg:** в бинарник вшиты только сетевые протоколы (`http`, `https`, `tcp`, `tls`, `hls`), контейнеры (`mp3`, `aac`, `ogg`, `flac`, `wav`, `mpegts`, `hls`) и аудиодекодеры (`mp3`, `aac`, `vorbis`, `opus`, `flac`, `pcm_*`) с фильтром `aresample` для плавной компенсации рассинхронизации часов (clock drift) при прямом выводе в `alsa/hw:`.
- **Независимость от обновлений системы:** бинарник не зависит от системного пакета `ffmpeg` (`libavcodec.so.*`) и не ломается при мажорных обновлениях дистрибутива.
- **Минимальный расход ресурсов:** ~4.6 МБ на диске, ~27–33 МБ RAM (`RSS`) при активном стриминге с 15-секундным буфером упреждения.

## Системные зависимости (Runtime)

Для запуска готового бинарника требуются только базовые системные библиотеки (`glibc`, `alsa-lib`, `libass`, `openssl`, `zlib`):

- **Void Linux:**
  ```sh
  sudo xbps-install -S alsa-lib libass openssl zlib
  sudo xbps-pkgdb -m manual libass
  ```
- **Debian 12 / Ubuntu 22.04+:**
  ```sh
  sudo apt install -y libasound2 libass9 libssl3 zlib1g
  ```
  *(В Debian 13+ пакет звука называется `libasound2t64`).*

## Сборка из исходников

Скрипт `build.sh` автоматически определяет Void Linux или Debian/Ubuntu, устанавливает необходимые `-devel` пакеты, компилирует минимальный статический `FFmpeg` и собирает `mpv-radio`:

```sh
chmod +x build.sh
./build.sh
```

По завершении рядом со скриптом появится готовый бинарник `./mpv-radio` (установить в систему можно через `OUT_BIN=/usr/local/bin/mpv-radio ./build.sh`).

## Запуск как фоновый демон (`runit`)

Пример файла `/etc/sv/mpv-radio/run` для Void Linux с управлением через UNIX-сокет `/tmp/radio-mpv.sock`:

```sh
#!/bin/sh
exec 2>&1
exec /usr/local/bin/mpv-radio \
  --config=no \
  --no-video \
  --vo=null \
  --no-osd-bar \
  --ao=alsa \
  --audio-device="alsa/hw:CARD=AUDIO,DEV=0" \
  --audio-buffer=0.5 \
  --cache=yes \
  --demuxer-max-bytes=4M \
  --demuxer-max-back-bytes=0 \
  --demuxer-readahead-secs=15 \
  --network-timeout=10 \
  --idle=yes \
  --input-ipc-server=/tmp/radio-mpv.sock
```


## Веб-интерфейс управления

Для удобного управления станциями, просмотра метаданных (`icy-title`), параметров потока (кодек, частота дискретизации, заполнение буфера) и перемотки кэша через браузер рекомендуется использовать легковесный веб-интерфейс **[radio-web-go](https://github.com/testandroid-mpv-lite/radio-web-go)**, который работает напрямую через этот же сокет `/tmp/radio-mpv.sock` и не требует внешних зависимостей.


### Быстрое управление из консоли (`socat`)

Для проверки или управления из скриптов можно отправлять JSON-команды напрямую в IPC-сокет:

- **Запустить поток:**
  ```sh
  echo '{"command": ["loadfile", "https://example.com"]}' | socat - /tmp/radio-mpv.sock
  ```
- **Остановить воспроизведение:**
  ```sh
  echo '{"command": ["stop"]}' | socat - /tmp/radio-mpv.sock
  ```
- **Узнать название текущего трека:**
  ```sh
  echo '{"command": ["get_property", "media-title"]}' | socat - /tmp/radio-mpv.sock
  ```

## Лицензия

Исходный код `mpv` и `FFmpeg` распространяется под лицензией **GPLv2+**.

## Ветка `dll-sync`: встроенный DLL-регулятор дрейфа клока
В данной ветке в ядро `mpv-radio` (`player/playloop.c`) встроен пропорциональный контроллер уровня буфера (Delay-Locked Loop) с экспоненциальным сглаживанием (EMA):
* Каждые `0.5` секунды измеряет заполнение входного кэша (`demuxer-cache-duration`).
* При снижении буфера ниже целевого порога (`5.0` сек) плавно корректирует коэффициент передискретизации через статический фильтр `aresample` (`--audio-pitch-correction=no`), удерживая запас на уровне 5 секунд 24/7 без односекундных пауз при дрейфе кварца ЦАП.
* Если сервер радиостанции отдаёт большой стартовый буфер (> `5.0` сек), воспроизведение идёт в чистом bit-perfect режиме (`speed = 1.00000`) до достижения целевой полки.
