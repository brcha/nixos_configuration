{ lib, rustPlatform, smartdns, clang, openssl, sqlite }:

# SmartDNS before 48.5 pins bindgen 0.69, which misreads the headers with libclang 22 and
# newer without failing the build; a plugin built that way can stop the daemon
assert lib.assertMsg (lib.versionAtLeast smartdns.version "48.5" || lib.versionOlder clang.version "22")
  "smartdns-ui: SmartDNS ${smartdns.version} cannot be built with libclang ${clang.version}";

rustPlatform.buildRustPackage {
  pname = "smartdns-ui";
  # The plugin binds the daemon's C headers, so it is built from the daemon's own source
  inherit (smartdns) version src;
  sourceRoot = "${smartdns.src.name}/plugin/smartdns-ui";

  # Upstream ships no lock file. When a SmartDNS update changes Cargo.toml, regenerate it
  # with `cargo generate-lockfile` in a copy of plugin/smartdns-ui.
  cargoLock.lockFile = ./smartdns-ui-Cargo.lock;
  postPatch = ''
    ln -s ${./smartdns-ui-Cargo.lock} Cargo.lock
  '';

  # The hook uses this clang's libclang
  nativeBuildInputs = [ rustPlatform.bindgenHook ];
  buildInputs = [ openssl sqlite ];

  # As upstream's Makefile builds it: the daemon that loads the plugin provides its symbols
  buildFeatures = [ "build-release" ];

  # The tests need the daemon built as a test library, and listening sockets
  doCheck = false;

  meta = {
    description = "Web dashboard plugin for SmartDNS";
    homepage = "https://github.com/pymumu/smartdns";
    license = lib.licenses.gpl3Plus;
    platforms = lib.platforms.linux;
  };
}
