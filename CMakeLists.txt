cmake_minimum_required(VERSION 3.20)
project(XieQian VERSION 1.3.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# MSVC 默认把 __cplusplus 固定在 199711L，C++20 特性检测需要该开关；
# 源码与执行字符集统一为 UTF-8，避免中文字面量在 Windows 上变成乱码
if(MSVC)
    add_compile_options(/Zc:__cplusplus /utf-8)
endif()

# 依赖最小化：只查 UI 实际用到的模块。
#   Quick / QuickControls2 / Qml —— QML 运行时（qt_add_qml_module 负责预编译）
#   Widgets        —— main.cpp 的 QApplication、QMessageBox 与后端 QFileDialog
#   Multimedia     —— Main.qml 的 SoundEffect（转盘/中奖/祈愿音效）
#   Sql            —— SQLite 持久层（data.db 事务存储，含祈愿保底/记录）
#   Concurrent     —— 名单解析、历史批量构建、启动 quick_check 放到工作线程
#   Core5Compat    —— 可选：QTextCodec 的 GBK/GB18030 解码，缺失时回落 Win32 代码页
find_package(Qt6 6.5 REQUIRED COMPONENTS
             Quick QuickControls2 Qml Widgets Multimedia Sql Concurrent
             OPTIONAL_COMPONENTS Core5Compat)
qt_standard_project_setup()

# 项目没有 .ui 文件，关掉 AUTOUIC 省一趟扫描
set(CMAKE_AUTOUIC OFF)
# ui/resources.qrc 承载图标 / 音效等非 QML 资源（QML 已迁移到 qt_add_qml_module）。
# Qt 6.4 的 qt_standard_project_setup() 不会自动打开 AUTORCC；显式打开，避免
# 只构建 C++ 程序时 qrc 被静默跳过、运行时出现 qrc:/ui/assets/... 找不到。
set(CMAKE_AUTORCC ON)

# 核心逻辑库：纯 C++，不链接任何 Qt 模块与平台 API
file(GLOB_RECURSE CORE_SOURCES CONFIGURE_DEPENDS "src/core/*.cpp")
add_library(xieqian_core STATIC ${CORE_SOURCES})
target_include_directories(xieqian_core PUBLIC include)

# UI 应用可执行文件：QML 由 qt_add_qml_module 注册并交给 qmlcachegen 预编译；
# ui/resources.qrc 只承载图标、音效与贴图等非 QML 资源（qrc:/ui/assets/... 不变）。
file(GLOB_RECURSE UI_SOURCES CONFIGURE_DEPENDS "src/ui/*.cpp" "src/ui/*.h")
add_executable(XieQian WIN32 ${UI_SOURCES} ui/resources.qrc)
target_link_libraries(XieQian PRIVATE xieqian_core
    Qt6::Quick Qt6::QuickControls2 Qt6::Qml Qt6::Widgets
    Qt6::Multimedia Qt6::Sql Qt6::Concurrent)

# ─────────────────────────────────────────────────────────────
# QML 预编译（qmlcachegen）：V1.3.0 引入。
# 资源路径保持 qrc:/ui/qml/Main.qml：
#   URI qml + RESOURCE_PREFIX /ui + 每个文件 QT_RESOURCE_ALIAS=相对 ui/qml 的路径
# → 模块资源前缀 /ui/qml，文件别名 Main.qml / pages/HomePage.qml；
#   生成的 qmldir 含 singleton Theme 与所有 QML 类型，qmlcachegen 在构建期编译字节码。
# 该组合已在 Qt 6.4（本地验证时临时降级 find_package 版本）上通过
# CMake + Ninja + qmlcachegen 全量构建；生产最低 Qt 6.5，CI 使用 6.8.3。
# ─────────────────────────────────────────────────────────────
file(GLOB_RECURSE XIEQIAN_QML_FILES CONFIGURE_DEPENDS "ui/qml/*.qml" "ui/qml/*.js")
foreach(qml_file IN LISTS XIEQIAN_QML_FILES)
    file(RELATIVE_PATH qml_alias "${CMAKE_CURRENT_SOURCE_DIR}/ui/qml" "${qml_file}")
    set_source_files_properties("${qml_file}" PROPERTIES QT_RESOURCE_ALIAS "${qml_alias}")
endforeach()
set_source_files_properties("${CMAKE_CURRENT_SOURCE_DIR}/ui/qml/Theme.qml"
    PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_qml_module(XieQian
    URI qml
    VERSION 1.0
    RESOURCE_PREFIX /ui
    QML_FILES ${XIEQIAN_QML_FILES}
)

# 版本号只在 CMakeLists.txt 维护，main.cpp 通过该宏读取，避免两处硬编码漂移
target_compile_definitions(XieQian PRIVATE XIEQIAN_APP_VERSION="${PROJECT_VERSION}")

# Qt 6 把 QTextCodec 搬到了 Core5Compat。若构建环境提供该模块则启用，
# 用于 GBK/GB18030 解码；否则回落 Win32 MultiByteToWideChar（见 text_decoder.cpp）。
if(TARGET Qt6::Core5Compat)
    target_link_libraries(XieQian PRIVATE Qt6::Core5Compat)
    target_compile_definitions(XieQian PRIVATE XIEQIAN_HAS_QTEXTCODEC=1)
endif()

# Windows 内存水位监控使用 GetProcessMemoryInfo（psapi）；Unix 走 /proc/self/statm
if(WIN32)
    target_link_libraries(XieQian PRIVATE psapi)
endif()

# ─────────────────────────────────────────────────────────────
# Release 构建优化（P1/P2）：
#   - MSVC /O2、GCC/Clang -O3；Release 剥离 qDebug 输出
#   - LTO：可用时启用（Qt 为动态库，不改变 ABI）
# ─────────────────────────────────────────────────────────────
if(MSVC)
    target_compile_options(XieQian PRIVATE
        $<$<CONFIG:Release>:/O2>
        $<$<CONFIG:Release>:/DQT_NO_DEBUG_OUTPUT>)
    target_compile_options(xieqian_core PRIVATE $<$<CONFIG:Release>:/O2>)
else()
    target_compile_options(XieQian PRIVATE
        $<$<CONFIG:Release>:-O3>
        $<$<CONFIG:Release>:-DQT_NO_DEBUG_OUTPUT>)
    target_compile_options(xieqian_core PRIVATE $<$<CONFIG:Release>:-O3>)
endif()

include(CheckIPOSupported)
check_ipo_supported(RESULT XIEQIAN_IPO_SUPPORTED LANGUAGES CXX)
if(XIEQIAN_IPO_SUPPORTED)
    set_property(TARGET XieQian PROPERTY INTERPROCEDURAL_OPTIMIZATION_RELEASE TRUE)
    set_property(TARGET xieqian_core PROPERTY INTERPROCEDURAL_OPTIMIZATION_RELEASE TRUE)
endif()

# 程序图标：rc 由 MSVC 资源编译器处理，仅 Windows 平台需要
if(WIN32)
    enable_language(RC)
    target_sources(XieQian PRIVATE assets/app.rc)
endif()

# 测试只在 BUILD_TESTING 打开时配置：Release 发布产物不再强制依赖 Catch2
include(CTest)
if(BUILD_TESTING)
    find_package(Catch2 3 REQUIRED)
    file(GLOB_RECURSE TEST_SOURCES CONFIGURE_DEPENDS "tests/*.cpp")
    add_executable(xieqian_tests ${TEST_SOURCES}
        src/ui/storage_recovery.cpp
        src/ui/storage_support.cpp
        src/ui/backend_bridge.cpp
        src/ui/backend_bridge.h
        src/ui/text_decoder.cpp)
    target_link_libraries(xieqian_tests PRIVATE xieqian_core
        Qt6::Sql Qt6::Qml Qt6::Widgets Qt6::Concurrent Catch2::Catch2WithMain)
    if(WIN32)
        target_link_libraries(xieqian_tests PRIVATE psapi)
    endif()
    target_include_directories(xieqian_tests PRIVATE src/ui)
    target_compile_definitions(xieqian_tests PRIVATE XIEQIAN_SOURCE_DIR="${CMAKE_SOURCE_DIR}")
    include(Catch)
    catch_discover_tests(xieqian_tests)
endif()
