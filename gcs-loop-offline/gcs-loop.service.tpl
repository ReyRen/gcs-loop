[Unit]
Description=GCS Loop Platform (Docker Compose)
Documentation=file://__INSTALL_DIR__/README.md
Requires=docker.service
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=__INSTALL_DIR__
ExecStart=__INSTALL_DIR__/manage.sh start --from-systemd
ExecStop=__INSTALL_DIR__/manage.sh stop --from-systemd
ExecReload=__INSTALL_DIR__/manage.sh restart --from-systemd
TimeoutStartSec=300
TimeoutStopSec=120

[Install]
WantedBy=multi-user.target
