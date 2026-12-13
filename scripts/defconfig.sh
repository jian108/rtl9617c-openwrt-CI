#!/usr/bin/env bash
# Run make defconfig once, then verify target/subtarget/profile selection.
set -euo pipefail

SRC="${1:-$(pwd)}"
cd "$SRC"

make defconfig

grep -q '^CONFIG_TARGET_rtl9617c=y' .config || {
  echo "::error::目标平台未选中 CONFIG_TARGET_rtl9617c"; exit 1; }
grep -q '^CONFIG_TARGET_rtl9617c_generic=y' .config || {
  echo "::error::Subtarget 未选中 CONFIG_TARGET_rtl9617c_generic"; exit 1; }

N=$(grep -c '^CONFIG_TARGET_rtl9617c_generic_DEVICE_.*=y' .config || true)
if [ "$N" -ne 1 ]; then
  echo "::error::应只选中 1 个机型，实际 $N 个"
  grep '^CONFIG_TARGET_rtl9617c_generic_DEVICE_' .config || true
  exit 1
fi

echo "配置校验通过: $(grep '^CONFIG_TARGET_rtl9617c_generic_DEVICE_.*=y' .config)"

# Honk must survive Kconfig resolution. Do not spend another long firmware
# build if make defconfig silently drops it or one of its companion packages.
required_honk_packages=(
  CONFIG_PACKAGE_honk
  CONFIG_PACKAGE_luci-app-honk
  CONFIG_PACKAGE_luci-lib-daeuniverse
  CONFIG_PACKAGE_vmlinux-btf-builtin
  CONFIG_PACKAGE_v2ray-geoip
  CONFIG_PACKAGE_v2ray-geosite
)
missing=0
for symbol in "${required_honk_packages[@]}"; do
  value="$(grep -E "^(${symbol}=|# ${symbol} is not set)" .config | tail -1 || true)"
  if [ "$value" != "${symbol}=y" ]; then
    echo "::error::make defconfig 后 Honk 必需包未保持启用: ${symbol}; 当前值: ${value:-未定义}"
    missing=1
  else
    echo "Honk config OK: $value"
  fi
done
required_kernel_options=(
  CONFIG_KERNEL_DEBUG_INFO
  CONFIG_KERNEL_DEBUG_INFO_BTF
)
for symbol in "${required_kernel_options[@]}"; do
  value="$(grep -E "^(${symbol}=|# ${symbol} is not set)" .config | tail -1 || true)"
  if [ "$value" != "${symbol}=y" ]; then
    echo "::error::内核 BTF 前置配置缺失: ${symbol}; 当前值: ${value:-未定义}"
    missing=1
  else
    echo "Kernel BTF config OK: $value"
  fi
done
if grep -q '^CONFIG_KERNEL_DEBUG_INFO_REDUCED=y' .config; then
  echo "::error::CONFIG_KERNEL_DEBUG_INFO_REDUCED=y 与完整 BTF 类型信息冲突"
  missing=1
fi
if [ "$missing" -ne 0 ]; then
  echo "::error::Honk package selection failed; stop before toolchain/firmware compilation."
  exit 1
fi
