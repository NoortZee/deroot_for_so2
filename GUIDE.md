# deroot_wayfroid — снятие рута и починка проверок в Waydroid

Готовый набор для случая: **Android-игра (например Standoff 2) отказывается запускаться**
на Waydroid — пишет «обнаружен root» или зависает на проверке целостности.

Проверено на: CachyOS, Waydroid 1.6.3, образ LineageOS 20 GApps (Android 13, x86_64),
AMD GPU, Standoff 2 1.1.0 (versionCode 203982).

## Что внутри

| Файл | Назначение |
|---|---|
| `waydroid-deroot.sh` | весь инструмент, 5 команд, все изменения обратимы |
| `GUIDE.md` | этот файл |

Все бэкапы складываются в `/var/lib/waydroid/deroot-backup/`.

## Требования

- Waydroid установлен и хоть раз запускался (`/var/lib/waydroid` существует)
- root на хосте (скрипт всегда через `sudo`)
- из утилит: `curl`, `unzip`, `tar`, `debugfs` (пакет `e2fsprogs`) — на CachyOS/Arch уже есть

## Быстрый старт

```bash
cd ~/deroot_wayfroid

sudo bash waydroid-deroot.sh check      # 1. посмотреть текущее состояние
sudo bash waydroid-deroot.sh cleanup    # 2. вынести Magisk/Kitsune в бэкап
sudo bash waydroid-deroot.sh props      # 3. release-keys + Pixel 5 вместо userdebug/test-keys
sudo bash waydroid-deroot.sh houdini    # 4. движок ARM-трансляции libhoudini (см. ниже)

sudo waydroid container restart         # 5. применить
waydroid show-full-ui                   # 6. запустить UI (от своего пользователя, без sudo)
```

Шаг 4 нужен не всегда: если после шага 3 игра запускается — `houdini` не требуется.
Если игра встаёт на 89 % «Checking application integrity» — нужен именно он.

## Команды по отдельности

### `check` — диагностика (ничего не меняет)
Показывает: есть ли `su`, процессы и пути Magisk, текущие пропсы, установленный движок
трансляции, режим SELinux, список бэкапов.

Ожидаемое «здоровое» состояние:
```
su: не найден
magisk-путей нет
процессов magisk нет
ro.build.tags                    release-keys
ro.build.type                    user
ro.debuggable                    0
ro.build.fingerprint             google/redfin/redfin:13/...:user/release-keys
ro.product.model                 Pixel 5
ro.boot.verifiedbootstate        green
ro.dalvik.vm.native.bridge       libhoudini.so
файл в оверлее: libhoudini.so
```

### `cleanup` — убрать рут
Выносит (не удаляет) в `/var/lib/waydroid/deroot-backup/<дата>/`:

- `etc/init/magisk/` — сам Magisk/Kitsune Mask в оверлее
- `etc/resetprop`, `etc/resetprop.sh`, `etc/init/resetprop.rc` — хук, который подменял пропсы
- `etc/init/hw/init.zygote*.rc` — подменённые zygote-конфиги (в них был `u:r:magisk:s0`)
- `/data/adb/magisk`, `/data/adb/modules` — данные Magisk

Сам по себе `/data/adb` не трогается: это штатный каталог Android, а не рут.

### `props` — пропсы без следов debug-сборки
Waydroid отдаёт себя как `userdebug`/`test-keys` — для античита это «рут». Команда делает
идентичность непротиворечивой: `release-keys`, `user`, `ro.debuggable=0`,
`ro.secure=1`, `verifiedbootstate=green`, `flash.locked=1` и полный набор
`fingerprint`/`description`/`incremental` от реальной сборки (Pixel 5, Android 13).

Правит **три** места, чтобы не зависеть от того, кто победит:

1. `/var/lib/waydroid/waydroid_base.prop` — шаблон, из него генерируется `waydroid.prop`
2. `/var/lib/waydroid/waydroid.prop` — применяется к текущей загрузке
3. `/var/lib/waydroid/overlay/system/build.prop` — копия `build.prop` образа с перезаписанными
   ключами (детерминированный путь, переживает обновления образа)

Команда идемпотентна: можно запускать повторно, дубликатов не будет.

### `houdini` — движок ARM-трансляции
В образах Waydroid стоит `libndk 0.2.3` (2019 год). Часть ARM64-игр на нём зависает без ошибок:
процесс живой, картинка застыла, в логе ошибок нет. Симптом — вечное «Checking application integrity».

Команда ставит Intel **houdini 14.0.0** (x86-транслятор):

1. бэкапит весь оверлей в `deroot-backup/overlay-<дата>.tar.gz`
2. скачивает пакет с GitHub и сверяет md5
3. останавливает сессию, снимает файлы libndk, ставит houdini (`bin/houdini*`, `lib*/libhoudini.so`, `etc/init/houdini.rc`)
4. переключает `ro.dalvik.vm.native.bridge` на `libhoudini.so`
5. перезапускает контейнер

### `revert` — откат
Возвращает `waydroid_base.prop`, `waydroid.prop` и `overlay/system/build.prop` из последних бэкапов.
Оверлей (то есть движок трансляции) откатывается вручную — команда печатает готовую строку `tar`.

## Типовые проблемы

| Симптом | Что делать |
|---|---|
| Диалог «We detected active root access» | `cleanup`, затем `props`, затем `container restart` |
| Висит на 89 % «Checking application integrity» | `houdini` + `container restart` |
| Чёрный экран вместо игры после неудачного запуска | `adb shell am force-stop <пакет>`, если не помогает — `sudo waydroid container restart` |
| В логе `ProcessRecord ... refused to die` | зависший процесс не убивается без root: только `container restart` |
| `su` снова находится после перезагрузки | вернулся Magisk (например, OTA-сервис): повторить `cleanup` |
| Пропсы откатились на `test-keys` | Waydroid перегенерировал `waydroid_base.prop`: повторить `props` |

Полезное для диагностики:
```bash
adb connect 192.168.240.112:5555
adb shell getprop ro.build.tags           # ожидаем release-keys
adb shell command -v su                   # ожидаем пусто
adb logcat -d | grep -iE "houdini|ndk_translation" | tail -5
```

## После обновлений

- **Waydroid обновился** (`waydroid upgrade` / `waydroid init`): перегенерируется
  `waydroid_base.prop` — снова выполнить `props`. Файлы оверлея (build.prop, houdini) переживают обновление.
- **Обновился образ системы**: overlay остаётся, но проверь `getprop ro.build.tags`;
  при сбросе — `props`.
- **Обновилась игра**: проверки могут вернуться. Сначала `check`, дальше по таблице выше.

## Чего скрипт не делает и не может

- `getenforce` в Waydroid всегда `Disabled` — SELinux в контейнере не включить.
- `/system` примонтирован как overlayfs, ядро — хостовое десктопное; изнутри это видно и не маскируется.
- Play Integrity настоящим устройством не притвориться: без фреймворка с хуками в GMS токен не подделать.
- Не ставит и не удаляет Magisk — только выносит его остатки в бэкап.

## Риски

Скрытие рута от античита — обход технических ограничений игры и нарушение её правил:
возможна блокировка аккаунта. Решение принимай с этим в голове.