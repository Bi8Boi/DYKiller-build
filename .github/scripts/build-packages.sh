#!/usr/bin/env bash

set -euo pipefail

rm -rf packages
mkdir -p packages

# 只编 rootless 一份 dylib（rootful/roothide 三包全编慢 3 倍，测试期不需要）
make package-rootless FINALPACKAGE=1
