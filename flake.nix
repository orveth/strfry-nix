{
  description = "NixOS module for strfry Nostr relay";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    let
      # NixOS module
      nixosModule = import ./module.nix;
    in
    {
      # Export the module for use in other flakes
      nixosModules.default = nixosModule;
      nixosModules.strfry = nixosModule;

    } // flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
      in
      {
        # Development shell for testing strfry locally
        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            strfry
            curl
            websocat
          ];

          shellHook = ''
            echo "strfry development environment"
            echo ""
            echo "Available commands:"
            echo "  strfry help           - Show strfry help"
            echo "  strfry --version      - Show version"
            echo ""
            echo "To start a test relay:"
            echo "  1. mkdir -p ./test-data"
            echo "  2. strfry --config=./strfry.conf"
            echo ""
          '';
        };

        # Package the example config
        packages.config-example = pkgs.writeTextFile {
          name = "strfry-config-example";
          text = builtins.readFile ./strfry.conf.example;
        };
      }
    );
}
