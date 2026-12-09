#!/bin/bash

export DISPLAY="${DISPLAY:-:0.0}"
export GST_GL_PLATFORM="${GST_GL_PLATFORM:-egl}"
export GST_GL_API="${GST_GL_API:-gles2}"

echo "Start UVC Camera M-JPEG Preview!"

if [ -d /usr/lib/arm-linux-gnueabihf ]; then
    gst_plugin_dir=/usr/lib/arm-linux-gnueabihf/gstreamer-1.0
else
    gst_plugin_dir=/usr/lib/aarch64-linux-gnu/gstreamer-1.0
fi
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$gst_plugin_dir"

# Use the first video node for each USB camera.
mapfile -t usb_videos < <(v4l2-ctl --list-devices | awk '
    /\(usb/ {
        if (getline > 0 && $1 ~ /^\/dev\/video[0-9]+$/)
            print $1
    }
')

echo "Found ${#usb_videos[@]} USB Cameras"
for device in "${usb_videos[@]}"; do
    echo "Start Preview USB Camera Video Path $device By GStreamer"
    # Prefer 1080p30 and fall back to another supported MJPEG mode.
    gst-launch-1.0 v4l2src device="$device" \
        ! capsfilter 'caps="image/jpeg,width=1920,height=1080,framerate=30/1; image/jpeg"' \
        ! jpegparse ! mppjpegdec format=NV12 dma-feature=true \
        ! glimagesink sync=false
done
