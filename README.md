# ROS 1 camera driver

Capture V4L2 video on Ubuntu 18.04 with Melodic or Ubuntu 20.04 with Noetic.
The driver publishes the camera model, frame timing and images. Raw images
are decoded on demand. Noetic also supports H.264 preview.

## Test without hardware

Source the ROS environment and configure the signed package archive first.

```sh
sudo apt install ros-$ROS_DISTRO-xgc-camera-driver
roslaunch xgc2_camera_driver camera.launch source_kind:=synthetic width:=320 height:=240
```

In another ROS shell, inspect a frame.

```sh
rostopic echo -n 1 /usb_cam/camera_info
```

For a camera that already publishes images, see the
[standalone image pipe](xgc2_camera_driver/README.md).

See [LICENSE](LICENSE) for the BSD 3-Clause terms.
