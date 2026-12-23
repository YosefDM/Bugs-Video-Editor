/*
 * Copyright (c) 2026 BUGS! Video Editor contributors
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

#include "simplemodewidget.h"

#include "collageitemview.h"

#include "Logger.h"
#include "qmltypes/qmlutilities.h"
#include "simplecontroller.h"
#include "videowidget.h"

#include <QApplication>
#include <QDir>
#include <QDragEnterEvent>
#include <QDropEvent>
#include <QFontDatabase>
#include <QHBoxLayout>
#include <QKeyEvent>
#include <QLabel>
#include <QMimeData>
#include <QMouseEvent>
#include <QPointingDevice>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWidget>
#include <QResizeEvent>
#include <QTouchEvent>
#include <QVBoxLayout>
#include <QtQml/qqml.h>

namespace {

const int kHeaderHeight = 64;
const int kLibraryWidth = 300;
const int kOptionsWidth = 300;
// Below this window width, such as a window snapped to half the screen, the side panels narrow
// so the video and tools keep enough room.
const int kNarrowWindow = 1100;
const int kNarrowSideWidth = 240;
const int kControlsHeight = 190; // room above the strip for the playhead's handle

// TEMPORARY, for comparing on Windows: BUGS_TOUCH=native leaves touch to Qt Quick, =off has the
// views refuse it (as in 1.2.0's first test build), and BUGS_TOUCH_LOG=1 logs where each touch
// and mouse event goes.
enum class TouchMode { Mouse, Native, Off };
TouchMode touchMode()
{
    const QByteArray mode = qgetenv("BUGS_TOUCH");
    return mode == "native" ? TouchMode::Native : mode == "off" ? TouchMode::Off : TouchMode::Mouse;
}
bool touchLog()
{
    static const bool on = !qgetenv("BUGS_TOUCH_LOG").isEmpty();
    return on;
}

QDir simpleQmlDir()
{
    QDir dir = QmlUtilities::qmlDir();
    dir.cd(QStringLiteral("views"));
    dir.cd(QStringLiteral("simple"));
    return dir;
}

void loadFonts()
{
    // Bundled so the app looks right offline and on any Windows install.
    QDir dir = simpleQmlDir();
    dir.cd(QStringLiteral("fonts"));
    const auto files = dir.entryList({QStringLiteral("*.ttf")}, QDir::Files);
    for (const auto &file : files) {
        if (QFontDatabase::addApplicationFont(dir.filePath(file)) < 0)
            LOG_WARNING() << "failed to load font" << file;
    }
}

} // namespace

SimpleModeWidget::SimpleModeWidget(QWidget *parent)
    : QWidget(parent)
    , m_controller(new SimpleController(this))
{
    loadFonts();
    qmlRegisterType<CollageItemView>("BugsSimple", 1, 0, "CollageItemView");
    setAcceptDrops(true);
    setFocusPolicy(Qt::StrongFocus);
    setAutoFillBackground(true);
    // Simple mode is in English. A right-to-left language chosen in Advanced would otherwise
    // swap the library and tool panels while the words stay left to right.
    setLayoutDirection(Qt::LeftToRight);

    auto *root = new QVBoxLayout(this);
    root->setContentsMargins(0, 0, 0, 0);
    root->setSpacing(0);

    auto *header = addView(QStringLiteral("Header.qml"));
    header->setFixedHeight(kHeaderHeight);
    root->addWidget(header);

    auto *body = new QHBoxLayout;
    body->setContentsMargins(0, 0, 0, 0);
    body->setSpacing(0);
    root->addLayout(body, 1);

    m_library = addView(QStringLiteral("Library.qml"));
    m_library->setFixedWidth(kLibraryWidth);
    body->addWidget(m_library);

    m_centerLayout = new QVBoxLayout;
    m_centerLayout->setContentsMargins(0, 0, 0, 0);
    m_centerLayout->setSpacing(0);
    body->addLayout(m_centerLayout, 1);

    // Holds the borrowed video widget with the mockup's breathing room around it.
    auto *preview = new QWidget(this);
    m_previewLayout = new QVBoxLayout(preview);
    m_previewLayout->setContentsMargins(24, 20, 24, 0);
    // Takes the video's place while a collage is open.
    m_collageView = addView(QStringLiteral("CollageView.qml"));
    m_collageView->hide();
    m_previewLayout->addWidget(m_collageView);
    m_centerLayout->addWidget(preview, 1);

    auto *controls = addView(QStringLiteral("Editor.qml"));
    controls->setFixedHeight(kControlsHeight);
    m_centerLayout->addWidget(controls);

    m_options = addView(QStringLiteral("Options.qml"));
    m_options->setFixedWidth(kOptionsWidth);
    body->addWidget(m_options);

    m_welcome = addView(QStringLiteral("Welcome.qml"));
    m_welcome->setParent(this);
    m_welcome->hide();

    // Drawn over everything, with see-through dimming around the card.
    m_dialogs = addView(QStringLiteral("Dialogs.qml"));
    m_dialogs->setParent(this);
    m_dialogs->setAttribute(Qt::WA_AlwaysStackOnTop);
    m_dialogs->setAttribute(Qt::WA_TranslucentBackground);
    m_dialogs->setClearColor(Qt::transparent);
    m_dialogs->hide();
    connect(m_controller, &SimpleController::dialogChanged, this, [this]() {
        if (!m_controller->dialog().isEmpty()) {
            m_dialogs->setGeometry(rect());
            m_dialogs->show();
            m_dialogs->raise();
            m_dialogs->setFocus();
        } else {
            m_dialogs->hide();
            setFocus();
        }
    });

    connect(m_controller, &SimpleController::changed, this, &SimpleModeWidget::applyTheme);
    connect(m_controller, &SimpleController::changed, this, &SimpleModeWidget::updateWelcome);
    connect(m_controller, &SimpleController::changed, this, &SimpleModeWidget::updateCollageView);
    applyTheme();
    hide();
}

QQuickWidget *SimpleModeWidget::addView(const QString &fileName)
{
    auto *view = new QQuickWidget(QmlUtilities::sharedEngine(), this);
    view->setResizeMode(QQuickWidget::SizeRootObjectToView);
    QmlUtilities::setCommonProperties(view->rootContext());
    view->rootContext()->setContextProperty(QStringLiteral("simple"), m_controller);
    view->setSource(QUrl::fromLocalFile(simpleQmlDir().absoluteFilePath(fileName)));
    if (view->status() != QQuickWidget::Ready) {
        for (const auto &error : view->errors())
            LOG_ERROR() << error.toString();
    }
    // Keeps keyboard focus on the page unless a text box wants it.
    view->setFocusPolicy(Qt::ClickFocus);
    // Touch is taken so that touchAsMouse() sees it.
    view->setAttribute(Qt::WA_AcceptTouchEvents, touchMode() != TouchMode::Off);
    m_views << view;
    return view;
}

void SimpleModeWidget::applyTheme()
{
    const QColor background = m_controller->dark() ? QColor(0x11, 0x12, 0x14)
                                                   : QColor(0xF6, 0xF7, 0xF9);
    QPalette p = palette();
    p.setColor(QPalette::Window, background);
    setPalette(p);
    for (auto *view : std::as_const(m_views)) {
        if (view != m_dialogs)
            view->setClearColor(background);
    }
}

void SimpleModeWidget::updateCollageView()
{
    // While photos are picked, the collage view's empty state replaces the open file, so it is
    // clear the picture shown is not what Finish would save.
    const bool collage = m_active
                         && (m_controller->collageActive() || m_controller->collagePicking());
    m_collageView->setVisible(collage);
    if (m_videoWidget)
        m_videoWidget->setVisible(!collage);
}

void SimpleModeWidget::updateWelcome()
{
    if (!m_welcome)
        return;
    const bool show = m_active && m_controller->welcome();
    if (show != m_welcome->isVisible()) {
        m_welcome->setVisible(show);
        if (show) {
            m_welcome->setGeometry(rect());
            m_welcome->raise();
        }
    }
}

void SimpleModeWidget::enter(QWidget *videoWidget)
{
    if (m_active)
        return;
    m_active = true;
    m_videoWidget = videoWidget;
    m_previewLayout->addWidget(m_videoWidget);
    m_videoWidget->show();

    auto *video = qobject_cast<Mlt::VideoWidget *>(videoWidget);
    video->rootContext()->setContextProperty(QStringLiteral("simple"), m_controller);
    video->setPersistentVui(
        QUrl::fromLocalFile(simpleQmlDir().absoluteFilePath(QStringLiteral("Vui.qml"))));
    // The preview stays dark in both light and dark mode.
    video->setClearColor(QColor(0x0B, 0x0C, 0x0E));
    video->quickWindow()->setColor(QColor(0x0B, 0x0C, 0x0E));
    m_videoWidget->installEventFilter(this);
    // As for the other views: a finger drags the crop box and the words like the mouse does.
    m_videoAcceptedTouch = video->testAttribute(Qt::WA_AcceptTouchEvents);
    video->setAttribute(Qt::WA_AcceptTouchEvents, touchMode() != TouchMode::Off);

    qApp->installEventFilter(this);
    show();
    raise();
    m_controller->activate();
    updateWelcome();
    setFocus();
}

void SimpleModeWidget::leave()
{
    if (!m_active)
        return;
    m_active = false;
    qApp->removeEventFilter(this);
    m_controller->deactivate();
    m_videoWidget->removeEventFilter(this);
    m_previewLayout->removeWidget(m_videoWidget);

    auto *video = qobject_cast<Mlt::VideoWidget *>(m_videoWidget);
    video->setAttribute(Qt::WA_AcceptTouchEvents, m_videoAcceptedTouch);
    video->setPersistentVui(QUrl());
    video->setClearColor(palette().window().color());
    m_videoWidget = nullptr;
    m_welcome->hide();
    hide();
}

bool SimpleModeWidget::eventFilter(QObject *watched, QEvent *event)
{
    if (touchLog()) {
        switch (event->type()) {
        case QEvent::TouchBegin:
        case QEvent::TouchUpdate:
        case QEvent::TouchEnd:
        case QEvent::TouchCancel: {
            auto *touch = static_cast<QTouchEvent *>(event);
            LOG_INFO() << "touch" << event->type() << watched->metaObject()->className()
                       << watched->objectName() << "points" << touch->points().size()
                       << (touch->points().isEmpty() ? QPointF()
                                                     : touch->points().first().position())
                       << "accepted" << event->isAccepted() << "spontaneous"
                       << event->spontaneous();
            break;
        }
        case QEvent::MouseButtonPress:
        case QEvent::MouseButtonRelease:
        case QEvent::MouseButtonDblClick: {
            auto *mouse = static_cast<QMouseEvent *>(event);
            LOG_INFO() << "mouse" << event->type() << watched->metaObject()->className()
                       << watched->objectName() << mouse->position() << "source" << mouse->source()
                       << "device" << mouse->pointingDevice()->name() << "spontaneous"
                       << event->spontaneous();
            break;
        }
        case QEvent::FocusIn:
            LOG_INFO() << "focus in" << watched->metaObject()->className() << watched->objectName();
            break;
        default:
            break;
        }
    }
    if (m_active && touchMode() == TouchMode::Mouse) {
        switch (event->type()) {
        case QEvent::TouchBegin:
        case QEvent::TouchUpdate:
        case QEvent::TouchEnd:
        case QEvent::TouchCancel: {
            auto *view = qobject_cast<QQuickWidget *>(watched);
            if (view && (m_views.contains(view) || watched == m_videoWidget))
                return touchAsMouse(view, static_cast<QTouchEvent *>(event));
            break;
        }
        default:
            break;
        }
    }
    if (m_active) {
        switch (event->type()) {
        case QEvent::ShortcutOverride:
            // Advanced's hundreds of keyboard shortcuts must not act on its hidden timeline.
            event->accept();
            return false;
        case QEvent::KeyPress:
            // The video widget hands keys it does not use to Advanced, which swallows Space.
            if (watched == m_videoWidget) {
                keyPressEvent(static_cast<QKeyEvent *>(event));
                return event->isAccepted();
            }
            // After clicking a button or the strip, the panel that was clicked has the keyboard.
            // Space and the arrows still play and step, unless Levi is typing in a box.
            if (isPlayerKeyFor(watched)) {
                auto *key = static_cast<QKeyEvent *>(event);
                key->setAccepted(true);
                keyPressEvent(key);
                if (key->isAccepted())
                    return true;
                key->setAccepted(true);
            }
            break;
        case QEvent::Wheel:
            // Advanced uses the wheel to zoom the video.
            if (watched == m_videoWidget)
                return true;
            break;
        default:
            break;
        }
    }
    return QWidget::eventFilter(watched, event);
}

// Levi's laptop has a touch screen, and a finger must do just what the mouse does. Windows turns
// a tap into a click itself, but Qt Quick ignores those clicks because it handles touch on its
// own, and its own handling never finished a tap on a time box, so the cursor never appeared, nor
// let a slider be dragged. So each touch on Simple mode's views is handed on as the press, moves
// and release of the mouse, with the keyboard going to the panel tapped, as a click gives it.
// Only the first finger counts; Advanced keeps Shotcut's own touch handling.
bool SimpleModeWidget::touchAsMouse(QWidget *view, QTouchEvent *touch)
{
    touch->accept();
    const QEventPoint *point = nullptr;
    if (touch->type() == QEvent::TouchBegin) {
        if (touch->points().isEmpty())
            return true;
        point = &touch->points().constFirst();
        m_touchId = point->id();
        m_touchView = view;
    } else {
        if (view != m_touchView)
            return true;
        point = touch->pointById(m_touchId);
        if (!point)
            return true;
    }
    QEvent::Type type = QEvent::MouseMove;
    Qt::MouseButton button = Qt::NoButton;
    Qt::MouseButtons buttons = Qt::LeftButton;
    if (touch->type() == QEvent::TouchBegin) {
        type = QEvent::MouseButtonPress;
        button = Qt::LeftButton;
        if (view->focusPolicy() & Qt::ClickFocus)
            view->setFocus(Qt::MouseFocusReason);
    } else if (touch->type() == QEvent::TouchEnd || touch->type() == QEvent::TouchCancel
               || point->state() == QEventPoint::State::Released) {
        type = QEvent::MouseButtonRelease;
        button = Qt::LeftButton;
        buttons = Qt::NoButton;
    } else if (point->state() == QEventPoint::State::Stationary) {
        return true;
    }
    const QPointF local = point->position();
    const QPointF scene = view->mapTo(view->window(), local);
    QMouseEvent mouse(type,
                      local,
                      scene,
                      point->globalPosition(),
                      button,
                      buttons,
                      touch->modifiers(),
                      QPointingDevice::primaryPointingDevice());
    if (type == QEvent::MouseButtonRelease) {
        m_touchView.clear();
        m_touchId = -1;
    }
    QCoreApplication::sendEvent(view, &mouse);
    return true;
}

bool SimpleModeWidget::isPlayerKeyFor(QObject *watched) const
{
    auto *view = qobject_cast<QQuickWidget *>(watched);
    if (!view || !m_views.contains(view) || view == m_dialogs || view == m_welcome)
        return false;
    const QQuickItem *item = view->quickWindow()->activeFocusItem();
    return !item || !(item->inherits("QQuickTextInput") || item->inherits("QQuickTextEdit"));
}

void SimpleModeWidget::resizeEvent(QResizeEvent *event)
{
    QWidget::resizeEvent(event);
    const bool narrow = width() < kNarrowWindow;
    m_library->setFixedWidth(narrow ? kNarrowSideWidth : kLibraryWidth);
    m_options->setFixedWidth(narrow ? kNarrowSideWidth : kOptionsWidth);
    if (m_welcome)
        m_welcome->setGeometry(rect());
    if (m_dialogs)
        m_dialogs->setGeometry(rect());
}

void SimpleModeWidget::keyPressEvent(QKeyEvent *event)
{
    const bool control = event->modifiers() & Qt::ControlModifier;
    const bool shift = event->modifiers() & Qt::ShiftModifier;
    switch (event->key()) {
    case Qt::Key_Space:
        m_controller->togglePlay();
        return;
    case Qt::Key_Delete:
    case Qt::Key_Backspace:
        // Removes the selected text or sticker on a collage.
        if (m_controller->collageActive() && m_controller->collageSelectedItem() >= 0) {
            m_controller->removeCollageItem(m_controller->collageSelectedItem());
            return;
        }
        break;
    case Qt::Key_Left:
        m_controller->stepFrames(shift ? -30 : -1);
        return;
    case Qt::Key_Right:
        m_controller->stepFrames(shift ? 30 : 1);
        return;
    case Qt::Key_Z:
        if (control) {
            if (shift)
                m_controller->redo();
            else
                m_controller->undo();
            return;
        }
        break;
    case Qt::Key_Y:
        if (control) {
            m_controller->redo();
            return;
        }
        break;
    default:
        break;
    }
    QWidget::keyPressEvent(event);
}

void SimpleModeWidget::dragEnterEvent(QDragEnterEvent *event)
{
    if (event->mimeData()->hasUrls())
        event->acceptProposedAction();
}

void SimpleModeWidget::dropEvent(QDropEvent *event)
{
    m_controller->addUrls(event->mimeData()->urls());
    event->acceptProposedAction();
}
