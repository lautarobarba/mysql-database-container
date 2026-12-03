#!/usr/bin/env bash
# Backup local diario de TODAS las bases de MySQL (sin envío remoto).
# Deja <db>-AAAAMMDD-HHMM.sql.gz en ./backups (montado en el contenedor como /backups)
# y borra los backups de este script con más de RETENTION_DAYS días.
# Programado en /etc/cron.d/desarrollosur-backups. Ver BACKUPS.md.

#========== CONFIG ==========
# Servicio definido en compose.yaml
SERVICE_NAME=mysql_db
# Días que se conservan los backups locales
RETENTION_DAYS=14
#======== END CONFIG ========

set -o pipefail
umask 077
export PATH=/usr/local/bin:/usr/bin:/bin:${PATH}
SCRIPT_PATH=$(realpath "$0")
WORKDIR=$(dirname "${SCRIPT_PATH}")
LOG_FILE=${WORKDIR}/backup.log
LOCAL_DIR=${WORKDIR}/backups
FECHA=$(date +%Y%m%d-%H%M)

log() {
    echo "[$(date)] $*" >>"${LOG_FILE}"
}
fail() {
    log "STATUS: ERROR - $*"
    log "STATUS: BACKUP INCOMPLETO"
    log "------------------------------------"
    exit 1
}

cd "${WORKDIR}" || exit 1
mkdir -p "${LOCAL_DIR}"
log "========== Comenzando script Backup (local) - MYSQL =========="

# La contraseña se toma de la variable del contenedor (no pasa por la línea de comandos del host)
DATABASES=$(docker compose exec -T "${SERVICE_NAME}" sh -c \
    'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot -N -e "SELECT schema_name FROM information_schema.schemata WHERE schema_name NOT IN (\"mysql\",\"information_schema\",\"performance_schema\",\"sys\")"' \
    2>>"${LOG_FILE}") || fail "no se pudo listar las bases de datos"
[ -n "${DATABASES}" ] || fail "no hay bases de datos para respaldar"

ERRORES=0
for DB_NAME in ${DATABASES}; do
    FILE=${LOCAL_DIR}/${DB_NAME}-${FECHA}.sql.gz
    log ">> Volcando ${DB_NAME} a ${FILE}"
    docker compose exec -T "${SERVICE_NAME}" sh -c \
        "MYSQL_PWD=\"\$MYSQL_ROOT_PASSWORD\" mysqldump -uroot --single-transaction --routines --triggers --events --set-gtid-purged=OFF ${DB_NAME}" \
        2>>"${LOG_FILE}" | gzip >"${FILE}"
    if [ $? -ne 0 ] || ! gzip -t "${FILE}" || ! zcat "${FILE}" | tail -n 1 | grep -q "Dump completed"; then
        log "STATUS: ERROR al volcar ${DB_NAME}"
        rm -f "${FILE}"
        ERRORES=$((ERRORES + 1))
        continue
    fi
    log "STATUS: OK ($(du -h "${FILE}" | cut -f1))"
done

log ">> Eliminando backups con más de ${RETENTION_DAYS} días"
find "${LOCAL_DIR}" -maxdepth 1 -type f -regextype posix-extended \
    -regex '.*-[0-9]{8}-[0-9]{4}\.sql\.gz' -mtime +$((RETENTION_DAYS - 1)) -print -delete >>"${LOG_FILE}" 2>&1
log "STATUS: OK"

if [ ${ERRORES} -ne 0 ]; then
    fail "${ERRORES} base(s) de datos no se pudieron respaldar"
fi
log "STATUS: BACKUP FINALIZADO CORRECTAMENTE"
log "------------------------------------"
exit 0
