# Run a command as tester in the installed rig, or open its interactive SSH shell.
param(
    [string]$Name = 'RatsLinuxRig',
    [string]$Root = (Join-Path $HOME 'RatsLinuxRig'),
    [string]$Command
)
$ErrorActionPreference = 'Stop'
$nic = Get-VMNetworkAdapter -VMName $Name
$ip = $nic.IPAddresses | Where-Object { $_ -match '^\d+\.' } | Select-Object -First 1
if (!$ip) {
    $mac = $nic.MacAddress -replace '(..)(?!$)','$1-'
    $ip = Get-NetNeighbor -InterfaceAlias "vEthernet ($($nic.SwitchName))" -AddressFamily IPv4 |
        Where-Object { $_.LinkLayerAddress -eq $mac -and $_.State -in 'Reachable','Stale','Delay','Probe','Permanent' } |
        Select-Object -First 1 -ExpandProperty IPAddress
}
if (!$ip) { throw "No guest IPv4 address yet. Check the VMConnect console for $Name." }
$dir = (Get-Item -LiteralPath (Join-Path $Root $Name)).FullName
$argsSsh = @('-i', "$dir\tester_key", '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes',
    '-o','ConnectTimeout=8','-o','StrictHostKeyChecking=accept-new','-o',"HostKeyAlias=$Name",
    '-o',('UserKnownHostsFile="' + "$dir\known_hosts" + '"'), "tester@$ip")
if ($Command) { $argsSsh += $Command }
& ssh.exe @argsSsh
if ($LASTEXITCODE) { throw "Guest SSH exited with code $LASTEXITCODE." }
