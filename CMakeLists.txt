cmake_minimum_required(VERSION 3.20)
project(XieQian VERSION 1.2.7 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# MSVC 默认把 __cplusplus 固定在 199711L，C++20 特性检测需要该开关；
# 源码与执行字符集统一为 UTF-8，避免中文字面量在 Windows 上变成乱码
if(MSVC)
    add_compile_options(/Zc:__cplusplus /utf-8)
endif()

# 依赖最小化：只查 UI 实际用到的模块。
#   Quick / QuickControls2 / Qml —— QML 运行时
#   Widgets        —— main.cpp 的 QApplication、QMessageBox 与后端 QFileDialog
#   Multimedia     —— Main.qml 的 SoundEffect（转盘/中奖音效）
#   Network        —— AiManager 的 HTTPS 请求与 QNetworkInformation 可达性
#   Sql            —— SQLite 持久层（data.db 事务存储）
#   Concurrent     —— 名单解析与启动 quick_check 放到工作线程
#   Core5Compat    —— 可选：QTextCodec 的 GBK/GB18030 解码，缺失时回落 Win32 代码页
find_package(Qt6 6.5 REQUIRED COMPONENTS
             Quick QuickControls2 Qml Widgets Multimedia Network Sql Concurrent
             OPTIONAL_COMPONENTS Core5Compat)
qt_standard_project_setup()

# qt_standard_project_setup() 只开 AUTOMOC 与 AUTOUIC；qml.qrc 必须靠 AUTORCC 才会被编译进资源，
# 否则构建照样通过、运行期却找不到 qrc:/ui/qml/Main.qml。项目没有 .ui 文件，AUTOUIC 关掉省一趟扫描。
set(CMAKE_AUTORCC ON)
set(CMAKE_AUTOUIC OFF)

# 核心逻辑库：纯 C++，不链接任何 Qt 模块与平台 API
file(GLOB_RECURSE CORE_SOURCES CONFIGURE_DEPENDS "src/core/*.cpp")
add_library(xieqian_core STATIC ${CORE_SOURCES})
target_include_directories(xieqian_core PUBLIC include)

# UI 应用可执行文件
file(GLOB_RECURSE UI_SOURCES CONFIGURE_DEPENDS "src/ui/*.cpp" "src/ui/*.h")
add_executable(XieQian WIN32 ${UI_SOURCES} ui/qml.qrc)
target_link_libraries(XieQian PRIVATE xieqian_core
    Qt6::Quick Qt6::QuickControls2 Qt6::Qml Qt6::Widgets
    Qt6::Multimedia Qt6::Network Qt6::Sql Qt6::Concurrent)

# 版本号只在 CMakeLists.txt 维护，main.cpp 通过该宏读取，避免两处硬编码漂移
target_compile_definitions(XieQian PRIVATE XIEQIAN_APP_VERSION="${PROJECT_VERSION}")

# Qt 6 把 QTextCodec 搬到了 Core5Compat。若构建环境提供该模块则启用，
# 用于 GBK/GB18030 解码；否则回落 Win32 MultiByteToWideChar（见 text_decoder.cpp）。
if(TARGET Qt6::Core5Compat)
    target_link_libraries(XieQian PRIVATE Qt6::Core5Compat)
    target_compile_definitions(XieQian PRIVATE XIEQIAN_HAS_QTEXTCODEC=1)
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
    add_executable(xieqian_tests ${TEST_SOURCES} src/ui/storage_recovery.cpp)
    target_link_libraries(xieqian_tests PRIVATE xieqian_core Qt6::Sql Qt6::Qml Catch2::Catch2WithMain)
    target_include_directories(xieqian_tests PRIVATE src/ui)
    target_compile_definitions(xieqian_tests PRIVATE XIEQIAN_SOURCE_DIR="${CMAKE_SOURCE_DIR}")
    include(Catch)
    catch_discover_tests(xieqian_tests)
endif()
