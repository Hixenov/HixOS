# HixOS

Дистрибутив на базе Arch Linux для игр, разработки и трейдинга. Собирается через [archiso](https://wiki.archlinux.org/title/Archiso).

**Состояние: фаза 4.** Собирается live-образ с Plasma 6 на Wayland: русский язык, раскладки us, ru и am (phonetic) по Alt+Shift, терминал Ghostty с Fish, Firefox, ChatGPT и Claude, KDE Connect. Ядра `linux` и `linux-lts`, только UEFI. Есть установщик: шифрование диска, Btrfs, снапшоты в меню загрузки, дуалбут с Windows и Secure Boot. Рядом с Windows систему выбирают в графическом меню. Установщик сам подбирает драйвер видеокарты и ставит Steam, инструменты разработки и приложения. Всё проверено только в VM, на настоящем ПК и видеокарте NVIDIA ещё нет.

- План по фазам: [docs/superpowers/plans/2026-12-19-hixos.md](docs/superpowers/plans/2026-12-19-hixos.md)
- Установка рядом с Windows: [docs/install.md](docs/install.md)
- Решения: [docs/decisions.md](docs/decisions.md)
- Тесты на игровом ПК: [docs/testing-on-gaming-pc.md](docs/testing-on-gaming-pc.md)
- Проверки на железе: [docs/hardware-checklist.md](docs/hardware-checklist.md)

## Сборка

ISO собирает GitHub Actions при каждом push с изменениями не только в `*.md`. Готовый образ лежит в артефакте `iso` 1 день. Если место под артефакты кончилось, его там нет, но тесты всё равно идут: между заданиями ISO передаётся через кэш Actions.

```
gh run download <run-id> --repo Hixenov/HixOS --name iso
sha256sum -c *.iso.sha256
```

Вручную, на Arch Linux с правами root и пакетами `archiso base-devel git gnu-efi gradle librsvg rust`: `./scripts/build.sh`.

## VM на Windows

`scripts/hyperv-vm.ps1 -Tag <черновик>` скачивает ISO из черновика GitHub Release и создаёт машину Hyper-V с диском-файлом. С `-SwapIso` запускает уже созданную машину с нового ISO, диск не меняется. Черновик создаёт workflow `draft-release` из ISO готового прогона `build`.

## Проверка установки

Задание `install` в workflow `build` ставит HixOS в QEMU рядом с заменой Windows и на второй диск. Оно сверяет диск Windows до и после, проверяет меню выбора, программы и файрвол, загружает систему с Secure Boot, ломает её и возвращает из снапшота. Логи и снимки лежат в артефактах `install-*`.

## Проверка Secure Boot

Workflow `secure-boot` загружает в QEMU цепочку shim → Limine → ядро с включённым Secure Boot, напрямую и через меню выбора системы, и проверяет, что без `.sbat` или с чужой подписью загрузка запрещена. Запускается при изменении этих файлов и раз в неделю. Сам live-образ не подписан.

## Скриншоты последней загрузки

Ветка [ci-screenshots](https://github.com/Hixenov/HixOS/tree/ci-screenshots). Коммит, к которому они относятся, записан в `RUN.txt`.

## Чужие программы в образе

- [Cybercenter](https://github.com/masterhej/cybercenter) 1.10.0, © 2026 Aleksandr Oreskin и CYBERFRACTURE.COM, лицензия AGPL-3.0-or-later. Пакет автора без изменений, исходники этой версии: [тег v1.10.0](https://github.com/masterhej/cybercenter/tree/v1.10.0). Тексты лицензии и NOTICE лежат в системе в `/usr/share/licenses/cybercenter` и `/usr/share/doc/cybercenter`.

## Лицензия

Код HixOS: [GPL-2.0-or-later](LICENSE), обои: CC-BY-SA-4.0. У пакетов других авторов свои лицензии, они указаны в их `PKGBUILD`.
