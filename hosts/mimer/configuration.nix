{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:
let
  vaultHost = "pass.poellebob.xyz";
  mailDomain = "poellebob.xyz";
  mailHost = "mail.${mailDomain}";
  davHost = "dav.${mailDomain}";
  cloudflareTokenFile = "/var/lib/secrets/vaultwarden-cloudflare-token";
  webdockBash = pkgs.writeShellScript "webdock-bash" ''
    export PATH="${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.gnugrep
      ]
    }''${PATH:+:$PATH}"
    exec -a "$0" ${pkgs.bashInteractive}/bin/bash "$@"
  '';
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ../../modules/admin.nix
  ];

  disko.devices.disk.main = {
    device = "/dev/sda";
    type = "disk";
    content = {
      type = "gpt";
      partitions = {
        boot = {
          size = "1M";
          type = "EF02";
          priority = 1;
        };
        ESP = {
          size = "512M";
          type = "EF00";
          priority = 2;
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
          };
        };
        root = {
          size = "100%";
          priority = 3;
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
      };
    };
  };

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  networking = {
    hostName = "mimer";
    useDHCP = false;
    useNetworkd = true;
    nftables.enable = true;
    firewall = {
      enable = true;
      # https://docs.webdock.io/faq/whitelisting-webssh/
      extraInputRules = ''
        ip saddr 45.148.29.100 tcp dport 22 accept
        ip6 saddr 2a06:1301:4050:45:148:29:100:0 tcp dport 22 accept
      '';
    };
  };

  systemd.network.networks."10-wan" = {
    matchConfig.MACAddress = "10:66:6a:eb:61:85";
    address = [
      "193.181.217.212/32"
      "2a0f:f01:208:9d5::/124"
    ];
    routes = [
      {
        Gateway = "169.254.255.1";
        GatewayOnLink = true;
      }
      { Gateway = "fe80::1"; }
    ];
    dns = [
      "1.1.1.1"
      "2606:4700:4700::1111"
    ];
    linkConfig.RequiredForOnline = "routable";
  };

  # Webdock adds a key via /bin/bash without running a login shell.
  virtualisation.incus.agent.enable = true;
  systemd.tmpfiles.rules = [
    "L+ /bin/bash - - - - ${webdockBash}"
    "d /home/admin/.ssh 0700 admin users -"
  ];

  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  mailserver = {
    enable = true;
    stateVersion = 5;
    fqdn = mailHost;
    domains = [ mailDomain ];
    x509.useACMEHost = mailHost;
    accounts."dev@${mailDomain}" = {
      hashedPasswordFile = "/var/lib/secrets/mail-viggo-password-hash";
      aliases = [
        "postmaster@${mailDomain}"
        "abuse@${mailDomain}"
        "gaming@${mailDomain}"
      ];
    };
  };

  # Keep SMTP on IPv4 until the mail hostname has matching IPv6 forward and reverse DNS.
  services.postfix.settings.main.inet_protocols = "ipv4";

  services.vaultwarden = {
    enable = true;
    domain = vaultHost;
    backupDir = "/var/backup/vaultwarden";
    config = {
      ROCKET_ADDRESS = "127.0.0.1";
      ROCKET_PORT = 8222;
      SIGNUPS_ALLOWED = false;
      ADMIN_TOKEN = "$argon2id$v=19$m=65540,t=4,p=1$UzdGNXpGczVldm1kVWEySFZPQlo2VU1VTW0xZU94RmJVQ1ZSWnFWSm1RST0$ipCeU06aLSiBMjLCZqDXh3iOj3586Kv2EX0MbwRkgs4";
      # Email actions (password reset, email change) need SMTP; relay through the
      # local Postfix, which trusts mynetworks (127.0.0.1/32) without auth.
      SMTP_HOST = "127.0.0.1";
      SMTP_PORT = 25;
      SMTP_SECURITY = "off";
      SMTP_FROM = "no-reply@poellebob.xyz";
      SMTP_FROM_NAME = "Bitwarden poellebob.xyz";
    };
  };

  services.radicale = {
    enable = true;
    settings = {
      auth = {
        type = "dovecot";
        dovecot_socket = "/run/dovecot2/radicale-auth-client";
        lc_username = true;
      };
      rights.type = "owner_only";
      storage.filesystem_folder = "/var/lib/radicale/collections";
    };
  };
  services.dovecot2.settings."service auth"."unix_listener radicale-auth-client" = {
    user = config.services.radicale.user;
    mode = "0600";
  };
  systemd.services.radicale = {
    wants = [ "dovecot.service" ];
    after = [ "dovecot.service" ];
  };

  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;
    virtualHosts.${vaultHost} = {
      useACMEHost = vaultHost;
      onlySSL = true;
      listenAddresses = [ "10.77.0.1" ];
      locations."/" = {
        proxyPass = "http://127.0.0.1:8222";
        proxyWebsockets = true;
      };
    };
    virtualHosts.${davHost} = {
      useACMEHost = davHost;
      onlySSL = true;
      listenAddresses = [ "10.77.0.1" ];
      locations = {
        "= /.well-known/caldav".return = "302 /";
        "= /.well-known/carddav".return = "302 /";
        "/".proxyPass = "http://127.0.0.1:5232";
      };
    };
  };

  security.acme = {
    acceptTerms = true;
    certs.${vaultHost} = {
      group = config.services.nginx.group;
      dnsProvider = "cloudflare";
      credentialFiles.CF_DNS_API_TOKEN_FILE = cloudflareTokenFile;
    };
    certs.${mailHost} = {
      dnsProvider = "cloudflare";
      credentialFiles.CF_DNS_API_TOKEN_FILE = cloudflareTokenFile;
    };
    certs.${davHost} = {
      group = config.services.nginx.group;
      dnsProvider = "cloudflare";
      credentialFiles.CF_DNS_API_TOKEN_FILE = cloudflareTokenFile;
    };
  };

  systemd.services.nginx = {
    after = [ "wireguard-wg0.service" ];
    requires = [ "wireguard-wg0.service" ];
  };
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.optimise.automatic = true;

  system.stateVersion = "26.05";
}
