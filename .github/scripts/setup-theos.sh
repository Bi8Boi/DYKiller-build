#!/usr/bin/env bash

set -euo pipefail

theos_dir=${THEOS_DIR:-"${GITHUB_WORKSPACE}/theos"}
theos_src=${THEOS_SRC:-"https://github.com/roothide/theos"}
theos_sdks=${THEOS_SDKS:-"https://github.com/theos/sdks"}
theos_sdks_branch=${THEOS_SDKS_BRANCH:-"master"}

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "DYKiller CI builds require a macOS runner." >&2
    exit 1
fi

# Theos resolves `latest` to the newest SDK across Xcode and ${THEOS}/sdks, and the theos/sdks
# repo tops out at iPhoneOS16.5.sdk — so the effective SDK is whatever Xcode the runner ships.
# Fail here with one clear line instead of a wall of `use of undeclared identifier` later.
min_ios_sdk=${DYKILLER_MIN_IOS_SDK:-26}
sdk_version=$(xcrun --sdk iphoneos --show-sdk-version)
if [[ "${sdk_version%%.*}" -lt "${min_ios_sdk}" ]]; then
    echo "DYKiller requires an iOS ${min_ios_sdk}+ SDK (UIGlassEffect / UICornerConfiguration); Xcode provides ${sdk_version}." >&2
    echo "  runner: $(sw_vers -productVersion), xcode: $(xcodebuild -version | head -1)" >&2
    exit 1
fi

# ins8: Intel runner 上 brew 包无 bottle、每次源码编译很慢；workflow 把 Cellar
# 缓存下来，命中时 ldid/gmake/7z 已在 PATH，直接跳过 brew install。
if command -v ldid >/dev/null 2>&1 && \
   [[ -x "$(brew --prefix make 2>/dev/null)/libexec/gnubin/make" ]]; then
    echo "Homebrew toolchain restored from cache; skipping brew install."
else
    brew install ldid make
fi

gnu_make_path="$(brew --prefix make)/libexec/gnubin"
if [[ -n "${GITHUB_PATH:-}" ]]; then
    echo "${gnu_make_path}" >> "${GITHUB_PATH}"
fi
if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "THEOS=${theos_dir}" >> "${GITHUB_ENV}"
fi
export THEOS="${theos_dir}"
export PATH="${gnu_make_path}:${PATH}"

if [[ ! -d "${theos_dir}/.git" ]]; then
    rm -rf "${theos_dir}"
    git clone "${theos_src}" "${theos_dir}" --recursive
else
    git -C "${theos_dir}" submodule update --init --recursive
fi

# Use the Logos revision selected by the build workflow.
git -C "${theos_dir}/vendor/logos" fetch origin "${THEOS_LOGOS_REV:?THEOS_LOGOS_REV must be set}"
git -C "${theos_dir}/vendor/logos" checkout --detach "${THEOS_LOGOS_REV}"
echo "DYKiller Logos revision: $(git -C "${theos_dir}/vendor/logos" rev-parse HEAD)"

mkdir -p "${theos_dir}/sdks"
# ins8 run#50: cached theos SDK can come back with broken framework symlinks
# (UIKit/UIKit.h not found). Validate before trusting the cache.
sdk_ok=0
for sdk in "${theos_dir}/sdks"/*.sdk; do
    [[ -f "${sdk}/System/Library/Frameworks/UIKit.framework/Headers/UIKit.h" ]] && sdk_ok=1
done
echo "SDK dirs: $(ls "${theos_dir}/sdks" 2>/dev/null | tr '\n' ' ') valid=${sdk_ok}"
if [[ "${sdk_ok}" != "1" ]]; then
    rm -rf "${theos_dir}/sdks"/*.sdk
    work_dir=$(mktemp -d)
    trap 'rm -rf "${work_dir}"' EXIT

    archive="${work_dir}/sdks.zip"
    curl -L "${theos_sdks}/archive/${theos_sdks_branch}.zip" -o "${archive}"
    unzip -q "${archive}" -d "${work_dir}/sdks"

    find "${work_dir}/sdks" -maxdepth 2 -type d -name '*.sdk' -exec cp -R {} "${theos_dir}/sdks/" \;
fi

echo "DYKiller Theos environment is ready at ${theos_dir}."
