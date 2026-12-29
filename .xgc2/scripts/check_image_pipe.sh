#!/usr/bin/env bash
# Run before installing capture, XRPC or camera-interface SDKs.
set -euo pipefail
test "$ROS_DISTRO" = melodic || test "$ROS_DISTRO" = noetic
root="$(cd "$(dirname "$0")/../.." && pwd)"
build="$(mktemp -d /tmp/xgc-image-pipe.XXXXXXXX)"
trap 'rm -rf -- "$build"' EXIT
set +u
source "/opt/ros/$ROS_DISTRO/setup.bash"
set -u
cd "$build"
cmake "$root/xgc2_camera_driver/image_pipe" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/opt/ros/"$ROS_DISTRO"
cmake --build . -- -j2
DESTDIR="$build/check" cmake --build . --target install
program="$build/check/opt/ros/$ROS_DISTRO/lib/xgc2_camera_driver/xgc2_ros_image_pipe"
test -x "$program"
links="$(ldd "$program")"
if grep -E 'not found|lib(xgc2?_|avcodec|swscale|opencv|cv_bridge|camera_info_manager)' <<<"$links"; then
  echo "Image subscriber acquired a capture or media dependency" >&2
  exit 1
fi
grep -q 'libroscpp\.so' <<<"$links"
rc=0
"$program" --help >out 2>err || rc=$?
test "$rc" = 2
test ! -s out
grep -q -- '--topic TOPIC' err
echo "PASS raw image subscriber without camera SDKs"
