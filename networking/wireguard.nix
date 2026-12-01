{ config, lib, ... }:
let
  cfg = config.homelab.wireguard;
  host = config.networking.hostName;
  hub = host == "mimer";
  addresses = {
    mimer = "10.77.0.1";
    odin = "10.77.0.2";
    thor = "10.77.0.3";
  };
  keys = import ./wireguard-public-keys.nix;
  address = addresses.${host};
  port = 51820;
  vpnHttps = hub && (config.services.vaultwarden.enable || config.services.radicale.enable);
  adminPeers = lib.filterAttrs (_: peer: peer.publicKey != null) cfg.adminPeers;
  adminAddresses = map (peer: peer.address) (lib.attrValues adminPeers);
  adminSourceSet = lib.concatStringsSep ", " adminAddresses;
  spokePeer = name: {
    publicKey = keys.${name};
    allowedIPs = [ "${addresses.${name}}/32" ];
  };
in
{
  options.homelab.wireguard.adminPeers = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule {
      options = {
        address = lib.mkOption {
          type = lib.types.strMatching "10[.]77[.]0[.]([1-9][0-9]?|1[0-9]{2}|2[0-4][0-9]|25[0-4])";
          description = "Unique IPv4 address in the WireGuard management subnet.";
        };
        publicKey = lib.mkOption {
          type = lib.types.nullOr (lib.types.strMatching "[A-Za-z0-9+/]{43}=");
          default = null;
          description = "Device WireGuard public key. Null leaves the device unenrolled.";
        };
      };
    });
    default = keys.adminPeers;
    description = "Named devices allowed to initiate SSH over WireGuard.";
  };

  config = lib.mkIf (adminPeers != { }) {
    assertions = [
      {
        assertion = lib.allUnique (lib.attrValues addresses ++ adminAddresses);
        message = "WireGuard server and enrolled admin peer addresses must be unique.";
      }
      {
        assertion = lib.allUnique (map (peer: peer.publicKey) (lib.attrValues adminPeers) ++ [ keys.mimer keys.odin keys.thor ]);
        message = "WireGuard servers and enrolled admin peers must use distinct public keys.";
      }
    ];

    age.secrets.wireguard = {
      file = ../secrets + "/${host}/wireguard.age";
      mode = "0400";
    };

    networking.wireguard.useNetworkd = false;
    networking.wireguard.interfaces.wg0 = {
      ips = [ "${address}/32" ];
      privateKeyFile = config.age.secrets.wireguard.path;
      listenPort = lib.mkIf hub port;
      peers =
        if hub then
          (map spokePeer [ "odin" "thor" ])
          ++ lib.mapAttrsToList (name: peer: {
            inherit name;
            inherit (peer) publicKey;
            allowedIPs = [ "${peer.address}/32" ];
          }) adminPeers
        else
          [
            {
              publicKey = keys.mimer;
              endpoint = "193.181.217.212:${toString port}";
              allowedIPs = [ "${addresses.mimer}/32" ] ++ map (ip: "${ip}/32") adminAddresses;
              persistentKeepalive = 25;
            }
          ];
    };

    boot.kernel.sysctl = lib.mkIf hub { "net.ipv4.ip_forward" = 1; };
    networking.firewall.allowedUDPPorts = lib.optionals hub [ port ];
    networking.firewall.interfaces.wg0.allowedTCPPorts =
      lib.optionals hub [ 22 ] ++ lib.optionals vpnHttps [ 443 ];
    networking.nftables.enable = true;
    systemd.services.wireguard-wg0 = {
      after = [ "nftables.service" ];
      requires = [ "nftables.service" ];
    };

    # An early hook drops unapproved VPN traffic before global port rules can allow it.
    networking.nftables.tables.homelab-wg = {
      family = "inet";
      content = ''
        chain input {
          type filter hook input priority -5; policy accept;
          iifname "wg0" ct state { established, related } accept
          iifname "wg0" ip saddr { ${adminSourceSet} } ip daddr ${address} tcp dport 22 ct state new accept
          ${lib.optionalString vpnHttps ''
            iifname "wg0" ip saddr { ${adminSourceSet} } ip daddr ${address} tcp dport 443 ct state new accept
          ''}
          iifname "wg0" counter drop
        }

        chain output {
          type filter hook output priority -5; policy accept;
          oifname "wg0" ct state { established, related } accept
          oifname "wg0" counter drop
        }

        chain forward {
          type filter hook forward priority -5; policy ${if hub then "drop" else "accept"};
          ${lib.optionalString hub ''
            iifname "wg0" oifname "wg0" ct state { established, related } accept
            iifname "wg0" oifname "wg0" ip saddr { ${adminSourceSet} } ip daddr { ${addresses.odin}, ${addresses.thor} } tcp dport 22 ct state new accept
          ''}
          iifname "wg0" counter drop
          oifname "wg0" counter drop
        }
      '';
    };
  };
}
