# Homebrew cask for Perch.
#
# Kept in this repository so the recipe is reviewed with the app; publishing it
# to the tap needs write access there and is a separate, manual step
# (docs/RELEASING.md). After a release, run
#   python3 scripts/update-cask.py --tag v<version>
# to fill in the version, the asset name and its checksum.
cask "perch" do
  version "0.8.1"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/chenweigao/perch/releases/download/v#{version}/Perch-#{version}-REVISION.zip"
  name "Perch"
  desc "Native workbench for remote coding agents"
  homepage "https://github.com/chenweigao/perch"

  depends_on macos: ">= 26"

  app "Perch.app"

  caveats <<~EOS
    Perch is ad-hoc signed and not notarized, so install it with
      brew install --cask --no-quarantine chenweigao/perch/perch
    or right-click the app and choose Open the first time.
  EOS
end
