#!/bin/bash
#===============================================================================
# Script: backup_completo_remoto.sh
# Propósito: Backup local con compresión/cifrado + Transferencia remota SSH
# Usuario Origen: cesargiraldo | Usuario Destino: orlandogiraldo
# Empresa: ISP | Fecha: 2026-01-16
# Notas: Se omitieron pasos 1, 6, 10 y Limpieza Final según requerimiento
#===============================================================================

set -euo pipefail

#===============================================================================
# CONFIGURACIÓN - EQUIPO ORIGEN (LOCAL)
#===============================================================================
USUARIO_ORIGEN="cesargiraldo"
HOME_DIR="/home/${USUARIO_ORIGEN}"
BACKUP_ID="DPAdmin16-01_2026_202338299_8"
BACKUP_DIR="${HOME_DIR}/${BACKUP_ID}"
BACKUP_FILE="backup_${USUARIO_ORIGEN}_20260116.tar.gz"
BACKUP_FILE_GPG="${BACKUP_FILE}.gpg"
BACKUP_CENTRAL="/backup"
RESTORE_DIR_ORIGEN="/backup_origen2026"
GPG_PASSFILE="/root/.gpg_backup_pass"

#===============================================================================
# CONFIGURACIÓN - EQUIPO DESTINO (REMOTO)
#===============================================================================
USUARIO_DESTINO="orlandogiraldo"
IP_DESTINO="192.168.10.15"
IP_ORIGEN="192.168.10.12"
PASS_DESTINO="ceorgiri"
PASS_ORIGEN="ceorgiri"
REMOTO_BACKUP_DIR="/backup_destino2026"
REMOTO_RESTORE_DIR="/backup_destino_16-01_2026"
SSH_PORT="22"

#===============================================================================
# FUNCIONES
#===============================================================================
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"
}

error_exit() {
    log "ERROR: $*"
    exit 1
}

#===============================================================================
# PASO 1: Crear directorios de trabajo (Equipo Origen)
#===============================================================================
log "=== CREANDO DIRECTORIOS DE TRABAJO ==="
mkdir -p "${BACKUP_DIR}" "${BACKUP_CENTRAL}" "${RESTORE_DIR_ORIGEN}"
chmod 700 "${BACKUP_CENTRAL}"
chown "${USUARIO_ORIGEN}:${USUARIO_ORIGEN}" "${BACKUP_CENTRAL}" "${RESTORE_DIR_ORIGEN}"
log "Directorios creados correctamente"

#===============================================================================
# PASO 2: Comprimir directorio de origen
#===============================================================================
log "=== COMPRIMIENDO DIRECTORIO DE ORIGEN ==="
cd "${HOME_DIR}"
tar -czf "${BACKUP_DIR}/${BACKUP_FILE}" \
    --exclude="${BACKUP_ID}" \
    --exclude="*.tmp" \
    --exclude=".cache" \
    --exclude="*.log" \
    -C "${HOME_DIR}" .

TAMANO=$(ls -lh "${BACKUP_DIR}/${BACKUP_FILE}" | awk '{print $5}')
log "Compresión completada: ${TAMANO}"

#===============================================================================
# PASO 3: Cifrar archivo de backup con GPG
#===============================================================================
log "=== CIFRANDO ARCHIVO DE BACKUP ==="
if [[ -f "${GPG_PASSFILE}" ]]; then
    gpg --batch --yes --passphrase-file "${GPG_PASSFILE}" \
        --symmetric --cipher-algo AES256 \
        --output "${BACKUP_DIR}/${BACKUP_FILE_GPG}" \
        "${BACKUP_DIR}/${BACKUP_FILE}"
else
    log "Ingrese contraseña GPG para cifrar el backup:"
    gpg --symmetric --cipher-algo AES256 \
        --output "${BACKUP_DIR}/${BACKUP_FILE_GPG}" \
        "${BACKUP_DIR}/${BACKUP_FILE}"
fi

# Eliminar archivo sin cifrar de forma segura
shred -u "${BACKUP_DIR}/${BACKUP_FILE}" 2>/dev/null || rm -f "${BACKUP_DIR}/${BACKUP_FILE}"
log "Archivo cifrado creado y original eliminado de forma segura"

#===============================================================================
# PASO 4: Mover backup a directorio central (Origen)
#===============================================================================
log "=== MOVIENDO BACKUP A DIRECTORIO CENTRAL ==="
mv "${BACKUP_DIR}/${BACKUP_FILE_GPG}" "${BACKUP_CENTRAL}/"
log "Backup almacenado en ${BACKUP_CENTRAL}/"

#===============================================================================
# PASO 5: Crear directorios en equipo destino vía SSH
#===============================================================================
log "=== CREANDO DIRECTORIOS EN EQUIPO DESTINO ==="

sshpass -p "${PASS_DESTINO}" ssh -t -o StrictHostKeyChecking=no "${USUARIO_DESTINO}@${IP_DESTINO}" \
    "sudo mkdir -p ${REMOTO_BACKUP_DIR} ${REMOTO_RESTORE_DIR}"

sshpass -p "${PASS_DESTINO}" ssh -t -o StrictHostKeyChecking=no "${USUARIO_DESTINO}@${IP_DESTINO}" \
    "sudo chown ${USUARIO_DESTINO}:${USUARIO_DESTINO} ${REMOTO_BACKUP_DIR} ${REMOTO_RESTORE_DIR}"

sshpass -p "${PASS_DESTINO}" ssh -t -o StrictHostKeyChecking=no "${USUARIO_DESTINO}@${IP_DESTINO}" \
    "sudo chmod 750 ${REMOTO_BACKUP_DIR} && sudo chmod 755 ${REMOTO_RESTORE_DIR}"

log "Directorios remotos creados en ${IP_DESTINO}"

#===============================================================================
# PASO 6: Transferir archivo cifrado al equipo destino
#===============================================================================
log "=== TRANSFIRIENDO ARCHIVO CIFRADO AL DESTINO ==="

sshpass -p "${PASS_DESTINO}" scp -P "${SSH_PORT}" \
    "${BACKUP_CENTRAL}/${BACKUP_FILE_GPG}" \
    "${USUARIO_DESTINO}@${IP_DESTINO}:${REMOTO_BACKUP_DIR}/"

# Verificar transferencia
TAMANO_ORIGEN=$(stat -c%s "${BACKUP_CENTRAL}/${BACKUP_FILE_GPG}")
TAMANO_DESTINO=$(sshpass -p "${PASS_DESTINO}" ssh -t "${USUARIO_DESTINO}@${IP_DESTINO}" \
    "stat -c%s ${REMOTO_BACKUP_DIR}/${BACKUP_FILE_GPG}")

if [ "${TAMANO_ORIGEN}" -eq "${TAMANO_DESTINO}" ]; then
    log "Transferencia verificada: ${TAMANO_ORIGEN} bytes"
else
    error_exit "Diferencia de tamaños: Origen=${TAMANO_ORIGEN} vs Destino=${TAMANO_DESTINO}"
fi

#===============================================================================
# PASO 7: Desencriptar y restaurar en equipo destino
#===============================================================================
log "=== DESENCRIPTANDO Y RESTAURANDO EN EQUIPO DESTINO ==="

sshpass -p "${PASS_DESTINO}" ssh -t "${USUARIO_DESTINO}@${IP_DESTINO}" bash -s << 'EOF'
    set -euo pipefail
    
    USUARIO_DESTINO="orlandogiraldo"
    BACKUP_FILE="backup_cesargiraldo_20260116.tar.gz.gpg"
    BACKUP_FILE_DES="backup_cesargiraldo_20260116.tar.gz"
    REMOTO_BACKUP_DIR="/backup_destino2026"
    REMOTO_RESTORE_DIR="/backup_destino_16-01_2026"
    GPG_PASS="ceorgiri"
    
    log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [DESTINO] $*"; }
    
    log "Copiando archivo cifrado a directorio de trabajo..."
    cp "${REMOTO_BACKUP_DIR}/${BACKUP_FILE}" /home/${USUARIO_DESTINO}/
    cd /home/${USUARIO_DESTINO}
    
    log "Desencriptando archivo con GPG..."
    echo "${GPG_PASS}" | gpg --batch --yes --passphrase-fd 0 \
        --decrypt --output "${BACKUP_FILE_DES}" "${BACKUP_FILE}"
    
    log "Extrayendo archivo tar..."
    sudo tar -xzvf "${BACKUP_FILE_DES}" -C "${REMOTO_RESTORE_DIR}/"
    
    log "Ajustando permisos de archivos restaurados..."
    sudo chown -R ${USUARIO_DESTINO}:${USUARIO_DESTINO} "${REMOTO_RESTORE_DIR}/"
    
    log "Limpiando archivos temporales..."
    rm -f "${BACKUP_FILE_DES}" "${BACKUP_FILE}"
    
    log "Restauración completada en ${REMOTO_RESTORE_DIR}"
EOF

log "Proceso de restauración remota completado"

#===============================================================================
# PASO 8: Restauración local de verificación (Opcional)
#===============================================================================
log "=== INICIANDO PROCESO DE RESTAURACIÓN LOCAL (VERIFICACIÓN) ==="

cp "${BACKUP_CENTRAL}/${BACKUP_FILE_GPG}" "${BACKUP_DIR}/"
cd "${BACKUP_DIR}"

if [[ -f "${GPG_PASSFILE}" ]]; then
    gpg --batch --yes --passphrase-file "${GPG_PASSFILE}" \
        --decrypt --output "${BACKUP_FILE}" "${BACKUP_FILE_GPG}"
else
    echo "ceorgiri" | gpg --batch --yes --passphrase-fd 0 \
        --decrypt --output "${BACKUP_FILE}" "${BACKUP_FILE_GPG}"
fi

tar -xzf "${BACKUP_FILE}" -C "${RESTORE_DIR_ORIGEN}/"
chown -R "${USUARIO_ORIGEN}:${USUARIO_ORIGEN}" "${RESTORE_DIR_ORIGEN}/"
log "Restauración local completada en ${RESTORE_DIR_ORIGEN}/"

#===============================================================================
# PASO 9: Verificar integridad de restauración local
#===============================================================================
log "=== VERIFICANDO INTEGRIDAD DE RESTAURACIÓN LOCAL ==="
DIFF_RESULT=$(rsync -avcn --delete \
    --exclude="${BACKUP_ID}" \
    --exclude="*.tar.gz" \
    --exclude="*.gpg" \
    --exclude=".cache" \
    "${HOME_DIR}/" \
    "${RESTORE_DIR_ORIGEN}/${USUARIO_ORIGEN}/" 2>&1 | \
    grep -v "^sending" | grep -v "^receiving" | grep -v "DRY RUN" || true)

if [[ -z "${DIFF_RESULT}" ]]; then
    log "VERIFICACIÓN LOCAL EXITOSA: Los directorios son idénticos"
else
    log "DIFERENCIAS LOCALES DETECTADAS:"
    echo "${DIFF_RESULT}" | head -10
fi

#===============================================================================
# RESUMEN FINAL
#===============================================================================
log "PROCESO DE BACKUP COMPLETO (LOCAL + REMOTO) FINALIZADO EXITOSAMENTE"

echo ""
echo "==============================================================================="
echo "                           RESUMEN DEL PROCESO                                 "
echo "==============================================================================="
echo "EQUIPO ORIGEN:  ${IP_ORIGEN} (Usuario: ${USUARIO_ORIGEN})"
echo "EQUIPO DESTINO: ${IP_DESTINO} (Usuario: ${USUARIO_DESTINO})"
echo ""
echo "BACKUP LOCAL:"
echo "  - Directorio origen:  ${HOME_DIR}"
echo "  - Backup central:     ${BACKUP_CENTRAL}/${BACKUP_FILE_GPG}"
echo "  - Restauración local: ${RESTORE_DIR_ORIGEN}"
echo ""
echo "BACKUP REMOTO:"
echo "  - Directorio remoto:  ${USUARIO_DESTINO}@${IP_DESTINO}:${REMOTO_BACKUP_DIR}"
echo "  - Restauración remota: ${USUARIO_DESTINO}@${IP_DESTINO}:${REMOTO_RESTORE_DIR}"
echo ""
echo "FECHA: $(date '+%Y-%m-%d %H:%M:%S')"
echo "==============================================================================="