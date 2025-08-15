#!/bin/bash
# ==================================================
# 1. SCRIPT PRINCIPAL - backup_incremental.sh
# ==================================================

#!/bin/bash

SOURCE_DIR="/srv/dados"
BACKUP_DIR="/backup/dados_backup"
LOG_FILE="/var/log/backup.log"
COMPRESSED_BACKUP_DIR="/backup/compressed"
DATE=$(date +"%Y%m%d_%H%M%S")
HOSTNAME=$(hostname)
MAX_BACKUPS=7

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
            echo -e "${GREEN}[$timestamp]${NC} [INFO] $message" | sudo tee -a "$LOG_FILE"
            ;;
        "WARN")
            echo -e "${YELLOW}[$timestamp]${NC} [WARN] $message" | sudo tee -a "$LOG_FILE"
            ;;
        "ERROR")
            echo -e "${RED}[$timestamp]${NC} [ERROR] $message" | sudo tee -a "$LOG_FILE"
            ;;
    esac
}

check_disk_space() {
    local required_space=1048576
    local available_space=$(df --output=avail "$(dirname "$BACKUP_DIR")" | tail -n1)
    
    if [ "$available_space" -lt "$required_space" ]; then
        log_message "ERROR" "Espaço insuficiente! Disponível: ${available_space}KB"
        return 1
    fi
    
    log_message "INFO" "Espaço em disco verificado: ${available_space}KB disponível"
    return 0
}

create_directories() {
    mkdir -p "$BACKUP_DIR" || {
        log_message "ERROR" "Falha ao criar diretório de backup: $BACKUP_DIR"
        return 1
    }
    
    mkdir -p "$COMPRESSED_BACKUP_DIR" || {
        log_message "ERROR" "Falha ao criar diretório de backup comprimido: $COMPRESSED_BACKUP_DIR"
        return 1
    }
    
    sudo mkdir -p "$(dirname "$LOG_FILE")" || {
        log_message "ERROR" "Falha ao criar diretório de logs: $(dirname "$LOG_FILE")"
        return 1
    }
    
    return 0
}

perform_backup() {
    log_message "INFO" "Iniciando backup incremental..."
    log_message "INFO" "Origem: $SOURCE_DIR"
    log_message "INFO" "Destino: $BACKUP_DIR"
    
    if [ ! -d "$SOURCE_DIR" ]; then
        log_message "ERROR" "Diretório fonte não encontrado: $SOURCE_DIR"
        return 1
    fi
    
    local source_files=$(find "$SOURCE_DIR" -type f | wc -l)
    local source_size=$(du -sh "$SOURCE_DIR" | cut -f1)
    log_message "INFO" "Arquivos na origem: $source_files ($source_size)"
    
    rsync -av \
        --delete \
        --compress \
        --compress-level=6 \
        --log-file="$LOG_FILE" \
        --stats \
        --human-readable \
        --progress \
        --exclude='*.tmp' \
        --exclude='*.swp' \
        --exclude='lost+found' \
        "$SOURCE_DIR/" \
        "$BACKUP_DIR/" \
        2>&1 | sudo tee -a "$LOG_FILE"
    
    local rsync_exit_code=${PIPESTATUS[0]}
    
    if [ $rsync_exit_code -eq 0 ]; then
        log_message "INFO" "Backup rsync concluído com SUCESSO"
        
        local backup_size=$(du -sh "$BACKUP_DIR" | cut -f1)
        local backup_files=$(find "$BACKUP_DIR" -type f | wc -l)
        
        log_message "INFO" "Estatísticas do backup:"
        log_message "INFO" "  - Tamanho total: $backup_size"
        log_message "INFO" "  - Arquivos copiados: $backup_files"
        
        return 0
    else
        log_message "ERROR" "Backup rsync falhou com código: $rsync_exit_code"
        return 1
    fi
}

create_compressed_backup() {
    log_message "INFO" "Criando backup comprimido..."
    
    local compressed_file="$COMPRESSED_BACKUP_DIR/backup_$DATE.tar.gz"
    
    tar -czf "$compressed_file" \
        -C "$(dirname "$BACKUP_DIR")" \
        "$(basename "$BACKUP_DIR")" \
        2>&1 | sudo tee -a "$LOG_FILE"
    
    if [ ${PIPESTATUS[0]} -eq 0 ]; then
        local compressed_size=$(du -sh "$compressed_file" | cut -f1)
        log_message "INFO" "Backup comprimido criado: $compressed_file"
        log_message "INFO" "Tamanho comprimido: $compressed_size"
        
        ln -sf "$compressed_file" "$COMPRESSED_BACKUP_DIR/backup_latest.tar.gz"
        log_message "INFO" "Link 'backup_latest.tar.gz' atualizado"
        
        return 0
    else
        log_message "ERROR" "Falha na criação do backup comprimido"
        return 1
    fi
}

cleanup_old_backups() {
    log_message "INFO" "Iniciando limpeza de backups antigos (>${MAX_BACKUPS} backups)..."
    
    local backup_count=$(find "$COMPRESSED_BACKUP_DIR" -name "backup_*.tar.gz" | wc -l)
    
    if [ $backup_count -gt $MAX_BACKUPS ]; then
        local removed_count=$(find "$COMPRESSED_BACKUP_DIR" -name "backup_*.tar.gz" -type f | sort | head -n $((backup_count - MAX_BACKUPS)) | xargs rm -f | wc -l)
        log_message "INFO" "Backups antigos removidos: $removed_count"
    else
        log_message "INFO" "Nenhum backup antigo para remover"
    fi
    
    sudo find "$(dirname "$LOG_FILE")" -name "backup*.log" -mtime +30 -delete 2>/dev/null
    log_message "INFO" "Limpeza concluída"
}

send_notification() {
    local status="$1"
    local message="$2"
    
    if command -v mail >/dev/null 2>&1; then
        echo "$message" | mail -s "Backup $status - $HOSTNAME" backup-admin@empresa.local 2>/dev/null
    fi
    
    echo "$(date): $status - $message" >> /tmp/backup_notifications.log
}

main() {
    log_message "INFO" "=========================================="
    log_message "INFO" "INICIANDO SISTEMA DE BACKUP INCREMENTAL"
    log_message "INFO" "=========================================="
    log_message "INFO" "Servidor: $HOSTNAME"
    log_message "INFO" "Data/Hora: $(date)"
    log_message "INFO" "Usuário: $(whoami)"
    
    create_directories || {
        log_message "ERROR" "Falha na criação de diretórios"
        exit 1
    }
    
    check_disk_space || {
        log_message "ERROR" "Verificação de espaço falhou"
        send_notification "FALHOU" "Backup falhou: espaço insuficiente em disco"
        exit 1
    }
    
    if perform_backup; then
        if create_compressed_backup; then
            cleanup_old_backups
            
            log_message "INFO" "=========================================="
            log_message "INFO" "BACKUP CONCLUÍDO COM SUCESSO"
            log_message "INFO" "=========================================="
            
            send_notification "SUCESSO" "Backup incremental realizado com sucesso em $(date)"
            exit 0
        else
            log_message "ERROR" "Falha na compressão do backup"
            send_notification "FALHOU" "Backup falhou: erro na compressão"
            exit 1
        fi
    else
        log_message "ERROR" "=========================================="
        log_message "ERROR" "BACKUP FALHOU"
        log_message "ERROR" "=========================================="
        
        send_notification "FALHOU" "Backup incremental falhou em $(date)"
        exit 1
    fi
}

if [ "$EUID" -eq 0 ]; then
    log_message "WARN" "Script executado como root."
fi

main "$@"