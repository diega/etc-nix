# The Rust toolchain mkRustPlatformFor picks: the version asked for, else the rust-version a tree's
# Cargo.toml declares (newest patch in the pinned rust-overlay), else 1.96.0, as mkRustPlatform
# always gave. Checked at evaluation time; no toolchain is downloaded.
{
  pkgs,
  nixpkgs,
  self,
}:
let
  inherit (nixpkgs) lib;
  linux = nixpkgs.legacyPackages.x86_64-linux;
  capabilities = import ../pkgs/lib/capabilities.nix { inherit lib; };
  rustc = rp: rp.toolchain.version;
  # The newest 1.100.x the pinned overlay has, so the test does not pin a patch release.
  newest1100 = lib.last (
    lib.sort lib.versionOlder (
      lib.filter (lib.hasPrefix "1.100.") (
        lib.attrNames (linux.extend self.inputs.rust-overlay.overlays.default).rust-bin.stable
      )
    )
  );
  forTree =
    src:
    rustc (
      self.lib.mkRustPlatformFor {
        pkgs = linux;
        inherit src;
      }
    );

  workspace = ./fixtures/cargo-workspace;
  package = ./fixtures/cargo-package;
  member = ./fixtures/cargo-member;

  cases = {
    reads-workspace = capabilities.rustVersion workspace == "1.100";
    reads-package = capabilities.rustVersion package == "1.99";
    reads-nothing = capabilities.rustVersion null == null;
    inherited-is-null = capabilities.rustVersion member == null;
    member-falls-back = forTree member == "1.96.0";
    picks-newest-patch = forTree workspace == newest1100;
    picks-package-patch = lib.hasPrefix "1.99." (forTree package);
    exact-version =
      rustc (
        self.lib.mkRustPlatformFor {
          pkgs = linux;
          version = "1.99.0";
        }
      ) == "1.99.0";
    version-beats-tree =
      rustc (
        self.lib.mkRustPlatformFor {
          pkgs = linux;
          src = workspace;
          version = "1.99.0";
        }
      ) == "1.99.0";
    default-unchanged = rustc (self.lib.mkRustPlatform linux) == "1.96.0";
    for-default = rustc (self.lib.mkRustPlatformFor { pkgs = linux; }) == "1.96.0";
    missing-minor-fails =
      !(builtins.tryEval (
        rustc (
          self.lib.mkRustPlatformFor {
            pkgs = linux;
            version = "1.500";
          }
        )
      )).success;
    missing-patch-fails =
      !(builtins.tryEval (
        rustc (
          self.lib.mkRustPlatformFor {
            pkgs = linux;
            version = "1.100.99";
          }
        )
      )).success;
  };

  failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) cases);
in
pkgs.runCommand "rust-toolchain" { inherit failed; } ''
  if [ -n "$failed" ]; then
    echo "rust-toolchain failed: $failed" >&2
    exit 1
  fi
  touch $out
''
