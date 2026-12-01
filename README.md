# Homelab

A NixOS homelab managed with Colmena from this repo. Follow this guide from top
to bottom to reproduce the same setup on your own hosts.

| Host | Runs |
| --- | --- |
| Mimer | WireGuard hub, password vault, mail server, contacts and calendars |
| Odin | Minecraft servers |
| Thor | Minecraft servers |

The guide uses `example.com` for your domain, `192.0.2.10` for Mimer's public
IPv4, and `10.77.0.0/24` for the WireGuard subnet. Replace them with your own
values everywhere, including the files listed in [Customize](#customize).
Only mail is reachable without the WireGuard VPN.

## What You Need

- A domain with Cloudflare-managed DNS.
- A VPS for Mimer with a stable public IPv4, outbound TCP 25 allowed, and
  reverse DNS (PTR) you can set.
- At least one other machine with Nix and an SSH keypair for deploys and
  editing secrets.
- WireGuard-compatible devices for VPN access.

## Prepare the Repo

```sh
git clone <your fork of this repo>
cd homelab
nix develop
```

### Customize

Replace the values in these files with your own. Keep host names consistent
with `networking.hostName` and the key names used in the same files.

| File | Change |
| --- | --- |
| `flake.nix` | `deployment.targetHost` per host and the deploy user if not `admin` |
| `hosts/mimer/configuration.nix` | `vaultHost`, `mailDomain`, `mailHost`, `davHost`; the WAN block (addresses, MAC, gateway, DNS from your provider); secret file paths under `/var/lib/secrets` if you rename them |
| `networking/wireguard.nix` | the `addresses` map, the hub `endpoint` (Mimer's public IPv4), and the `10.77.0.0/24` addresses |
| `networking/wireguard-public-keys.nix` | host and admin-device public keys |
| `secrets/secrets.nix` | SSH public keys of each host's `root` and of machines allowed to edit secrets |
| `hosts/odin`, `hosts/thor` | hardware, networking, and Minecraft service settings |

Use each WireGuard address only once across hosts and devices.

### Create Secrets

Generate one WireGuard key pair per host. First add the file names to
`secrets/secrets.nix`, then for each host run:

```sh
wg genkey | tee /tmp/wg-private | wg pubkey
agenix -e secrets/<host>/wireguard.age -i ~/.ssh/id_ed25519
shred -u /tmp/wg-private
```

Paste the private key into the editor that `agenix` opens. Put the printed
public key in `networking/wireguard-public-keys.nix`. Commit the `.age` files;
never commit private or unencrypted secrets.

## Bootstrap Mimer

1. Provision the VPS with NixOS so it can build from this flake.
2. On your deploy machine, get the host's SSH public key with
   `ssh-keyscan 192.0.2.10` and add it to `secrets/secrets.nix`.
3. In `flake.nix`, temporarily set Mimer's `deployment.targetHost` to
   `192.0.2.10`, then run:

   ```sh
   ssh-add ~/.ssh/id_ed25519
   colmena apply --on mimer
   ```

4. Enroll your deploy machine (see [Enroll Devices](#enroll-devices)) and
   connect over WireGuard. Set `deployment.targetHost` back to the WireGuard
   address (`10.77.0.1`) and deploy again.

## Deploy

From this repo on a device connected to the VPN, load your SSH key and deploy
the host you want to update. This example deploys Thor:

```sh
nix develop
ssh-add ~/.ssh/id_ed25519
colmena apply --on thor
```

To build without activating, use `colmena build --on thor` instead.

## Enroll Devices

1. Set up the device with the WireGuard config from your dotfiles.
2. On that device, run `sudo wg show wg0 public-key`.
3. Add only the public key to the device's entry in
   [`networking/wireguard-public-keys.nix`](networking/wireguard-public-keys.nix).
   Never share the private key.
4. From an already enrolled device, deploy Mimer first, then Odin and Thor.
   Test the new device by connecting over SSH.

To revoke a device, set its `publicKey` to `null` and deploy in the same order.
Deploy from a device that will keep access.

## Set Up the Cloudflare Token

Create a Cloudflare API token scoped to `example.com` with `Zone:DNS:Edit` and
`Zone:Zone:Read`. On Mimer, run:

```sh
sudo install -d -m 0700 /var/lib/secrets
sudo touch /var/lib/secrets/vaultwarden-cloudflare-token
sudo chmod 0600 /var/lib/secrets/vaultwarden-cloudflare-token
sudoedit /var/lib/secrets/vaultwarden-cloudflare-token
```

Put only the token in the file. Do not commit it to Git.

## Password Vault

### Set Up the Vault

1. In Cloudflare for `example.com`, add a **DNS-only** A record named `pass`
   pointing to `10.77.0.1`. Do not add a public IP or Cloudflare Tunnel route.
2. [Set up the Cloudflare token](#set-up-the-cloudflare-token) on Mimer.
3. [Deploy Mimer](#deploy) with `colmena apply --on mimer`, then run
   `curl --fail https://pass.example.com/alive` from that client. For TLS
   errors, run `sudo journalctl -u acme-order-renew-pass.example.com`
   on Mimer.
4. Generate a hashed admin token:

   ```sh
   nix-shell -p libargon2 --run 'printf "%s" "your-admin-password" | argon2 "$(head -c 32 /dev/urandom | base64)" -e -id -k 65540 -t 4 -p 1'
   ```

   Set the hash as `ADMIN_TOKEN` in `hosts/mimer/configuration.nix` and
   deploy. Sign in at `https://pass.example.com/admin` with the plain admin
   password (keep it out of Git and the vault itself), then invite users
   from the admin panel. Invitees finish signup through the emailed link;
   open signups stay disabled.

### Use the Vault

Connect to WireGuard and open `https://pass.example.com`, or enter that URL
as the self-hosted server in your Bitwarden client.

### Back Up the Vault

Copy the nightly backup from `/var/backup/vaultwarden` to encrypted off-host
storage and test a restore. Keep your vault recovery code and WireGuard
recovery credentials outside the vault.

## Mail Server

### Set Up Mail

1. In Cloudflare, add a **DNS-only** A record for `mail` pointing to
   `192.0.2.10`. Leave NS records unchanged and do not add an AAAA record.
2. At your provider, set reverse DNS (PTR) for `192.0.2.10` to
   `mail.example.com`. Confirm TCP 25 is allowed in both directions and
   TCP 465 and 993 inbound.
3. On Mimer, [set the mailbox password](#set-or-change-the-mail-password) and
   [set up the Cloudflare token](#set-up-the-cloudflare-token) if not already
   present.
4. [Deploy Mimer](#deploy) with `colmena apply --on mimer`. On Mimer, run
   `systemctl status postfix dovecot rspamd` and
   `sudo journalctl -u acme-order-renew-mail.example.com` to check the services
   and certificate. Confirm TCP 25 is reachable from outside the VPN.
5. Once the server is reachable and the certificate is valid, add these records
   in Cloudflare. If you already have SPF or DMARC records, update them instead
   of adding duplicates. Use the SPF value below only if Mimer is your sole
   sender.

   | Name | Type | Value |
   | --- | --- | --- |
   | `@` | MX | Priority `10`, target `mail.example.com` |
   | `@` | TXT | `v=spf1 ip4:192.0.2.10 -all` |
   | `mail._domainkey` | TXT | Public `v=DKIM1; ...` value from `/var/dkim/<your-domain>.mail.txt` on Mimer |
   | `_dmarc` | TXT | `v=DMARC1; p=none` |

6. Send a message to an external mailbox and reply from it. Check the received
   message headers for SPF, DKIM, and DMARC passes.
7. Tighten DMARC only after confirming all legitimate senders pass. In
   Cloudflare, edit the existing `_dmarc` TXT record and change `p=none` to
   `p=quarantine`, keeping the `rua=mailto:...` address. Watch the DMARC
   reports in Cloudflare's Email section for a few days, then switch to
   `p=reject`. Never add a second `_dmarc` record.

### Use Your Mailbox

Add the account manually in your mail client. You do not need WireGuard, and
there is no webmail login.

| Setting | Value |
| --- | --- |
| Username | Your mailbox address, configured in `hosts/mimer/configuration.nix` |
| Password | The password you entered in `mkpasswd` |
| Incoming IMAP | `mail.example.com`, port `993`, SSL/TLS |
| Outgoing SMTP | `mail.example.com`, port `465`, SSL/TLS, authentication required |

Use `you+github@example.com` to receive mail in the `github` folder. Replace
`github` with any service name; no setup is needed for each tag. Mail to the
aliases you configure in `hosts/mimer/configuration.nix` also goes to the
mailbox.

### Set or Change the Mail Password

SSH into Mimer and run, using the hash file path configured in
`hosts/mimer/configuration.nix`:

```sh
sudo install -d -m 0700 /var/lib/secrets
hash=$(nix shell nixpkgs#mkpasswd -c mkpasswd -m yescrypt) &&
  printf '%s\n' "$hash" | sudo sh -c 'umask 077; tee /var/lib/secrets/mail-password-hash >/dev/null'
unset hash
```

Use the password you typed at the prompt, not the hash. If mail is already
deployed, run `sudo systemctl restart dovecot` and update your mail, contacts,
and calendar clients.

### Back Up Mail

Copy `/var/vmail`, `/var/dkim`, and the mailbox password hash file to encrypted
off-host storage and test a restore.

## Contacts and Calendars

### Set Up Contacts and Calendars

1. In Cloudflare for `example.com`, add these records. Leave MX and NS
   unchanged.

   | Type | Name | Value |
   | --- | --- | --- |
   | A | `dav` | `10.77.0.1`, **DNS only** |
   | SRV | `_caldavs._tcp` | Priority `0`, weight `0`, port `443`, target `dav.example.com` |
   | SRV | `_carddavs._tcp` | Priority `0`, weight `0`, port `443`, target `dav.example.com` |

2. Make sure the [Cloudflare token](#set-up-the-cloudflare-token) and
   [mailbox password hash](#set-or-change-the-mail-password) are on Mimer.
   There is no separate DAV password to set up.
3. [Deploy Mimer](#deploy) with `colmena apply --on mimer`. From an enrolled
   device, open `https://dav.example.com/` and test syncing an event and a
   contact. If the site fails to load, check `sudo journalctl -u radicale` and
   `sudo journalctl -u acme-order-renew-dav.example.com` on Mimer.

### Connect a Device

Connect to WireGuard. In a discovery-capable client such as DAVx5, add a DAV
account with your mailbox address and mail password. If the client asks for a
server URL, enter `https://dav.example.com/` for both CalDAV and CardDAV.

To create your first calendar and address book, open `https://dav.example.com/`
in your browser and sign in. Refresh the collection list in your client and
select the calendar and address book to sync.

#### Thunderbird

Thunderbird's calendar and address book auto-discovery does not use the SRV
records; it probes `/.well-known/caldav` and `/.well-known/carddav` on the email
domain, which is the mail server here, not the DAV server. Discovery finds
nothing, so set up both manually. Connect to WireGuard first, since the DAV
server only listens inside it.

Thunderbird can only discover collections that already exist. If there are
none yet, create them at `https://dav.example.com/` in a browser: create a new
collection for both i use `Calendar, journal and tasks` and
`Address book` for the two.

### Back Up Contacts and Calendars

Copy `/var/lib/radicale/collections` to encrypted off-host storage and test
a restore.

## Minecraft

```sh
sudo systemctl start minecraft-server-bedwars
journalctl -u minecraft-server-bedwars -f
mc-attach bedwars
mc-console bedwars "say Hello"
```

## Snapshots

Before the first deploy of a host and after major changes, create a manual
snapshot of it in your provider's dashboard. Restoring a snapshot replaces the
disk, so keep the per-service off-host backups from this guide as well.

## Edit a Secret

From `secrets/`:

```sh
agenix -e <host>/<secret>.age -i ~/.ssh/id_ed25519
```
