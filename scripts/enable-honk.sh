#!/usr/bin/env bash
# Enable Honk + embedded Doona + LuCI for the PT1570-R10 ImmortalWrt build.
set -euo pipefail

SRC="${1:-$(pwd)}"
cd "$SRC"

PROFILE="youhua_pt1570_r10_4ge"
HONK_REPO="https://github.com/jian108/honk-inbound.git"
HONK_REF="6.6-main"
HONK_PACKAGE="$SRC/feeds/honkfeed/honk"
KERNEL_CONFIG="$SRC/target/linux/rtl9617c/config-6.18"

[ -f "$KERNEL_CONFIG" ] || {
  echo "::error::未找到 RTL9617C Linux 6.18 内核配置：$KERNEL_CONFIG"
  exit 1
}
[ -f "$HONK_PACKAGE/Makefile" ] || {
  echo "::error::未找到 daeuniverse Honk OpenWrt package feed：$HONK_PACKAGE"
  exit 1
}
[ -f "$SRC/feeds/honkfeed/luci-app-honk/Makefile" ] || {
  echo "::error::未找到 luci-app-honk package"
  exit 1
}
[ -f "$SRC/feeds/honkfeed/luci-lib-daeuniverse/Makefile" ] || {
  echo "::error::未找到 luci-lib-daeuniverse package"
  exit 1
}

# Use the exact user-selected Honk source branch, not the feed's upstream clone.
rm -rf "$HONK_PACKAGE/src"
git clone --depth 1 --branch "$HONK_REF" "$HONK_REPO" "$HONK_PACKAGE/src"
HONK_COMMIT="$(git -C "$HONK_PACKAGE/src" rev-parse HEAD)"
HONK_VERSION="$(awk '
  /^\[workspace\.package\]/ { in_section=1; next }
  /^\[/ { in_section=0 }
  in_section && /^version[[:space:]]*=/ {
    gsub(/[" ]/, "", $3); print $3; exit
  }
' "$HONK_PACKAGE/src/Cargo.toml")"
[ -n "$HONK_VERSION" ] || {
  echo "::error::无法从 Honk Cargo.toml 读取 workspace version"
  exit 1
}
HONK_GIT_TAG="v$HONK_VERSION"

echo "Honk source: $HONK_REPO@$HONK_REF ($HONK_COMMIT)"
echo "Honk Cargo version: $HONK_VERSION; embedded version tag: $HONK_GIT_TAG"
echo "HONK_VERSION=$HONK_VERSION" >> "$GITHUB_ENV"
echo "HONK_GIT_TAG=$HONK_GIT_TAG" >> "$GITHUB_ENV"
echo "HONK_SOURCE_COMMIT=$HONK_COMMIT" >> "$GITHUB_ENV"

# Honk CO-RE requires kernel BTF and TC/eBPF + NFQUEUE support.
# These are kernel Kconfig symbols, not userspace package selections.
required_kernel=(
  CONFIG_BPF=y
  CONFIG_BPF_SYSCALL=y
  CONFIG_BPF_JIT=y
  CONFIG_NET_CLS=y
  CONFIG_NET_CLS_ACT=y
  CONFIG_NET_CLS_BPF=m
  CONFIG_NET_ACT_BPF=m
  CONFIG_NET_SCH_INGRESS=y
  CONFIG_VETH=m
  CONFIG_NETFILTER_NETLINK_QUEUE=m
  CONFIG_NFT_QUEUE=m
  CONFIG_NF_CONNTRACK=m
)
for item in "${required_kernel[@]}"; do
  key="${item%%=*}"
  sed -i "/^$key=/d; /^# $key is not set$/d" "$KERNEL_CONFIG"
  echo "$item" >> "$KERNEL_CONFIG"
done

# OpenWrt exposes kernel debug/BTF controls as top-level CONFIG_KERNEL_* symbols.
# include/kernel-defaults.mk maps these into the real Linux .config; setting raw
# CONFIG_DEBUG_INFO_* only in target fragments can be overridden by generic config.
required_kernel_options=(
  CONFIG_KERNEL_DEBUG_INFO=y
  CONFIG_KERNEL_DEBUG_INFO_BTF=y
)
for item in "${required_kernel_options[@]}"; do
  key="${item%%=*}"
  sed -i "/^$key=/d; /^# $key is not set$/d" .config
  echo "$item" >> .config
done
key=CONFIG_KERNEL_DEBUG_INFO_REDUCED
sed -i "/^$key=/d; /^# $key is not set$/d" .config
echo "# $key is not set" >> .config

# Include the Honk core, its LuCI app/shared library, built-in-BTF provider,
# and GeoIP/GeoSite databases in the firmware image.
required_packages=(
  CONFIG_PACKAGE_honk=y
  CONFIG_PACKAGE_luci-app-honk=y
  CONFIG_PACKAGE_luci-lib-daeuniverse=y
  CONFIG_PACKAGE_vmlinux-btf-builtin=y
  CONFIG_PACKAGE_v2ray-geoip=y
  CONFIG_PACKAGE_v2ray-geosite=y
)
for item in "${required_packages[@]}"; do
  key="${item%%=*}"
  sed -i "/^$key=/d; /^# $key is not set$/d" .config
  echo "$item" >> .config
done

# Fail early if geodata packages are absent from the selected ImmortalWrt feeds.
GEO_MAKEFILE="$(find "$SRC/feeds" -type f -path '*/v2ray-geodata/Makefile' -print -quit)"
if [ -z "$GEO_MAKEFILE" ]; then
  echo "::error::feeds 中未找到 v2ray-geodata；Honk 运行所需的 GeoIP/GeoSite 包无法满足"
  exit 1
fi
echo "GeoIP/GeoSite package source: $GEO_MAKEFILE"

echo "PT1570-R10 Honk integration prepared."
echo "Kernel BTF/eBPF/NFQUEUE Kconfig fragment enabled."
echo "Packages selected: honk, luci-app-honk, luci-lib-daeuniverse, vmlinux-btf-builtin, v2ray-geoip, v2ray-geosite."
