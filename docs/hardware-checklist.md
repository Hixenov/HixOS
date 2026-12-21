# Проверки на реальном ПК

Всё, что нельзя проверить в VM. Пункты дополняются по мере работы.

## 0. До любых изменений

В PowerShell от администратора, до входа в BIOS:

- [ ] `manage-bde -protectors -get C:`: ключ восстановления BitLocker сохранён вне этого ПК
- [ ] `Suspend-BitLocker -MountPoint C: -RebootCount 0`
- [ ] `manage-bde -status C:` показывает, что защита отключена
- [ ] Fast Startup выключен (обновления Windows могут включить его обратно)
- [ ] Записан вывод `Get-Disk`: сколько дисков и на каком Windows

## 1. Загрузка

- [ ] shim → Limine → ядро с включённым Secure Boot. Главный риск: на железе эту связку никто не подтвердил
- [ ] MOK добавляется через синий экран MokManager после `sudo hixos-secureboot enroll` (в VM ключ кладётся в `MokList` сразу)
- [ ] Установка по [install.md](install.md): разделы видны, на ESP Windows хватает места, копия ESP сохранена
- [ ] В BIOS запись HixOS первая и остаётся после перезагрузки и после запуска Windows
- [ ] В db прошивки есть Microsoft UEFI CA 2011 или 2023
- [ ] Пункт Windows в меню запускает Windows, ключ BitLocker не запрашивается
- [ ] Windows запускается из boot-меню BIOS
- [ ] После всех изменений Windows запущена напрямую, затем выполнено `Resume-BitLocker -MountPoint C:`

## 2. FACEIT

- [ ] Работает с установленной WSL2
- [ ] Работает при запуске Windows через пункт меню Limine
- [ ] Работает при запуске Windows из boot-меню BIOS

## 3. Система

- [ ] Раскладки us, ru, am (phonetic) переключаются по Alt+Shift, армянские буквы видны
- [ ] Live-образ на RTX 50 с открытым драйвером nouveau: есть ли изображение, нужен ли `nomodeset`
- [ ] NVIDIA RTX 50: Plasma на Wayland, частота монитора, сон и пробуждение
- [ ] Ctrl+Alt+C в Ghostty запускает настоящий Claude Code (в VM его заменяет заглушка)
- [ ] Steam и CS2 (нативная версия)
- [ ] Звук, сеть, Bluetooth, KDE Connect
- [ ] Загрузка в снапшот и восстановление, загрузка `linux-lts`
- [ ] Сколько места в `/boot` занимают ядра и снапшоты после месяца обновлений
- [ ] TradingView MCP: `tv_health_check`, порт 9222 слушает только 127.0.0.1
