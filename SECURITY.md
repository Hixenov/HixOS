# Безопасность

Нашёл уязвимость? Не открывай обычный Issue. Нажми **Security → Report a vulnerability** в этом репозитории: сообщение увидит только владелец.

Напиши, что происходит, как это повторить и какая версия пакета (`pacman -Q | grep hixos`).

Уязвимости в пакетах самого Arch сообщай на [security.archlinux.org](https://security.archlinux.org).

## Проверить скачанный ISO

```
gh attestation verify hixos-*.iso --repo Hixenov/HixOS
```

Команда показывает, что файл собран в GitHub Actions этого репозитория и из какого коммита.

---

Found a vulnerability? Please use **Security → Report a vulnerability** instead of a public issue.
