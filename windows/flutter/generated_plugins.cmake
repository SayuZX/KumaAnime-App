#
# Generated file, do not edit.
#

list(APPEND FLUTTER_PLUGIN_LIST
  app_links
  audioplayers_windows
  awesome_notifications
  battery_plus
  connectivity_plus
  desktop_webview_window
  dynamic_color
  emoji_picker_flutter
  file_selector_windows
  firebase_core
  cloud_firestore
  firebase_app_check
  firebase_auth
  firebase_remote_config
  firebase_storage
  flutter_secure_storage_windows
  flutter_webrtc
  fvp
  geolocator_windows
  local_auth_windows
  media_kit_libs_windows_video
  permission_handler_windows
  record_windows
  screen_brightness_windows
  screen_retriever_windows
  url_launcher_windows
  share_plus
  media_kit_video
  window_manager
  window_to_front
)

list(APPEND FLUTTER_FFI_PLUGIN_LIST
  jni
)

set(PLUGIN_BUNDLED_LIBRARIES)

foreach(plugin ${FLUTTER_PLUGIN_LIST})
  add_subdirectory(flutter/ephemeral/.plugin_symlinks/${plugin}/windows plugins/${plugin})
  target_link_libraries(${BINARY_NAME} PRIVATE ${plugin}_plugin)
  list(APPEND PLUGIN_BUNDLED_LIBRARIES $<TARGET_FILE:${plugin}_plugin>)
  list(APPEND PLUGIN_BUNDLED_LIBRARIES ${${plugin}_bundled_libraries})
endforeach(plugin)

foreach(ffi_plugin ${FLUTTER_FFI_PLUGIN_LIST})
  add_subdirectory(flutter/ephemeral/.plugin_symlinks/${ffi_plugin}/windows plugins/${ffi_plugin})
  list(APPEND PLUGIN_BUNDLED_LIBRARIES ${${ffi_plugin}_bundled_libraries})
endforeach(ffi_plugin)
