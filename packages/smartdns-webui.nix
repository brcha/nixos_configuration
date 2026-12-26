{ lib, buildNpmPackage, fetchFromGitHub }:

buildNpmPackage {
  pname = "smartdns-webui";
  # Upstream's own packages build the main branch; its only tag is older than the plugin
  version = "1.0.0-unstable-2026-12-26";

  src = fetchFromGitHub {
    owner = "pymumu";
    repo = "smartdns-webui";
    rev = "67605469753e20aec4aab355e69e8b8d9398c9b9";
    hash = "sha256-r9wzcnBKsN/ph8qb427YgUM1HvWf4DiKbvVmJ0VPFZo=";
  };

  npmDepsHash = "sha256-wzZR37hU3umelVAqseX6yKGwD44b2tfvmHs179CiKac=";

  # A static site: the plugin serves these files itself
  installPhase = ''
    runHook preInstall

    cp -r out $out

    runHook postInstall
  '';

  meta = {
    description = "Web front end of the SmartDNS dashboard";
    homepage = "https://github.com/pymumu/smartdns-webui";
    license = lib.licenses.mit;
  };
}
