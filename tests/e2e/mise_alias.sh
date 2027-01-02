#!/usr/bin/env bash
# Copyright 2026 Han Li and contributors
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#   http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Run from the checkout with mise, vfox, Python 3 and Java on PATH.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" VFOX_HOME="$work/vfox"
export MISE_DATA_DIR="$HOME/.local/share/mise" MISE_CONFIG_DIR="$HOME/.config/mise"
export MISE_CACHE_DIR="$HOME/.cache/mise" MISE_STATE_DIR="$HOME/.local/state/mise"
unset SCALA_HOME
mkdir -p "$HOME"

# Install the working tree, not the published plugin. Run outside the checkout
# so the repository's .tool-versions does not select other tools.
python3 -m zipfile -c "$work/plugin.zip" metadata.lua hooks lib LICENSE README.md
cd "$work"
vfox add --source "$work/plugin.zip" scala
# A Scala 2 distribution can have unversioned jars, a versionless directory,
# and no working Java. The full mise entry name is still a usable version.
external="$work/external scala"
mkdir -p "$external/bin" "$external/lib"
touch "$external/lib/scala-library.jar" "$external/lib/scala-compiler.jar"
printf '#!/bin/sh\nexit 127\n' > "$external/bin/scala"
chmod +x "$external/bin/scala"
mise link scala@2.13.18 "$external"
linked=$(vfox link --detect -y scala)
printf '%s\n' "$linked"
# CI colors the linked name even when stdout is captured.
linked=$(printf '%s\n' "$linked" | sed $'s/\x1b\\[[0-9;]*m//g')
# macOS may resolve a temporary directory through /private.
grep -F "Linked scala@2.13.18 -> $(cd "$external" && pwd -P)" <<< "$linked"

mise use -g scala@3.3.4
installs="$MISE_DATA_DIR/installs/scala"
test "$installs/3" -ef "$installs/3.3.4"
# Also cover a hand-set SCALA_HOME that names the moving alias.
SCALA_HOME="$installs/3" vfox link --detect -y scala
mise use -g scala@3.5.0
test "$installs/3" -ef "$installs/3.5.0"

# The alias now points elsewhere; the name that vfox linked must not follow it.
version=$(vfox exec scala@3.3.4 -- scalac -version 2>&1)
printf '%s\n' "$version"
grep -Fq 'Scala compiler version 3.3.4 ' <<< "$version"
