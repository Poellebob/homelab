{
  description = "Two-node NixOS homelab managed with Colmena";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    colmena = {
      url = "github:nix-community/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.stable.follows = "nixpkgs";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    playit = {
      url = "github:pedorich-n/playit-nixos-module";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    nix-minecraft = {
      url = "github:Infinidoge/nix-minecraft";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-mailserver = {
      url = "gitlab:simple-nixos-mailserver/nixos-mailserver/nixos-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      colmena,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
        overlays = [ inputs.nix-minecraft.overlays.default ];
      };
      # Colmena also passes this via NIX_SSHOPTS for store copies.
      deploymentSshConfig = builtins.toFile "homelab-ssh-config" ''
        Host 10.77.0.1 10.77.0.2 10.77.0.3
          IdentitiesOnly yes
          IdentityFile ~/.ssh/id_ed25519
      '';
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        packages = [
          colmena.packages.${system}.colmena
          inputs.agenix.packages.${system}.default
          pkgs.cloudflared
          pkgs.wireguard-tools
        ];
      };

      colmenaHive = colmena.lib.makeHive ({
        meta = {
          nixpkgs = pkgs;
          specialArgs = { inherit inputs; };
        };

        defaults = {
          environment.systemPackages = with pkgs; [
            git
            vim
            neovim
            kitty
            btop
            wget
            curl
            cloudflared
            wireguard-tools
          ];

          deployment = {
            targetUser = "admin";
            buildOnTarget = true;
            tags = [ "homelab" ];
            sshOptions = [
              "-F"
              deploymentSshConfig
              "-o"
              "ForwardAgent=yes"
            ];
          };
        };

        odin = {
          imports = [
            ./hosts/odin/configuration.nix
            ./modules/server.nix
            ./modules/services.nix
            ./networking/wireguard.nix
            inputs.agenix.nixosModules.default
          ];
          homelab = {
            services = {
              htx = {
                enable = true;
                autoStart = true;
                port = 25565;
                voiceChat = {
                  port = 24454;
                  bindAddress = "";
                  publicEndpoint = "69.9.185.16:12864";
                };
                resourcePack.publicUrl = "http://209.25.141.17:24224";
              };
              bedwars = {
                enable = true;
                autoStart = false;
                port = 23344;
              };
            };
          };
          deployment.targetHost = "10.77.0.2";
        };

        thor = {
          imports = [
            ./hosts/thor/configuration.nix
            ./modules/server.nix
            ./modules/services.nix
            ./networking/wireguard.nix
            inputs.agenix.nixosModules.default
          ];
          homelab = {
            packages = with pkgs; [
              steamcmd
            ];
            services = {
              andrea = {
                enable = true;
                autoStart = true;
                port = 23343;
                voiceChat = {
                  port = 24454;
                  bindAddress = "";
                  publicEndpoint = "69.9.185.16:37637";
                };
                resourcePack.publicUrl = "http://209.25.141.16:42867";
              };
              star = {
                enable = true;
                autoStart = true;
                port = null;
              };
              hacker = {
                enable = true;
                autoStart = true;
                port = null;
              };
              cockpit = {
                enable = true;
                port = 9090;
              };
              windrose = {
                enable = true;
                ports = [ ];
              };
            };
          };
          deployment.targetHost = "10.77.0.3";
        };

        mimer = {
          imports = [
            inputs.disko.nixosModules.disko
            inputs.agenix.nixosModules.default
            inputs.nixos-mailserver.nixosModules.default
            ./hosts/mimer/configuration.nix
            ./networking/wireguard.nix
          ];
          deployment.targetHost = "10.77.0.1";
        };
      });

      nixosConfigurations = self.colmenaHive.nodes;
    };
}
