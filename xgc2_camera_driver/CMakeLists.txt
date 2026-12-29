cmake_minimum_required(VERSION 3.10)
project(xgc2_camera_driver VERSION 0.1.0 LANGUAGES CXX)

set(CAMERA_CATKIN_COMPONENTS
  camera_info_manager
  cv_bridge
  diagnostic_msgs
  diagnostic_updater
  geometry_msgs
  roscpp
  sensor_msgs
  tf2_ros
  xgc_camera_msgs
)

# Only the Noetic media path consumes the compressed video interface.
set(XGC2_CAMERA_MEDIA FALSE)
if("$ENV{ROS_DISTRO}" STREQUAL "noetic")
  find_package(PkgConfig REQUIRED)
  pkg_check_modules(FFMPEG REQUIRED IMPORTED_TARGET libavcodec libavutil libswscale)
  find_package(xgc_xrpc REQUIRED COMPONENTS http json_http)
  list(APPEND CAMERA_CATKIN_COMPONENTS foxglove_msgs)
  set(XGC2_CAMERA_MEDIA TRUE)
endif()

find_package(catkin REQUIRED COMPONENTS ${CAMERA_CATKIN_COMPONENTS})
find_package(OpenCV REQUIRED COMPONENTS core imgcodecs imgproc)
find_package(Threads REQUIRED)
find_package(yaml-cpp REQUIRED)
find_package(xgc_camera CONFIG REQUIRED)

catkin_package()

add_executable(xgc2_camera_driver_node
  src/camera_driver_node.cpp
  src/capture_source.cpp
  src/clock_mapper.cpp
  src/still_asset.cpp
)
add_dependencies(xgc2_camera_driver_node ${catkin_EXPORTED_TARGETS})
if(XGC2_CAMERA_MEDIA)
  target_sources(xgc2_camera_driver_node PRIVATE
    src/h264_decoder.cpp
    src/h264_encoder.cpp
    src/jpeg_decoder.cpp
    src/media_outputs.cpp
    src/media_pipeline.cpp
    src/rtp_h264.cpp
    src/source_control_service.cpp
    src/source_state.cpp
  )
  target_compile_definitions(xgc2_camera_driver_node PRIVATE XGC2_CAMERA_MEDIA=1)
  target_compile_features(xgc2_camera_driver_node PRIVATE cxx_std_17)
  target_link_libraries(xgc2_camera_driver_node PRIVATE xgc_xrpc::json_http PkgConfig::FFMPEG)
else()
  target_compile_features(xgc2_camera_driver_node PRIVATE cxx_std_14)
endif()
target_compile_options(xgc2_camera_driver_node PRIVATE -Wall -Wextra -Wpedantic)
target_link_libraries(xgc2_camera_driver_node
  PRIVATE
    ${catkin_LIBRARIES}
    ${OpenCV_LIBRARIES}
    ${YAML_CPP_LIBRARIES}
    Threads::Threads
    xgc::camera
)
target_include_directories(xgc2_camera_driver_node PRIVATE ${catkin_INCLUDE_DIRS} ${OpenCV_INCLUDE_DIRS} ${YAML_CPP_INCLUDE_DIR})

# Reads a sensor_msgs/Image topic into a pipe for an encoder pipeline. It needs
# only roscpp and builds as C++14, so Melodic robots can use it.
add_subdirectory(image_pipe)

install(TARGETS xgc2_camera_driver_node
  RUNTIME DESTINATION ${CATKIN_PACKAGE_BIN_DESTINATION}
)
install(DIRECTORY launch config
  DESTINATION ${CATKIN_PACKAGE_SHARE_DESTINATION}
)
# Process definitions for the supervisor; they describe the media-capable node,
# so they ship only with it.
if(XGC2_CAMERA_MEDIA)
  install(DIRECTORY process-definitions/
    DESTINATION ${CATKIN_GLOBAL_SHARE_DESTINATION}/xgc2/process-definitions
    FILES_MATCHING PATTERN "*.json"
  )
endif()
install(FILES README.md
  DESTINATION ${CATKIN_PACKAGE_SHARE_DESTINATION}
)
catkin_install_python(PROGRAMS
  scripts/xgc_camera_apply_alignment
  scripts/xgc_camera_alignment
  scripts/xgc_camera_bag_export
  DESTINATION ${CATKIN_PACKAGE_BIN_DESTINATION}
)

if(CATKIN_ENABLE_TESTING)
  find_package(rostest REQUIRED)
  if(NOT "$ENV{ROS_DISTRO}" STREQUAL "melodic")
    catkin_add_nosetests(test/test_4k_defaults.py)
    catkin_add_nosetests(test/test_camera_tools.py)
  endif()
  catkin_add_gtest(test_clock_mapper
    test/test_clock_mapper.cpp
    src/clock_mapper.cpp
  )
  if(TARGET test_clock_mapper)
    target_compile_features(test_clock_mapper PRIVATE cxx_std_14)
    target_include_directories(test_clock_mapper PRIVATE src)
    target_link_libraries(test_clock_mapper xgc::camera)
  endif()
  catkin_add_gtest(test_still_asset
    test/test_still_asset.cpp
    src/still_asset.cpp
  )
  if(TARGET test_still_asset)
    target_compile_features(test_still_asset PRIVATE cxx_std_14)
    target_include_directories(test_still_asset PRIVATE src ${OpenCV_INCLUDE_DIRS} ${YAML_CPP_INCLUDE_DIR})
    target_link_libraries(test_still_asset ${OpenCV_LIBRARIES} ${YAML_CPP_LIBRARIES})
  endif()
  catkin_add_gtest(test_capture_source
    test/test_capture_source.cpp
    src/capture_source.cpp
  )
  if(TARGET test_capture_source)
    target_compile_features(test_capture_source PRIVATE cxx_std_14)
    target_include_directories(test_capture_source PRIVATE src ${OpenCV_INCLUDE_DIRS})
    target_link_libraries(test_capture_source ${OpenCV_LIBRARIES} xgc::camera)
  endif()
  if(XGC2_CAMERA_MEDIA)
    catkin_add_gtest(test_h264_encoder
      test/test_h264_encoder.cpp
      src/h264_decoder.cpp
      src/h264_encoder.cpp
      src/jpeg_decoder.cpp
    )
    if(TARGET test_h264_encoder)
      target_compile_features(test_h264_encoder PRIVATE cxx_std_14)
      target_include_directories(test_h264_encoder PRIVATE src test ${OpenCV_INCLUDE_DIRS})
      target_link_libraries(test_h264_encoder PkgConfig::FFMPEG ${OpenCV_LIBRARIES})
    endif()
    catkin_add_gtest(test_media_pipeline
      test/test_media_pipeline.cpp
      src/h264_decoder.cpp
      src/h264_encoder.cpp
      src/jpeg_decoder.cpp
      src/media_pipeline.cpp
      src/rtp_h264.cpp
    )
    if(TARGET test_media_pipeline)
      target_compile_features(test_media_pipeline PRIVATE cxx_std_14)
      target_include_directories(test_media_pipeline PRIVATE src test ${OpenCV_INCLUDE_DIRS})
      target_link_libraries(test_media_pipeline PkgConfig::FFMPEG ${OpenCV_LIBRARIES} Threads::Threads)
    endif()
    catkin_add_gtest(test_source_control_service
      test/test_source_control_service.cpp
      src/h264_decoder.cpp
      src/h264_encoder.cpp
      src/jpeg_decoder.cpp
      src/media_pipeline.cpp
      src/rtp_h264.cpp
      src/source_control_service.cpp
      src/source_state.cpp
      src/still_asset.cpp
    )
    if(TARGET test_source_control_service)
      target_compile_features(test_source_control_service PRIVATE cxx_std_17)
      target_include_directories(test_source_control_service PRIVATE src test ${OpenCV_INCLUDE_DIRS})
      target_link_libraries(test_source_control_service
        xgc_xrpc::json_http PkgConfig::FFMPEG ${OpenCV_LIBRARIES} ${YAML_CPP_LIBRARIES} Threads::Threads)
    endif()
    catkin_add_gtest(test_rtp_h264
      test/test_rtp_h264.cpp
      src/rtp_h264.cpp
    )
    if(TARGET test_rtp_h264)
      target_compile_features(test_rtp_h264 PRIVATE cxx_std_14)
      target_include_directories(test_rtp_h264 PRIVATE src)
      target_link_libraries(test_rtp_h264 Threads::Threads)
    endif()
  endif()
  catkin_add_gtest(test_image_pipe test/test_image_pipe.cpp)
  if(TARGET test_image_pipe)
    target_compile_features(test_image_pipe PRIVATE cxx_std_14)
    target_include_directories(test_image_pipe PRIVATE src)
  endif()
  catkin_add_gtest(test_camera_info_contract test/test_camera_info_contract.cpp)
  if(TARGET test_camera_info_contract)
    target_compile_features(test_camera_info_contract PRIVATE cxx_std_14)
    target_include_directories(test_camera_info_contract PRIVATE src)
  endif()
  if(NOT "$ENV{ROS_DISTRO}" STREQUAL "melodic")
    add_rostest(test/synthetic_driver.test)
    add_rostest(test/still_driver.test)
    add_rostest(test/image_pipe.test)
    if(XGC2_CAMERA_MEDIA)
      add_rostest(test/media_driver.test)
      add_rostest(test/frozen_calibration.test)
      add_rostest(test/process_definitions.test)
    endif()
  endif()
endif()
