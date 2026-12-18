#!/bin/bash
set -e
cd -- "$(dirname -- "$0")"
exec bash ../device/rockchip/common/data/armsom-rootfs/image.sh linaro
