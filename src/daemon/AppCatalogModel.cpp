#include "AppCatalogModel.hpp"
#include "ConfigStore.hpp"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QTextStream>
#include <QStandardPaths>
#include <QSet>
#include <QProcess>
#include <QRegularExpression>
#include <QIcon>
#include <QDebug>

namespace {
QString cleanExec(const QString &exec) {
    QString result = exec;
    // Remove standard desktop entry field codes like %f, %F, %u, %U, %i, %c, %k etc.
    static QRegularExpression fieldCodeRegex(R"(\s*['"]?%[a-zA-Z]['"]?)");
    result.remove(fieldCodeRegex);
    return result.trimmed();
}

int matchScore(const QString &text, const QString &query) {
    if (query.isEmpty()) return 0;
    QString t = text.toLower();
    QString q = query.toLower();
    
    if (t == q) return 100;
    if (t.startsWith(q)) return 90 - t.indexOf(q);
    if (t.contains(q)) return 70 - t.indexOf(q);
    
    // Fuzzy subsequence match
    int textIdx = 0;
    int queryIdx = 0;
    while (textIdx < t.length() && queryIdx < q.length()) {
        if (t[textIdx] == q[queryIdx]) {
            queryIdx++;
        }
        textIdx++;
    }
    if (queryIdx == q.length()) {
        return 10;
    }
    return -1;
}

bool isHyprlandLuaConfig() {
    static const bool cached = QFile::exists(
        QDir::homePath() + "/.config/hypr/hyprland.lua");
    return cached;
}

QString escapeLuaString(const QString &s) {
    QString out = s;
    out.replace('\\', "\\\\");
    out.replace('"', "\\\"");
    return out;
}


} // namespace

AppCatalogModel::AppCatalogModel(ConfigStore *configStore, QObject *parent)
    : QAbstractListModel(parent), m_configStore(configStore), m_watcher(this), m_refreshTimer(this) {
    m_refreshTimer.setSingleShot(true);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this]() {
        m_refreshTimer.start(800);
    });
    connect(&m_refreshTimer, &QTimer::timeout, this, &AppCatalogModel::refresh);
    if (m_configStore) {
        connect(m_configStore, &ConfigStore::pinnedAppsChanged, this, &AppCatalogModel::rebuildWheelApps);
    }
    refresh();
}

int AppCatalogModel::rowCount(const QModelIndex &parent) const {
    if (parent.isValid()) {
        return 0;
    }
    return m_filteredApps.size();
}

QVariant AppCatalogModel::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() < 0 || index.row() >= m_filteredApps.size()) {
        return QVariant();
    }
    const AppInfo &app = m_filteredApps.at(index.row());
    switch (role) {
        case DesktopIdRole:
            return app.desktopId;
        case NameRole:
            return app.name;
        case ExecRole:
            return app.exec;
        case IconNameRole:
            return app.iconName;
        case FirstLetterRole:
            return app.firstLetter;
        case HasIconRole:
            return app.hasIcon;
        default:
            return QVariant();
    }
}

QHash<int, QByteArray> AppCatalogModel::roleNames() const {
    QHash<int, QByteArray> roles;
    roles[DesktopIdRole] = "desktopId";
    roles[NameRole] = "name";
    roles[ExecRole] = "exec";
    roles[IconNameRole] = "iconName";
    roles[FirstLetterRole] = "firstLetter";
    roles[HasIconRole] = "hasIcon";
    return roles;
}

QString AppCatalogModel::desktopIdAt(int row) const {
    if (row < 0 || row >= m_filteredApps.size()) return QString();
    return m_filteredApps.at(row).desktopId;
}

QString AppCatalogModel::nameAt(int row) const {
    if (row < 0 || row >= m_filteredApps.size()) return QString();
    return m_filteredApps.at(row).name;
}

QVariantMap AppCatalogModel::filteredAppAt(int row) const {
    if (row < 0 || row >= m_filteredApps.size()) return QVariantMap();
    const AppInfo &app = m_filteredApps.at(row);
    return {
        {QStringLiteral("desktopId"), app.desktopId},
        {QStringLiteral("name"), app.name},
        {QStringLiteral("exec"), app.exec},
        {QStringLiteral("iconName"), app.iconName},
        {QStringLiteral("firstLetter"), app.firstLetter},
        {QStringLiteral("hasIcon"), app.hasIcon},
    };
}

void AppCatalogModel::launch(const QString &desktopId) {
    const AppInfo *app = appByDesktopId(desktopId);
    if (app) {
        launchExec(app->exec);
    } else {
        // Fallback for hardcoded apps that might not have been fully parsed
        for (const auto &val : m_wheelApps) {
            QVariantMap map = val.toMap();
            if (map.value("desktopId").toString() == desktopId) {
                launchExec(map.value("exec").toString());
                return;
            }
        }
        qWarning() << "Could not launch app with desktopId:" << desktopId;
    }
}


// this needed to be changed to new lua syntax style from the old old hyprctl dispatch exec <exec
void AppCatalogModel::launchExec(const QString &exec) {
    QString cleaned = cleanExec(exec);
    if (cleaned.isEmpty()) {
        qWarning() << "Cleaned exec string is empty, cannot launch.";
        return;
    }

    QStringList args;
    if (isHyprlandLuaConfig()) {
        // Lua root: hyprctl dispatch evaluates everything after "dispatch"
        // as raw Lua (hl.dispatch(...)), so it must be a valid, self-contained
        // Lua expression passed as ONE argv element.
        const QString luaExpr = QStringLiteral("hl.dsp.exec_cmd(\"%1\")")
                                     .arg(escapeLuaString(cleaned));
        args << "dispatch" << luaExpr;
        qDebug() << "Launching via hyprctl dispatch (lua):" << luaExpr;
    } else {
        // Classic hyprlang root: original keyword-argument syntax.
        args << "dispatch" << "exec" << "--" << cleaned;
        qDebug() << "Launching via hyprctl dispatch (classic):" << cleaned;
    }

    QProcess::startDetached("hyprctl", args);
}

QString AppCatalogModel::searchQuery() const {
    return m_searchQuery;
}

int AppCatalogModel::count() const {
    return m_filteredApps.size();
}

void AppCatalogModel::setSearchQuery(const QString &query) {
    if (m_searchQuery == query) return;
    m_searchQuery = query;
    updateFilteredApps();
    emit searchQueryChanged();
}

QVariantList AppCatalogModel::wheelApps() const {
    return m_wheelApps;
}

const AppInfo *AppCatalogModel::appByDesktopId(const QString &desktopId) const {
    for (const auto &app : m_allApps) {
        if (app.desktopId == desktopId) {
            return &app;
        }
    }
    return nullptr;
}

const QVector<AppInfo> &AppCatalogModel::apps() const {
    return m_allApps;
}

QStringList AppCatalogModel::applicationDirectories() const {
    QStringList directories;
    for (const QString &dirPath : QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation)) {
        directories.append(dirPath);
        if (!QDir(dirPath).exists()) {
            continue;
        }

        QDirIterator it(dirPath, QDir::Dirs | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            directories.append(it.next());
        }
    }
    return directories;
}

void AppCatalogModel::scanApps() {
    m_allApps.clear();
    QSet<QString> processedDesktopIds;

    const QStringList appDirs = QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
    for (const QString &dirPath : appDirs) {
        QDir dir(dirPath);
        if (!dir.exists()) continue;

        // Scan recursively to catch subdirectories (e.g. kde or categories)
        QDirIterator it(dirPath, QStringList() << "*.desktop", QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            QString filePath = it.next();
            QString desktopId = QFileInfo(filePath).fileName();

            if (processedDesktopIds.contains(desktopId)) continue;
            processedDesktopIds.insert(desktopId);

            QFile file(filePath);
            if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) continue;

            QTextStream in(&file);
            QString name;
            QString exec;
            QString iconName;
            bool noDisplay = false;
            bool hidden = false;
            bool inDesktopEntry = false;

            while (!in.atEnd()) {
                QString line = in.readLine().trimmed();
                if (line.startsWith("[Desktop Entry]")) {
                    inDesktopEntry = true;
                    continue;
                }
                if (line.startsWith("[") && inDesktopEntry) {
                    // Entered another section
                    inDesktopEntry = false;
                }
                if (!inDesktopEntry) continue;

                // Simple parser
                if (line.startsWith("Name=")) {
                    name = line.mid(5).trimmed();
                } else if (line.startsWith("Exec=")) {
                    exec = line.mid(5).trimmed();
                } else if (line.startsWith("Icon=")) {
                    iconName = line.mid(5).trimmed();
                } else if (line.startsWith("NoDisplay=")) {
                    noDisplay = (line.mid(10).trimmed().toLower() == "true");
                } else if (line.startsWith("Hidden=")) {
                    hidden = (line.mid(7).trimmed().toLower() == "true");
                }
            }

            if (noDisplay || hidden || name.isEmpty() || exec.isEmpty()) {
                continue;
            }

            AppInfo app;
            app.desktopId = desktopId;
            app.name = name;
            app.exec = exec;
            app.iconName = iconName;
            app.firstLetter = name.left(1).toUpper();
            if (app.firstLetter.isEmpty()) {
                app.firstLetter = "?";
            }

            // Check if icon exists
            app.hasIcon = false;
            if (!iconName.isEmpty()) {
                if (QIcon::hasThemeIcon(iconName) || QFile::exists(iconName)) {
                    app.hasIcon = true;
                } else {
                    int lastDot = iconName.lastIndexOf('.');
                    if (lastDot > 0) {
                        QString nameWithoutExt = iconName.left(lastDot);
                        if (QIcon::hasThemeIcon(nameWithoutExt)) {
                            app.hasIcon = true;
                            app.iconName = nameWithoutExt;
                        }
                    }
                }
            }

            if (!app.hasIcon) {
                qWarning() << "Fallback to text icon for app:" << app.name << " (Icon entry:" << app.iconName << ")";
            }

            m_allApps.append(app);
        }
    }

    qDebug() << "scanApps:" << m_allApps.size() << "apps, kile found:"
         << (appByDesktopId("org.kde.kile.desktop") != nullptr);
        
}

void AppCatalogModel::rebuildWheelApps() {
    // Get target lists from ConfigStore or fallback
    QStringList targetDesktopIds;
    if (m_configStore) {
        targetDesktopIds = m_configStore->pinnedApps();
    }

    // Fill remaining slots up to at least 8 elements using non-duplicate discovered system apps
    QSet<QString> addedIds(targetDesktopIds.begin(), targetDesktopIds.end());
    for (const AppInfo &app : m_allApps) {
        if (targetDesktopIds.size() >= 8) {
            break;
        }
        if (!addedIds.contains(app.desktopId)) {
            targetDesktopIds.append(app.desktopId);
            addedIds.insert(app.desktopId);
        }
    }

    m_wheelApps.clear();
    for (int i = 0; i < targetDesktopIds.size(); ++i) {
        QString targetId = targetDesktopIds.at(i);
        const AppInfo *foundApp = appByDesktopId(targetId);
        
        QVariantMap map;
        if (foundApp) {
            map["desktopId"] = foundApp->desktopId;
            map["name"] = foundApp->name;
            map["exec"] = foundApp->exec;
            map["iconName"] = foundApp->iconName;
            map["firstLetter"] = foundApp->firstLetter;
            map["hasIcon"] = foundApp->hasIcon;
        } else {
            // Setup generic fallback item for pinned apps not installed on system
            map["desktopId"] = targetId;
            QString base = targetId;
            if (base.endsWith(".desktop")) {
                base.chop(8);
            }
            QString fallbackExec = base;
            QString fallbackIcon = base;
            QString fallbackName;
            if (!base.isEmpty()) {
                fallbackName = base.at(0).toUpper() + base.mid(1);
            } else {
                fallbackName = "Unknown";
            }
            
            map["name"] = fallbackName;
            map["exec"] = fallbackExec;
            map["iconName"] = fallbackIcon;
            map["firstLetter"] = fallbackName.isEmpty() ? "?" : fallbackName.left(1).toUpper();
            
            bool hasIcon = false;
            if (QIcon::hasThemeIcon(fallbackIcon)) {
                hasIcon = true;
            }
            map["hasIcon"] = hasIcon;
            
            if (!hasIcon) {
                qWarning() << "Fallback to text icon for app:" << fallbackName << " (Icon entry:" << fallbackIcon << ")";
            }
        }
        m_wheelApps.append(map);
    }
    emit wheelAppsChanged();
}

void AppCatalogModel::refresh() {
    scanApps();
    rebuildWheelApps();
    updateFilteredApps();
    rewatch();
}

void AppCatalogModel::refreshIfStale() {
    const QStringList directories = applicationDirectories();
    if (directories.size() != m_directoryMtimes.size()) {
        refresh();
        return;
    }

    for (const QString &path : directories) {
        const QDateTime mtime = QFileInfo(path).lastModified();
        if (!m_directoryMtimes.contains(path) || m_directoryMtimes.value(path) != mtime) {
            refresh();
            return;
        }
    }
}

void AppCatalogModel::rewatch() {
    m_watcher.removePaths(m_watcher.directories());
    const QStringList directories = applicationDirectories();
    QStringList existingDirectories;
    m_directoryMtimes.clear();
    for (const QString &path : directories) {
        const QFileInfo info(path);
        m_directoryMtimes.insert(path, info.lastModified());
        if (info.isDir()) {
            existingDirectories.append(path);
        }
    }
    m_watcher.addPaths(existingDirectories);
}

void AppCatalogModel::updateFilteredApps() {
    beginResetModel();
    m_filteredApps.clear();
    
    if (!m_searchQuery.trimmed().isEmpty()) {
        struct ScoredApp {
            AppInfo app;
            int score;
        };
        QVector<ScoredApp> scoredApps;
        for (const auto &app : m_allApps) {
            int score = matchScore(app.name, m_searchQuery);
            if (score >= 0) {
                scoredApps.append({app, score});
            }
        }
        
        // Sort by score descending
        std::sort(scoredApps.begin(), scoredApps.end(), [](const ScoredApp &a, const ScoredApp &b) {
            return a.score > b.score;
        });
        
        for (const auto &sa : scoredApps) {
            m_filteredApps.append(sa.app);
        }
    }
    endResetModel();
    emit countChanged();
}

AppIconProvider::AppIconProvider()
    : QQuickImageProvider(QQuickImageProvider::Pixmap) {}

QPixmap AppIconProvider::requestPixmap(const QString &id, QSize *size, const QSize &requestedSize) {
    int width = requestedSize.width() > 0 ? requestedSize.width() : 64;
    int height = requestedSize.height() > 0 ? requestedSize.height() : 64;
    
    QIcon icon;
    if (id.startsWith("/")) {
        icon = QIcon(id);
    } else {
        icon = QIcon::fromTheme(id);
    }
    
    if (icon.isNull()) {
        int lastDot = id.lastIndexOf('.');
        if (lastDot > 0) {
            icon = QIcon::fromTheme(id.left(lastDot));
        }
    }
    
    if (size) {
        *size = QSize(width, height);
    }
    
    if (icon.isNull()) {
        QPixmap empty(width, height);
        empty.fill(Qt::transparent);
        return empty;
    }
    
    return icon.pixmap(width, height);
}

