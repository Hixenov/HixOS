# HixOS

Дистрибутив на базе Arch Linux для игр, разработки и трейдинга. Собирается через [archiso](https://wiki.archlinux.org/title/Archiso).

**Состояние: фаза 2.** Собирается live-образ с Plasma 6 на Wayland: русский язык, раскладки us, ru и am (phonetic) по Alt+Shift, терминал Ghostty с Fish, Firefox, KDE Connect. Ядра `linux` и `linux-lts`, только UEFI. Установщика пока нет, ставить HixOS ещё рано.

- План по фазам: [docs/superpowers/plans/2026-12-19-hixos.md](docs/superpowers/plans/2026-12-19-hixos.md)
- Решения: [docs/decisions.md](docs/decisions.md)
- Тесты на игровом ПК: [docs/testing-on-gaming-pc.md](docs/testing-on-gaming-pc.md)
- Проверки на железе: [docs/hardware-checklist.md](docs/hardware-checklist.md)

## Сборка

ISO собирает GitHub Actions при каждом push с изменениями не только в `*.md`. Готовый образ лежит в артефакте `iso` 3 дня:

```
gh run download <run-id> --repo Hixenov/HixOS --name iso
sha256sum -c *.iso.sha256
```

Вручную, на Arch Linux с правами root и пакетами `archiso base-devel librsvg`: `./scripts/build.sh`.

## Проверка Secure Boot

Workflow `secure-boot` загружает в QEMU цепочку shim → Limine → ядро с включённым Secure Boot и проверяет, что без `.sbat` или с чужой подписью загрузка запрещена. Запускается при изменении этих файлов и раз в неделю. Сам live-образ не подписан.

## Скриншоты последней загрузки

Ветка [ci-screenshots](https://github.com/Hixenov/HixOS/tree/ci-screenshots). Коммит, к которому они относятся, записан в `RUN.txt`.
