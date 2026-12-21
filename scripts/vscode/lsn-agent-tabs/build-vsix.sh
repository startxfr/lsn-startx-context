#!/bin/sh
# Builds the VSIX of the LSN agent tabs extension, with no npm and no download: a zip of the files of this directory
# plus the two manifest files that VSCodium expects. Output outside every repository: ~/.local/state/lsn-agent-tabs/.
#   sh scripts/vscode/lsn-agent-tabs/build-vsix.sh
#   codium --install-extension ~/.local/state/lsn-agent-tabs/lsn-agent-tabs-<version>.vsix
set -eu
here=$(cd "$(dirname "$0")" && pwd -P)
out="$HOME/.local/state/lsn-agent-tabs"
umask 077
mkdir -p "$out"
# the output directory: a directory of yours, not a link, that nobody else can write
[ -d "$out" ] && [ ! -L "$out" ] && [ "$(stat -c %u "$out")" = "$(id -u)" ] || { echo "refused: $out is not a directory of yours" >&2; exit 1; }
chmod 700 "$out"
python3 -I - "$here" "$out" <<'PY'
import json, os, sys, zipfile
from xml.sax.saxutils import escape, quoteattr
here, out = sys.argv[1], sys.argv[2]
os.umask(0o077)
pkg = json.load(open(os.path.join(here, "package.json")))
e = lambda v: escape(str(v))
a = lambda v: quoteattr(str(v))
ver, name, pub = pkg["version"], pkg["name"], pkg["publisher"]
manifest = f"""<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011" xmlns:d="http://schemas.microsoft.com/developer/vsx-schema-design/2011">
  <Metadata>
    <Identity Language="en-US" Id={a(name)} Version={a(ver)} Publisher={a(pub)} />
    <DisplayName>{e(pkg["displayName"])}</DisplayName>
    <Description xml:space="preserve">{e(pkg["description"])}</Description>
    <Categories>Other</Categories>
    <Properties>
      <Property Id="Microsoft.VisualStudio.Code.Engine" Value={a(pkg["engines"]["vscode"])} />
      <Property Id="Microsoft.VisualStudio.Code.ExtensionDependencies" Value={a(",".join(pkg.get("extensionDependencies", [])))} />
      <Property Id="Microsoft.VisualStudio.Code.ExtensionKind" Value="workspace" />
    </Properties>
  </Metadata>
  <Installation><InstallationTarget Id="Microsoft.VisualStudio.Code" /></Installation>
  <Dependencies />
  <Assets><Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true" /></Assets>
</PackageManifest>
"""
types = """<?xml version="1.0" encoding="utf-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension=".json" ContentType="application/json" />
  <Default Extension=".js" ContentType="application/javascript" />
  <Default Extension=".md" ContentType="text/markdown" />
  <Default Extension=".vsixmanifest" ContentType="text/xml" />
</Types>
"""
target = os.path.join(out, f"{name}-{ver}.vsix")
with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", types)
    z.writestr("extension.vsixmanifest", manifest)
    for f in ("package.json", "extension.js", "sessions.js", "README.md"):
        z.write(os.path.join(here, f), "extension/" + f)
os.chmod(target, 0o600)
print(target)
PY
