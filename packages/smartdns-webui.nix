{ lib, buildNpmPackage, fetchFromGitHub }:

buildNpmPackage {
  pname = "smartdns-webui";
  # Upstream's own packages build the main branch; its only tag is older than the plugin
  version = "1.0.0-unstable-2026-11-21";

  src = fetchFromGitHub {
    owner = "pymumu";
    repo = "smartdns-webui";
    rev = "6a64c5bbfe89f7d05eec1a5d0b1c7d41972eb86c";
    hash = "sha256-1an7EEGgZricL147ZewFMX1dS3sgAdFHLmUIw7CdGo4=";
  };

  npmDepsHash = "sha256-0EvVluQSvw8s9/YOrFhAKB5bWTgxM+Q7KRw325Q8ixQ=";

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
