{ modulesPath, pkgs, ... }:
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
    hostName = "orch";
    useDHCP = false;
    useNetworkd = true;
    firewall.enable = true;
  };

  systemd.network.networks."10-wan" = {
    matchConfig.MACAddress = "10:66:6a:43:ad:94";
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

  services.openssh = {
    enable = true;
    openFirewall = true;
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

  environment.systemPackages = with pkgs; [ git vim wireguard-tools ];

  system.stateVersion = "26.05";
}
