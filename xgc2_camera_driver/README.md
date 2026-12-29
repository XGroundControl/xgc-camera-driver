# ROS 1 image pipe

Use a separate subscriber to read a raw Image topic into another program.
The image pipe runs independently of the capture driver. Set the dimensions
to match the source, and redirect standard output to a raw video consumer.

```sh
sudo apt install ros-$ROS_DISTRO-xgc-camera-image-pipe
/opt/ros/$ROS_DISTRO/lib/xgc2_camera_driver/xgc2_ros_image_pipe \
  --topic /usb_cam/image_raw --format bgr8 --width 320 --height 240 --max-fps 30 > video.bgr
```

The output contains tightly packed frames with no header. Stop the subscriber
with Ctrl+C. Check available disk space before saving a stream.
