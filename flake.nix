{
  description = "Secure local Browser Use MCP wrapper, packaged from a self-contained release bundle";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      uv2nix,
      pyproject-nix,
      pyproject-build-systems,
    }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      packages = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        rec {
          # What consumers get: the published Python runtime bundle, no venv build.
          default = pkgs.callPackage ./package.nix { };

          # What CI builds (uv2nix Python environment) before bundling it.
          unbundled = pkgs.callPackage ./unbundled.nix {
            inherit
              pkgs
              uv2nix
              pyproject-nix
              pyproject-build-systems
              ;
          };

          browser-use-mcp = default;
        }
      );

      checks = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          browserUseMcp = self.packages.${system}.default;
        in
        {
          default = pkgs.runCommand "browser-use-mcp-check" { } ''
            grep -Fq '${pkgs.chromium}/bin/chromium' ${browserUseMcp}/bin/browser-use-mcp
            grep -Fq 'unset PYTHONPATH PYTHONHOME' ${browserUseMcp}/bin/browser-use-mcp
            mkdir -p "$out"
          '';
        }
      );

      overlays.default = _final: _prev: {
        browser-use-mcp = _final.callPackage ./package.nix { };
      };
    };
}
