#!/bin/bash
# Run only inside the rootfs. The host passes the selected packages as arguments.
set -Ee -o pipefail
trap 'echo "Rootfs setup failed in ${BASH_SOURCE[0]}:$LINENO" >&2' ERR
[[ $0 == /packages/rootfs-chroot.sh ]] || { echo "Run this script inside the staged rootfs" >&2; exit 1; }
source /packages/target.sh
fix_rootfs_owners "$1"
camera_key=$8
shift 8
camera_debs=("$@")

ln -sf /run/resolvconf/resolv.conf /etc/resolv.conf

echo "deb http://mirrors.aliyun.com/debian/ bookworm-backports main contrib" >> /etc/apt/sources.list
echo "deb-src http://mirrors.aliyun.com/debian/ bookworm-backports main contrib" >> /etc/apt/sources.list

update_packages

apt-get install -y alsa-utils alsa-ucm-conf || exit 1

echo -e "\033[47;36m ---------- ArmSom -------- \033[0m"
install_packages dialog toilet u-boot-tools edid-decode logrotate

# pip3 install -i https://pypi.tuna.tsinghua.edu.cn/simple setuptools wheel
# pip3 install -i https://pypi.tuna.tsinghua.edu.cn/simple python-periphery Adafruit-Blinka

passwd root <<IEOF
root
root
IEOF

for unit in apt-daily.service apt-daily.timer apt-daily-upgrade.timer apt-daily-upgrade.service; do
    if [[ -f /lib/systemd/system/$unit || -f /etc/systemd/system/$unit ]]; then
        systemctl disable "$unit"
    fi
done

# set localtime
ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
if [[ "$TARGET" == "gnome" ]]; then
    install_packages mpv
    glib-compile-schemas /usr/share/glib-2.0/schemas || exit 1
elif [[ "$TARGET" == "xfce" ]]; then
    install_packages mpv
    if [[ -d /home/armsom/.config ]]; then
        chown -hR armsom:armsom /home/armsom/.config
    fi
    ln -sf /usr/share/backgrounds/armsom/landscape.png /etc/alternatives/desktop-background
elif [[ "$TARGET" == "lxde" ]]; then
    install_packages mpv
    ln -sf /usr/share/backgrounds/armsom/landscape.png /etc/alternatives/desktop-background
elif [ "$TARGET" == "server" ]; then
    install_packages bluez bluez-tools
fi

install_packages /packages/install_packages/*.deb
verify_debs /packages/install_packages/*.deb

apt-get install -y --no-remove /packages/armsom-overlay.deb || exit 1
overlay_sum=$(sha256sum /packages/armsom-overlay.deb) || exit 1
mkdir -p /var/lib/armsom || exit 1
printf '%s\n' "${overlay_sum%% *}" > /var/lib/armsom/overlay-package.sha256 || exit 1
# RK3528/Sige1 uses cfg80211 with the SYN43752 SDIO module.
if [ "$SOC" = "rk3528" ]; then
    install_packages wireless-regdb || exit 1
fi
install_kernel_packages

echo -e "\033[47;36m ----- power management ----- \033[0m"
install_packages pm-utils triggerhappy bsdmainutils
configure_power_key

echo -e "\033[47;36m ----------- RGA  ----------- \033[0m"
install_packages /packages/rga2/*.deb

if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    echo -e "\033[47;36m ------ Setup Video---------- \033[0m"
    install_packages gstreamer1.0-plugins-bad gstreamer1.0-plugins-base gstreamer1.0-plugins-ugly gstreamer1.0-tools gstreamer1.0-alsa \
    gstreamer1.0-plugins-base-apps

    install_packages /packages/mpp/*.deb
    install_packages /packages/gst-rkmpp/*.deb
    install_packages /packages/gstreamer/*.deb
    install_packages /packages/gst-plugins-base1.0/*.deb
    install_packages /packages/gst-plugins-bad1.0/*.deb
    install_packages /packages/gst-plugins-good1.0/*.deb
elif [ "$TARGET" == "server" ]; then
    echo -e "\033[47;36m ------ Setup Video---------- \033[0m"
    install_packages /packages/mpp/*.deb
    install_packages /packages/gst-rkmpp/*.deb
    install_packages v4l-utils || exit 1
    if [[ "$ISP/$ARCH" == rkaiq_rk3576/arm64 || "$ISP/$ARCH" == rkaiq_rk3588/arm64 ]]; then
        # Camera capture, JPEG and H.264/MP4 recording on Server images.
        install_packages gstreamer1.0-tools gstreamer1.0-plugins-base gstreamer1.0-plugins-good gstreamer1.0-plugins-bad || exit 1
    fi
fi

if [[ "$TARGET" == "gnome" ]]; then
    echo -e "\033[47;36m ----- Install Xserver------- \033[0m"
    install_packages /packages/xserver/xserver-xorg-*.deb

    apt-mark hold xserver-xorg-core xserver-xorg-legacy
elif [[ "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    echo -e "\033[47;36m ----- Install Xserver------- \033[0m"
    install_packages /packages/xserver/*.deb

    apt-mark hold xserver-common xserver-xorg-core xserver-xorg-legacy
fi

if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    if [ "$SOC" = "rk3528" ]; then
        install_packages /packages/xserver/utgard-450/armsom-rk3528-glamor_1.0_arm64.deb || exit 1
    fi
    echo -e "\033[47;36m ----- Install Camera ------- \033[0m"
    install_packages cheese v4l-utils
    install_packages /packages/libv4l/*.deb
    install_packages /packages/cheese/*.deb

    echo -e "\033[47;36m ----- Wayland/Weston ------- \033[0m"
    install_packages libseat-dev
    install_packages /packages/weston/*.deb
    install_packages /packages/wayland/*.deb

    echo -e "\033[47;36m -------     ibus    -------- \033[0m"
    install_packages ibus ibus-libpinyin

    # PulseAudio owns the desktop audio outputs and the BlueZ media endpoints.
    install_packages pulseaudio pulseaudio-module-bluetooth pulseaudio-utils pavucontrol || exit 1
    apt purge -f -y pipewire-pulse || exit 1


    echo -e "\033[47;36m ------ update chromium ----- \033[0m"
    install_packages /packages/chromium/*.deb
fi

echo -e "\033[47;36m ------- Install libdrm ------ \033[0m"
install_packages /packages/libdrm/*.deb

# Install the desktop test packages separately from armsom-overlay.
if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    if compgen -G "/packages/armsom/*.deb" >/dev/null; then
        echo -e "\033[47;36m -------- armsom-test --------- \033[0m"
        install_packages libqt5gui5 qtmultimedia5-dev libqt5multimedia5 libqt5multimediawidgets5

        install_packages /packages/armsom/*.deb
    fi
fi

if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    echo -e "\033[47;36m ------ libdrm-cursor -------- \033[0m"
    install_packages /packages/libdrm-cursor/*.deb

    echo -e "\033[47;36m --------  blueman  ---------- \033[0m"
    echo exit 101 > /usr/sbin/policy-rc.d
    chmod +x /usr/sbin/policy-rc.d
    install_packages blueman
    rm -f /usr/sbin/policy-rc.d

    install_packages /packages/blueman/*.deb

    if [ "$VERSION" == "debug" ]; then
        echo -e "\033[47;36m ------ Install glmark2 ------ \033[0m"
        install_packages /packages/glmark2/*.deb
    fi
fi

if [ -e "/usr/lib/aarch64-linux-gnu" ]; then
    echo -e "\033[47;36m ------- move rknpu2 --------- \033[0m"
    mv /packages/rknpu2/rknpu2.tar  /
fi

echo -e "\033[47;36m ----- Install rktoolkit ----- \033[0m"
install_packages /packages/rktoolkit/*.deb

if [[ "$TARGET" == "gnome" || "$TARGET" == "xfce" || "$TARGET" == "lxde" ]]; then
    echo -e "\033[47;36m Install Chinese fonts.................... \033[0m"
    # Uncomment en_US.UTF-8 for inclusion in generation
    sed -i 's/^# *\(en_US.UTF-8\)/\1/' /etc/locale.gen
    echo "LANG=en_US.UTF-8" >> /etc/default/locale

    # Generate locale
    locale-gen
fi

install_packages ttf-wqy-zenhei fonts-aenigma
install_packages xfonts-intl-chinese

configure_server_console
configure_time

if [ "${#camera_debs[@]}" -gt 0 ]; then
    apt-get install -y --no-remove --no-install-recommends "${camera_debs[@]/#//packages/camera/}" \
        gstreamer1.0-tools /packages/mpp/librockchip-mpp1_*.deb \
        /packages/gst-rkmpp/gstreamer1.0-rockchip1_*.deb || exit 1
    # Check the plugin ABI without caching the build host's lack of an MPP encoder.
    GST_PLUGIN_SYSTEM_PATH_1_0='' GST_REGISTRY=/packages/camera-registry.bin \
        gst-inspect-1.0 /usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstrockchipmpp.so \
        > /packages/camera-mpp.log 2>&1 || { cat /packages/camera-mpp.log >&2; exit 1; }
fi

if [ -n "$camera_key" ]; then
    mkdir -p /var/lib/armsom || exit 1
    printf '%s\n' "$camera_key" > /var/lib/armsom/camera-packages.sha256 || exit 1
fi

hold_upgradable_packages
configure_network_services
trim_dri_drivers
rm -rf -- /sha256sum*
finish_rootfs
