#!/bin/bash
set -e -o pipefail
cd -- "$(dirname -- "$0")"
source ../device/rockchip/common/data/armsom-rootfs/host.sh

# Directory contains the target rootfs
TARGET_ROOTFS_DIR="binary"

if [[ -z $SOC ]]; then
    echo "---------------------------------------------------------"
    echo "please enter soc number:"
    echo "请输入要构建CPU的序号:"
    echo "[0] Exit Menu"
    echo "[1] rk3128"
    echo "[2] rk3528"
    echo "[3] rk3562"
    echo "[4] rk3566/rk3568"
    echo "[5] rk3576"
    echo "[6] rk3588/rk3588s"
    echo "---------------------------------------------------------"
    read -r input

    case $input in
        0)  exit ;;
        1)  SOC=rk3128 ;;
        2)  SOC=rk3528 ;;
        3)  SOC=rk3562 ;;
        4)  SOC=rk356x ;;
        5)  SOC=rk3576 ;;
        6)  SOC=rk3588 ;;
        *)  echo 'input soc number error, exit !'
            exit 1;;
    esac
    echo -e "\033[47;36m set SOC=$SOC...... \033[0m"
fi

if [[ -z $TARGET ]]; then
    echo "---------------------------------------------------------"
    echo "please enter TARGET version number:"
    echo "[0] Exit Menu"
    echo "[1] xfce"
    echo "[2] lxde"
    echo "[3] gnome"
    echo "[4] server"
    echo "---------------------------------------------------------"
    read -r input

    case $input in
        0)  exit ;;
        1)  TARGET=xfce ;;
        2)  TARGET=lxde ;;
        3)  TARGET=gnome ;;
        4)  TARGET=server ;;
        *)  echo -e "\033[47;36m input TARGET version number error, exit ! \033[0m"
            exit 1;;
    esac
    echo -e "\033[47;36m set TARGET=$TARGET...... \033[0m"
fi

case "${ARCH:-$1}" in
    arm|arm32|armhf)
        ARCH=armhf
        ;;
    *)
        ARCH=arm64
        ;;
esac

echo -e "\033[47;36m Building for $ARCH \033[0m"

camera_key=
camera_debs=()
source ./camera-packages.sh
select_camera_packages "$SOC" "$ARCH" "$TARGET" || exit 1

overlay_debs=(packages/arm64/armsom/armsom-overlay_*_arm64.deb)
if [[ ${#overlay_debs[@]} != 1 || ! -f ${overlay_debs[0]} ]]; then
    echo 'Expected one packages/arm64/armsom/armsom-overlay_*_arm64.deb' >&2
    exit 1
fi

VERSION=${VERSION:-release}
echo "Building $TARGET for $SOC ($VERSION)"
case "$TARGET" in
    gnome|xfce|lxde|server) ;;
    *) echo "Unsupported Debian target: $TARGET" >&2; exit 1 ;;
esac
rootfs_select_packages debian
rootfs_extract linaro-bookworm-"$TARGET"-"$ARCH"-alip-*.tar.gz
rootfs_stage_packages

# Stage the shared menu separately from the desktop-only production test packages.
if [[ $ARCH == arm64 ]]; then
    sudo mv -- "$TARGET_ROOTFS_DIR/packages/armsom/${overlay_debs[0]##*/}" "$TARGET_ROOTFS_DIR/packages/armsom-overlay.deb"
else
    sudo install -m 0644 -- "${overlay_debs[0]}" "$TARGET_ROOTFS_DIR/packages/armsom-overlay.deb"
fi

# overlay folder
sudo cp -rpf overlay/* "$TARGET_ROOTFS_DIR/"
if [[ "$TARGET" == "gnome" ]]; then
    sudo install -D -m 0644 ../device/rockchip/common/data/armsom-gnome/90_armsom-power.gschema.override \
        "$TARGET_ROOTFS_DIR/usr/share/glib-2.0/schemas/90_armsom-power.gschema.override"
fi
case "$TARGET" in
    gnome|xfce|lxde)
        policy=etc/wireplumber/bluetooth.lua.d/80-pulseaudio-bluetooth.lua
        sudo install -D -m 0644 "overlay-desktop/$policy" "$TARGET_ROOTFS_DIR/$policy"
        ;;
esac
if [ "$SOC/$ARCH/$TARGET" = rk3528/arm64/xfce ]; then
    sudo cp -R overlay-rk3528-utgard-450-xfce/. "$TARGET_ROOTFS_DIR/"
fi

# overlay-firmware folder
sudo cp -rpf overlay-firmware/* "$TARGET_ROOTFS_DIR/"

# overlay-debug folder
# adb, video, camera  test file
if [ "$VERSION" == "debug" ]; then
    sudo cp -rpf overlay-debug/* "$TARGET_ROOTFS_DIR/"
fi

sudo bash "$ROOTFS_DATA/armsom-init/install.sh" "$TARGET_ROOTFS_DIR" \
    "$SOC" "$ARCH" "$TARGET" "$VERSION"

rootfs_chroot "$camera_key" "${camera_debs[@]}"

TARGET="$TARGET" SOC="$SOC" ./mk-image.sh
