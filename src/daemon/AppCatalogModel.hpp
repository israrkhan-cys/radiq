#pragma once

#include <QAbstractListModel>
#include <QString>
#include <QVector>
#include <QVariantList>
#include <QQuickImageProvider>
#include <QFileSystemWatcher>
#include <QTimer>
#include <QDateTime>
#include <QHash>

struct AppInfo {
    QString desktopId;
    QString name;
    QString exec;
    QString iconName;
    QString firstLetter;
    bool hasIcon = false;
};

class ConfigStore;


class AppCatalogModel final : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY searchQueryChanged)
    Q_PROPERTY(QVariantList wheelApps READ wheelApps NOTIFY wheelAppsChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    

public:
    enum Roles {
        DesktopIdRole = Qt::UserRole + 1,
        NameRole,
        ExecRole,
        IconNameRole,
        FirstLetterRole,
        HasIconRole
    };

    explicit AppCatalogModel(ConfigStore *configStore = nullptr, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE QString desktopIdAt(int row) const;
    Q_INVOKABLE QString nameAt(int row) const;
    Q_INVOKABLE QVariantMap filteredAppAt(int row) const;
    Q_INVOKABLE void launch(const QString &desktopId);
    Q_INVOKABLE void launchExec(const QString &exec);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void refreshIfStale();

    QString searchQuery() const;
    void setSearchQuery(const QString &query);
    int count() const;

    QVariantList wheelApps() const;

    const AppInfo *appByDesktopId(const QString &desktopId) const;
    const QVector<AppInfo> &apps() const;

signals:
    void searchQueryChanged();
    void wheelAppsChanged();
    void countChanged();

private:
    void scanApps();
    void rebuildWheelApps();
    void updateFilteredApps();
    QStringList applicationDirectories() const;
    void rewatch();

    QVector<AppInfo> m_allApps;
    QVector<AppInfo> m_filteredApps;
    QVariantList m_wheelApps;
    QString m_searchQuery;
    ConfigStore *m_configStore = nullptr;
    QFileSystemWatcher m_watcher;
    QTimer m_refreshTimer;
    QHash<QString, QDateTime> m_directoryMtimes;
};

class AppIconProvider final : public QQuickImageProvider {
public:
    AppIconProvider();
    QPixmap requestPixmap(const QString &id, QSize *size, const QSize &requestedSize) override;
};
