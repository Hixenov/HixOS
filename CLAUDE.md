# HixOS — CLAUDE.md

Собственный дистрибутив на базе Arch Linux, собирается через archiso.
Со мной общайся по-русски. Код, комментарии и коммиты пиши на английском.

## Цели
- Игры (в первую очередь CS2, нативная Linux-версия), разработка (Rust, Git/GitHub, Claude Code), трейдинг (TradingView + TradingView MCP).
- Надёжность и откат важнее экзотики: времени чинить систему мало.
- Железо: AMD Ryzen (Zen 4/5) + NVIDIA RTX 50-й серии. ISO должен работать и на графике Intel/AMD, драйвер выбирается автоматически.
- Дуалбут с Windows (FACEIT и GTA Online). Secure Boot остаётся включённым.
- Локаль: ru_RU.UTF-8 + en_US.UTF-8. Раскладки us, ru, am (phonetic), переключение Alt+Shift. Часовой пояс Asia/Yerevan.

## Структура репозитория (целевая — обновляй, если меняется)
```
profile/              archiso-профиль на основе releng
  airootfs/           файлы, которые попадают в live-систему
  packages.x86_64
  pacman.conf
  profiledef.sh       здесь же file_permissions для скриптов
installer/            hixos-install, post-install, конфиг archinstall
repo/                 PKGBUILD-ы AUR-пакетов → собственный pacman-репозиторий
branding/             логотип, обои, тема загрузчика, os-release
scripts/make-dot-logo.py   логотип и обои из точек по branding/logo-dots*.txt
scripts/make-boot-menu-art.py   ладони для меню выбора системы (нужен numpy)
scripts/build.sh      сборка ISO → out/
scripts/package-sources.sh, check-versions.sh   у изменённого пакета должен быть новый номер
scripts/prepare-repo.sh    подпись и база для открытого репозитория пакетов
scripts/make-signing-key.sh  ключ подписи пакетов, запускает только владелец
scripts/check-actions.sh   действия GitHub только по хешу коммита
scripts/github-settings.sh настройки безопасности GitHub, --apply после открытия репозитория
scripts/build-packages.sh  сборка пакетов из repo/ в локальный репозиторий
scripts/guest-report.sh    проверки внутри live-системы в VM
scripts/installed-report.sh  проверки внутри установленной системы в VM
scripts/programs-report.sh   проверка TradingView и рабочего стола в VM
scripts/tests/        быстрые тесты без VM (права файлов, выбор драйвера)
scripts/vm-lib.sh     общий код тестов в VM
scripts/test-vm.sh    запуск ISO в QEMU (UEFI, OVMF)
scripts/test-install.sh    установка, дуалбут и откат в QEMU на файлах-образах
docs/install.md       установка рядом с Windows и откат
docs/desktop.md       два вида рабочего стола, живые обои
docs/updates.md       обновление системы, выпуск пакетов, утечка ключа
docs/decisions.md     журнал решений: что выбрали и почему
docs/superpowers/plans/     общий план и задачи по фазам
docs/hardware-checklist.md  проверки на реальном ПК с live-USB
```

## Команды (обновляй, когда меняются)
- Сборка: push в репозиторий → workflow `build` в GitHub Actions → артефакт `iso`. Скрипт `./scripts/build.sh` вызывает CI, вручную он работает только на Arch от root
- Ход сборки: `gh run watch <id> --exit-status`
- Скриншоты загрузки: ветка `ci-screenshots`, команды в разделе «Скриншоты из CI». Открой и посмотри сам
- Тест в VM на игровом ПК: `./scripts/test-vm.sh out/<iso>` — QEMU + OVMF; с `--smoke <dir>` без окна, сохраняет скриншоты и лог
- Проверка shim → Limine с Secure Boot: workflow `secure-boot`, скрипт `./scripts/test-secure-boot.sh <папка логов>` (только Arch, файлы-образы)
- Проверка установки: задание `install`, скрипт `./scripts/test-install.sh dualboot|second-disk <папка логов> <iso>` (только Arch, файлы-образы). Логи и снимки: `gh run download <id> -p 'install-*'`
- Выпуск пакетов: `gh workflow run publish.yml -f run_id=<зелёный прогон build>`, только после «ок», см. `docs/updates.md`
- Проверка прав, симлинков и CRLF: `./scripts/check-modes.sh`. Симлинк с ноутбука: `./scripts/git-symlink.sh <путь> <цель>`
- Проверка пакетов: `pacman -Si` для всего списка выполняет задание `lint`

## Среда сборки
- mkarchiso нужны Arch и root. Если хост не Arch, сборка идёт в контейнере `archlinux:latest` с `--privileged` или в WSL2 Arch.
- Рабочая папка сборки (work/) должна лежать на Linux-ФС, не на NTFS.
- Если нужен sudo-пароль или установка чего-то на хост, не обходи это: дай мне готовую команду, я выполню её сам.

## Где работаем
- **Ноутбук (Windows, репозиторий на exFAT)**: основное место правок. ISO здесь не собираем. Права и симлинки на диске не хранятся, они живут в индексе git: новому скрипту нужен `git update-index --chmod=+x`. После `git reset` симлинки надо добавить заново, перед push запускай `check-modes.sh`.
- **GitHub Actions**: сборка, пакеты, smoke-тест.
- **Игровой ПК**: установка, дуалбут и Secure Boot, см. `docs/testing-on-gaming-pc.md`.
- **Облачная сессия**: по желанию, правила ниже.

## Скриншоты из CI
Smoke-тест кладёт скриншоты последнего запуска в orphan-ветку `ci-screenshots`, CI перезаписывает её через force-push:
```
git fetch origin +ci-screenshots:refs/remotes/origin/ci-screenshots
git ls-tree -r --name-only origin/ci-screenshots
git show origin/ci-screenshots:RUN.txt
git show origin/ci-screenshots:<file>.png > <папка вне репозитория>/<file>.png
```
Сначала сверь SHA в `RUN.txt` со своим коммитом, иначе скриншот может быть от другого запуска. Сам в эту ветку не пушь.

## Облачная сессия
Сессия Claude Code в облаке с клоном `Hixenov/HixOS`.

**Первым делом в каждой сессии.** По умолчанию git там настроен как `Claude <noreply@anthropic.com>`:
```
git config user.name "Hixenov"
git config user.email "205503302+Hixenov@users.noreply.github.com"
```
Перед каждым push проверь авторов: `git log --format='%an <%ae>'`. Там должен быть только этот адрес.

**Ветка.** По умолчанию сессия работает в своей ветке. Push в `main` я разрешаю первым сообщением сессии. Если такого разрешения нет, работай и пушь в ветку сессии.

**Что делать:** правки, lint (`bash -n`, проверка JSON/YAML, shellcheck, если установлен), commit, push, `gh run watch`, просмотр скриншотов из CI.

**Чего не делать:** не запускать `mkarchiso` и QEMU, не собирать ISO и пакеты. Сборка, пакеты, `pacman -Si` и smoke-тест идут только в GitHub Actions. Тесты установки, дуалбута и Secure Boot идут на игровом ПК.

**Если `gh run watch` откажет** (`gh` может работать только через REST):
```
gh api repos/Hixenov/HixOS/actions/runs
gh api repos/Hixenov/HixOS/actions/runs/<id>/jobs
```

**Скриншоты.** Бери их из ветки `ci-screenshots`. Артефакты Actions отсюда не скачиваются: они лежат на `productionresultssa*.blob.core.windows.net`. `upload-artifact` остаётся для скачивания вручную.

**Доступ в сеть:** `archlinux.org`, `aur.archlinux.org`, `geo.mirror.pkgbuild.com`, `github.com`.

**Только после отдельного «ок» в чате:** GitHub Release, секреты, GPG-ключи.

## Жёсткие правила — без исключений
- Никаких разметок, mkfs, wipefs, dd, установщиков, bootctl, efibootmgr и sbctl на реальных дисках и прошивке хоста. Всё запускается только в QEMU на файлах-образах.
- Перед любыми действиями с Secure Boot, ESP или разделами на реальном ПК напомни мне сохранить ключ восстановления BitLocker и приостановить BitLocker.
- Установщик по умолчанию не трогает существующие разделы и ESP Windows. Любое форматирование — только после явного подтверждения на экране.
- Никаких паролей, токенов и ключей в репозитории.
- Пакеты, опции и параметры ядра не выдумывай. Источник истины — ArchWiki и man.
- Твики только проверенные, без «магических» настроек ради FPS.

## Как работаем
1. Большие изменения начинаются с плана. Жди моего «ок».
2. Цикл каждой фазы: коммит → push → сборка и загрузка в QEMU в CI → посмотреть скриншот → короткий отчёт (что сделано, как проверено, что дальше).
3. «Готово» говори только с доказательствами: лог сборки, скриншот, вывод команды.
4. Всё, что в VM не проверить (NVIDIA, Steam/CS2, Secure Boot на железе, TradingView MCP), записывай в `docs/hardware-checklist.md`.
5. Каждое заметное решение — одной строкой в `docs/decisions.md`.
6. Работаем в `main`, новых веток не создаём. Исключение: `ci-screenshots`, её ведёт CI.
7. Одна логическая правка — один коммит (Conventional Commits: feat:, fix:, docs:, chore:).

## Ключевые решения по системе
- База: Arch Linux + archiso. В os-release: `ID=hixos`, `ID_LIKE=arch`.
- Рабочий стол: KDE Plasma 6 на Wayland, плюс KDE Connect (телефон Samsung Galaxy). Второй вид: глобальная тема HixOS Dock (`repo/hixos-dock`), по умолчанию остаётся HixOS.
- ФС и откат: Btrfs + snapper + snap-pac, загрузка в снапшоты из меню. Запасное ядро — linux-lts.
- Загрузчик: Limine через shim + MOK, ключи прошивки не меняем. Файлы в `EFI/hixos/` на ESP Windows, ядра и `limine.conf` на FAT32 4 ГиБ. Рядом с Windows перед ним графическое меню rEFInd (`repo/refind-hixos`), отдельной записью в прошивке. Запасной вариант `sbctl` только после отдельного «ок». Подробности в плане и `docs/decisions.md`.
- Шифрование: раздел системы в LUKS2, по умолчанию включено. Пароль диска и ключ восстановления, без TPM.
- NVIDIA: только open kernel modules (для RTX 50 обязательны). Актуальные пакеты и параметры — по ArchWiki.
- Игры: Steam (multilib), gamemode, MangoHud, gamescope, ProtonUp-Qt. CS2 запускается нативно, не через Proton.
- Разработка: base-devel, rustup, git, github-cli, Docker, Node.js, Claude Code (официальный установщик).
- Помощники (`repo/hixos-ai`): ChatGPT и Claude в окнах Chromium, `claude` ставит Claude Code при первом запуске. Браузер по умолчанию Firefox.
- Приложения: Telegram, Spotify, TradingView (из AUR через свой репозиторий), Flatpak + Flathub, PipeWire.

## TradingView + MCP
- Официальный Claude Desktop на Linux поддерживает только Ubuntu/Debian. Поэтому на HixOS TradingView MCP подключается к Claude Code (CLI).
- В системе должны быть nodejs, npm, git и TradingView Desktop.
- Два ярлыка: обычный «TradingView» и «TradingView (Claude)». Второй запускается с `--remote-debugging-port=9222`. Порт слушает только 127.0.0.1 и в файрволе наружу не открывается. В автозапуск отладочный режим не ставить.
- Сам MCP-сервер (tradesdontlie/tradingview-mcp или используемый форк) ставлю я в `~/tradingview-mcp`. Регистрация:
  `claude mcp add --scope user tradingview -- node ~/tradingview-mcp/src/server.js`
  Проверка: попросить Claude вызвать `tv_health_check`.
- Через MCP — только графики, индикаторы, Pine Script и скриншоты. Торговую панель, брокера и ордера не трогать.
- Проверка MCP — пункт в `docs/hardware-checklist.md` (в VM без подписки и входа не проверяется).
