# Homelab

## Connect

Connect to the WireGuard VPN, then SSH as `admin`:

| Host | SSH command |
| --- | --- |
| Mimer | `ssh admin@10.77.0.1` |
| Odin | `ssh admin@10.77.0.2` |
| Thor | `ssh admin@10.77.0.3` |

If the VPN is down, use WebSSH for Mimer in the Webdock dashboard.

## Deploy

From this repo on a device connected to the VPN, load your SSH key and deploy
the host you want to update. This example deploys Thor:

```sh
nix develop
ssh-add ~/.ssh/id_ed25519
colmena apply --on thor
```

To build without activating, use `colmena build --on thor` instead.

## VPN Access

1. Set up the device using the WireGuard instructions in `~/nixos-dotfiles/README.md`.
2. On that device, run `sudo wg show wg0 public-key`.
3. Add only the public key to its entry in [`networking/wireguard-public-keys.nix`](networking/wireguard-public-keys.nix). Never share the private key.
4. From an already enrolled device, deploy Mimer first, then Odin and Thor. Test the new device by connecting over SSH.

To revoke a device, set its `publicKey` to `null` and deploy in the same order.
Deploy from a device that will keep access.

## Minecraft

```sh
sudo systemctl start minecraft-server-bedwars
journalctl -u minecraft-server-bedwars -f
mc-attach bedwars
mc-console bedwars "say Hello"
```

## Edit a Secret

From `secrets/`:

```sh
agenix -e thor/cloudflared-credentials.age -i ~/.ssh/id_ed25519
```
