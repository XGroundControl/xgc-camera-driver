#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
cd "${REPO_ROOT}"

python3 xgc2_camera_driver/test/check_camera_rules.py

for script in .xgc2/scripts/*.sh; do
  bash -n "${script}"
done

PYTHONPYCACHEPREFIX="${TMPDIR:-/tmp}/xgc2-camera-pycache" python3 -m py_compile \
  xgc2_camera_driver/test/*.py \
  .xgc2/scripts/xgc2_artifact_manifest.py

MANIFEST_TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${MANIFEST_TEST_ROOT}"' EXIT
MANIFEST_TEST_ARCH="$(dpkg --print-architecture)"
export MANIFEST_TEST_VERSION="$(awk '/^version: / {print $2;exit}' .xgc2/product.yml)"
dpkg --validate-version "$MANIFEST_TEST_VERSION"
mkdir -p \
  "${MANIFEST_TEST_ROOT}/package/DEBIAN" \
  "${MANIFEST_TEST_ROOT}/debs" \
  "${MANIFEST_TEST_ROOT}/manifests"
chmod 0755 "$MANIFEST_TEST_ROOT/package/DEBIAN"
printf '%s\n' \
  'Package: xgc-camera-manifest-contract' \
  "Version: $MANIFEST_TEST_VERSION" \
  'Section: misc' \
  'Priority: optional' \
  "Architecture: ${MANIFEST_TEST_ARCH}" \
  'Maintainer: XGroundControl Maintainers <apt@xgroundcontrol.com>' \
  'Description: XGC2 camera build-manifest contract test' \
  >"${MANIFEST_TEST_ROOT}/package/DEBIAN/control"
dpkg-deb --build \
  "${MANIFEST_TEST_ROOT}/package" \
  "${MANIFEST_TEST_ROOT}/debs/xgc-camera-manifest-contract_${MANIFEST_TEST_VERSION}_${MANIFEST_TEST_ARCH}.deb" \
  >/dev/null
python3 .xgc2/scripts/xgc2_artifact_manifest.py build \
  --deb-dir "${MANIFEST_TEST_ROOT}/debs" \
  --output-dir "${MANIFEST_TEST_ROOT}/manifests" \
  --product xgc-camera-ros1 \
  --product-version "$MANIFEST_TEST_VERSION" \
  --distribution focal \
  --architecture "${MANIFEST_TEST_ARCH}" \
  --source-sha 0000000000000000000000000000000000000000 \
  --ci-run-id compliance \
  --ci-workflow ci \
  --ci-workflow-ref refs/heads/main

MANIFEST_TEST_ROOT="${MANIFEST_TEST_ROOT}" python3 - <<'PY'
import json
import os
import pathlib
import xml.etree.ElementTree as ET

root = pathlib.Path(".")
for path in sorted(root.glob("xgc2_camera_*/package.xml")):
    ET.parse(path)
for path in sorted(root.glob("xgc2_camera_*/*/*.launch")):
    ET.parse(path)

manifest_paths = list(
    (pathlib.Path(os.environ["MANIFEST_TEST_ROOT"]) / "manifests").glob("*.json")
)
assert len(manifest_paths) == 1
manifest = json.loads(manifest_paths[0].read_text(encoding="utf-8"))
assert set(manifest) == {
    "schema", "product", "source_sha", "version", "distribution",
    "architecture", "ci", "created_at", "debs",
}
assert manifest["schema"] == "xgc2.build-artifact.v1"
assert manifest["product"] == "xgc-camera-ros1"
assert manifest["version"] == os.environ["MANIFEST_TEST_VERSION"]
assert set(manifest["ci"]) == {"run_id", "workflow", "workflow_ref"}
assert len(manifest["debs"]) == 1
deb = manifest["debs"][0]
assert set(deb) == {
    "file", "package", "version", "architecture", "sha256", "size",
}
assert deb["package"] == "xgc-camera-manifest-contract"
assert deb["version"] == os.environ["MANIFEST_TEST_VERSION"]
assert len(deb["sha256"]) == 64
assert deb["size"] > 0
PY

grep -q '^id: xgc-camera-ros1$' .xgc2/product.yml
grep -Eq '^version: [0-9]+\.[0-9]+\.[0-9]+-[0-9]+$' .xgc2/product.yml
product_version="$(awk '/^version:/ {print $2; exit}' .xgc2/product.yml)"
grep -Fqx "    bionic: ${product_version}" .xgc2/product.yml
grep -Fqx "    focal: ${product_version}" .xgc2/product.yml
if grep -q '^    focal: .*~focal' .xgc2/product.yml; then
  echo "ROS1 package version must not retain a focal suffix" >&2
  exit 1
fi
bash -n .xgc2/scripts/check_image_pipe.sh
grep -q 'xgc-camera-image-pipe' .xgc2/scripts/package_debs.sh
if grep -q 'libxgc-camera-dev' .xgc2/scripts/package_debs.sh; then exit 1; fi
grep -q 'xgc::camera' xgc2_camera_driver/CMakeLists.txt
grep -q 'libxgc-camera1 (>= 0.1.0-13~bionic)' \
  .xgc2/scripts/package_debs.sh
grep -q 'libxgc-camera1 (>= 0.1.0-13~focal)' \
  .xgc2/scripts/package_debs.sh
grep -q 'ros-melodic-rosbag, ros-melodic-roscpp' \
  .xgc2/scripts/package_debs.sh
grep -q 'ros-noetic-rosbag, ros-noetic-roscpp' \
  .xgc2/scripts/package_debs.sh
grep -q 'xgc2-build-bionic-full-melodic:1.0.0' \
  .github/workflows/ci.yml
image="$(grep -Eo 'xgc2-build-focal-full-noetic:[0-9.]+@sha256:[0-9a-f]{64}' .xgc2/scripts/build_debs_in_docker.sh)"
for workflow in .github/workflows/{ci,release}.yml; do
  test "$(grep -Fc "$image" "$workflow")" = 2
done
grep -q 'libxgc-camera-dev' \
  .xgc2/scripts/build_debs_in_docker.sh
grep -q 'ros-${ROS_DISTRO}-xgc-camera-msgs' \
  .xgc2/scripts/build_debs_in_docker.sh
if grep -E 'apt-get .*(foxglove-msgs|image-transport|sensor-msgs|camera-info-manager)' \
  .xgc2/scripts/build_debs_in_docker.sh; then
  echo "third-party ROS build dependencies must come from the XGC2 image" >&2
  exit 1
fi
python3 - <<'PYTHON'
from pathlib import Path
import xml.etree.ElementTree as ET

package = Path("xgc2_camera_driver")
assert {p.relative_to(Path(".")).as_posix() for p in Path(".").rglob("package.xml") if
        all(not x.startswith(".") for x in p.parts)} == {"xgc2_camera_driver/package.xml"}
assert {p.name for p in (package / "process-definitions").glob("*.json")} == {
    "xgc2-camera-v4l2.json", "xgc2-camera-still.json"}
manifest = ET.parse(package / "package.xml")
media = [d for d in manifest.getroot() if d.text == "foxglove_msgs"]
assert {d.tag for d in media} == {"build_depend", "exec_depend"}
assert all(d.get("condition") == "$ROS_DISTRO == 'noetic'" for d in media)
assert not any(d.text == "image_transport" for d in manifest.getroot())
for launch in ("camera.launch", "usb_camera_4k.launch"):
    args = {a.get("name"): a for a in ET.parse(package / "launch" / launch).getroot().findall("arg")}
    assert args["camera_info_file"].get("default") == ""
PYTHON

echo "ROS1 camera product compliance passed"
