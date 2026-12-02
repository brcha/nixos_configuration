{ lib, buildGo127Module, fetchFromGitHub }:

# go.mod needs Go 1.27.3 and the default Go is older; use buildGoModule once it is not
buildGo127Module rec {
  pname = "proton-cal";
  version = "0.1.3";

  src = fetchFromGitHub {
    owner = "cheeseandcereal";
    repo = "proton-cal";
    tag = "v${version}";
    hash = "sha256-uoHYvL0XnYd2lmmL4bxAbKsgUmAq5JecmK4VBKuaKJc=";
  };

  vendorHash = "sha256-HhxjlctVq+wmlWYMzYNiTvg5/fBoUe/6jTIwrpWgExs=";

  env.CGO_ENABLED = 0;

  ldflags = [
    "-s"
    "-w"
    "-X github.com/cheeseandcereal/proton-cal/pkg/cli.version=${version}"
  ];

  # Asserts the unstamped version, "dev"
  checkFlags = [ "-skip=^TestCLIVersionFlag$" ];

  meta = {
    description = "Command-line client and MCP server for Proton Calendar";
    homepage = "https://github.com/cheeseandcereal/proton-cal";
    license = lib.licenses.unlicense;
    mainProgram = "proton-cal";
  };
}
