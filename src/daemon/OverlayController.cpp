#include "OverlayController.hpp"
#include "SocketServer.hpp"

#include <LayerShellQt/Window>

#include <QQuickWindow>
#include <QGuiApplication>
#include <QScreen>
#include <QProcess>
#include <QJsonDocument>
#include <QJsonObject>
#include <QDebug>
#include <QRect>

OverlayController::OverlayController(QQuickWindow *window, QObject *parent)
    : QObject(parent), m_window(window) {}

void OverlayController::setWindow(QQuickWindow *window) {
    m_window = window;
}

void OverlayController::bindSocketServer(SocketServer *server) {
    connect(server, &SocketServer::showRequested, this, &OverlayController::showOverlay);
    connect(server, &SocketServer::hideRequested, this, &OverlayController::hideOverlay);
    connect(server, &SocketServer::toggleRequested, this, &OverlayController::toggleOverlay);
}

QScreen* OverlayController::currentActiveScreen() const {
    QProcess process;
    process.start(QStringLiteral("hyprctl"), QStringList() << QStringLiteral("-j") << QStringLiteral("activeworkspace"));
    if (process.waitForFinished(500) && process.exitCode() == 0) {
        QByteArray output = process.readAllStandardOutput();
        QJsonParseError parseError;
        QJsonDocument doc = QJsonDocument::fromJson(output, &parseError);
        if (parseError.error == QJsonParseError::NoError && doc.isObject()) {
            QJsonObject obj = doc.object();
            QString monitorName = obj.value(QStringLiteral("monitor")).toString();
            if (!monitorName.isEmpty()) {
                const auto screens = QGuiApplication::screens();
                for (QScreen *screen : screens) {
                    if (screen && screen->name() == monitorName) {
                        qDebug() << "Matched active Hyprland monitor:" << monitorName << "to QScreen:" << screen->name();
                        return screen;
                    }
                }
                qWarning() << "Active Hyprland monitor '" << monitorName << "' was not found in QGuiApplication::screens().";
            } else {
                qWarning() << "hyprctl activeworkspace output missing 'monitor' property.";
            }
        } else {
            qWarning() << "Failed to parse hyprctl activeworkspace JSON:" << parseError.errorString();
        }
    } else {
        qWarning() << "hyprctl activeworkspace command failed or timed out. Error:" << process.errorString();
    }

    QScreen *primary = QGuiApplication::primaryScreen();
    qWarning() << "Falling back to primary screen:" << (primary ? primary->name() : QStringLiteral("null"));
    return primary;
}

void OverlayController::showOverlay() {
    if (!m_window) {
        return;
    }

    QScreen *targetScreen = currentActiveScreen();
    if (targetScreen) {
        if (m_window->screen() != targetScreen) {
            qDebug() << "Reassigning overlay from screen"
                     << (m_window->screen() ? m_window->screen()->name() : QStringLiteral("none"))
                     << "to" << targetScreen->name();
            m_window->setScreen(targetScreen);
        }
        auto *layerWindow = LayerShellQt::Window::get(m_window);
        if (layerWindow && layerWindow->screen() != targetScreen) {
            layerWindow->setScreen(targetScreen);
        }
        m_window->setGeometry(targetScreen->geometry());
    }

    m_window->show();
    m_window->requestActivate();
    m_window->raise();
}

void OverlayController::hideOverlay() {
    emit closeRequested();
}

void OverlayController::finishHide() {
    if (!m_window) {
        return;
    }
    m_window->hide();
}

void OverlayController::toggleOverlay() {
    if (!m_window) {
        return;
    }
    if (m_window->isVisible()) {
        hideOverlay();
    } else {
        showOverlay();
    }
}
