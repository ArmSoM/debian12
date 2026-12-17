#!/bin/bash -e

# Directory contains the target rootfs
TARGET_ROOTFS_DIR="binary"

if [ ! $SOC ]; then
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
    read input

    case $input in
        0)  exit ;;
        1)  SOC=rk3128 ;;
        2)  SOC=rk3528 ;;
        3)  SOC=rk3562 ;;
        4)  SOC=rk356x ;;
        5)  SOC=rk3576 ;;
        6)  SOC=rk3588 ;;
        *)  echo 'input soc number error, exit !'
            exit;;
    esac
    echo -e "\033[47;36m set SOC=$SOC...... \033[0m"
fi

if [ ! $TARGET ]; then
    echo "---------------------------------------------------------"
    echo "please enter TARGET version number:"
    echo "[0] Exit Menu"
    echo "[1] xfce"
    echo "[2] lxde"
    echo "[3] gnome"
    echo "[4] server"
    echo "---------------------------------------------------------"
    read input

    case $input in
        0)  exit ;;
        1)  TARGET=xfce ;;
        2)  TARGET=lxde ;;
        3)  TARGET=gnome ;;
        4)  TARGET=server ;;
        *)  echo -e "\033[47;36m input TARGET version number error, exit ! \033[0m"
            exit;;
    esac
    echo -e "\033[47;36m set TARGET=$TARGET...... \033[0m"
fi

install_packages() {
    case $SOC in
        rk3399|rk3399pro)
        MALI=midgard-t86x-r18p0
        MALI_PKG=libmali-*$MALI*-x11*
        ISP=rkisp
        ;;
        rk3328|rk3528)
        MALI=utgard-450
        MALI_PKG=libmali-*$MALI*-x11*
        ISP=rkisp
        MIRROR=carp-rk352x
        ;;
        rk3128|rk3036)
        MALI=utgard-400
        MALI_PKG=libmali-*$MALI*-x11*
        ISP=rkisp
        ;;
        rk3562)
        MALI=bifrost-g52-g13p0
        MALI_PKG=libmali-*$MALI*-x11-wayland-gbm*
        ISP=rkaiq_rk3562
        MIRROR=carp-rk356x
        ;;
        rk356x|rk3566|rk3568)
        MALI=bifrost-g52-g13p0
        MALI_PKG=libmali-*$MALI*-x11-wayland-gbm*
        ISP=rkaiq_rk3568
        MIRROR=carp-rk356x
        ;;
        rk3576)
        MALI=bifrost-g52-g13p0
        MALI_PKG=libmali-*$MALI*-x11-wayland-gbm*
        ISP=rkaiq_rk3576
        ;;
        rk3588|rk3588s)
        MALI=valhall-g610-g24p0
        MALI_PKG=libmali-*$MALI*-x11-wayland-gbm*
        ISP=rkaiq_rk3588
        MIRROR=carp-rk3588
        ;;
    esac
}

case "${ARCH:-$1}" in
    arm|arm32|armhf)
        ARCH=armhf
        ;;
    *)
        ARCH=arm64
        ;;
esac

echo -e "\033[47;36m Building for $ARCH \033[0m"

source ./camera-packages.sh
select_camera_packages "$SOC" "$ARCH" "$TARGET" || exit 1

overlay_debs=(packages/arm64/armsom/armsom-overlay_*_arm64.deb)
if [[ ${#overlay_debs[@]} != 1 || ! -f ${overlay_debs[0]} ]]; then
    echo 'Expected one packages/arm64/armsom/armsom-overlay_*_arm64.deb' >&2
    exit 1
fi

if [ ! $VERSION ]; then
    VERSION="release"
fi

echo -e "\033[47;36m Building for $VERSION \033[0m"

if [ ! -e linaro-bookworm-$TARGET-$ARCH-alip-*.tar.gz ]; then
    echo "\033[41;36m Run mk-base-debian.sh first \033[0m"
    exit -1
fi

echo -e "\033[47;36m Extract image \033[0m"
sudo rm -rf $TARGET_ROOTFS_DIR
sudo tar -xpf linaro-bookworm-$TARGET-$ARCH-alip-*.tar.gz

# packages folder
sudo mkdir -p $TARGET_ROOTFS_DIR/packages
sudo cp -rpf packages/$ARCH/* $TARGET_ROOTFS_DIR/packages

# Stage the shared menu separately from the desktop-only production test packages.
if [[ $ARCH == arm64 ]]; then
    sudo mv -- "$TARGET_ROOTFS_DIR/packages/armsom/${overlay_debs[0]##*/}" "$TARGET_ROOTFS_DIR/packages/armsom-overlay.deb"
else
    sudo install -m 0644 -- "${overlay_debs[0]}" "$TARGET_ROOTFS_DIR/packages/armsom-overlay.deb"
fi

#GPU/CAMERA packages folder
install_packages
sudo mkdir -p $TARGET_ROOTFS_DIR/packages/install_packages
sudo cp -rpfv packages/$ARCH/libmali/$MALI_PKG.deb $TARGET_ROOTFS_DIR/packages/install_packages
sudo cp -rpfv packages/$ARCH/${ISP:0:5}/camera_engine_$ISP*.deb $TARGET_ROOTFS_DIR/packages/install_packages

#linux kernel deb
kernel_headers=(../linux-headers-*.deb)
if [ -f "${kernel_headers[0]}" ]; then
    [ "${#kernel_headers[@]}" = 1 ] || { echo "Expected exactly one kernel headers DEB" >&2; exit 1; }
    Image_Deb=$(basename "${kernel_headers[0]}")
    [ -f "../${Image_Deb/headers/image}" ] || { echo "Matching kernel image DEB missing" >&2; exit 1; }
    sudo mkdir -p $TARGET_ROOTFS_DIR/var/lib/armsom/kernel-packages
    sudo touch $TARGET_ROOTFS_DIR/boot/build-host
    sudo cp -vrpf ../${Image_Deb} $TARGET_ROOTFS_DIR/var/lib/armsom/kernel-packages
    sudo cp -vrpf ../${Image_Deb/headers/image} $TARGET_ROOTFS_DIR/var/lib/armsom/kernel-packages
fi

# overlay folder
sudo cp -rpf overlay/* $TARGET_ROOTFS_DIR/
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
sudo cp -rpf overlay-firmware/* $TARGET_ROOTFS_DIR/

# overlay-debug folder
# adb, video, camera  test file
if [ "$VERSION" == "debug" ]; then
    sudo cp -rpf overlay-debug/* $TARGET_ROOTFS_DIR/
fi

# Prevent dpkg interactive dialogues
export DEBIAN_FRONTEND=noninteractive

echo -e "\033[47;36m Change root.....................\033[0m"
ID=$(stat --format %u $TARGET_ROOTFS_DIR)

cat << EOF | sudo chroot $TARGET_ROOTFS_DIR

# Fixup owners
if [ "$ID" -ne 0 ]; then
    find / -user $ID -exec chown -h 0:0 {} \;
fi
for u in \$(ls /home/); do
    chown -h -R \$u:\$u /home/\$u
done

ln -sf /run/resolvconf/resolv.conf /etc/resolv.conf

echo "deb http://mirrors.aliyun.com/debian/ bookworm-backports main contrib" >> /etc/apt/sources.list
echo "deb-src http://mirrors.aliyun.com/debian/ bookworm-backports main contrib" >> /etc/apt/sources.list

export LC_ALL=C.UTF-8

# Avoid long APT stalls; retain normal signature, TLS and date checks.
printf '%s\n' 'Acquire::http::Timeout "15";' 'Acquire::https::Timeout "15";' \
    'Acquire::Retries "1";' > /etc/apt/apt.conf.d/80armsom-network
apt-get -o APT::Update::Error-Mode=any update || exit 1
apt-get upgrade -y

export APT_INSTALL="apt-get install -fy --allow-downgrades"
apt-get install -y alsa-utils alsa-ucm-conf || exit 1

echo -e "\033[47;36m ---------- ArmSom -------- \033[0m"
\${APT_INSTALL} dialog toilet u-boot-tools edid-decode logrotate

# pip3 install -i https://pypi.tuna.tsinghua.edu.cn/simple setuptools wheel
# pip3 install -i https://pypi.tuna.tsinghua.edu.cn/simple python-periphery Adafruit-Blinka

passwd root <<IEOF
root
root
IEOF

systemctl disable apt-daily.service
systemctl disable apt-daily.timer

systemctl disable apt-daily-upgrade.timer
systemctl disable apt-daily-upgrade.service

# set localtime
ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
if [[ "$TARGET" == "gnome" ]]; then
    \${APT_INSTALL} mpv 
    # Keep AC-powered boards awake; users can enable idle suspend in Settings.
    printf '%s\n' '[org.gnome.settings-daemon.plugins.power]' \
        "sleep-inactive-ac-type='nothing'" \
        > /usr/share/glib-2.0/schemas/90_armsom-power.gschema.override || exit 1
    glib-compile-schemas /usr/share/glib-2.0/schemas || exit 1
    #Desktop background picture
    # ln -sf /usr/share/images/desktop-base/armsom-wallpaper.png /etc/alternatives/desktop-background
elif [[ "$TARGET" == "xfce" ]]; then
    \${APT_INSTALL} mpv
    #Desktop background picture
    chown -hR armsom:armsom /home/armsom/.config
    ln -sf /usr/share/images/desktop-base/armsom-wallpaper.png /etc/alternatives/desktop-background
elif [[ "$TARGET" == "lxde" ]]; then
    \${APT_INSTALL} mpv
    #Desktop background picture
    # ln -sf /usr/share/desktop-base/images/armsom-wallpaper.png 
elif [ "$TARGET" == "server" ]; then
    \${APT_INSTALL} bluez bluez-tools
fi

\${APT_INSTALL} /packages/install_packages/*.deb

apt-get install -y --no-remove /packages/armsom-overlay.deb || exit 1
overlay_sum=\$(sha256sum /packages/armsom-overlay.deb) || exit 1
mkdir -p /var/lib/armsom || exit 1
printf '%s\n' "\${overlay_sum%% *}" > /var/lib/armsom/overlay-package.sha256 || exit 1
# RK3528/Sige1 uses cfg80211 with the SYN43752 SDIO module.
if [ "$SOC" = "rk3528" ]; then
    \${APT_INSTALL} wireless-regdb || exit 1
fi
if ls /var/lib/armsom/kernel-packages/*.deb >/dev/null 2>&1; then
    \${APT_INSTALL} /var/lib/armsom/kernel-packages/*.deb || exit 1
fi

echo -e "\033[47;36m ----- power management ----- \033[0m"
\${APT_INSTALL} pm-utils triggerhappy bsdmainutils
cp /etc/Powermanager/triggerhappy.service  /lib/systemd/system/triggerhappy.service
sed -i "s/#HandlePowerKey=.*/HandlePowerKey=ignore/" /etc/systemd/logind.conf

echo -e "\033[47;36m ----------- RGA  ----------- \033[0m"
\${APT_INSTALL} /packages/rga2/*.deb


if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    echo -e "\033[47;36m ------ Setup Video---------- \033[0m"
    \${APT_INSTALL} gstreamer1.0-plugins-bad gstreamer1.0-plugins-base gstreamer1.0-plugins-ugly gstreamer1.0-tools gstreamer1.0-alsa \
    gstreamer1.0-plugins-base-apps

    \${APT_INSTALL} /packages/mpp/*
    \${APT_INSTALL} /packages/gst-rkmpp/*.deb
    \${APT_INSTALL} /packages/gstreamer/*.deb
    \${APT_INSTALL} /packages/gst-plugins-base1.0/*.deb
    \${APT_INSTALL} /packages/gst-plugins-bad1.0/*.deb
    \${APT_INSTALL} /packages/gst-plugins-good1.0/*.deb
elif [ "$TARGET" == "server" ]; then
    echo -e "\033[47;36m ------ Setup Video---------- \033[0m"
    \${APT_INSTALL} /packages/mpp/*
    \${APT_INSTALL} /packages/gst-rkmpp/*.deb
    \${APT_INSTALL} v4l-utils || exit 1
    if [[ "$ISP/$ARCH" == rkaiq_rk3576/arm64 || "$ISP/$ARCH" == rkaiq_rk3588/arm64 ]]; then
        # Camera capture, JPEG and H.264/MP4 recording on Server images.
        \${APT_INSTALL} gstreamer1.0-tools gstreamer1.0-plugins-base gstreamer1.0-plugins-good gstreamer1.0-plugins-bad || exit 1
    fi
fi

if [[ "$TARGET" == "gnome" ]]; then
    echo -e "\033[47;36m ----- Install Xserver------- \033[0m"
    \${APT_INSTALL} /packages/xserver/xserver-xorg-*.deb

    apt-mark hold xserver-xorg-core xserver-xorg-legacy
elif [[ "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    echo -e "\033[47;36m ----- Install Xserver------- \033[0m"
    \${APT_INSTALL} /packages/xserver/*.deb

    apt-mark hold xserver-common xserver-xorg-core xserver-xorg-legacy
fi

if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    if [ "$SOC" = "rk3528" ]; then
        \${APT_INSTALL} /packages/xserver/utgard-450/armsom-rk3528-glamor_1.0_arm64.deb || exit 1
    fi
    echo -e "\033[47;36m ----- Install Camera ------- \033[0m"
    \${APT_INSTALL} cheese v4l-utils
    \${APT_INSTALL} /packages/libv4l/*.deb
    \${APT_INSTALL} /packages/cheese/*.deb

    echo -e "\033[47;36m ----- Wayland/Weston ------- \033[0m"
    \${APT_INSTALL} libseat-dev
    \${APT_INSTALL} /packages/weston/*.deb
    \${APT_INSTALL} /packages/wayland/*.deb

    echo -e "\033[47;36m -------     ibus    -------- \033[0m"
    \${APT_INSTALL} ibus ibus-libpinyin

    # PulseAudio owns the desktop audio outputs and the BlueZ media endpoints.
    \${APT_INSTALL} pulseaudio pulseaudio-module-bluetooth pulseaudio-utils pavucontrol || exit 1
    apt purge -f -y pipewire-pulse || exit 1

    # echo -e "\033[47;36m ------ Install openbox ----- \033[0m"
    # \${APT_INSTALL} /packages/openbox/*.deb

    echo -e "\033[47;36m ------ update chromium ----- \033[0m"
    \${APT_INSTALL} /packages/chromium/*.deb
fi

echo -e "\033[47;36m ------- Install libdrm ------ \033[0m"
\${APT_INSTALL} /packages/libdrm/*.deb

# ==================== 新增：armsom-test 安装逻辑 ====================
if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    if [ -d "/packages/armsom" ]; then
        echo -e "\033[47;36m -------- armsom-test --------- \033[0m"
        # 1. 先通过 apt 安装官方源里的 Qt5 多媒体依赖项
        \${APT_INSTALL} libqt5gui5 qtmultimedia5-dev libqt5multimedia5 libqt5multimediawidgets5
        
        # 2. 再通过 apt 自动搜寻安装本地 /packages/armsom/ 下的所有 deb 包
        \${APT_INSTALL} /packages/armsom/*.deb
    fi
fi
# ===================================================================

if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    echo -e "\033[47;36m ------ libdrm-cursor -------- \033[0m"
    \${APT_INSTALL} /packages/libdrm-cursor/*.deb

    echo -e "\033[47;36m --------  blueman  ---------- \033[0m"
    \${APT_INSTALL} blueman
    echo exit 101 > /usr/sbin/policy-rc.d
    chmod +x /usr/sbin/policy-rc.d
    \${APT_INSTALL} blueman
    rm -f /usr/sbin/policy-rc.d

    \${APT_INSTALL} /packages/blueman/*.deb

    if [ "$VERSION" == "debug" ]; then
    echo -e "\033[47;36m ------ Install glmark2 ------ \033[0m"
    \${APT_INSTALL} /packages/glmark2/*.deb
    fi
fi

if [ -e "/usr/lib/aarch64-linux-gnu" ] ;
then
echo -e "\033[47;36m ------- move rknpu2 --------- \033[0m"
mv /packages/rknpu2/rknpu2.tar  /
fi

echo -e "\033[47;36m ----- Install rktoolkit ----- \033[0m"
\${APT_INSTALL} /packages/rktoolkit/*.deb

if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    echo -e "\033[47;36m Install Chinese fonts.................... \033[0m"
    # Uncomment en_US.UTF-8 for inclusion in generation
    sed -i 's/^# *\(en_US.UTF-8\)/\1/' /etc/locale.gen
    echo "LANG=en_US.UTF-8" >> /etc/default/locale

    # Generate locale
    locale-gen
fi

\${APT_INSTALL} ttf-wqy-zenhei fonts-aenigma
\${APT_INSTALL} xfonts-intl-chinese

# HACK debian11.3 to fix bug
#\${APT_INSTALL} fontconfig --reinstall

# HACK to disable the kernel logo on bootup
#sed -i "/exit 0/i \ echo 3 > /sys/class/graphics/fb0/blank" /etc/rc.local

# ArmSoM server images: expose the local text login on the display.
# This block runs inside the image chroot, never on the build host.
if [ "$TARGET" = server ]; then
    \${APT_INSTALL} kbd || exit 1
    systemctl set-default multi-user.target || exit 1
    systemctl mask bootanim.service || exit 1
    systemctl unmask getty@tty1.service || exit 1
    systemctl enable getty@tty1.service || exit 1
    chvt_path=\$(command -v chvt) || exit 1
    mkdir -p /etc/systemd/system/getty@tty1.service.d || exit 1
    printf '%s\n' '[Service]' 'TTYVTDisallocate=yes' \
        "ExecStartPre=-\${chvt_path} 1" \
        > /etc/systemd/system/getty@tty1.service.d/armsom-server-console.conf || exit 1
fi

# Use the distro time client on both new and cached base rootfs tarballs.
\${APT_INSTALL} --purge systemd-timesyncd || exit 1
systemctl unmask systemd-timesyncd.service || exit 1
systemctl enable systemd-timesyncd.service || exit 1
mkdir -p /usr/lib/systemd/timesyncd.conf.d || exit 1
printf '%s\n' '[Time]' 'NTP=ntp.aliyun.com time.cloudflare.com ntp.ubuntu.com' \
    > /usr/lib/systemd/timesyncd.conf.d/20-armsom.conf || exit 1
ln -snf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
printf '%s\n' Asia/Shanghai > /etc/timezone

if [ "${#camera_debs[@]}" -gt 0 ]; then
    apt-get install -y --no-remove --no-install-recommends $(printf ' /packages/camera/%q' "${camera_debs[@]}") \
        gstreamer1.0-tools /packages/mpp/librockchip-mpp1_*.deb \
        /packages/gst-rkmpp/gstreamer1.0-rockchip1_*.deb || exit 1
    # Check the plugin ABI without caching the build host's lack of an MPP encoder.
    GST_PLUGIN_SYSTEM_PATH_1_0= GST_REGISTRY=/packages/camera-registry.bin \
        gst-inspect-1.0 /usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstrockchipmpp.so \
        > /packages/camera-mpp.log 2>&1 || { cat /packages/camera-mpp.log >&2; exit 1; }
fi

if [ -n "$camera_key" ]; then
    mkdir -p /var/lib/armsom || exit 1
    printf '%s\n' '$camera_key' > /var/lib/armsom/camera-packages.sha256 || exit 1
fi

# mark package to hold
apt list --upgradable | cut -d/ -f1 | xargs apt-mark hold

#---------------Custom Script--------------
systemctl mask systemd-networkd-wait-online.service
systemctl mask NetworkManager-wait-online.service
systemctl disable hostapd
systemctl enable wifibt-init
rm /lib/systemd/system/wpa_supplicant@.service

#---------------Clean--------------
if [ -e "/usr/lib/arm-linux-gnueabihf/dri" ] ;
then
    # Only preload libdrm-cursor for X
    sed -i "1aexport LD_PRELOAD=/usr/lib/arm-linux-gnueabihf/libdrm-cursor.so.1" /usr/bin/X
    cd /usr/lib/arm-linux-gnueabihf/dri/
    cp kms_swrast_dri.so swrast_dri.so rockchip_dri.so /
    rm /usr/lib/arm-linux-gnueabihf/dri/*.so
    mv /*.so /usr/lib/arm-linux-gnueabihf/dri/
elif [ -e "/usr/lib/aarch64-linux-gnu/dri" ];
then
    # Only preload libdrm-cursor for X
    sed -i "1aexport LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libdrm-cursor.so.1" /usr/bin/X
    cd /usr/lib/aarch64-linux-gnu/dri/
    cp kms_swrast_dri.so swrast_dri.so rockchip_dri.so /
    rm /usr/lib/aarch64-linux-gnu/dri/*.so
    mv /*.so /usr/lib/aarch64-linux-gnu/dri/
    rm /etc/profile.d/qt.sh
fi
cd -

// fix: MACAddressPolicy 
truncate -s 0 /etc/machine-id
truncate -s 0 /var/lib/dbus/machine-id 2>/dev/null || true

rm -rf /var/lib/apt/lists/*
rm -rf /var/cache/
rm -rf /packages/
rm -rf /boot/*
rm -rf /sha256sum*

EOF

TARGET=$TARGET SOC=$SOC ./mk-image.sh 
