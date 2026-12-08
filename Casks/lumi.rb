# DRAFT, not published. The project has decided against a paid Developer ID (2026-12-08),
# so the app is not notarized and Gatekeeper blocks it on other Macs. Homebrew is deprecating
# casks that fail Gatekeeper checks, so this stays a draft; users build from source (CONTRIBUTING.md).
cask "lumi" do
  version "0.10.0"
  sha256 :no_check # TODO: real sha256 of the release DMG

  url "https://github.com/AffectFutureTechnology/lumi-touchbar/releases/download/v#{version}/Lumi-#{version}.dmg"
  name "Lumi"
  desc "Touch Bar and screen-edge glow when AI apps finish a reply"
  homepage "https://github.com/AffectFutureTechnology/lumi-touchbar"

  depends_on macos: ">= :catalina"

  app "Lumi.app"

  zap trash: [
    "~/Library/Application Support/Lumi",
    "~/Library/Preferences/io.github.affectfuturetechnology.lumi.plist",
  ]
end
