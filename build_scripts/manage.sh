#!/bin/bash

cd "../"

APPS_JSON_BASE64=$(base64 -w 0 ./apps.json)
IMAGE_TAG=pht/frappe
IMAGE_VERSION=latest
DOCKER_COMPOSE_PROJECT_NAME=pht
DOCKER_COMPOSE_CONFIG_FILE=gitops/pht.yaml
DOCKER_COMPOSE_ENV_FILE=gitops/pht.env
DOMAIN_ONE=www.providencehealthtech.com

DB_USER=root
DB_PASS=pass
DB_NAME=pht_erp

ADMIN_PASS=Administrator

Help() {
  echo "Help managing PHT Frappe stuff"
}

Build() {
  echo "building erpnext image\n"
  docker build --no-cache \
  --build-arg APPS_JSON_BASE64=$APPS_JSON_BASE64 \
  --tag=$IMAGE_TAG:$IMAGE_VERSION \
  --file=images/custom/Containerfile .
}

Config() {
  docker compose --project-name $DOCKER_COMPOSE_PROJECT_NAME \
    --env-file $DOCKER_COMPOSE_ENV_FILE \
    -f compose.yaml \
    -f overrides/compose.redis.yaml \
    -f overrides/compose.multi-bench.yaml \
    -f overrides/
    --verbose config > $DOCKER_COMPOSE_CONFIG_FILE
}

Deploy() {
  echo "starting required containers"
  docker compose --project-name $DOCKER_COMPOSE_PROJECT_NAME \
    -f $DOCKER_COMPOSE_CONFIG_FILE \
    up -d

  echo "pausing to allow containers to finish starting"
  sleep 15

  echo "creating new site"
  docker compose --project-name $DOCKER_COMPOSE_PROJECT_NAME \
    exec backend \
    bench new-site $DOMAIN_ONE \
      --no-mariadb-socket \
      --db-name $DB_NAME \
      --mariadb-root-password $DB_PASS \
      --force \
      --install-app frappe \
      --admin-password pass

  echo "install chat app"
  docker compose --project-name $DOCKER_COMPOSE_PROJECT_NAME \
    exec backend \
    bench --site $DOMAIN_ONE \
      install-app chat
}

Restore() {
  echo "restoring a backup"

  # Get the container of the backend
  CONTAINER_NAME="$DOCKER_COMPOSE_PROJECT_NAME-backend-1"
  APP_CONTAINER=$(docker container ls --quiet --filter "name=$CONTAINER_NAME")

  echo "backend container has ID of $APP_CONTAINER"

  DOCKER_CONTAINER_CP_PATH=/home/frappe/frappe-bench

  # Copy the public files
  docker cp $1 $APP_CONTAINER:$DOCKER_CONTAINER_CP_PATH/sql.gz

  # Copy the private files
  docker cp $2 $APP_CONTAINER:$DOCKER_CONTAINER_CP_PATH/public.tgz

  # Copy the SQL tar
  docker cp $3 $APP_CONTAINER:$DOCKER_CONTAINER_CP_PATH/private.tgz

  CP_COMMAND="docker compose --project-name $DOCKER_COMPOSE_PROJECT_NAME \
    exec backend \
    bench --site $DOMAIN_ONE restore \
      sql.gz \
      --db-root-username $DB_USER \
      --db-root-password $DB_PASS \
      --db-name $DB_NAME \
      --admin-password $ADMIN_PASS \
      --with-public-files public.tgz \
      --with-private-files private.tgz"
  echo $CP_COMMAND
}

Destroy() {
  echo "destroying the environment"
  docker compose --project-name $DOCKER_COMPOSE_PROJECT_NAME down -v
  DB_CONTAINER_NAME=$1
  DB_NAME=$2

  echo "dropping database"
  DB_CONTAINER_ID=$(docker container ls --quiet --filter "name=$DB_CONTAINER_NAME")
  SQL_COMMAND="mysql --execute='DROP DATABASE $DB_NAME;' --user=root --password=$DB_PASS"
  docker exec $DB_CONTAINER_ID bash -c "$SQL_COMMAND"
}

Backup() {
  # Get a backup
  echo "Backup a site"
}

if [[ $1 == build ]]
then
  Build
elif [[ $1 == config ]]
then
  Config
elif [[ $1 == deploy ]]
then
  Deploy
elif [[ $1 == restore ]]
then
  PUB_FILES_PATH=$2
  PRIV_FILES_PATH=$3
  SQL_PATH=$4
  Restore $PUB_FILES_PATH $PRIV_FILES_PATH $SQL_PATH
elif [[ $1 == destroy ]]
then
  Destroy $2 $3
else
  Help
fi
