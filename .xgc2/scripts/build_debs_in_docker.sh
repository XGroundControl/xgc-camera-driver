#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
DOCKER_IMAGE="${DOCKER_IMAGE:-ghcr.io/xgc-team/xgc2-images/xgc2-build-focal-full-noetic:1.0.8@sha256:fce2d76fddf4f6439bf0a188249b731650febdc163befc360bed186b269d252a}"
WORK_DIR="${WORK_DIR:-${REPO_ROOT}/.work/docker}"
OUTPUT_DIR="${OUTPUT_DIR:-${REPO_ROOT}/debs}"
INSTALL_CHECK="${INSTALL_CHECK:-true}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --image) DOCKER_IMAGE="$2"; shift 2 ;;
    --work-dir) WORK_DIR="$2"; shift 2 ;;
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    --skip-install-check) INSTALL_CHECK=false; shift ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done

mkdir -p "${WORK_DIR}" "${OUTPUT_DIR}"
docker pull "${DOCKER_IMAGE}"
docker run --rm \
  -e DEBIAN_FRONTEND=noninteractive \
  -e INSTALL_CHECK="${INSTALL_CHECK}" \
  -e PACKAGE_VERSION="${PACKAGE_VERSION:-}" \
  -e XGC2_APT_SOURCE_URL \
  -e XGC2_DEPENDENCY_SET_DIGEST \
  -e XGC2_APT_OVERLAY_URL="${XGC2_APT_OVERLAY_URL:-}" \
  -v "${REPO_ROOT}:/workspace/repo:ro" \
  -v "${WORK_DIR}:/workspace/work" \
  -v "${OUTPUT_DIR}:/workspace/out" \
  "${DOCKER_IMAGE}" bash -lc '
    set -euo pipefail
    : "${ROS_DISTRO:?ROS_DISTRO must be set in the image}"
    # shellcheck disable=SC1091
    . /etc/os-release
    suite="${VERSION_CODENAME:-}"
    [[ -n "${suite}" ]] || { echo "VERSION_CODENAME missing" >&2; exit 1; }

    for pkg in \
      cmake \
      dpkg-dev \
      fakeroot \
      file \
      libyaml-cpp-dev \
      pkg-config \
      rsync \
      "ros-${ROS_DISTRO}-camera-info-manager" \
      "ros-${ROS_DISTRO}-cv-bridge" \
      "ros-${ROS_DISTRO}-diagnostic-updater" \
      "ros-${ROS_DISTRO}-geometry-msgs" \
      "ros-${ROS_DISTRO}-roscpp" \
      "ros-${ROS_DISTRO}-rostest" \
      "ros-${ROS_DISTRO}-tf2-ros"
    do
      if ! dpkg -s "${pkg}" >/dev/null 2>&1; then
        echo "image is missing ${pkg}" >&2
        exit 1
      fi
    done
    if [[ "${ROS_DISTRO}" == "noetic" ]]; then
      # The H.264/RTP media outputs are built on Ubuntu 20.04 and newer only.
      for pkg in libavcodec-dev libavutil-dev libswscale-dev ros-noetic-foxglove-msgs; do
        dpkg -s "${pkg}" >/dev/null 2>&1 || {
          echo "image is missing ${pkg}" >&2
          exit 1
        }
      done
    fi

    case "$suite:$ROS_DISTRO" in
      focal:noetic|bionic:melodic) ;;
      *) echo "unsupported camera target: $suite/$ROS_DISTRO" >&2; exit 1 ;;
    esac
    if [[ -n "${XGC2_APT_OVERLAY_URL:-}" && ! "${XGC2_DEPENDENCY_SET_DIGEST:-}" =~ ^[0-9a-f]{64}$ ]]; then
      echo "a fixed source requires a dependency_set_digest" >&2
      exit 1
    fi
    bash /workspace/repo/.xgc2/scripts/check_image_pipe.sh
    bash /workspace/repo/.xgc2/scripts/product-apt.sh "$suite"
    apt-get -o APT::Update::Error-Mode=any update
    camera_version="$(bash /workspace/repo/.xgc2/scripts/sdk-version.sh libxgc-camera-dev "$suite")"
    messages="ros-${ROS_DISTRO}-xgc-camera-msgs"
    messages_version="$(bash /workspace/repo/.xgc2/scripts/sdk-version.sh "$messages" "$suite")"
    apt-get install -y --no-install-recommends "libxgc-camera-dev=$camera_version" "ros-${ROS_DISTRO}-xgc-camera-msgs=$messages_version"
    test "$(dpkg-query -W -f="\${Version}" libxgc-camera1)" = "$camera_version"
    if [[ "$ROS_DISTRO" == noetic ]]; then
      xrpc_version="$(bash /workspace/repo/.xgc2/scripts/sdk-version.sh libxgc-xrpc-dev "$suite")"
      apt-get install -y --no-install-recommends "libxgc-xrpc-dev=$xrpc_version"
      test "$(dpkg-query -W -f="\${Version}" libxgc-xrpc3)" = "$xrpc_version"
    fi
    rm -rf /workspace/work/src /workspace/work/build /workspace/work/devel /workspace/work/install-root
    mkdir -p /workspace/work/src/xgc2_camera_driver
    rsync -a --delete /workspace/repo/xgc2_camera_driver/ /workspace/work/src/xgc2_camera_driver/
    cd /workspace/work
    set +u
    source "/opt/ros/${ROS_DISTRO}/setup.bash"
    set -u
    catkin_make -j2 -DCMAKE_BUILD_TYPE=RelWithDebInfo
    export ROS_HOSTNAME=127.0.0.1
    ROS_HOME=/workspace/work/ros-home ROS_LOG_DIR=/workspace/work/ros-log catkin_make -j2 run_tests
    catkin_test_results --verbose
    if [[ "${ROS_DISTRO}" == "noetic" && "$(dpkg --print-architecture)" == "amd64" ]]; then
      nice -n 19 python3 /workspace/repo/xgc2_camera_driver/test/test_peer_lifecycle.py \
        --bin-dir /workspace/work/devel/lib/xgc2_camera_driver --long
    fi
    DESTDIR=/workspace/work/install-root catkin_make -j2 install \
      -DCMAKE_INSTALL_PREFIX="/opt/ros/${ROS_DISTRO}" \
      -DCATKIN_ENABLE_TESTING=OFF
    /workspace/repo/.xgc2/scripts/package_debs.sh \
      --install-root /workspace/work/install-root \
      --output-dir /workspace/out
    if [[ "${INSTALL_CHECK}" == true ]]; then
      dpkg -i /workspace/out/ros-${ROS_DISTRO}-xgc-camera-image-pipe_*_"$(dpkg --print-architecture)".deb
      test ! -x /opt/ros/"$ROS_DISTRO"/lib/xgc2_camera_driver/xgc2_camera_driver_node
      dpkg -i /workspace/out/ros-${ROS_DISTRO}-xgc-camera-driver_*_"$(dpkg --print-architecture)".deb
      /workspace/repo/.xgc2/scripts/check_installed_packages.sh
    fi
  '

find "${OUTPUT_DIR}" -maxdepth 1 -type f -name '*.deb' -print | sort
