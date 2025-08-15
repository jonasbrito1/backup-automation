# ==================================================
# 3. BACKUP COM HARD LINKS - backup_snapshot.sh
# ==================================================

#!/bin/bash

SOURCE_DIR="/srv/dados"
BACKUP_BASE="/backup/snapshots"
DATE=$(date +"%Y%m%d_%H%M%S")
CURRENT_BACKUP="$BACKUP_BASE/backup_$DATE"
LATEST_LINK="$BACKUP_BASE/latest"
LOG_FILE="/var/log/backup_snapshot.log"
MAX_SNAPSHOTS=7

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log_message() {
    local level="$1"
    local message="$2"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    case $level in
        "INFO")
            echo -e "${GREEN}[$timestamp]${NC} [INFO] $message" | tee -a "$LOG_FILE"
            ;;
        "WARN")
            echo -e "${YELLOW}[$timestamp]${NC} [WARN] $message" | tee -a "$LOG_FILE"
            ;;
        "ERROR")
            echo -e "${RED}[$timestamp]${NC} [ERROR] $message" | tee -a "$LOG_FILE"
            ;;
    esac
}

if [ ! -d "$SOURCE_DIR" ]; then
    log_message "ERROR" "Diretório fonte não encontrado: $SOURCE_DIR"
    exit 1
fi

mkdir -p "$BACKUP_BASE"

log_message "INFO" "=== INICIANDO BACKUP SNAPSHOT ==="
log_message "INFO" "Origem: $SOURCE_DIR"
log_message "INFO" "Destino: $CURRENT_BACKUP"

if [ -L "$LATEST_LINK" ] && [ -d "$LATEST_LINK" ]; then
    PREVIOUS_BACKUP=$(readlink "$LATEST_LINK")
    log_message "INFO" "Criando hard links baseado em: $PREVIOUS_BACKUP"
    
    cp -al "$LATEST_LINK" "$CURRENT_BACKUP" 2>&1 | tee -a "$LOG_FILE"
    
    if [ ${PIPESTATUS[0]} -eq 0 ]; then
        log_message "INFO" "Hard links criados com sucesso"
    else
        log_message "ERROR" "Falha ao criar hard links"
        exit 1
    fi
else
    log_message "INFO" "Primeiro snapshot - será um backup completo"
    mkdir -p "$CURRENT_BACKUP"
fi

log_message "INFO" "Sincronizando arquivos com rsync..."

rsync -av \
    --delete \
    --stats \
    --human-readable \
    --progress \
    "$SOURCE_DIR/" \
    "$CURRENT_BACKUP/" \
    2>&1 | tee -a "$LOG_FILE"

RSYNC_EXIT_CODE=${PIPESTATUS[0]}

if [ $RSYNC_EXIT_CODE -eq 0 ]; then
    log_message "INFO" "Sincronização concluída com SUCESSO"
    
    ln -sfn "$CURRENT_BACKUP" "$LATEST_LINK"
    log_message "INFO" "Link 'latest' atualizado para: $CURRENT_BACKUP"
    
    SNAPSHOT_SIZE=$(du -sh "$CURRENT_BACKUP" | cut -f1)
    FILE_COUNT=$(find "$CURRENT_BACKUP" -type f | wc -l)
    
    log_message "INFO" "Estatísticas do snapshot:"
    log_message "INFO" "  - Tamanho aparente: $SNAPSHOT_SIZE"
    log_message "INFO" "  - Arquivos: $FILE_COUNT"
    
    TOTAL_SNAPSHOTS=$(find "$BACKUP_BASE" -maxdepth 1 -name "backup_*" -type d | wc -l)
    REAL_USAGE=$(du -sh "$BACKUP_BASE" | cut -f1)
    
    log_message "INFO" "  - Total de snapshots: $TOTAL_SNAPSHOTS"
    log_message "INFO" "  - Espaço real usado: $REAL_USAGE"
    
    log_message "INFO" "Iniciando limpeza de snapshots antigos..."
    
    SNAPSHOTS_TO_REMOVE=$(find "$BACKUP_BASE" -maxdepth 1 -name "backup_*" -type d | sort | head -n -$MAX_SNAPSHOTS)
    
    if [ -n "$SNAPSHOTS_TO_REMOVE" ]; then
        echo "$SNAPSHOTS_TO_REMOVE" | while read old_snapshot; do
            log_message "WARN" "Removendo snapshot antigo: $old_snapshot"
            rm -rf "$old_snapshot"
        done
        
        REMOVED_COUNT=$(echo "$SNAPSHOTS_TO_REMOVE" | wc -l)
        log_message "INFO" "Snapshots removidos: $REMOVED_COUNT"
    else
        log_message "INFO" "Nenhum snapshot antigo para remover"
    fi
    
    log_message "INFO" "=== SNAPSHOT CONCLUÍDO COM SUCESSO ==="
    exit 0
else
    log_message "ERROR" "Falha na sincronização (código: $RSYNC_EXIT_CODE)"
    
    if [ -d "$CURRENT_BACKUP" ]; then
        log_message "INFO" "Removendo snapshot incompleto: $CURRENT_BACKUP"
        rm -rf "$CURRENT_BACKUP"
    fi
    
    exit 1
fi