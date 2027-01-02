#!/usr/bin/env bash
set -euo pipefail
# LEDE master lacks the H5000M profile. Keep this target and its packages isolated.
base=$PWD
mkdir h5000m-source
cd h5000m-source
fetch_source() {
  local repo=$1 sha=$2 dest=$3
  mkdir -p "$dest"
  curl -fsSL --retry 4 "https://codeload.github.com/$repo/tar.gz/$sha" |
    tar -xz --strip-components=1 -C "$dest"
  test -s "$dest/${4:-Makefile}"
}
git init -q
git fetch --depth=1 https://github.com/immortalwrt/immortalwrt.git 5743a9883e8ee24c1a9851c1bf32d02bbbe619a3
git checkout --detach FETCH_HEAD
grep -Fx 'define Device/hiveton_h5000m' target/linux/mediatek/image/filogic.mk
fetch_source FAN789/luci-app-h5000m-fancontrol 9eaf2524830eae7e17139983713fd22eb3c2d14a package/luci-app-h5000m-fancontrol
fetch_source FAN789/luci-app-h5000m-netmode c6710f8fb536c84a6e8506d4acdaae4e8c763568 package/luci-app-h5000m-netmode
fetch_source lonelysix-editor/luci-app-modemwebui 49fe24de940ccadf0d3d86daccedf9ad62b23e0b package/modemwebui-feed luci-app-modemwebui/Makefile
test -s package/modemwebui-feed/luci-app-modemwebui/usr/bin/webuiserver
echo 'src-git qmodem https://github.com/FUjr/QModem.git^c3d231c8eb3b892785b215e7e988718eba4bdfe2' >> feeds.conf.default
./scripts/feeds update -a
./scripts/feeds install -a -p qmodem
./scripts/feeds install -a

# Keep sbwml's LuCI, geo2txt and patched MosDNS core together.
fetch_source sbwml/luci-app-mosdns a8a6caffe04167dbb17407a63463eb4ce7243873 package/mosdns-suite luci-app-mosdns/Makefile
for pkg in mosdns geo2txt luci-app-mosdns; do
  test -s "package/mosdns-suite/$pkg/Makefile"
  for link in package/feeds/*/"$pkg"; do
    if [[ -L "$link" ]]; then unlink "$link"; fi
  done
done

profile=TARGET_mediatek_filogic_DEVICE_hiveton_h5000m
packages=(luci luci-compat luci-lua-runtime qmodem luci-app-qmodem-next
          luci-app-modemwebui luci-app-h5000m-fancontrol luci-app-h5000m-netmode
          luci-app-passwall sing-box hysteria xray-core
          luci-app-mosdns mosdns geo2txt
          kmod-hwmon-pwmfan kmod-usb-net-cdc-mbim)
{
  echo CONFIG_TARGET_mediatek=y
  echo CONFIG_TARGET_mediatek_filogic=y
  echo "CONFIG_${profile}=y"
  echo CONFIG_TARGET_ROOTFS_SQUASHFS=y
  echo CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox=y
  echo CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Hysteria=y
  echo CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y
  echo CONFIG_LUCI_LANG_zh_Hans=y
  printf 'CONFIG_PACKAGE_%s=y\n' "${packages[@]}"
} > .config
make defconfig
grep -Fx "CONFIG_${profile}=y" .config
for pkg in "${packages[@]}"; do
  grep -Fx "CONFIG_PACKAGE_${pkg}=y" .config || { echo "Missing package: $pkg"; exit 1; }
done
make -j8 download
make -j"$(nproc)" || make -j1 V=s

cd bin/targets/mediatek/filogic
images=(*h5000m*squashfs-sysupgrade.bin)
manifests=(*h5000m*.manifest)
test -s "${images[0]}"
test -s "${manifests[0]}"
for pkg in "${packages[@]}"; do
  awk -v p="$pkg" '$1==p {found=1} END {exit !found}' "${manifests[0]}" ||
    { echo "Missing from firmware: $pkg"; exit 1; }
done
mkdir "$base/h5000m-output"
cp "${images[@]}" "${manifests[@]}" *.buildinfo "$base/h5000m-output/"
cd "$base/h5000m-output"
sha256sum *.bin > SHA256SUMS
