cmake_minimum_required(VERSION 3.10)
project(xgc_camera_image_pipe LANGUAGES CXX)

# Build this consumer by itself in a ROS SDK or as part of the driver workspace.
# Name the libraries it actually uses. The driver's catkin component set also
# contains the hardware, camera-message and media stack.
find_package(Threads REQUIRED)
find_package(roscpp CONFIG REQUIRED)
find_package(sensor_msgs CONFIG REQUIRED)
add_executable(xgc2_ros_image_pipe ../src/ros_image_pipe.cpp)
target_compile_features(xgc2_ros_image_pipe PRIVATE cxx_std_14)
target_compile_options(xgc2_ros_image_pipe PRIVATE -Wall -Wextra -Wpedantic)
target_include_directories(xgc2_ros_image_pipe PRIVATE
  ${roscpp_INCLUDE_DIRS} ${sensor_msgs_INCLUDE_DIRS})
target_link_libraries(xgc2_ros_image_pipe PRIVATE ${roscpp_LIBRARIES} Threads::Threads)
# Core starts this exact path. Only the pipe package owns the executable.
install(TARGETS xgc2_ros_image_pipe RUNTIME DESTINATION lib/xgc2_camera_driver)
