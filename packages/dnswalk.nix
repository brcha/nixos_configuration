{ lib, stdenvNoCC, fetchFromGitHub, fetchpatch, perl }:

stdenvNoCC.mkDerivation {
  pname = "dnswalk";
  # Untagged upstream, so the version is the date of the pinned commit
  version = "0-unstable-2021-05-25";

  src = fetchFromGitHub {
    owner = "davebarr";
    repo = "dnswalk";
    rev = "dfc12dcae1fa94898ac560c6248422fdedab73c4";
    hash = "sha256-0NYJ06bYKmoJRX3Ag1YbYRFP43nQR3U+h/h9o5YWxTs=";
  };

  patches = [
    # The SOA lookup is sent without the recursion-desired flag, which resolver stubs such as
    # systemd-resolved refuse. Drop this once upstream merges it.
    (fetchpatch {
      url = "https://github.com/davebarr/dnswalk/commit/83625aeb4adbb844ce0832329896040663b55e6b.patch";
      hash = "sha256-kyCoH9ghSS2WFb5haH3l1WX1DAWAFJlGVwsY9LNWb2c=";
    })
  ];

  # The fixup phase points the script at this Perl, which finds Net::DNS
  buildInputs = [ (perl.withPackages (ps: [ ps.NetDNS ])) ];

  dontBuild = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 dnswalk $out/bin/dnswalk
    install -Dm644 dnswalk.1 $out/share/man/man1/dnswalk.1
    # The licence asks for the documentation to be distributed with the program
    install -Dm644 -t $out/share/doc/dnswalk README dnswalk.errors

    runHook postInstall
  '';

  doInstallCheck = true;
  # Without a zone the script dies with its usage message, after loading Net::DNS
  installCheckPhase = ''
    runHook preInstallCheck

    { $out/bin/dnswalk 2>&1 || true; } | grep -q '^Usage: dnswalk domain'

    runHook postInstallCheck
  '';

  meta = {
    description = "DNS database debugger that checks a zone through a zone transfer";
    homepage = "https://github.com/davebarr/dnswalk";
    # No licence file; the README allows free distribution together with the documentation
    license = lib.licenses.free;
    mainProgram = "dnswalk";
  };
}
