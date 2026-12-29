#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
ROS_DISTRO="${ROS_DISTRO:-noetic}"
INSTALL_ROOT=""
OUTPUT_DIR=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-root) INSTALL_ROOT="$2"; shift 2 ;;
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done

if [[ -z "${INSTALL_ROOT}" || -z "${OUTPUT_DIR}" ]]; then
  echo "--install-root and --output-dir are required" >&2
  exit 1
fi

VERSION="$(awk -F': *' '/^version:/ {print $2; exit}' "${REPO_ROOT}/.xgc2/product.yml")"
if [[ -z "${VERSION}" ]]; then
  echo "package version is missing" >&2
  exit 1
fi

case "$ROS_DISTRO" in
  melodic) suite=bionic ;;
  noetic) suite=focal ;;
  *) echo "unsupported ROS_DISTRO=$ROS_DISTRO" >&2; exit 1 ;;
esac
if [[ "${PACKAGE_VERSION:-$VERSION}" != "$VERSION" ]] ||
   ! grep -Fqx "    $suite: $VERSION" "$REPO_ROOT/.xgc2/product.yml"; then
  echo "Debian version must match product.yml and release.apt_versions.$suite ($VERSION)" >&2
  exit 1
fi
ARCH="$(dpkg --print-architecture)"
PREFIX="/opt/ros/${ROS_DISTRO}"
BUILD_ROOT="$(mktemp -d)"
trap 'rm -rf "${BUILD_ROOT}"' EXIT
mkdir -p "${OUTPUT_DIR}"

copy_path() {
  local source="$1"
  local package_root="$2"
  if [[ ! -e "${source}" ]]; then
    return
  fi
  local relative="${source#${INSTALL_ROOT}}"
  mkdir -p "${package_root}$(dirname "${relative}")"
  cp -a "${source}" "${package_root}${relative}"
}

copy_ros_package() {
  local ros_package="$1"
  local package_root="$2"
  copy_path "${INSTALL_ROOT}${PREFIX}/share/${ros_package}" "${package_root}"
  copy_path "${INSTALL_ROOT}${PREFIX}/lib/${ros_package}" "${package_root}"
  copy_path "${INSTALL_ROOT}${PREFIX}/include/${ros_package}" "${package_root}"
  copy_path "${INSTALL_ROOT}${PREFIX}/lib/python3/dist-packages/${ros_package}" "${package_root}"
  copy_path "${INSTALL_ROOT}${PREFIX}/lib/python2.7/dist-packages/${ros_package}" "${package_root}"
}

write_control() {
  local package_root="$1"
  local package_name="$2"
  local dependencies="$3"
  local description="$4"
  mkdir -p "${package_root}/DEBIAN" "${package_root}/usr/share/doc/${package_name}"
  cat >"${package_root}/DEBIAN/control" <<EOF
Package: ${package_name}
Version: ${VERSION}
Section: misc
Priority: optional
Architecture: ${ARCH}
Maintainer: XGroundControl Maintainers <apt@xgroundcontrol.com>
Depends: ${dependencies}
Description: ${description}
EOF
  install -m 0644 "${REPO_ROOT}/LICENSE" "${package_root}/usr/share/doc/${package_name}/copyright"
  chmod 0755 "${package_root}/DEBIAN"
}

driver_depends() {
  case "${ROS_DISTRO}" in
    melodic)
      # Melodic builds the ROS-only camera: no FFmpeg, no XRPC.
      printf '%s' "libopencv-core3.2, libopencv-imgcodecs3.2, libopencv-imgproc3.2, libxgc-camera1 (>= 0.1.0-13~bionic), libyaml-cpp0.5v5, ros-melodic-camera-info-manager, ros-melodic-cv-bridge, ros-melodic-diagnostic-msgs, ros-melodic-diagnostic-updater, ros-melodic-geometry-msgs, ros-melodic-rosbag, ros-melodic-roscpp, ros-melodic-roslaunch, ros-melodic-rostopic, ros-melodic-sensor-msgs, ros-melodic-tf2-ros, ros-melodic-xgc-camera-msgs (>= 1.5.0-1)"
      ;;
    noetic)
      printf '%s' "libavcodec58, libavutil56, libopencv-core4.2, libopencv-imgcodecs4.2, libopencv-imgproc4.2, libswscale5, libxgc-camera1 (>= 0.1.0-13~focal), libxgc-xrpc3 (>= 0.2.1-9~focal), libyaml-cpp0.6, ros-noetic-camera-info-manager, ros-noetic-cv-bridge, ros-noetic-diagnostic-msgs, ros-noetic-diagnostic-updater, ros-noetic-foxglove-msgs, ros-noetic-geometry-msgs, ros-noetic-rosbag, ros-noetic-roscpp, ros-noetic-roslaunch, ros-noetic-rostopic, ros-noetic-sensor-msgs, ros-noetic-tf2-ros, ros-noetic-xgc-camera-msgs (>= 1.5.0-1)"
      ;;
    *)
      echo "unsupported ROS_DISTRO: ${ROS_DISTRO}" >&2
      exit 1
      ;;
  esac
}

build_driver() {
  local package_name="ros-${ROS_DISTRO}-xgc-camera-driver"
  local package_root="${BUILD_ROOT}/${package_name}"
  mkdir -p "${package_root}"
  copy_ros_package xgc2_camera_driver "${package_root}"
  # Process definitions belong to the supervisor's flat definition directory,
  # not under the ROS prefix.
  local definitions="${INSTALL_ROOT}${PREFIX}/share/xgc2/process-definitions"
  if [[ -d "${definitions}" ]]; then
    mkdir -p "${package_root}/usr/share/xgc2/process-definitions"
    for name in xgc2-camera-v4l2 xgc2-camera-still; do
      install -m 0644 "$definitions/$name.json" "$package_root/usr/share/xgc2/process-definitions/"
    done
  fi
  write_control "${package_root}" "${package_name}" \
    "$(driver_depends)" \
    "XGC2 ROS ${ROS_DISTRO} adapter for the independent Linux camera core"
  test -x "${package_root}${PREFIX}/lib/xgc2_camera_driver/xgc2_camera_driver_node"
  local pipe="${PREFIX}/lib/xgc2_camera_driver/xgc2_ros_image_pipe"
  local pipe_name="ros-${ROS_DISTRO}-xgc-camera-image-pipe"
  local pipe_root="${BUILD_ROOT}/${pipe_name}"
  test -x "$package_root$pipe"
  install -d "$pipe_root$(dirname "$pipe")"
  mv "$package_root$pipe" "$pipe_root$pipe"
  write_control "$pipe_root" "$pipe_name" \
    "libc6, libgcc1 | libgcc-s1, libstdc++6, ros-${ROS_DISTRO}-roscpp" \
    "Read sensor_msgs/Image from ROS and stream raw frames to standard output"
  cat >>"$pipe_root/DEBIAN/control" <<EOF
Breaks: ${package_name} (<< 0.4.0-8)
Conflicts: ros-${ROS_DISTRO}-xgc2-camera-driver
Replaces: ${package_name} (<< 0.4.0-8), ros-${ROS_DISTRO}-xgc2-camera-driver
EOF
  cat >>"$package_root/DEBIAN/control" <<EOF
Conflicts: ros-${ROS_DISTRO}-xgc2-camera-driver
Replaces: ros-${ROS_DISTRO}-xgc2-camera-driver
EOF
  find "$pipe_root" -type d -exec chmod 0755 {} +
  chmod 0644 "$pipe_root/DEBIAN/control"
  chmod 0755 "$pipe_root$pipe"
  strip --strip-unneeded "$pipe_root$pipe"
  local needed
  needed="$(LC_ALL=C readelf -d "$pipe_root$pipe")"
  if grep -E 'NEEDED.*lib(xgc2?_|avcodec|swscale|opencv|cv_bridge|camera_info_manager)' <<<"$needed"; then
    echo "Image pipe requires a driver library" >&2
    exit 1
  fi
  grep -q 'NEEDED.*libroscpp' <<<"$needed"
  fakeroot dpkg-deb --build "$pipe_root" "$OUTPUT_DIR/${pipe_name}_${VERSION}_${ARCH}.deb" >/dev/null
  if [[ "${ROS_DISTRO}" == "noetic" ]]; then
    test -f "${package_root}/usr/share/xgc2/process-definitions/xgc2-camera-v4l2.json"
    test -f "${package_root}/usr/share/xgc2/process-definitions/xgc2-camera-still.json"
  fi
  find "${package_root}" -type d -exec chmod 0755 {} +
  find "${package_root}" -type f -exec chmod 0644 {} +
  chmod 0755 "${package_root}${PREFIX}/lib/xgc2_camera_driver/xgc2_camera_driver_node"
  for bin in xgc_camera_apply_alignment xgc_camera_alignment xgc_camera_bag_export
  do
    if [[ -e "${package_root}${PREFIX}/lib/xgc2_camera_driver/${bin}" ]]; then
      chmod 0755 "${package_root}${PREFIX}/lib/xgc2_camera_driver/${bin}"
    fi
  done
  strip --strip-unneeded "${package_root}${PREFIX}/lib/xgc2_camera_driver/xgc2_camera_driver_node"
  rm -f "${OUTPUT_DIR}/${package_name}_"*"_${ARCH}.deb"
  fakeroot dpkg-deb --build "${package_root}" "${OUTPUT_DIR}/${package_name}_${VERSION}_${ARCH}.deb" >/dev/null
}

build_driver
find "${OUTPUT_DIR}" -maxdepth 1 -type f -name '*.deb' -print | sort
