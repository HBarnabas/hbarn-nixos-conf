# NixOS Flake

### Structure:

**Hosts:** Contains system level configurations organizes (mostly) into logical modules. (goal: potentially have multiple hosts for different platform ie.: desktop, laptop, rpi, ...)

**Home:** Contains user configuration matching the users defined in `hosts/<host>/users.nix`. Defining per user Home Manager config with separate user-space modules (DEs, shells, ...) and apps (packages, per-package customizations).

### Attention

The flake follows the **Unstable channel**!

### Installation

On fresh install: clone repo onto machine, cd into the dir and run the following:

```bash
# in /etc/nixos dir
sudo nixos-rebuild switch --flake .
```

### Desktop

The desktop installs the SwayFX package selected by Home Manager on the system
PATH so greetd launches the same build. The desktop overlay provides
`ps4-pkg-tool` (CLI) and `ps4-pkg-tool-gui` (Qt GUI), both installed by default.

### Server

The `server` target is an x86_64 NixOS host with one normal user (`hbarn`),
key-only SSH, and a single-node k3s server. It does not import Home Manager or
the desktop's package overlays.

Before deploying:

1. Set `sshPublicKey` in `hosts/server/configuration.nix` to the complete SSH public key string (for example, `ssh-ed25519 AAAA... admin@laptop`). An empty key intentionally blocks deployment. Never put a private key here.
2. On the target server, replace `hosts/server/hardware-configuration.nix` using `nixos-generate-config --show-hardware-config`. From an installer, mount the target filesystems first and pass `--root /mnt`. The committed file is only a placeholder, with no disk or boot configuration.
3. Configure the target's boot loader in `hosts/server/configuration.nix` (for example, systemd-boot for UEFI, or GRUB with the correct BIOS disk).
4. Include the new files in Git's index when using this Git-backed flake.

For an existing NixOS installation, deploy from the repository with:

```bash
sudo nixos-rebuild switch --flake .#server
```

From an installer, use `sudo nixos-install --flake .#server` instead.
Connect with `ssh hbarn@<server-address>`. The wheel user has passwordless sudo
because no account password is provisioned; protect the corresponding SSH
private key accordingly. Root SSH and password-based SSH logins are disabled.

k3s runs with its default single-node datastore. Use `sudo k3s kubectl get nodes`
to check it and `/etc/rancher/k3s/k3s.yaml` for the root-readable admin kubeconfig.
The firewall also permits the configured Kubernetes and workload ports; review
`hosts/server/modules/network.nix` before exposing the server to other networks.
The host advertises `192.168.0.0/24` as a Tailscale subnet route. Approve that
route for `server` in Headscale if it has not already been approved; advertising
it in NixOS does not itself approve it in the control server. At boot,
`tailscaled` waits for k3s and `https://vpn.barnabash.com/health` to respond
successfully before starting, allowing the Headscale workload and local DNS to
become available first. If Headscale never becomes reachable, Tailscale remains
waiting rather than starting in a disconnected state.

The server installs the proprietary NVIDIA driver and NVIDIA Container Toolkit
for an RTX 2080 Super. The NVIDIA container runtime uses CDI, and K3s deploys
NVIDIA's device plugin, which time-slices the GPU into four shared slots. GPU
workloads can request
`nvidia.com/gpu: 1` in their container resource limits and must set
`runtimeClassName: nvidia` to use the NVIDIA container runtime. Time-slicing
does not isolate GPU memory or guarantee a share of GPU time. The plugin and
driver require the GPU to be physically installed before rebuilding; after
deployment, confirm that `nvidia-smi` works on the host and
`sudo k3s kubectl describe node` lists `nvidia.com/gpu`.

#### Artifact Registry Image Pulls With Workload Identity Federation

The server installs the pinned `gcp-wif-credential-provider` v0.1.0 binary and
its kubelet configuration under `/var/lib/rancher/credentialprovider`. K3s
passes these default paths to kubelet. The NixOS module also installs the
audience-token RBAC as a k3s server manifest. After rebuilding, run
`sudo systemd-tmpfiles --create` and `sudo systemctl restart k3s` so kubelet
loads the provider.

Workload ServiceAccounts must opt in with the
`gcp-wif-credential-provider.dlouwers.github.io/workload-identity-provider`
annotation set to
`projects/866971661813/locations/global/workloadIdentityPools/k3s-workloads/providers/k3s-oidc`.
Grant the corresponding federated principal Artifact Registry reader access.
The plugin does not use a long-lived credential file; it exchanges the
ServiceAccount token kubelet supplies.

#### Samba Storage

The ext4 filesystem with UUID `1a97377c-cad8-4ab8-808f-d5b044993866`
is mounted at `/mnt/hdd-smb` and shared as `hdd`. Confirm the UUID with
`lsblk -f` on the server before deploying; this configuration does not format
the disk. The server can boot without the disk, but Samba will not start until
the filesystem is mounted. Once the disk is available, start it with
`sudo systemctl start samba-smbd`.

The share allows unauthenticated read/write access from `192.168.0.0/24` on
`enp6s0`, using TCP port 445. Anyone on that network can modify or delete its
contents; this is not suitable for untrusted networks. It is not exposed on
Tailscale. Connect directly to `smb://<server-lan-ip>/hdd` (Windows:
`\\<server-lan-ip>\hdd`); network discovery is not configured. Some clients
disable insecure guest access by default and require an explicit client-side
setting to connect.

At service startup the disk root is owned by the dedicated `smbguest` account
and set to mode 0755. Existing files are not changed recursively and must
already be accessible to that account if they are to be read or modified.
Check the mount and service with `findmnt /mnt/hdd-smb` and
`systemctl status samba-smbd`.

DHCP waits for an IPv4 address before marking the network online, so Samba
does not start with only IPv6 listeners. After rebuilding, run
`sudo systemctl restart samba-smbd` to bind the current LAN address.
Verify with `sudo ss -lntp 'sport = :445'`: the server's `192.168.0.x:445`
address must appear. On macOS, use Finder's **Go > Connect to Server**, enter
`smb://<server-lan-ip>/hdd`, and choose **Guest** when prompted.

Guest-only connections use the global `smbguest` guest account without a
`force user` override. That override replaces Samba's Guest SID with a Unix
user SID, which can fail its ACL checks even when filesystem ownership matches.
Samba logs to the system journal at normal verbosity. For connection or access
errors, inspect `sudo journalctl -u samba-smbd --since '2 minutes ago' --no-pager`.

#### Memory And Swap

The server uses 25% zram at priority 100, with no disk-backed swap configured.
This provides compressed swap for host services and occasional system updates
without reserving disk space for a swapfile.

k3s permits host swap through `fail-swap-on=false`, while retaining Kubernetes'
default `NoSwap` policy for pods. Host services can use zram, but pods cannot.
The kubelet flag is needed even with only zram enabled. Zram is emergency
headroom, not additional schedulable RAM. Set realistic pod memory requests and
limits in the Flux manifests; pods can still be OOM-killed at their memory
limits or evicted under node memory pressure.

After deploying, check `swapon --show`, `free -h`, and
`sudo k3s kubectl describe node` to verify swap and node memory health.
