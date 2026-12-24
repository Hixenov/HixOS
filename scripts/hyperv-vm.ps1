#Requires -Version 7
<#
.SYNOPSIS
Download the test ISO and create a Hyper-V machine for it.

.DESCRIPTION
The machine gets one new disk file and the ISO, no disk of this computer.
Existing machines and disk files are never changed. Without administrator
rights the script downloads and checks the ISO, then asks Windows for the
rights to create the machine.

.EXAMPLE
pwsh -File scripts/hyperv-vm.ps1 -Tag vm-test-123
pwsh -File scripts/hyperv-vm.ps1 -DownloadOnly -Tag vm-test-123
pwsh -File scripts/hyperv-vm.ps1 -Tag vm-test-456 -SwapIso
pwsh -File scripts/hyperv-vm.ps1 -Eject
#>
[CmdletBinding()]
param(
    [ValidatePattern('^vm-test-[0-9]+$')] [string] $Tag,
    # Not in C:\: a new folder there can need administrator rights
    [string] $Folder = (Join-Path $HOME 'HixOS-VM'),
    # The most it may take. It starts with 2 GB and grows, so it also fits a
    # computer with 8 GB
    [ValidateRange(3, 16)] [int] $MemoryGB = 4,
    [switch] $DownloadOnly,
    # Start the existing machine from the ISO of another release, keep its disk
    [switch] $SwapIso,
    # After the installation: take the ISO out, so the disk starts
    [switch] $Eject,
    # Set by the script itself when it asks for administrator rights
    [switch] $Elevated
)
$ErrorActionPreference = 'Stop'
$name = 'HixOS'
$disk = Join-Path $Folder 'HixOS.vhdx'
# Which release the ISO in the folder came from
$tagFile = Join-Path $Folder 'tag.txt'
$known = Get-Content -LiteralPath $tagFile -ErrorAction Ignore
if (-not $Tag) { $Tag = $known }
# A folder for each release: two ISOs of one day have the same name, and a
# running machine keeps its file open
$isoFolder = if ($Tag) { Join-Path $Folder $Tag } else { $Folder }
if ($Tag -eq $known -and -not (Test-Path -LiteralPath $isoFolder)) { $isoFolder = $Folder }

function Test-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    # Not by name: on a Russian Windows the group is called differently
    ([Security.Principal.WindowsPrincipal] $identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-VerifiedIso {
    $list = Get-ChildItem -LiteralPath $isoFolder -Filter '*.iso.sha256' -ErrorAction Ignore |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $list) { return }
    $hash, $file = (Get-Content -LiteralPath $list.FullName -TotalCount 1) -split '\s+\*?', 2
    $iso = Join-Path $isoFolder (Split-Path $file -Leaf)
    if ((Test-Path -LiteralPath $iso) -and (Get-FileHash -LiteralPath $iso -Algorithm SHA256).Hash -eq $hash) { $iso }
}
function Save-Asset([string] $Url, [long] $Size, [string] $Path) {
    # gh starts from zero after a broken connection, curl goes on
    foreach ($attempt in 1..50) {
        $have = if (Test-Path -LiteralPath $Path) { (Get-Item -LiteralPath $Path).Length } else { 0 }
        if ($have -eq $Size) { return }
        if ($have -gt $Size) { Remove-Item -LiteralPath $Path }
        if ($attempt -gt 1) {
            Write-Host ('Связь оборвалась, продолжаю с {0:N0} МБ' -f ($have / 1MB))
            Start-Sleep 3
        }
        # The token goes through stdin, so it is not in the list of processes.
        # curl does not pass it on to the storage server after the redirect
        "header = `"Authorization: Bearer $(gh auth token)`"" | curl.exe --config - --fail --location `
            --silent --show-error --connect-timeout 30 --speed-limit 1000 --speed-time 60 `
            --header 'Accept: application/octet-stream' --continue-at - --output $Path $Url
    }
    throw "Не скачалось: $(Split-Path $Path -Leaf)"
}
function Get-Iso {
    if (-not $Tag) { throw 'Укажи -Tag, например vm-test-123' }
    $free = (Get-PSDrive (Split-Path $Folder -Qualifier).TrimEnd(':')).Free
    if ($free -lt 25GB) { throw ('Нужно 25 ГБ свободного места, есть {0:N0}' -f ($free / 1GB)) }
    New-Item -ItemType Directory -Force $isoFolder | Out-Null
    Write-Host 'Скачиваю ISO, около 3 ГБ'
    # Drafts are not found by tag, only in the list
    $assets = gh api repos/Hixenov/HixOS/releases --jq '.[] | .tag_name as $t | .assets[] | [$t, .url, .size, .name] | @tsv' |
        Where-Object { $_.StartsWith("$Tag`t") }
    if ($LASTEXITCODE -or -not $assets) { throw "Выпуск $Tag не найден" }
    foreach ($asset in $assets) {
        $null, $url, $size, $file = $asset -split "`t"
        Save-Asset $url ([long] $size) (Join-Path $isoFolder (Split-Path $file -Leaf))
    }
    $parts = Get-ChildItem -LiteralPath $isoFolder -Filter '*.iso.part*' | Sort-Object Name
    if (-not $parts) { throw 'В выпуске нет частей ISO' }
    $target = $parts[0].FullName -replace '\.part\d+$'
    $out = [IO.File]::Create($target)
    try {
        foreach ($part in $parts) {
            $in = [IO.File]::OpenRead($part.FullName)
            try { $in.CopyTo($out, 4MB) } finally { $in.Dispose() }
        }
    } finally { $out.Dispose() }
    $iso = Get-VerifiedIso
    # Also after a mismatch, otherwise the next start takes the same bad parts
    $parts | Remove-Item
    if (-not $iso) { throw 'Контрольная сумма ISO не совпала, запусти ещё раз' }
    Set-Content -LiteralPath $tagFile $Tag
    Write-Host "Контрольная сумма совпала: $iso"
    $iso
}

if (-not $Eject) {
    $iso = Get-VerifiedIso
    if (-not $iso) { $iso = Get-Iso }
    if ($DownloadOnly) { return }
}
if (-not (Test-Admin)) {
    # Never ask twice, otherwise a mistake here opens windows without end
    if ($Elevated) { throw 'Windows не дала права администратора' }
    $arguments = '-NoExit', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Folder', "`"$Folder`"", '-MemoryGB', $MemoryGB, '-Elevated'
    if ($Tag) { $arguments += '-Tag', $Tag }
    if ($Eject) { $arguments += '-Eject' }
    if ($SwapIso) { $arguments += '-SwapIso' }
    Start-Process pwsh -Verb RunAs -ArgumentList $arguments
    return
}
if (-not (Get-Command New-VM -ErrorAction Ignore)) { throw 'Hyper-V выключен' }

if ($Eject) {
    Get-VMDvdDrive -VMName $name | Set-VMDvdDrive -Path $null
    Set-VMFirmware -VMName $name -FirstBootDevice (Get-VMHardDiskDrive -VMName $name)
    Write-Host 'ISO вынут, VM запустится с диска'
    return
}

if ($SwapIso) {
    $vm = Get-VM -Name $name
    if ($vm.State -eq 'Saved') {
        # The ISO cannot change under a frozen system
        Write-Host "VM $name сохранена. Всё, что было в ней открыто, пропадёт, её диск останется."
        if ((Read-Host 'Сбросить сохранённое состояние? Напиши «да»') -ne 'да') { return }
        Remove-VMSavedState -VMName $name
        $vm = Get-VM -Name $name
    }
    if ($vm.State -ne 'Off') { throw "Сначала выключи VM $name, потом запусти ещё раз" }
    $dvd = Get-VMDvdDrive -VM $vm | Select-Object -First 1
    if ($dvd) { $dvd | Set-VMDvdDrive -Path $iso } else { Add-VMDvdDrive -VM $vm -Path $iso }
    Set-VMFirmware -VM $vm -FirstBootDevice (Get-VMDvdDrive -VM $vm | Select-Object -First 1)
    Start-VM -VM $vm
    vmconnect localhost $name
    Write-Host "VM $name запущена с $iso"
    return
}

if (Get-VM -Name $name -ErrorAction Ignore) { throw "VM $name уже есть. Открой её: vmconnect localhost $name" }
if (Test-Path -LiteralPath $disk) { throw "Файл $disk уже есть, не трогаю его" }
# The file grows with its contents. hixos-install wants 40 GiB for the system.
New-VHD -Path $disk -SizeBytes 60GB -Dynamic | Out-Null
$vm = New-VM -Name $name -Generation 2 -MemoryStartupBytes 2GB -VHDPath $disk -Path $Folder -SwitchName 'Default Switch'
Set-VM -VM $vm -ProcessorCount 4 -DynamicMemory -MemoryMinimumBytes 2GB `
    -MemoryMaximumBytes ($MemoryGB * 1GB) -AutomaticCheckpointsEnabled $false -CheckpointType Disabled `
    -AutomaticStartAction Nothing -AutomaticStopAction ShutDown
$dvd = Add-VMDvdDrive -VM $vm -Path $iso -Passthru
# The ISO is not signed
Set-VMFirmware -VM $vm -EnableSecureBoot Off -FirstBootDevice $dvd
Set-VMVideo -VM $vm -ResolutionType Single -HorizontalResolution 1600 -VerticalResolution 900
Start-VM -VM $vm
vmconnect localhost $name
Write-Host "VM $name запущена"
