# Тесты на игровом ПК

VM работает в WSL2 и использует только временные файлы. Диски Windows она не трогает.

1. **До входа в BIOS** выполни раздел 0 из [hardware-checklist.md](hardware-checklist.md): сохрани ключ BitLocker и приостанови защиту.
2. Включи SVM (AMD-V) в BIOS, если он выключен. Secure Boot и TPM не трогай.
3. В PowerShell от администратора поставь Arch и перезагрузи ПК:
   ```
   wsl --install archlinux
   ```
4. В Arch, от root:
   ```
   pacman -Syu --needed qemu-desktop edk2-ovmf swtpm socat git github-cli gptfdisk mtools dosfstools ntfsprogs
   ls -l /dev/kvm
   ```
   Если `/dev/kvm` нет, VM будет работать очень медленно: проверь SVM.
5. Клонируй репозиторий в домашнюю папку WSL, не в `/mnt/c`. Нужно около 60 ГБ свободного места.
   ```
   gh auth login
   cd ~ && gh repo clone Hixenov/HixOS && cd HixOS
   ```
6. Скачай ISO из последнего успешного запуска и загрузи его:
   ```
   gh run list --workflow build --status success -L 1
   gh run download <run-id> --name iso --dir out
   (cd out && sha256sum -c *.iso.sha256)
   ./scripts/test-vm.sh out/*.iso
   ```
   Без окна, со скриншотами: `./scripts/test-vm.sh --smoke smoke out/*.iso`.
7. Запусти FACEIT в Windows и проверь, что он работает с установленной WSL2.

Пришли: скриншот VM, вывод `ls -l /dev/kvm` и `Get-Disk`.
