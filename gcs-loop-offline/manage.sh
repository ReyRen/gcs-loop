#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
SERVICE_NAME="gcs-loop"
SYSTEMD_UNIT_PATH="/etc/systemd/system/${SERVICE_NAME}.service"

# Resolve active runtime root (source repo, installed gcs-loop dir, or offline/runtime)
if [ -d "$SOURCE_ROOT/.git" ] && [ -f "$SOURCE_ROOT/release/deployment/docker-compose/docker-compose.yml" ]; then
  PROJECT_ROOT="$SOURCE_ROOT"
  RUNNING_IN_SOURCE=1
elif [ -f "$SCRIPT_DIR/release/deployment/docker-compose/docker-compose.yml" ]; then
  PROJECT_ROOT="$SCRIPT_DIR"
  RUNNING_IN_SOURCE=0
elif [ -f "$SCRIPT_DIR/runtime/release/deployment/docker-compose/docker-compose.yml" ]; then
  PROJECT_ROOT="$SCRIPT_DIR/runtime"
  RUNNING_IN_SOURCE=0
else
  PROJECT_ROOT="$SCRIPT_DIR"
  RUNNING_IN_SOURCE=0
fi

RUNTIME_ROOT="$SCRIPT_DIR/runtime"
IMAGES_DIR="$SCRIPT_DIR/images"
DATA_DIR="$SCRIPT_DIR/data"
FRONTEND_BUNDLE_DIR="$SCRIPT_DIR/frontend/micro-app-prompt"
DATA_ARCHIVE="$DATA_DIR/gcs-loop-data.tar.gz"
MANIFEST="$SCRIPT_DIR/manifest.txt"
SERVICE_TEMPLATE="$SCRIPT_DIR/gcs-loop.service.tpl"
SITE_ENV="$SCRIPT_DIR/site.env"

COMPOSE_DIR="$PROJECT_ROOT/release/deployment/docker-compose"
COMPOSE_FILE="$COMPOSE_DIR/docker-compose.yml"
COMMON_ENV="$COMPOSE_DIR/env/common.env"
LIVE_ENV="$COMPOSE_DIR/.env.local"

DEPLOY_ARCH=""
ARCH_ENV=""
IMAGE_ARCHIVE=""
APP_IMAGE_ARCHIVE=""
DEPLOY_ENV=""
HELPER_IMAGE=""
DATA_VOLUMES=""

RUNTIME_CONTAINERS="
gcs-loop-app
gcs-loop-redis
gcs-loop-mysql
gcs-loop-clickhouse
gcs-loop-minio
gcs-loop-rmq-namesrv
gcs-loop-rmq-broker
gcs-loop-nginx
gcs-loop-python-faas
gcs-loop-js-faas
"

INIT_CONTAINERS="
gcs-loop-mysql-init
gcs-loop-clickhouse-init
gcs-loop-minio-init
gcs-loop-rmq-init
"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

info() {
  echo "[gcs-loop] $*"
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

set_project_root() {
  PROJECT_ROOT="$1"
  COMPOSE_DIR="$PROJECT_ROOT/release/deployment/docker-compose"
  COMPOSE_FILE="$COMPOSE_DIR/docker-compose.yml"
  COMMON_ENV="$COMPOSE_DIR/env/common.env"
  LIVE_ENV="$COMPOSE_DIR/.env.local"
}

detect_host_arch() {
  case "$(uname -m)" in
    x86_64|amd64) DEPLOY_ARCH="amd64" ;;
    aarch64|arm64) DEPLOY_ARCH="arm64" ;;
    *) die "unsupported architecture: $(uname -m)" ;;
  esac
  ARCH_ENV="$COMPOSE_DIR/env/$DEPLOY_ARCH.env"
  IMAGE_ARCHIVE="$IMAGES_DIR/gcs-loop-images-$DEPLOY_ARCH.tar.gz"
  APP_IMAGE_ARCHIVE="$IMAGES_DIR/gcs-loop-app-$DEPLOY_ARCH.tar.gz"
}

select_deploy_env() {
  if [ -f "$LIVE_ENV" ]; then
    DEPLOY_ENV="$LIVE_ENV"
  elif [ -f "$SITE_ENV" ]; then
    DEPLOY_ENV="$SITE_ENV"
  else
    die "missing site configuration: copy $SCRIPT_DIR/site.env.example to $SCRIPT_DIR/site.env and set COZE_LOOP_PUBLIC_BASE_URL"
  fi
}

select_helper_image() {
  HELPER_IMAGE=$(sed -n 's/^GCS_LOOP_APP_IMAGE=//p' "$ARCH_ENV" "$DEPLOY_ENV" | tail -n 1)
  [ -n "$HELPER_IMAGE" ] || die "GCS_LOOP_APP_IMAGE is not configured"
}

select_data_volumes() {
  nginx_volume=$(sed -n 's/^COZE_LOOP_NGINX_DATA_VOLUME_NAME=//p' "$COMMON_ENV" "$DEPLOY_ENV" | tail -n 1)
  [ -n "$nginx_volume" ] || die "COZE_LOOP_NGINX_DATA_VOLUME_NAME is not configured"
  DATA_VOLUMES="
coze-loop_redis_data:redis
coze-loop_mysql_data:mysql
coze-loop_clickhouse_data:clickhouse
coze-loop_minio_data:minio-data
coze-loop_minio_config:minio-config
coze-loop_rmqnamesrv_data:rocketmq-namesrv
coze-loop_rocketmq_broker_data:rocketmq-broker
$nginx_volume:nginx
coze-loop_python_faas_workspace:python-faas
coze-loop_js_faas_workspace:js-faas
"
}

check_host() {
  detect_host_arch
  require_command docker
  docker info >/dev/null 2>&1 || die "Docker Engine is not running or current user lacks permission"
  docker compose version >/dev/null 2>&1 || die "Docker Compose v2 plugin is required"
  [ -f "$COMPOSE_FILE" ] || die "missing Compose file: $COMPOSE_FILE"
  [ -f "$COMMON_ENV" ] || die "missing common environment file: $COMMON_ENV"
  [ -f "$ARCH_ENV" ] || die "missing $DEPLOY_ARCH environment file: $ARCH_ENV"
}

check_site_url() {
  value=$(sed -n 's/^COZE_LOOP_PUBLIC_BASE_URL=//p' "$DEPLOY_ENV" | tail -n 1)
  case "$value" in
    http://*|https://*) ;;
    *) die "COZE_LOOP_PUBLIC_BASE_URL in $DEPLOY_ENV must be a complete http:// or https:// URL" ;;
  esac
  case "$value" in
    *CHANGE_ME*) die "replace CHANGE_ME in $DEPLOY_ENV with the real site URL" ;;
  esac
}

compose() {
  docker compose \
    -f "$COMPOSE_FILE" \
    --env-file "$COMMON_ENV" \
    --env-file "$ARCH_ENV" \
    --env-file "$DEPLOY_ENV" \
    "$@"
}

prepare_deployment() {
  check_host
  select_deploy_env
  select_helper_image
  select_data_volumes
  check_site_url
  compose --profile '*' config --quiet
}

image_list() {
  compose --profile '*' config --images | LC_ALL=C sort -u
}

check_images_loaded() {
  missing=0
  for image in $(image_list); do
    if ! docker image inspect "$image" >/dev/null 2>&1; then
      echo "missing image: $image" >&2
      missing=1
      continue
    fi
    arch=$(docker image inspect -f '{{.Architecture}}' "$image" 2>/dev/null || true)
    if [ "$arch" != "$DEPLOY_ARCH" ]; then
      echo "architecture mismatch for $image: got $arch, expected $DEPLOY_ARCH" >&2
      missing=1
    fi
  done
  [ "$missing" -eq 0 ] || die "load $IMAGE_ARCHIVE before starting"
}

base_images_loaded() {
  for image in $(image_list); do
    if [ "$image" = "$HELPER_IMAGE" ]; then
      continue
    fi
    docker image inspect "$image" >/dev/null 2>&1 || return 1
    arch=$(docker image inspect -f '{{.Architecture}}' "$image" 2>/dev/null || true)
    [ "$arch" = "$DEPLOY_ARCH" ] || return 1
  done
  return 0
}

load_archive_file() {
  archive="$1"
  require_command gzip
  [ -f "$archive" ] || die "image archive not found: $archive"
  gzip -t "$archive" || die "image archive is damaged: $archive"
  info "Loading images from $(basename "$archive")..."
  gzip -dc "$archive" | docker load
}

load_images() {
  mode=${1:-full}
  prepare_deployment
  if [ "$mode" = "incremental" ] && [ -f "$APP_IMAGE_ARCHIVE" ] && base_images_loaded; then
    info "All base infrastructure images already present; loading incremental app image only."
    load_archive_file "$APP_IMAGE_ARCHIVE"
  else
    load_archive_file "$IMAGE_ARCHIVE"
  fi
  check_images_loaded
}

has_systemd() {
  command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]
}

systemd_unit_installed() {
  has_systemd && [ -f "$SYSTEMD_UNIT_PATH" ]
}

get_systemd_install_dir() {
  if [ -f "$SYSTEMD_UNIT_PATH" ]; then
    sed -n 's/^WorkingDirectory=//p' "$SYSTEMD_UNIT_PATH" | tail -n 1
  fi
}

resolve_target_dir() {
  requested=${1:-}
  for_upgrade=${2:-0}

  if [ -n "$requested" ]; then
    target=${requested%/}
  elif [ "$for_upgrade" = "1" ] && [ -n "$(get_systemd_install_dir)" ]; then
    target=$(get_systemd_install_dir)
  elif [ "$(basename "$SCRIPT_DIR")" = "gcs-loop" ]; then
    target="$SCRIPT_DIR"
  else
    target="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)/gcs-loop"
  fi

  case "$target" in
    /*) ;;
    *) target="$(pwd)/$target" ;;
  esac

  target_base=$(basename "$target")
  [ "$target_base" = "gcs-loop" ] || die "target deployment directory must be named 'gcs-loop' (got: '$target_base'). Example: /data/apps/gcs-loop"
  echo "$target"
}

install_systemd_unit() {
  target_dir="$1"
  has_systemd || die "systemd is not active on this host (pass --no-systemd to skip)"
  [ -f "$target_dir/gcs-loop.service.tpl" ] || die "missing systemd template: $target_dir/gcs-loop.service.tpl"

  escaped_dir=$(printf '%s\n' "$target_dir" | sed 's/[&|\\]/\\&/g')
  sed "s|__INSTALL_DIR__|$escaped_dir|g" "$target_dir/gcs-loop.service.tpl" > "$SYSTEMD_UNIT_PATH"
  chmod 644 "$SYSTEMD_UNIT_PATH"
  systemctl daemon-reload
  systemctl enable "$SERVICE_NAME" >/dev/null
  info "Installed and enabled systemd service: $SYSTEMD_UNIT_PATH (WorkingDirectory=$target_dir)"
}

uninstall_systemd_unit() {
  if ! has_systemd; then
    info "systemd is not active; skipping unit removal."
    return 0
  fi
  if [ -f "$SYSTEMD_UNIT_PATH" ]; then
    systemctl stop "$SERVICE_NAME" 2>/dev/null || true
    systemctl disable "$SERVICE_NAME" 2>/dev/null || true
    rm -f "$SYSTEMD_UNIT_PATH"
    systemctl daemon-reload
    info "Removed systemd service: $SYSTEMD_UNIT_PATH"
  else
    info "systemd service is not installed."
  fi
}

start_services() {
  from_systemd=0
  if [ "${1:-}" = "--from-systemd" ]; then
    from_systemd=1
  fi

  if [ "$from_systemd" -eq 0 ] && systemd_unit_installed; then
    info "Starting via systemd ($SERVICE_NAME.service)..."
    systemctl start "$SERVICE_NAME"
    return 0
  fi

  prepare_deployment
  check_images_loaded
  info "Starting all services without pulling or building images..."
  compose --profile '*' up --detach --pull never --no-build
}

stop_services() {
  from_systemd=0
  if [ "${1:-}" = "--from-systemd" ]; then
    from_systemd=1
  fi

  if [ "$from_systemd" -eq 0 ] && systemd_unit_installed; then
    info "Stopping via systemd ($SERVICE_NAME.service)..."
    systemctl stop "$SERVICE_NAME"
    return 0
  fi

  prepare_deployment
  info "Stopping containers (named data volumes are preserved)..."
  compose --profile '*' down
}

restart_services() {
  from_systemd=0
  if [ "${1:-}" = "--from-systemd" ]; then
    from_systemd=1
  fi

  if [ "$from_systemd" -eq 0 ] && systemd_unit_installed; then
    info "Restarting via systemd ($SERVICE_NAME.service)..."
    systemctl restart "$SERVICE_NAME"
    return 0
  fi

  prepare_deployment
  check_images_loaded
  info "Reconciling containers and restarting app without building or pulling..."
  compose --profile '*' up --detach --pull never --no-build
  compose restart app
}

show_status() {
  if systemd_unit_installed; then
    systemctl --no-pager --lines=0 status "$SERVICE_NAME" || true
    echo
  fi
  prepare_deployment
  compose --profile '*' ps --all
}

show_logs() {
  prepare_deployment
  tail_lines="200"
  follow_flag="--follow"
  service_arg=""

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --tail)
        [ "$#" -ge 2 ] || die "--tail requires a number"
        tail_lines="$2"
        shift 2
        ;;
      --no-follow)
        follow_flag=""
        shift
        ;;
      -h|--help)
        echo "Usage: $0 logs [service] [--tail N] [--no-follow]"
        echo "Services: app nginx mysql redis clickhouse minio rocketmq-namesrv rocketmq-broker gcs-loop-python-faas gcs-loop-js-faas"
        return 0
        ;;
      -*)
        die "unknown option for logs: $1"
        ;;
      *)
        [ -z "$service_arg" ] || die "only one service name may be specified"
        service_arg="$1"
        shift
        ;;
    esac
  done

  if [ -n "$service_arg" ]; then
    # shellcheck disable=SC2086
    compose --profile '*' logs $follow_flag --tail="$tail_lines" "$service_arg"
  else
    # shellcheck disable=SC2086
    compose --profile '*' logs $follow_flag --tail="$tail_lines"
  fi
}

runtime_ready() {
  for container in $RUNTIME_CONTAINERS; do
    state=$(docker inspect -f '{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$container" 2>/dev/null || true)
    [ "$state" = "running|healthy" ] || return 1
  done
  for container in $INIT_CONTAINERS; do
    state=$(docker inspect -f '{{.State.Status}}|{{.State.ExitCode}}' "$container" 2>/dev/null || true)
    [ "$state" = "exited|0" ] || return 1
  done
  return 0
}

verify_services() {
  prepare_deployment
  attempt=0
  while [ "$attempt" -lt 180 ]; do
    if runtime_ready; then
      docker exec gcs-loop-nginx sh -c 'curl -fsS http://127.0.0.1/api-docs/openapi.json >/dev/null' || die "Nginx API gateway check failed"
      info "PASS: 10 runtime containers are healthy, 4 init containers exited with code 0, and Nginx API gateway is reachable."
      show_status
      return 0
    fi
    attempt=$((attempt + 1))
    if [ $((attempt % 6)) -eq 0 ]; then
      info "Waiting for services to become healthy ($((attempt * 5))s)..."
    fi
    sleep 5
  done
  show_status
  die "services did not become healthy within 15 minutes"
}

export_frontend() {
  dest=${1:-}
  [ -n "$dest" ] || die "usage: $0 export-frontend <destination_dir>"
  mkdir -p "$dest"

  if [ -s "$FRONTEND_BUNDLE_DIR/index.html" ]; then
    rm -rf "${dest:?}"/*
    cp -a "$FRONTEND_BUNDLE_DIR/." "$dest/"
    chmod -R a+rX "$dest"
    info "Synced micro-app-prompt frontend assets to $dest"
  elif docker ps --format '{{.Names}}' | grep -qx "gcs-loop-nginx"; then
    rm -rf "${dest:?}"/*
    docker cp gcs-loop-nginx:/usr/share/nginx/html/. "$dest/"
    chmod -R a+rX "$dest"
    info "Copied micro-app-prompt frontend assets from gcs-loop-nginx to $dest"
  else
    die "frontend bundle not found at $FRONTEND_BUNDLE_DIR and gcs-loop-nginx is not running"
  fi
}

check_account_setup() {
  [ -t 0 ] && [ -t 1 ] || die "init-account requires an interactive terminal; do not pass a password as an argument"
  [ -r "$SCRIPT_DIR/init_account.js" ] || die "missing init_account.js"
}

init_account() {
  check_account_setup
  prepare_deployment
  app_id=$(compose --profile '*' ps --quiet --status running app)
  js_id=$(compose --profile '*' ps --quiet --status running gcs-loop-js-faas)
  [ -n "$app_id" ] && [ -n "$js_id" ] || die "start this site's services before initializing its account"
  [ "$(docker inspect -f '{{.State.Health.Status}}' "$app_id")" = "healthy" ] || die "wait for the app to become healthy before initializing its account"
  js_image=$(docker inspect -f '{{.Image}}' "$js_id")

  docker run --rm --interactive --tty --pull never --network "container:$app_id" \
    --entrypoint /bin/bash "$js_image" -c '
      set +x
      set -eu
      IFS= read -r -p "Loop account email: " email
      IFS= read -rs -p "Password: " password
      printf "\n" >&2
      IFS= read -rs -p "Confirm password: " confirmation
      printf "\n" >&2
      if [ -z "$email" ] || [ -z "$password" ] || [ "$password" != "$confirmation" ]; then
        echo "Email and password are required, and the passwords must match." >&2
        exit 1
      fi
      printf "%s\n%s\n" "$email" "$password" | deno eval "$1"
    ' init-account "$(cat "$SCRIPT_DIR/init_account.js")"
}

run_data_container() {
  mode=$1
  command=$2
  shift 2
  set -- docker run --rm --entrypoint sh "$@"
  for spec in $DATA_VOLUMES; do
    volume=${spec%%:*}
    directory=${spec#*:}
    if [ "$mode" = "read" ]; then
      set -- "$@" -v "$volume:/volumes/$directory:ro"
    else
      set -- "$@" -v "$volume:/volumes/$directory"
    fi
  done
  set -- "$@" "$HELPER_IMAGE" -c "$command"
  "$@"
}

backup_data() {
  prepare_deployment
  require_command gzip
  check_images_loaded
  mkdir -p "$DATA_DIR"
  for spec in $DATA_VOLUMES; do
    volume=${spec%%:*}
    docker volume inspect "$volume" >/dev/null 2>&1 || die "data volume does not exist: $volume"
  done

  tmp="$DATA_ARCHIVE.tmp.$$"
  rm -f "$tmp"
  running=$(compose ps --status running --quiet | wc -l | tr -d ' ')
  restart_after_backup=0
  cleanup_backup() {
    rm -f "$tmp"
    if [ "$restart_after_backup" -eq 1 ]; then
      echo "Restarting services after interrupted backup..." >&2
      compose --profile '*' up --detach --pull never --no-build >/dev/null 2>&1 || true
    fi
  }
  trap cleanup_backup EXIT HUP INT TERM

  if [ "$running" -gt 0 ]; then
    info "Stopping the stack briefly for a consistent data snapshot..."
    compose --profile '*' down
    restart_after_backup=1
  fi

  info "Backing up all ten Compose named volumes..."
  run_data_container read 'cd /volumes && tar -czf - .' > "$tmp"
  gzip -t "$tmp" || die "generated data archive failed validation"
  mv "$tmp" "$DATA_ARCHIVE"

  if [ "$restart_after_backup" -eq 1 ]; then
    info "Restarting the stack..."
    compose --profile '*' up --detach --pull never --no-build
    restart_after_backup=0
  fi
  trap - EXIT HUP INT TERM
  info "Created $DATA_ARCHIVE"
}

volume_is_empty() {
  volume=$1
  docker run --rm --entrypoint sh -v "$volume:/volume:ro" "$HELPER_IMAGE" -c '[ -z "$(ls -A /volume)" ]'
}

restore_data() {
  prepare_deployment
  require_command gzip
  check_images_loaded
  [ -f "$DATA_ARCHIVE" ] || die "data archive not found: $DATA_ARCHIVE"
  gzip -t "$DATA_ARCHIVE" || die "data archive is damaged: $DATA_ARCHIVE"

  for spec in $DATA_VOLUMES; do
    volume=${spec%%:*}
    if docker volume inspect "$volume" >/dev/null 2>&1 && ! volume_is_empty "$volume"; then
      die "refusing to overwrite non-empty volume $volume; restore onto a fresh deployment"
    fi
  done

  compose --profile '*' down
  for spec in $DATA_VOLUMES; do
    volume=${spec%%:*}
    docker volume create "$volume" >/dev/null
  done
  info "Restoring packaged data snapshot into Docker named volumes..."
  run_data_container write 'cd /volumes && tar -xzf -' -i < "$DATA_ARCHIVE"
  info "Data restore complete."
}

sync_runtime_to_target() {
  target_dir="$1"
  preserve_site_config="${2:-0}"
  update_model_config="${3:-0}"

  src_compose="$PROJECT_ROOT/release/deployment/docker-compose"
  dst_compose="$target_dir/release/deployment/docker-compose"

  if [ "$target_dir" = "$PROJECT_ROOT" ] && [ "$target_dir" = "$SCRIPT_DIR" ]; then
    info "Deploying in-place at $target_dir"
    if [ -f "$SITE_ENV" ] && [ ! -f "$dst_compose/.env.local" ]; then
      cp "$SITE_ENV" "$dst_compose/.env.local"
    fi
    return 0
  fi

  mkdir -p "$target_dir/release/deployment/docker-compose"

  saved_env=""
  saved_model=""
  if [ "$preserve_site_config" = "1" ]; then
    ts=$(date -u '+%Y%m%dT%H%M%SZ')
    backup_dir="$target_dir/.upgrade-backups/$ts"
    mkdir -p "$backup_dir"
    if [ -f "$dst_compose/.env.local" ]; then
      cp -a "$dst_compose/.env.local" "$backup_dir/.env.local"
      saved_env="$backup_dir/.env.local"
    fi
    if [ -f "$dst_compose/conf/model_config.yaml" ]; then
      cp -a "$dst_compose/conf/model_config.yaml" "$backup_dir/model_config.yaml"
      saved_model="$backup_dir/model_config.yaml"
    fi
    if [ -f "$dst_compose/conf/evaluation.yaml" ]; then
      cp -a "$dst_compose/conf/evaluation.yaml" "$backup_dir/evaluation.yaml"
    fi
    info "Backed up existing site configs to $backup_dir"
  fi

  # Sync compose files, env, conf, and bootstrap cleanly
  rm -rf "$dst_compose/bootstrap" "$dst_compose/env" "$dst_compose/conf"
  cp -a "$src_compose/." "$dst_compose/"
  rm -f "$dst_compose/.env.local"

  if [ -n "$saved_env" ]; then
    cp -a "$saved_env" "$dst_compose/.env.local"
  elif [ -f "$SITE_ENV" ]; then
    cp -a "$SITE_ENV" "$dst_compose/.env.local"
  elif [ -f "$LIVE_ENV" ] && [ "$LIVE_ENV" != "$dst_compose/.env.local" ]; then
    cp -a "$LIVE_ENV" "$dst_compose/.env.local"
  fi

  if [ "$preserve_site_config" = "1" ] && [ "$update_model_config" = "0" ] && [ -n "$saved_model" ]; then
    cp -a "$saved_model" "$dst_compose/conf/model_config.yaml"
    info "Preserved existing site conf/model_config.yaml (pass --update-model-config to overwrite)."
  fi

  # Copy management scripts, templates, docs, and prebuilt micro-app frontend
  for f in manage.sh init_account.js init_account_test.js gcs-loop.service.tpl site.env.example README.md manifest.txt; do
    if [ -f "$SCRIPT_DIR/$f" ]; then
      cp -a "$SCRIPT_DIR/$f" "$target_dir/$f"
    fi
  done
  chmod +x "$target_dir/manage.sh"

  if [ -d "$FRONTEND_BUNDLE_DIR" ]; then
    mkdir -p "$target_dir/frontend/micro-app-prompt"
    rm -rf "$target_dir/frontend/micro-app-prompt"/*
    cp -a "$FRONTEND_BUNDLE_DIR/." "$target_dir/frontend/micro-app-prompt/"
  fi
}

install_bundle() {
  target_opt=""
  install_mode=""
  frontend_dir=""
  use_systemd=1

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --target-dir)
        [ "$#" -ge 2 ] || die "--target-dir requires a path ending in /gcs-loop"
        target_opt="$2"
        shift 2
        ;;
      --init-account)
        [ -z "$install_mode" ] || die "cannot combine --init-account and --restore-data"
        install_mode="init-account"
        shift
        ;;
      --restore-data)
        [ -z "$install_mode" ] || die "cannot combine --init-account and --restore-data"
        install_mode="restore-data"
        shift
        ;;
      --frontend-dir)
        [ "$#" -ge 2 ] || die "--frontend-dir requires a destination directory"
        frontend_dir="$2"
        shift 2
        ;;
      --no-systemd)
        use_systemd=0
        shift
        ;;
      *)
        die "unknown option for install: $1"
        ;;
    esac
  done

  if [ "$install_mode" = "init-account" ]; then
    check_account_setup
  fi

  target_dir=$(resolve_target_dir "$target_opt" 0)
  info "Fresh install target directory: $target_dir"

  prepare_deployment
  load_images full
  sync_runtime_to_target "$target_dir" 0 1
  set_project_root "$target_dir"

  if [ "$install_mode" = "restore-data" ]; then
    restore_data
  fi

  if [ "$use_systemd" -eq 1 ] && has_systemd; then
    install_systemd_unit "$target_dir"
    systemctl start "$SERVICE_NAME"
  else
    start_services --from-systemd
  fi

  verify_services

  if [ -n "$frontend_dir" ]; then
    export_frontend "$frontend_dir"
  fi

  case "$install_mode" in
    init-account)
      init_account
      ;;
    "")
      info "Fresh database has no default login. Run '$target_dir/manage.sh init-account' to initialize the site Loop account."
      ;;
  esac
}

upgrade_bundle() {
  target_opt=""
  all_images=0
  update_model_config=0
  frontend_dir=""
  use_systemd=1

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --target-dir)
        [ "$#" -ge 2 ] || die "--target-dir requires a path ending in /gcs-loop"
        target_opt="$2"
        shift 2
        ;;
      --all-images)
        all_images=1
        shift
        ;;
      --update-model-config)
        update_model_config=1
        shift
        ;;
      --frontend-dir)
        [ "$#" -ge 2 ] || die "--frontend-dir requires a destination directory"
        frontend_dir="$2"
        shift 2
        ;;
      --no-systemd)
        use_systemd=0
        shift
        ;;
      *)
        die "unknown option for upgrade: $1"
        ;;
    esac
  done

  target_dir=$(resolve_target_dir "$target_opt" 1)
  [ -f "$target_dir/release/deployment/docker-compose/docker-compose.yml" ] || die "existing deployment not found at $target_dir; run '$0 install' for a fresh deployment"
  info "Incremental upgrade target directory: $target_dir"

  # Use existing target .env.local if bundle has no site.env
  if [ ! -f "$SITE_ENV" ] && [ -f "$target_dir/release/deployment/docker-compose/.env.local" ]; then
    SITE_ENV="$target_dir/release/deployment/docker-compose/.env.local"
  fi

  prepare_deployment
  if [ "$all_images" -eq 1 ]; then
    load_images full
  else
    load_images incremental
  fi

  sync_runtime_to_target "$target_dir" 1 "$update_model_config"
  set_project_root "$target_dir"
  prepare_deployment

  nginx_volume=$(sed -n 's/^COZE_LOOP_NGINX_DATA_VOLUME_NAME=//p' "$COMMON_ENV" "$DEPLOY_ENV" | tail -n 1)
  info "Refreshing app/nginx containers and static nginx asset volume (business data volumes are preserved)..."
  docker stop gcs-loop-nginx gcs-loop-app >/dev/null 2>&1 || true
  docker rm gcs-loop-nginx gcs-loop-app >/dev/null 2>&1 || true
  if [ -n "$nginx_volume" ] && docker volume inspect "$nginx_volume" >/dev/null 2>&1; then
    docker volume rm "$nginx_volume" >/dev/null
  fi

  if [ "$use_systemd" -eq 1 ] && has_systemd; then
    install_systemd_unit "$target_dir"
    systemctl restart "$SERVICE_NAME"
  else
    compose --profile '*' up --detach --pull never --no-build
  fi

  verify_services

  if [ -n "$frontend_dir" ]; then
    export_frontend "$frontend_dir"
  fi

  info "Incremental upgrade completed at $target_dir (all persistent data volumes preserved)."
}

export_images() {
  prepare_deployment
  require_command gzip
  check_images_loaded
  mkdir -p "$IMAGES_DIR"

  raw="$IMAGE_ARCHIVE.raw.$$"
  tmp="$IMAGE_ARCHIVE.tmp.$$"
  list="$IMAGE_ARCHIVE.list.$$"
  app_raw="$APP_IMAGE_ARCHIVE.raw.$$"
  app_tmp="$APP_IMAGE_ARCHIVE.tmp.$$"
  rm -f "$raw" "$tmp" "$list" "$app_raw" "$app_tmp"
  trap 'rm -f "$raw" "$tmp" "$list" "$app_raw" "$app_tmp"' EXIT HUP INT TERM
  image_list > "$list"

  set --
  while IFS= read -r image; do
    arch=$(docker image inspect -f '{{.Architecture}}' "$image")
    [ "$arch" = "$DEPLOY_ARCH" ] || die "image $image is $arch, expected $DEPLOY_ARCH"
    set -- "$@" "$image"
  done < "$list"

  info "Exporting $(wc -l < "$list" | tr -d ' ') $DEPLOY_ARCH runtime images (full archive)..."
  docker save --output "$raw" "$@"
  gzip -1 -c "$raw" > "$tmp"
  gzip -t "$tmp" || die "generated full image archive failed validation"
  mv "$tmp" "$IMAGE_ARCHIVE"
  rm -f "$raw" "$list"

  info "Exporting $HELPER_IMAGE (incremental app archive)..."
  docker save --output "$app_raw" "$HELPER_IMAGE"
  gzip -1 -c "$app_raw" > "$app_tmp"
  gzip -t "$app_tmp" || die "generated app image archive failed validation"
  mv "$app_tmp" "$APP_IMAGE_ARCHIVE"
  rm -f "$app_raw"

  trap - EXIT HUP INT TERM
  info "Created $IMAGE_ARCHIVE and $APP_IMAGE_ARCHIVE"
}

export_frontend_from_image() {
  prepare_deployment
  check_images_loaded
  tmp_dir=$(mktemp -d)
  cid=""
  cleanup_fe() {
    [ -z "$cid" ] || docker rm -f "$cid" >/dev/null 2>&1 || true
    rm -rf "$tmp_dir"
  }
  trap cleanup_fe EXIT HUP INT TERM

  cid=$(docker create "$HELPER_IMAGE")
  docker cp "$cid:/coze-loop/resources/." "$tmp_dir/"
  [ -s "$tmp_dir/index.html" ] || die "prebuilt frontend index.html not found inside $HELPER_IMAGE:/coze-loop/resources"
  rm -rf "$FRONTEND_BUNDLE_DIR"
  mkdir -p "$FRONTEND_BUNDLE_DIR"
  cp -a "$tmp_dir/." "$FRONTEND_BUNDLE_DIR/"
  chmod -R a+rX "$FRONTEND_BUNDLE_DIR"

  trap - EXIT HUP INT TERM
  cleanup_fe
  info "Exported micro-app-prompt frontend assets into $FRONTEND_BUNDLE_DIR"
}

write_manifest() {
  prepare_deployment
  {
    echo "gcs-loop offline bundle"
    echo "generated_at=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "source_commit=$(git -C "$SOURCE_ROOT" rev-parse HEAD)"
    echo "platform=linux/$DEPLOY_ARCH"
    echo "ascend_npu_required=false (CPU-only Docker stack; compatible with ARM64 CPU and Ascend 910C HDK 26.1.1 hosts; connects to 910C vLLM/MindIE over HTTP)"
    echo "docker_server=$(docker version --format '{{.Server.Version}}')"
    echo "compose_version=$(docker compose version --short)"
    [ ! -d "$RUNTIME_ROOT" ] || echo "runtime_directory_size=$(du -sh "$RUNTIME_ROOT" | awk '{print $1}')"
    [ ! -d "$FRONTEND_BUNDLE_DIR" ] || echo "frontend_directory_size=$(du -sh "$FRONTEND_BUNDLE_DIR" | awk '{print $1}')"
    if [ -f "$FRONTEND_BUNDLE_DIR/index.html" ]; then
      fe_js=$(grep -o 'index\.[a-z0-9]*\.js' "$FRONTEND_BUNDLE_DIR/index.html" | head -n 1 || true)
      [ -z "$fe_js" ] || echo "frontend_entry=$fe_js"
    fi
    echo
    echo "runtime_images:"
    for image in $(image_list); do
      docker image inspect -f '  {{index .RepoTags 0}} | {{.Id}} | {{.Os}}/{{.Architecture}} | {{.Size}} bytes' "$image"
    done
    echo
    echo "archives:"
    [ ! -f "$IMAGE_ARCHIVE" ] || echo "  images/$(basename "$IMAGE_ARCHIVE") | $(wc -c < "$IMAGE_ARCHIVE" | tr -d ' ') bytes"
    [ ! -f "$APP_IMAGE_ARCHIVE" ] || echo "  images/$(basename "$APP_IMAGE_ARCHIVE") | $(wc -c < "$APP_IMAGE_ARCHIVE" | tr -d ' ') bytes"
    [ ! -f "$DATA_ARCHIVE" ] || echo "  data/$(basename "$DATA_ARCHIVE") | $(wc -c < "$DATA_ARCHIVE" | tr -d ' ') bytes"
    echo
    echo "data_volumes:"
    for spec in $DATA_VOLUMES; do
      echo "  ${spec%%:*}"
    done
  } > "$MANIFEST"
}

build_bundle() {
  include_data=${1:-}
  [ -z "$include_data" ] || [ "$include_data" = "--include-data" ] || die "usage: $0 bundle [--include-data]"
  [ "$RUNNING_IN_SOURCE" -eq 1 ] || die "bundle creation requires gcs-loop-offline/ inside a Git checkout"
  [ -z "$(git -C "$SOURCE_ROOT" status --porcelain --untracked-files=no)" ] || die "commit tracked changes before creating a bundle"

  export_images
  export_frontend_from_image

  if [ "$include_data" = "--include-data" ]; then
    backup_data
    verify_services
  else
    rm -f "$DATA_ARCHIVE"
  fi

  require_command tar
  stage=$(mktemp -d)
  cleanup_bundle() {
    rm -rf "$stage"
  }
  trap cleanup_bundle EXIT HUP INT TERM
  mkdir -p "$stage/runtime"
  git -C "$SOURCE_ROOT" archive --format=tar --output "$stage/runtime.tar" HEAD -- release/deployment/docker-compose
  tar -xf "$stage/runtime.tar" -C "$stage/runtime"
  rm -f "$stage/runtime.tar"
  rm -rf "$RUNTIME_ROOT"
  mv "$stage/runtime" "$RUNTIME_ROOT"

  write_manifest
  trap - EXIT HUP INT TERM
  cleanup_bundle
  info "Self-contained offline delivery directory ready: $SCRIPT_DIR"
  info "Copy ONLY this directory to the air-gapped target host."
}

uninstall_bundle() {
  purge_data=0
  if [ "${1:-}" = "--purge-data" ]; then
    purge_data=1
  elif [ "$#" -gt 0 ]; then
    die "usage: $0 uninstall [--purge-data]"
  fi

  uninstall_systemd_unit
  if [ -f "$COMPOSE_FILE" ]; then
    prepare_deployment
    compose --profile '*' down
    if [ "$purge_data" -eq 1 ]; then
      info "Purging all Docker named volumes..."
      for spec in $DATA_VOLUMES; do
        docker volume rm "${spec%%:*}" 2>/dev/null || true
      done
    fi
  fi
  info "Uninstall complete."
}

usage() {
  cat <<EOF
Usage: $0 COMMAND [OPTIONS]

Site deployment & upgrade commands:
  install [--target-dir <path>/gcs-loop] [--init-account|--restore-data] [--frontend-dir <path>] [--no-systemd]
                            Fresh offline install into a directory named 'gcs-loop' and register gcs-loop.service
  upgrade [--target-dir <path>/gcs-loop] [--all-images] [--update-model-config] [--frontend-dir <path>] [--no-systemd]
                            Incremental offline upgrade (preserves .env.local, model_config.yaml, and all data volumes)
  export-frontend <dir>     Sync prebuilt micro-app-prompt static files to the main platform frontend directory
  init-account              Interactively create a site Loop login and personal workspace
  install-systemd           Register and enable /etc/systemd/system/gcs-loop.service for current directory
  uninstall-systemd         Disable and remove /etc/systemd/system/gcs-loop.service
  uninstall [--purge-data]  Remove systemd service and stop containers (keeps data volumes unless --purge-data)

Operations commands (also via 'systemctl start|stop|restart|status gcs-loop'):
  start                     Start stack offline (--pull never)
  stop                      Stop containers and preserve named volumes
  restart                   Reconcile containers and restart app offline
  status                    Show systemd status and all container states
  logs [service] [--tail N] [--no-follow]
                            View logs for all services or a single service (e.g. app, nginx, mysql)
  verify                    Wait for and verify 10 healthy runtime containers + 4 init containers + Nginx API
  load-images               Load packaged images without starting services
  restore-data              Restore packaged data snapshot onto empty named volumes

Bundle-maintainer commands (run on ARM43/X86 build host):
  bundle [--include-data]   Build self-contained gcs-loop-offline/ (full + incremental images, frontend, runtime, manifest)
  export-images             Export full and app-only image archives
  backup-data               Snapshot all 10 named volumes into data/gcs-loop-data.tar.gz
EOF
}

command=${1:-help}
shift || true
case "$command" in
  install) install_bundle "$@" ;;
  upgrade) upgrade_bundle "$@" ;;
  export-frontend) export_frontend "$@" ;;
  init-account)
    [ "$#" -eq 0 ] || die "usage: $0 init-account"
    init_account
    ;;
  install-systemd)
    target=$(resolve_target_dir "${1:-}" 0)
    install_systemd_unit "$target"
    ;;
  uninstall-systemd) uninstall_systemd_unit ;;
  uninstall) uninstall_bundle "$@" ;;
  load-images) load_images full ;;
  restore-data) restore_data ;;
  start) start_services "$@" ;;
  stop) stop_services "$@" ;;
  restart) restart_services "$@" ;;
  status) show_status ;;
  logs) show_logs "$@" ;;
  verify) verify_services ;;
  export-images) export_images ;;
  backup-data) backup_data ;;
  bundle) build_bundle "${1:-}" ;;
  help|-h|--help) usage ;;
  *) usage >&2; die "unknown command: $command" ;;
esac
