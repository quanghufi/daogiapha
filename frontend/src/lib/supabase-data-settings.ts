/**
 * @deprecated Admin backup operations live in `backup-service.ts` and are
 * reachable only from the session-bound admin API routes. Keep these aliases
 * for older imports that only need to validate or normalize a backup file.
 */
export {
  normalizeBackup,
  validateBackupFileV2 as validateBackupFile,
} from '@/lib/backup-format';
export type { BackupFileV2 as BackupFile } from '@/types';
