include(${CMAKE_CURRENT_LIST_DIR}/utils.cmake)

# Keep the revision and SHA-256 in sync with Meta/CMake/flatpak/org.ladybird.Ladybird.json.
set(HSTS_PRELOAD_REVISION "1fad90b6937e4cdab096e8bb9fc93f425771a590")
set(HSTS_PRELOAD_SHA256 "c4253b92e85ef5779d08a1cc76f265efeb66060e1fe1cced690de13a139a12db")

set(HSTS_PRELOAD_PATH "${LADYBIRD_CACHE_DIR}/HSTSPreload" CACHE PATH "Download location for HSTS preload files")
set(HSTS_PRELOAD_DATA_URL "https://raw.githubusercontent.com/chromium/chromium/${HSTS_PRELOAD_REVISION}/net/http/transport_security_state_static.json")
set(HSTS_PRELOAD_DATA_PATH "${HSTS_PRELOAD_PATH}/${HSTS_PRELOAD_REVISION}/transport_security_state_static.json")
set(HSTS_PRELOAD_DATA_HEADER HSTSPreloadData.h)
set(HSTS_PRELOAD_DATA_IMPLEMENTATION HSTSPreloadData.cpp)

download_file("${HSTS_PRELOAD_DATA_URL}" "${HSTS_PRELOAD_DATA_PATH}" SHA256 "${HSTS_PRELOAD_SHA256}")
# Check the SHA-256 again when the downloaded file changes.
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${HSTS_PRELOAD_DATA_PATH}")

invoke_py_generator(
    "HSTSPreloadData"
    "generate_hsts_preload_data.py"
    "${HSTS_PRELOAD_DATA_PATH}"
    "${HSTS_PRELOAD_DATA_HEADER}"
    "${HSTS_PRELOAD_DATA_IMPLEMENTATION}"
    arguments -p "${HSTS_PRELOAD_DATA_PATH}"
)

set(HSTS_PRELOAD_SOURCES
    ${HSTS_PRELOAD_DATA_HEADER}
    ${HSTS_PRELOAD_DATA_IMPLEMENTATION}
)
