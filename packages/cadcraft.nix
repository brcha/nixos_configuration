{ lib
, rustPlatform
, fetchFromGitHub
, pkg-config
, patchelf
, versionCheckHook
, vulkan-loader
, libxkbcommon
, libx11
, libxcb
, libxcursor
, libxi
, libxrandr
, wayland
, dbus
}:

# Adapted from the nixpkgs recipe, which is at 0.6.2
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "cadcraft";
  version = "0.22.1";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "storytold";
    repo = "cadcraft";
    tag = "v${finalAttrs.version}";
    hash = "sha256-as+iHeRFatRhauENua1B1KdbAM5zuHl7VZCTyVTuvTc=";
  };

  cargoHash = "sha256-xhPRfnTotIh/qBxocF7esI5D7Rcv+9EhzJnYS7Iyyeo=";

  # Nix updates the package, so the check at startup is off by default. Help > Check for
  # Updates still works, and the preferences can turn the startup check back on.
  postPatch = ''
    substituteInPlace crates/ui-egui/src/options.rs \
      --replace-fail "check_updates_at_start: true" "check_updates_at_start: false"
  '';

  cargoBuildFlags = [
    "--package=cadcraft"
    "--package=cadcraft-cli"
  ];

  # Upstream's tests fail in the build sandbox: they write to the home directory, and one
  # needs a GPU adapter
  doCheck = false;

  nativeBuildInputs = [
    pkg-config
    patchelf
  ];

  postInstall = ''
    install -Dm644 -t $out/share/applications packaging/linux/ai.storyteller.cadcraft.desktop
    install -Dm644 packaging/linux/ai.storyteller.cadcraft.mime.xml $out/share/mime/packages/ai.storyteller.cadcraft.xml
    mkdir -p $out/share/icons
    cp -R assets/app-icon/hicolor $out/share/icons/
  '';

  # Loaded with dlopen by winit, wgpu and rfd (libdbus, for the file dialogs)
  postFixup = ''
    patchelf --add-rpath ${
      lib.makeLibraryPath [
        libxkbcommon
        libx11
        libxcb
        libxcursor
        libxi
        libxrandr
        wayland
        vulkan-loader
        dbus
      ]
    } $out/bin/cadcraft
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  meta = {
    description = "2D drafting app for DXF and DWG drawings";
    homepage = "https://github.com/storytold/cadcraft";
    license = lib.licenses.OR [
      lib.licenses.mit
      lib.licenses.asl20
    ];
    mainProgram = "cadcraft";
    platforms = lib.platforms.linux;
  };
})
