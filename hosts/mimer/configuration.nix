{ lib, modulesPath, pkgs, ... }:
let
  webdockBash = pkgs.writeShellScript "webdock-bash" ''
    export PATH="${lib.makeBinPath [ pkgs.coreutils pkgs.gnugrep ]}''${PATH:+:$PATH}"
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
    dns = [ "1.1.1.1" "2606:4700:4700::1111" ];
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

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.optimise.automatic = true;

  system.stateVersion = "26.05";
}
