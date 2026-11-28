#include <QApplication>
#include <QByteArray>
#include <QDebug>
#include <QDir>
#include <QHashFunctions>
#include <QIcon>
#include <QLocalServer>
#include <QLocalSocket>
#include <QLockFile>
#include <QMessageBox>
#include <QNetworkInformation>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QScreen>
#include <QStandardPaths>
#include <QThread>
#include <QTimer>

#include <memory>

#include "backend_bridge.h"

// CMakeLists.txt 通过 XIEQIAN_APP_VERSION 注入版本号；单独编译 main.cpp 时兜底
#ifndef XIEQIAN_APP_VERSION
#define XIEQIAN_APP_VERSION "1.2.7"
#endif

#ifdef Q_OS_WIN
#include <QAbstractNativeEventFilter>
#include <QPointer>

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <windowsx.h>
#endif

namespace {

#ifdef Q_OS_WIN
// 无边框窗口在 Qt 里默认没有 WS_THICKFRAME，系统既不提供边缘缩放，
// QWindow::startSystemResize() 也会因为缺少系统菜单而直接失败。
// 这里补回厚边框样式，客户区由下面的 WM_NCCALCSIZE 铺满整个窗口，
// 所以视觉上只剩 1px 透明系统边框。
void applyNativeThickFrame(QQuickWindow *window)
{
    if (window == nullptr) {
        return;
    }

    const HWND hwnd = reinterpret_cast<HWND>(window->winId());
    if (hwnd == nullptr) {
        return;
    }

    const LONG_PTR style = GetWindowLongPtr(hwnd, GWL_STYLE);
    if ((style & WS_THICKFRAME) != 0) {
        return;
    }

    SetWindowLongPtr(hwnd, GWL_STYLE, style | WS_THICKFRAME);
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

// 窗口几何完全交给系统：客户区覆盖整窗、边缘缩放走原生命中测试、
// 标题栏走 HTCAPTION（拖动/吸附/还原/双击最大化都是 Win32 原生行为）。
// QML 不再写 x/y/width/height，也不会出现动画中间态与合成表面错位。
class FramelessWindowFilter : public QAbstractNativeEventFilter
{
public:
    explicit FramelessWindowFilter(QQuickWindow *window) : window_(window) {}

    bool nativeEventFilter(const QByteArray &eventType, void *message, qintptr *result) override
    {
        if ((eventType != "windows_generic_MSG" && eventType != "windows_dispatcher_MSG")
            || result == nullptr || window_.isNull()) {
            return false;
        }

        MSG *msg = static_cast<MSG *>(message);
        if (msg->hwnd != reinterpret_cast<HWND>(window_->winId())) {
            return false;
        }

        if (msg->message == WM_NCCALCSIZE) {
            return handleNcCalcSize(msg, result);
        }
        if (msg->message == WM_NCHITTEST) {
            return handleNcHitTest(msg, result);
        }
        return false;
    }

private:
    // 客户区铺满窗口：普通状态去掉系统边框内缩，最大化时对齐显示器工作区。
    // 两处都返回 0，系统不会再给客户区留黑边。
    bool handleNcCalcSize(MSG *msg, qintptr *result)
    {
        if (msg->wParam == FALSE) {
            return false;
        }

        auto *params = reinterpret_cast<NCCALCSIZE_PARAMS *>(msg->lParam);
        if (params == nullptr) {
            return false;
        }

        if (IsZoomed(msg->hwnd) == TRUE) {
            MONITORINFO monitor{};
            monitor.cbSize = sizeof(monitor);
            if (GetMonitorInfo(MonitorFromWindow(msg->hwnd, MONITOR_DEFAULTTONEAREST),
                               &monitor) != 0) {
                params->rgrc[0] = monitor.rcWork;
            }
        }

        *result = 0;
        return true;
    }

    // 命中测试：
    // - 非最大化时边缘 6px 返回 HTLEFT/HTTOP 等，缩放与贴边都交给系统；
    // - 最大化时边缘一律 HTCLIENT，避免拉出黑边或错位；
    // - 标题栏区域返回 HTCAPTION，拖动最大化窗口即原生“扯下来”还原。
    bool handleNcHitTest(MSG *msg, qintptr *result)
    {
        POINT cursor{GET_X_LPARAM(msg->lParam), GET_Y_LPARAM(msg->lParam)};
        if (ScreenToClient(msg->hwnd, &cursor) == 0) {
            return false;
        }

        RECT client{};
        if (GetClientRect(msg->hwnd, &client) == 0) {
            return false;
        }

        const int width = client.right - client.left;
        const int height = client.bottom - client.top;
        if (width <= 0 || height <= 0) {
            return false;
        }

        const bool maximized = IsZoomed(msg->hwnd) == TRUE;
        const int captionHeight = captionHeightPx();
        const int captionInset = captionInsetPx();

        const bool inCaption = cursor.y < captionHeight && cursor.x < width - captionInset;
        if (inCaption) {
            *result = HTCAPTION;
            return true;
        }

        if (maximized) {
            *result = HTCLIENT;
            return true;
        }

        const int border = resizeBorderPx();
        const bool left = cursor.x < border;
        const bool right = cursor.x >= width - border;
        const bool top = cursor.y < border;
        const bool bottom = cursor.y >= height - border;

        if (left && top) {
            *result = HTTOPLEFT;
        } else if (right && top) {
            *result = HTTOPRIGHT;
        } else if (left && bottom) {
            *result = HTBOTTOMLEFT;
        } else if (right && bottom) {
            *result = HTBOTTOMRIGHT;
        } else if (left) {
            *result = HTLEFT;
        } else if (right) {
            *result = HTRIGHT;
        } else if (top) {
            *result = HTTOP;
        } else if (bottom) {
            *result = HTBOTTOM;
        } else {
            return false;
        }

        return true;
    }

    // 命中区域按物理像素计算，需要跟着 DPI 缩放走，否则高缩放下边角很难点中
    [[nodiscard]] int resizeBorderPx() const
    {
        const qreal ratio = devicePixelRatio();
        return qMax(4, qRound(5.0 * ratio));
    }

    [[nodiscard]] int captionHeightPx() const
    {
        const int value = window_->property("captionHeight").toInt();
        return value > 0 ? qRound(value * devicePixelRatio()) : 60;
    }

    [[nodiscard]] int captionInsetPx() const
    {
        const int value = window_->property("captionInset").toInt();
        return value > 0 ? qRound(value * devicePixelRatio()) : 152;
    }

    [[nodiscard]] qreal devicePixelRatio() const
    {
        if (QScreen *screen = window_->screen()) {
            return qMax<qreal>(1.0, screen->devicePixelRatio());
        }
        return 1.0;
    }

    QPointer<QQuickWindow> window_;
};
#endif

QString singleInstanceKey()
{
    // 安装路径 + 用户目录共同参与哈希：多副本、多用户之间互不干扰
    const QString seed = QCoreApplication::applicationFilePath() + QLatin1Char('|')
                         + QDir::homePath();
    return QStringLiteral("XieQian.singleinstance.%1")
        .arg(QString::number(static_cast<qulonglong>(qHash(seed)), 16));
}

// 通知已运行的主实例把窗口拉到前台。主实例可能正在初始化数据库（几百毫秒），
// 因此这里短间隔重试几次，避免次实例抢在激活通道 listen 之前静默失败。
bool notifyExistingInstance(const QString &key)
{
#ifdef Q_OS_WIN
    // 次实例主动放弃前台权，允许主实例调用 SetForegroundWindow 抢焦点；
    // 否则 Windows 的前台锁会把 requestActivate 降级成任务栏闪烁。
    AllowSetForegroundWindow(ASFW_ANY);
#endif

    constexpr int kMaxAttempts = 5;
    for (int attempt = 0; attempt < kMaxAttempts; ++attempt) {
        QLocalSocket socket;
        socket.connectToServer(key);
        if (socket.waitForConnected(400)) {
            socket.write("ACTIVATE");
            socket.flush();
            (void)socket.waitForBytesWritten(400);
            socket.disconnectFromServer();
            if (socket.state() != QLocalSocket::UnconnectedState) {
                (void)socket.waitForDisconnected(200);
            }
            return true;
        }

        if (attempt + 1 < kMaxAttempts) {
            QThread::msleep(120);
        }
    }
    return false;
}

// 把主窗口从后台 / 最小化状态拉到前台。
// 先恢复窗口状态再 raise + requestActivate；Windows 上再走一次 Win32 兜底，
// 因为 Qt 的 requestActivate 在部分场景会被前台锁忽略。
void activateMainWindow(QQuickWindow *window)
{
    if (window == nullptr) {
        return;
    }

    // 保留“最大化”状态：只摘掉 Minimized 位，而不是无脑 showNormal 把窗口缩回去
    const Qt::WindowStates state = window->windowStates();
    if (state & Qt::WindowMinimized) {
        window->setWindowStates(state & ~Qt::WindowMinimized);
    }
    if (window->visibility() == QWindow::Hidden) {
        window->show();
    }
    window->raise();
    window->requestActivate();

#ifdef Q_OS_WIN
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    if (hwnd == nullptr) {
        // 兜底：按 QML 里的窗口标题找（当前无翻译资源，标题固定）
        hwnd = FindWindowW(L"撷签 · 课堂抽签", nullptr);
    }
    if (hwnd != nullptr) {
        if (IsIconic(hwnd) == TRUE) {
            ShowWindow(hwnd, SW_RESTORE);
        } else {
            ShowWindow(hwnd, SW_SHOW);
        }
        SetWindowPos(hwnd, HWND_TOP, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
        BringWindowToTop(hwnd);
        SetForegroundWindow(hwnd);
    }
#endif

    // 窗口管理器（尤其是“窗口已在前台但被其它窗口盖住”）会在随后的合成帧
    // 才处理激活请求，再补一次 raise，确保用户真的看到窗口。
    QTimer::singleShot(80, window, [window]() {
        window->raise();
        window->requestActivate();
    });
}

}  // namespace

int main(int argc, char *argv[])
{
    // 高 DPI 下不做四舍五入，1px 边框与 16px 圆角才不会被缩放成 2px 或 0px
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(
        Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);

    QApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("XieQian"));
    QCoreApplication::setApplicationVersion(QStringLiteral(XIEQIAN_APP_VERSION));
    // 任务栏与窗口图标：rc 资源负责 exe 图标，这里保证运行时窗口也用同一枚图标
    app.setWindowIcon(QIcon(QStringLiteral(":/ui/assets/app-icon-512.png")));

    // ── 网络前置拦截 ────────────────────────────────────────────────
    // 启动时就把 QNetworkInformation 的可达性后端装好，之后每个 AI 入口
    // （颁奖词 / 名单 OCR / 成绩单 OCR / 函数生成）在发请求前都能同步判断：
    // 断网直接返回“无网络连接”，不会先建 socket 再等 30 秒超时。
    if (!QNetworkInformation::loadDefaultBackend()) {
        qWarning().noquote() << "[NET] reachability backend unavailable | AI 请求将退化放行";
    }
    if (QNetworkInformation *network = QNetworkInformation::instance()) {
        const auto logReachability = [](QNetworkInformation::Reachability value) {
            const char *name = "Unknown";
            switch (value) {
            case QNetworkInformation::Reachability::Online:
                name = "Online";
                break;
            case QNetworkInformation::Reachability::Disconnected:
                name = "Disconnected";
                break;
            case QNetworkInformation::Reachability::Local:
                name = "Local";
                break;
            case QNetworkInformation::Reachability::Site:
                name = "Site";
                break;
            case QNetworkInformation::Reachability::Unknown:
                name = "Unknown";
                break;
            }
            qInfo().noquote() << "[NET] reachability=" << name;
        };
        QObject::connect(network, &QNetworkInformation::reachabilityChanged, &app,
                         logReachability);
        logReachability(network->reachability());
    }

    // 单实例锁 + 激活通道：两个进程同时写 SQLite 会互相覆盖状态；
    // 已有实例时唤醒它的窗口再退出，而不是只弹“已在运行”。
    const QString instanceKey = singleInstanceKey();
    const QString lockPath = QDir(QStandardPaths::writableLocation(QStandardPaths::TempLocation))
                                 .filePath(QStringLiteral("XieQian.lock"));
    QLockFile lockFile(lockPath);
    lockFile.setStaleLockTime(0);
    if (!lockFile.tryLock(150)) {
        if (notifyExistingInstance(instanceKey)) {
            return 0;
        }
        // 唤醒失败：只有锁确实陈旧（持有者进程已死）才接管，避免破坏互斥
        if (!lockFile.removeStaleLockFile() || !lockFile.tryLock(500)) {
            // 锁仍被活进程持有但激活通道不可用：给出明确提示，而不是静默退出让用户以为程序没启动
            QMessageBox::information(
                nullptr, QStringLiteral("撷签 · 已在运行"),
                QStringLiteral("撷签已经在运行，但主窗口暂时没有响应。\n"
                               "请稍候在任务栏中切换到「撷签」，或关闭后台进程后重试。"));
            return 0;
        }
    }

    // 激活通道必须在初始化数据库之前就位：主实例建库期间启动的第二个实例
    // 也要能连上来，否则会因为“server 还没 listen”而误判为没有主实例。
    QLocalServer activationServer;
    activationServer.setSocketOptions(QLocalServer::UserAccessOption);
    if (!activationServer.listen(instanceKey)) {
        // 上次进程异常退出可能残留同名 server，清理后重试一次
        QLocalServer::removeServer(instanceKey);
        if (!activationServer.listen(instanceKey)) {
            qWarning().noquote() << "[LIFE] activation server unavailable:"
                                 << activationServer.errorString();
        }
    }

    QQuickWindow *mainWindow = nullptr;
    bool activationPending = false;
    const auto activateWhenReady = [&mainWindow, &activationPending]() {
        if (mainWindow != nullptr) {
            activateMainWindow(mainWindow);
            activationPending = false;
        } else {
            // 窗口还没加载完：先记下请求，engine.load 之后补做
            activationPending = true;
        }
    };

    QObject::connect(&activationServer, &QLocalServer::newConnection, &activationServer,
                     [&activationServer, &activateWhenReady]() {
                         while (QLocalSocket *socket = activationServer.nextPendingConnection()) {
                             // 本地套接字按字节流投递：一条 8 字节的 ACTIVATE 也可能被拆成
                             // 多次 readyRead。缓冲用 shared_ptr 按连接独立持有——lambda 被
                             // Qt 复制保存，以下两次调用必须共用同一份缓冲。
                             auto readPending = [socket, &activationServer, &activateWhenReady,
                                                 buffer = std::make_shared<QByteArray>()]() {
                                 *buffer += socket->readAll();
                                 if (!buffer->contains("ACTIVATE")) {
                                     // 防御异常客户端：不无限累积，超长直接断开
                                     if (buffer->size() > 64) {
                                         socket->disconnectFromServer();
                                     }
                                     return;
                                 }
                                 buffer->clear();
                                 // 回调里只读数据 + 排期；真正的 raise/requestActivate
                                 // 排到事件循环空闲再执行，避免在 socket 回调里嵌套处理
                                 // 窗口事件（主线程被占满时次实例会一直等不到响应而卡死）。
                                 QTimer::singleShot(0, &activationServer, activateWhenReady);
                                 socket->disconnectFromServer();
                             };
                             QObject::connect(socket, &QLocalSocket::readyRead, socket, readPending);
                             QObject::connect(socket, &QLocalSocket::disconnected, socket,
                                              &QLocalSocket::deleteLater);
                             // readyRead 只对“连接建立之后新到达”的数据发射；若次实例在
                             // newConnection 投递前就把 ACTIVATE 写进了管道，这里主动排空
                             // 一次，避免唤醒请求被永久遗漏（第二次点图标“没反应”）。
                             if (socket->bytesAvailable() > 0) {
                                 readPending();
                             }
                         }
                     });

    BackendBridge backendBridge;

    // ── 数据库防弹衣回执 ──────────────────────────────────────────
    // quick_check 与隔离重建在 BackendBridge 启动流程内完成：损坏库会被静默改名为
    // data_corrupted_<时间戳>.db 并立刻重建新库。这里只负责把“数据已隔离重置”
    // 用一次阻塞弹窗讲清楚，绝不让用户面对白屏或闪退。
    const auto reportRecoveredDatabase = [](const QString &oldFile) {
        qWarning().noquote() << "[DB] startup recovery | isolated=" << oldFile;
        QMessageBox::warning(
            nullptr, QStringLiteral("撷签 · 数据已隔离重置"),
            QStringLiteral("检测到本地数据库损坏（多由突然断电或还原卡中断写入导致）。\n\n"
                           "旧库已自动隔离为：\n%1\n\n"
                           "程序已重建新数据库，抽签功能可以继续使用；"
                           "如需找回名单，可把该文件交给技术支持尝试修复。")
                .arg(oldFile));
    };
    if (!backendBridge.recoveredDatabasePath().isEmpty()) {
        reportRecoveredDatabase(backendBridge.recoveredDatabasePath());
    }
    // quick_check 超过主线程 200ms 等待上限时，恢复会稍后在事件循环里完成，
    // 用信号再补一次提示（快路径下信号在构造期已发出，不会重复弹窗）。
    QObject::connect(&backendBridge, &BackendBridge::storageRecovered, &app,
                     reportRecoveredDatabase);

    if (!backendBridge.storageReady()) {
        QMessageBox::warning(nullptr, QStringLiteral("撷签 · 数据存储"),
                             QStringLiteral("本地数据库初始化失败，本次运行的数据不会保存。\n\n%1")
                                 .arg(backendBridge.storageError()));
    }

    QQmlApplicationEngine engine;
    // QML 所有页面都通过 backendBridge 访问后端；缺这条注册会让按钮点击后全部无响应
    engine.rootContext()->setContextProperty(QStringLiteral("backendBridge"), &backendBridge);

    engine.load(QUrl(QStringLiteral("qrc:/ui/qml/Main.qml")));

    if (engine.rootObjects().isEmpty()) {
        return -1;
    }

    mainWindow = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());

#ifdef Q_OS_WIN
    if (mainWindow != nullptr) {
        applyNativeThickFrame(mainWindow);
        app.installNativeEventFilter(new FramelessWindowFilter(mainWindow));
    }
#endif

    // 启动阶段到达的“唤醒”请求在这里兑现
    if (activationPending) {
        activateMainWindow(mainWindow);
        activationPending = false;
    }

    return app.exec();
}
