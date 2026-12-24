# HixOS

Дистрибутив на базе Arch Linux для игр, разработки и трейдинга. Собирается через [archiso](https://wiki.archlinux.org/title/Archiso).

**Состояние: фаза 3.** Собирается live-образ с Plasma 6 на Wayland: русский язык, раскладки us, ru и am (phonetic) по Alt+Shift, терминал Ghostty с Fish, Firefox, KDE Connect. Ядра `linux` и `linux-lts`, только UEFI. Есть установщик: Btrfs, снапшоты в меню загрузки, дуалбут с Windows и Secure Boot. Он проверен только в VM, на настоящем ПК ещё нет. Драйвера NVIDIA и игр пока нет, они в фазе 4.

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

Вручную, на Arch Linux с правами root и пакетами `archiso base-devel librsvg`: `./scripts/build.sh`.

## Проверка установки

Задание `install` в workflow `build` ставит HixOS в QEMU рядом с заменой Windows и на второй диск. Оно сверяет диск Windows до и после, загружает систему с Secure Boot, ломает её и возвращает из снапшота. Логи и снимки лежат в артефактах `install-*`.

## Проверка Secure Boot

Workflow `secure-boot` загружает в QEMU цепочку shim → Limine → ядро с включённым Secure Boot и проверяет, что без `.sbat` или с чужой подписью загрузка запрещена. Запускается при изменении этих файлов и раз в неделю. Сам live-образ не подписан.

## Скриншоты последней загрузки

Ветка [ci-screenshots](https://github.com/Hixenov/HixOS/tree/ci-screenshots). Коммит, к которому они относятся, записан в `RUN.txt`.

## Чужие программы в образе

- [Cybercenter](https://github.com/masterhej/cybercenter) 1.10.0, © 2026 Aleksandr Oreskin и CYBERFRACTURE.COM, лицензия AGPL-3.0-or-later. Пакет автора без изменений, исходники этой версии: [тег v1.10.0](https://github.com/masterhej/cybercenter/tree/v1.10.0). Тексты лицензии и NOTICE лежат в системе в `/usr/share/licenses/cybercenter` и `/usr/share/doc/cybercenter`.
