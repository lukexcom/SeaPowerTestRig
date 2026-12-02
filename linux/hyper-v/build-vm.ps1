# Build the Ubuntu Desktop guest from the verified Canonical installation DVD.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Iso,
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_-]{0,62}$')][string]$Name = 'RatsLinuxRig',
    [string]$Root = (Join-Path $HOME 'RatsLinuxRig'),
    [string]$WslDistro = 'Ubuntu',
    [string]$Gpu,
    [ValidateRange(2,64)][int]$Cores = 6,
    [ValidateRange(8,128)][int]$MemoryGiB = 16,
    [ValidateRange(64,1024)][int]$DiskGiB = 100,
    [switch]$CheckOnly
)
$ErrorActionPreference = 'Stop'
$isoPath = (Get-Item -LiteralPath $Iso).FullName
if ((Get-FileHash -LiteralPath $isoPath).Hash -ne '601e30fbf5d97759367c632e2c33630665039b7e2158fd068403da3ccf1bda1f') {
    throw 'Expected the Canonical Ubuntu 26.04.1 Desktop amd64 ISO. Check the release SHA256SUMS.'
}
$null = Get-VMSwitch -Name 'Default Switch'
$query = Get-Command Get-VMHostPartitionableGpu,Get-VMPartitionableGpu -ErrorAction SilentlyContinue | Select-Object -First 1
if (!$query) { throw 'Hyper-V GPU partition discovery is unavailable.' }
$cards = @(& $query)
$canSelect = (Get-Command Add-VMGpuPartitionAdapter).Parameters.ContainsKey('InstancePath')
if (!$canSelect -and $cards.Count -gt 1) { throw 'This host cannot select among multiple partitionable GPUs.' }
$drivers = Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'"
$matchesGpu = @(foreach ($card in $cards) {
    $id = (($card.Name -replace '^\\\\\?\\','') -split '#',4)[0..2] -join '\'
    foreach ($d in $drivers | Where-Object { $_.DeviceID -eq $id -and $_.DeviceName -like "*$Gpu*" }) {
        if ($id -match 'VEN_(10DE|1002)') {
            [pscustomobject]@{ Card=$card; Driver=$d; Vendor=$(if ($Matches[1] -eq '10DE') {'NVIDIA'} else {'AMD'}) }
        }
    }
})
if ($matchesGpu.Count -ne 1) { throw 'Select one partitionable NVIDIA or AMD display adapter with -Gpu.' }
$selected = $matchesGpu[0]
$infKey = "HKLM:\DRIVERS\DriverDatabase\DriverInfFiles\$($selected.Driver.InfName)"
$folder = (Get-ItemProperty -LiteralPath $infKey -Name Active).Active
if (!$folder -or $folder -ne [IO.Path]::GetFileName($folder)) { throw 'Invalid active DriverStore package name.' }
& wsl.exe -d $WslDistro --exec xorriso -version | Out-Null
if ($LASTEXITCODE) { throw "Install xorriso in the $WslDistro WSL distro." }
$umd = if ($selected.Vendor -eq 'NVIDIA') {'libnvwgf2umx.so'} else {'amdxc64.so'}
foreach ($file in "/usr/lib/wsl/drivers/$folder/$umd",'/usr/lib/wsl/lib/libdxcore.so','/usr/lib/wsl/lib/libd3d12.so','/usr/lib/wsl/lib/libd3d12core.so') {
    & wsl.exe -d $WslDistro --exec test -r $file
    if ($LASTEXITCODE) { throw "Missing host graphics library $file. Check the selected Windows driver and WSL version." }
}
"Verified ISO and selected $($selected.Driver.DeviceName), driver $($selected.Driver.DriverVersion), $folder"
if ($CheckOnly) { return }
$Root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root)
$dir = Join-Path $Root $Name
if ((Get-VM | Where-Object Name -eq $Name) -or (Test-Path -LiteralPath $dir)) {
    throw "VM or build directory already exists: $Name, $dir"
}
[IO.Directory]::CreateDirectory($Root) | Out-Null
$null = New-Item -ItemType Directory -Path $dir
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
$bytes = New-Object byte[] 24
try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
$password = [Convert]::ToBase64String($bytes)
$credential = [pscredential]::new('tester',(ConvertTo-SecureString $password -AsPlainText -Force))
$credential | Export-Clixml -LiteralPath (Join-Path $dir 'tester.xml')
$scriptPath = (& wsl.exe -d $WslDistro --exec wslpath -u "$PSScriptRoot\prepare-media.sh").Trim()
if ($LASTEXITCODE) { throw 'Could not translate media builder path for WSL.' }
$password | & wsl.exe -d $WslDistro --exec bash $scriptPath $isoPath $dir $folder $selected.Vendor
$password = $null
if ($LASTEXITCODE) { throw "Media preparation failed. Inspect $dir before retrying." }
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
& icacls.exe "$dir\tester_key" /inheritance:r /grant:r "*${sid}:(F)" | Out-Null
if ($LASTEXITCODE) { throw 'Could not restrict the SSH private key to the build user.' }
$vm = New-VM -Name $Name -Generation 2 -MemoryStartupBytes ($MemoryGiB * 1GB) -Path $Root -NewVHDPath "$dir\system.vhdx" -NewVHDSizeBytes ($DiskGiB * 1GB) -SwitchName 'Default Switch'
Set-VM -VM $vm -ProcessorCount $Cores -StaticMemory -AutomaticCheckpointsEnabled $false -CheckpointType Disabled -AutomaticStartAction Nothing -AutomaticStopAction ShutDown -GuestControlledCacheTypes $true -LowMemoryMappedIoSpace 1GB -HighMemoryMappedIoSpace 32GB
$dvd = Add-VMDvdDrive -VM $vm -Path "$dir\installer.iso" -Passthru
$disk = Get-VMHardDiskDrive -VM $vm
# The empty disk falls through to the DVD. After install, EFI boots the disk.
Set-VMFirmware -VM $vm -EnableSecureBoot Off -BootOrder $disk,$dvd
Set-VMVideo -VM $vm -ResolutionType Single -HorizontalResolution 1920 -VerticalResolution 1080
$gpuArgs = @{VMName=$Name}
if ($canSelect) { $gpuArgs.InstancePath = $selected.Card.Name }
Add-VMGpuPartitionAdapter @gpuArgs
$limits = @{}
foreach ($resource in 'VRAM','Compute','Decode','Encode') {
    $limit = [uint64]([Math]::Min([double]$selected.Card."MaxPartition$resource",1000000000) * 0.25)
    $limits["MaxPartition$resource"] = $limit
    $limits["OptimalPartition$resource"] = $limit
    $limits["MinPartition$resource"] = [uint64]($limit * 0.8)
}
Set-VMGpuPartitionAdapter -VMName $Name @limits
& "$PSScriptRoot\..\..\windows\network-rules.ps1" -Name $Name -AllowHostSsh | Out-Null
Start-VM -VM $vm
"Ubuntu installation started. Open vmconnect.exe localhost $Name to watch. See docs/linux-vm.md for readiness checks."
