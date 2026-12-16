{ lib, buildNpmPackage, fetchFromGitHub }:

buildNpmPackage {
  pname = "smartdns-webui";
  # Upstream's own packages build the main branch; its only tag is older than the plugin
  version = "1.0.0-unstable-2026-12-13";

  src = fetchFromGitHub {
    owner = "pymumu";
    repo = "smartdns-webui";
    rev = "aff26435ba4532a59e3daf0702c8b470330f4e2f";
    hash = "sha256-Rah922JeTDrc94joVuoVHBiwuD/qJB+1pnE8q6Tb+7s=";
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
