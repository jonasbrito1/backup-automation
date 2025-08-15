# ==================================================
# 2. SCRIPT DE RESTAURAÇÃO - restore_backup.sh
# ==================================================

#!/bin/bash

RESTORE_DIR="/tmp/restore_test_$(date +%Y%m%d_%H%M%S)"
BACKUP_SOURCE="/backup/dados_backup"
COMPRESSED_BACKUP="/backup/compressed/backup_latest.tar.gz"
LOG_FILE="/var/log/restore.log"

log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

usage() {
    echo "Uso: $0 [opções]"
    echo "Opções:"
    echo "  -s, --sync      Restaurar do backup sincronizado"
    echo "  -c, --compress  Restaurar do backup comprimido"
    echo "  -a, --all       Restaurar ambos e comparar"
    echo "  -h, --help      Exibir esta ajuda"
    exit 1
}

restore_from_sync() {
    log_message "Restaurando do backup sincronizado..."
    mkdir -p "$RESTORE_DIR/from_sync"
    
    rsync -av "$BACKUP_SOURCE/" "$RESTORE_DIR/from_sync/" 2>&1 | tee -a "$LOG_FILE"
    
    if [ ${PIPESTATUS[0]} -eq 0 ]; then
        log_message "Restauração do backup sincronizado: SUCESSO"
        return 0
    else
        log_message "Restauração do backup sincronizado: FALHOU"
        return 1
    fi
}

restore_from_compressed() {
    log_message "Restaurando do backup comprimido..."
    mkdir -p "$RESTORE_DIR/from_compressed"
    
    if [ -f "$COMPRESSED_BACKUP" ]; then
        tar -xzf "$COMPRESSED_BACKUP" -C "$RESTORE_DIR/from_compressed/" 2>&1 | tee -a "$LOG_FILE"
        
        if [ ${PIPESTATUS[0]} -eq 0 ]; then
            log_message "Restauração do backup comprimido: SUCESSO"
            return 0
        else
            log_message "Restauração do backup comprimido: FALHOU"
            return 1
        fi
    else
        log_message "Backup comprimido não encontrado: $COMPRESSED_BACKUP"
        return 1
    fi
}

verify_integrity() {
    log_message "=== VERIFICAÇÃO DE INTEGRIDADE ==="
    
    if [ -d "$RESTORE_DIR/from_sync" ]; then
        log_message "Comparando arquivos originais vs backup sincronizado..."
        
        if diff -r /srv/dados "$RESTORE_DIR/from_sync/" >/dev/null 2>&1; then
            log_message "SYNC: Arquivos íntegros ✓"
        else
            log_message "SYNC: Diferenças encontradas ✗"
            diff -r /srv/dados "$RESTORE_DIR/from_sync/" | head -10 | tee -a "$LOG_FILE"
        fi
    fi
    
    if [ -f "/srv/dados/sistemas/deploy.sh" ] && [ -f "$RESTORE_DIR/from_sync/sistemas/deploy.sh" ]; then
        log_message "Verificando permissões do arquivo deploy.sh:"
        log_message "Original: $(ls -la /srv/dados/sistemas/deploy.sh)"
        log_message "Restaurado: $(ls -la $RESTORE_DIR/from_sync/sistemas/deploy.sh)"
    fi
    
    local original_files=$(find /srv/dados -type f | wc -l)
    local restored_files=$(find "$RESTORE_DIR/from_sync" -type f 2>/dev/null | wc -l)
    
    log_message "Estatísticas:"
    log_message "  - Arquivos originais: $original_files"
    log_message "  - Arquivos restaurados: $restored_files"
    
    if [ "$original_files" -eq "$restored_files" ]; then
        log_message "Contagem de arquivos: ✓ CORRETO"
    else
        log_message "Contagem de arquivos: ✗ DIFERENTE"
    fi
}

main() {
    log_message "=== TESTE DE RESTAURAÇÃO ==="
    log_message "Diretório de teste: $RESTORE_DIR"
    
    case "${1:-all}" in
        -s|--sync)
            restore_from_sync && verify_integrity
            ;;
        -c|--compress)
            restore_from_compressed
            ;;
        -a|--all)
            restore_from_sync
            restore_from_compressed
            verify_integrity
            ;;
        -h|--help)
            usage
            ;;
        *)
            restore_from_sync && verify_integrity
            ;;
    esac
    
    log_message "Teste de restauração concluído!"
    log_message "Arquivos restaurados em: $RESTORE_DIR"
    log_message "Log completo em: $LOG_FILE"
}

main "$@"