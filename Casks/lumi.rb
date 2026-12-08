# DRAFT, not published. Needs a GitHub release with a DMG and its sha256.
# Without a Developer ID signature + notarization, Gatekeeper blocks the app on other Macs,
# and Homebrew is deprecating casks that fail Gatekeeper checks, so this stays a draft until then.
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
