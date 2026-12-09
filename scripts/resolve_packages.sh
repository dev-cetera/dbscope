#!/usr/bin/env bash
# Fetches the packages the whole repo needs before `flutter analyze`. Usage: bash scripts/resolve_packages.sh
#
# The root analyze also covers packages/, and two of them have dependencies
# the app itself doesn't (dbscope_pg_core's tests use package:test; the
# PGlite plugin has its own). Every workflow that analyzes calls this one
# script, so a new package's resolve step is added once, here.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter pub get
(cd packages/dbscope_pg_core && dart pub get)
(cd packages/dbscope_pglite_plugin && flutter pub get)
