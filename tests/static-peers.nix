# staticPeers: peers a node keeps connected and redials. core-geth gets them in a config file
# (--config, [Node.P2P] StaticNodes), Retc as --trusted-peers; unset, neither appears. Checked at
# evaluation time on x86_64-linux hosts; the clients are never built.
{
  pkgs,
  nixpkgs,
  self,
}:
let
  inherit (nixpkgs) lib;
  linux = nixpkgs.legacyPackages.x86_64-linux;
  peers = [
    "enode://${lib.fixedWidthString 128 "a" ""}@203.0.113.10:30303"
    "enode://${lib.fixedWidthString 128 "b" ""}@203.0.113.11:30303"
  ];

  startScript =
    {
      module,
      option,
      unit,
      instance,
    }:
    let
      system = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          module
          {
            boot.isContainer = true;
            system.stateVersion = "25.11";
            etc.${option}.instances.t = instance;
          }
        ];
      };
      exec = system.config.systemd.services.${unit}.serviceConfig.ExecStart;
    in
    if lib.isDerivation exec then exec.text else exec;

  coreGeth =
    extra:
    startScript {
      module = self.nixosModules.coreGeth;
      option = "coreGeth";
      unit = "core-geth-t";
      instance = {
        package = linux.callPackage ../pkgs/core-geth-bin.nix {
          version = "1.12.22";
          hash = lib.fakeHash;
        };
      }
      // extra;
    };
  retc =
    extra:
    startScript {
      module = self.nixosModules.retc;
      option = "retc";
      unit = "retc-t";
      # Only the rendered command is read, so any package stands in for Retc.
      instance = {
        package = linux.hello;
      }
      // extra;
    };

  # The config file core-geth should get, written out literally: equal store paths mean equal
  # text, so a quoting slip in the module fails the test.
  expectedTomlDrv = linux.writeText "core-geth-static-peers.toml" ''
    [Node.P2P]
    StaticNodes = ["${builtins.elemAt peers 0}", "${builtins.elemAt peers 1}"]
  '';
  expectedToml = builtins.unsafeDiscardStringContext "${expectedTomlDrv}";

  has = needle: text: lib.hasInfix needle (builtins.unsafeDiscardStringContext text);

  cases = {
    core-geth-config = has "--config ${expectedToml}" (coreGeth {
      staticPeers = peers;
    });
    # The script refers to the file, so it is in the system's closure.
    core-geth-config-in-closure =
      builtins.getContext (coreGeth {
        staticPeers = peers;
      }) ? ${builtins.unsafeDiscardStringContext expectedTomlDrv.drvPath};
    core-geth-unset = !(has "--config" (coreGeth { }));
    retc-trusted = has "--trusted-peers ${lib.concatStringsSep "," peers}" (retc {
      staticPeers = peers;
    });
    retc-unset = !(has "--trusted-peers" (retc { }));
  };

  failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) cases);
in
pkgs.runCommand "static-peers" { inherit failed; } ''
  if [ -n "$failed" ]; then
    echo "static-peers failed: $failed" >&2
    exit 1
  fi
  touch $out
''
