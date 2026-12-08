{ pkgs, available, ... }:

{
  home.packages = available (with pkgs; [
    # Video download and processing
    yt-dlp
    # ffmpeg-full pulls in llama-cpp, which fails its tests on macOS and is not cached there
    (if stdenv.hostPlatform.isLinux then ffmpeg-full else ffmpeg)

    # Matroska tools
    mkvtoolnix-cli

    # Images and rendering
    imagemagick
    povray
  ]);
}
