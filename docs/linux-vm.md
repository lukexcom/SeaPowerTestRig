# Ubuntu Desktop test rig on Windows Hyper-V

The builder creates a separate Generation 2 Ubuntu 26.04.1 Desktop VM named `RatsLinuxRig`. Windows keeps its graphics card and Hyper-V gives the guest a partition. VMConnect provides the screen, keyboard and mouse. Steam and a local copy of GE-Proton install before the tester signs in to Steam.

GPU-P on Windows client editions is experimental. Microsoft's supported configurations use server hardware and specific drivers. The guest uses a Linux DirectX kernel module and Linux graphics libraries from the selected Windows GPU driver package. [Microsoft GPU support guidance](https://learn.microsoft.com/en-us/troubleshoot/windows-server/virtualization/troubleshoot-hyper-v-gpu-assignment-partitioning-passthrough-issues)

## Before you start

| Requirement | Details |
|---|---|
| Windows host | Windows 10 or 11 Pro x64 with Hyper-V, its PowerShell module, VMConnect and the Default Switch. Run as a Hyper-V administrator. |
| GPU | A partitionable NVIDIA or AMD card. The current Windows driver must include its Linux D3D12 user-mode library. A second GPU is optional. Older Hyper-V modules can use a single partitionable adapter. |
| Capacity | Defaults are 6 virtual CPUs, 16 GiB of static RAM and a dynamically growing 100 GiB VHDX. Allow space for the disk, a roughly 7 GiB installation DVD and any offline backups. |
| Installation media | Download Ubuntu **26.04.1 Desktop amd64**. The builder compares its SHA-256 with Canonical's release digest. [Ubuntu release media](https://releases.ubuntu.com/26.04.1/) |
| Host tools | An Ubuntu WSL2 distro, Windows OpenSSH Client and internet access. The build uses WSL for ISO authoring and Microsoft's matching D3D12 libraries. The installed guest boots independently of WSL. |
| Game | A Steam account with access to Sea Power and the desired Workshop items. |

On a fresh Windows Pro host, an administrator can enable Hyper-V with `Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All` and install the host tools distro with `wsl --install -d Ubuntu`. Restart if prompted and launch Ubuntu once to finish creating its user. Check `wsl -l -v` for version 2. [Install Hyper-V](https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/get-started/install-hyper-v?pivots=windows) · [Install WSL](https://learn.microsoft.com/en-us/windows/wsl/install)

## Build

1. Install the media tools once in the host's Ubuntu WSL distro.

   ~~~powershell
   wsl -d Ubuntu -u root -- apt-get update
   wsl -d Ubuntu -u root -- apt-get install -y xorriso openssl openssh-client
   ~~~

2. From the repository root in Windows PowerShell, check the ISO and GPU, then create the rig.

   ~~~powershell
   $iso = "$HOME\Downloads\ubuntu-26.04.1-desktop-amd64.iso"
   .\linux\hyper-v\build-vm.ps1 -Iso $iso -CheckOnly
   .\linux\hyper-v\build-vm.ps1 -Iso $iso
   ~~~

   Use `-Gpu 'NVIDIA'` or `-Gpu 'Radeon'` on hosts whose Hyper-V module supports adapter selection. `-Name`, `-Root`, `-WslDistro`, `-Cores`, `-MemoryGiB` and `-DiskGiB` override the defaults. The build directory defaults to `~\RatsLinuxRig\RatsLinuxRig`. Choose a new name for a second build.

3. Open the Basic Session console with `vmconnect.exe localhost RatsLinuxRig`. Ubuntu installs automatically, then a first-boot service installs Steam, Proton, the Keel prerequisites and the GPU driver. During this step a Linux sign-in screen can appear. Wait for the VM to reboot and open Steam automatically. Once the installed guest accepts SSH, the host can read the setup log.

   ~~~powershell
   .\linux\hyper-v\guest.ps1 -Command 'journalctl -u rats-firstboot -n 30 --no-pager'
   ~~~

4. The desktop signs in as **tester**. In a terminal on that desktop run `/opt/rats/verify.sh`. A pass requires the selected physical GPU in the Vulkan output and a visible rotating cube. Repeat after shutting down Ubuntu and starting the VM again.

5. Sign in to Steam, install Sea Power and subscribe to Keel and the other Workshop items. Let the downloads finish. Launch Sea Power from Steam, enable Keel in the game's Mods menu, quit and launch again from Steam. **Ctrl+Shift+K** opens Keel's report. The rig preselects GE-Proton for Sea Power and installs the pinned BepInEx loader and the downloaded Keel starter at game launch. [Keel Workshop item](https://steamcommunity.com/sharedfiles/filedetails/?id=3835527459) · [Mission test checklist](testing.md)

## Day to day

| Task | Command or procedure |
|---|---|
| Open the desktop | `vmconnect.exe localhost RatsLinuxRig` |
| Enter text from Windows | Choose **Clipboard > Type Clipboard Text** in VMConnect Basic Session. |
| Start or shut down | `Start-VM RatsLinuxRig` on the host. Use Ubuntu's power menu to shut down cleanly. |
| Open a guest shell | `.\linux\hyper-v\guest.ps1` from the host. SSH uses the per-build key and known-hosts file. |
| Inspect mods | Run `rats-rig status` in the guest. The last launch is logged in `~/.local/share/rats/keel-install.log`. The Proton profile supplies the DLL override directly, so the Steam launch-option check can show unset. |
| Recover the Ubuntu password | From the build directory, use `(Import-Clixml .\tester.xml).GetNetworkCredential().Password` privately as the Windows user who built the rig. |
| Change the Ubuntu password | From the repository root on the Windows host, run `.\linux\hyper-v\change-guest-password.ps1`. Use the new password at the Ubuntu lock screen. |
| Make a clean copy | Shut down Ubuntu, verify `Get-VM RatsLinuxRig` reports `Off`, then copy `system.vhdx` to a backup directory. To restore, shut down, move the current disk aside and copy the backup to the original disk path. |
| Retire the rig | Shut down Ubuntu, remove its registration with `Remove-VM -Name RatsLinuxRig`, then remove its build directory when you no longer need the disk or keys. |

The Default Switch supplies NAT. The builder applies the rig's private-network restrictions and permits management SSH from the host gateway. The build disables Secure Boot **in this VM** to load the out-of-tree Linux module. Keep the DVD and disk local. The DVD contains host-specific driver files, a public SSH key and a password hash. The private key and Windows-encrypted credential stay in the host build directory.

Run the password script with the VM running, as the Windows user who built the rig. Enter the new password twice at the masked prompts. The script verifies the new password through Ubuntu before replacing `tester.xml`. For a custom rig, supply `-Name` and `-Root`.

If you previously changed the password inside Ubuntu with `passwd`, add `-CurrentPassword (Read-Host 'Current Ubuntu password' -AsSecureString)` so the script can authenticate with that password.

If the change is interrupted and `tester.xml.pending` exists, run `.\linux\hyper-v\change-guest-password.ps1 -Resume` with the same rig settings. It uses the encrypted password you already entered. When saving a clean disk after a password change, back up its matching `tester.xml` too. Restore them together.

## What has been tested

On December 2, 2026, the Ubuntu 26.04.1 guest on Windows 10 Pro build 19045 shared a GeForce RTX 3090 with Windows driver 32.0.15.9579. The Steam sign-in screen appeared in Basic Session. Mesa reported accelerated OpenGL 4.6 inside the local Steam Linux Runtime. A 64-bit Windows program created a Direct3D 11 hardware device at feature level 11_0 through the Sea Power Proton profile. The VMConnect console displayed a Vulkan cube on the RTX 3090 before and after a full guest shutdown and start.

Sea Power startup, mission performance and Keel's in-game report still need a signed-in game test. Windows 11 hosts and AMD GPUs also need hardware validation. Record those results using the [test checklist](testing.md).

A second install from an empty VHDX reached the Steam sign-in screen unattended and passed the GPU check. A stand-in game executable and Workshop file verified that the Proton launch hook extracted BepInEx and copied the starter into the game's plugins directory. The final unprivileged Steam installer was also exercised with an empty user home.

## Troubleshooting

| Symptom | What to check |
|---|---|
| No GPU matches | Check `Get-VMHostPartitionableGpu` or `Get-VMPartitionableGpu` and the installed Windows display driver. |
| Driver has no Linux library | Check the active Windows driver package for `libnvwgf2umx.so` (NVIDIA) or `amdxc64.so` (AMD). Update the host driver and regenerate the media. |
| First boot fails | Read `journalctl -u rats-firstboot --no-pager`. After correcting the error, run `sudo systemctl restart rats-firstboot` in the guest. The VM and build files are kept for inspection. |
| Hardware disappears after an update | Check `uname -r`, `dkms status`, `ls -l /dev/dxg` and the Windows driver version. Rebuild after a host driver update to synchronize the guest libraries. |
| VMConnect works but Vulkan shows only llvmpipe | Run `/opt/rats/verify.sh` on the desktop to test the Dozen Vulkan driver explicitly. Check the first-boot logs for its build result. |
| Steam opens but Sea Power fails | Under **Sea Power > Properties > Compatibility**, check that `GE-Proton11-16-x86_64` is selected. Check the Keel install log and start the game from Steam after changing mods. |
| No SSH address yet | Let the installer finish. Use VMConnect to inspect the guest network and first-boot service. |
| DNS or host SSH stops working after a host restart | Run `.\windows\network-rules.ps1 -Name RatsLinuxRig -AllowHostSsh` to refresh the rules for the current Default Switch gateway. |

GE-Proton and Valve's Steam Linux Runtime 4 come from checksum-pinned releases. The rig keeps a local runtime with Proton so the game container can load the host-matched graphics libraries. The Sea Power profile uses WineD3D over Mesa D3D12. The separate Vulkan check exercises on-screen GPU-P presentation. [GE-Proton release](https://github.com/GloriousEggroll/proton-ge-custom/releases/tag/GE-Proton11-16) · [Valve runtime](https://repo.steampowered.com/steamrt4/images/4.0.20261021.265997/) · [Linux GPU-P module](https://github.com/staralt/dxgkrnl-dkms) · [Mesa release notes](https://docs.mesa3d.org/relnotes/26.1.0.html)
