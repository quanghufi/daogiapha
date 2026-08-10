// ═══════════════════════════════════════════════════════════════════════════
// Types for Gia Phả Điện Tử
// ═══════════════════════════════════════════════════════════════════════════

// ─── Person ───────────────────────────────────────────────────────────────────

export interface Person {
  id: string;
  handle: string;
  display_name: string;
  first_name?: string;
  middle_name?: string;
  surname?: string;
  pen_name?: string;    // Tên tự (courtesy name)
  taboo_name?: string;  // Tên húy (taboo name)
  gender: 1 | 2; // 1=Male, 2=Female
  generation: number;
  chi?: number;

  // Birth
  birth_date?: string;
  birth_year?: number;
  birth_place?: string;

  // Death
  death_date?: string;
  death_year?: number;
  death_place?: string;
  death_lunar?: string; // "15/7" format

  // Status
  is_living: boolean;
  is_patrilineal: boolean;

  // Contact
  phone?: string | null;
  email?: string | null;
  zalo?: string | null;
  facebook?: string | null;
  address?: string | null;
  hometown?: string;

  // Bio
  occupation?: string;
  biography?: string;
  notes?: string | null;
  avatar_url?: string | null;
  /** Object path used for signed URLs; external avatar_url remains a fallback. */
  avatar_path?: string | null;

  // Privacy: 0=public, 1=members only, 2=private
  privacy_level: number;

  // Timestamps
  created_at: string;
  updated_at: string;
}

export type CreatePersonInput = Omit<Person, 'id' | 'created_at' | 'updated_at'>;
export type UpdatePersonInput = Partial<CreatePersonInput>;

export interface PersonCapabilities {
  canViewSensitive: boolean;
  canSuggest: boolean;
  canEdit: boolean;
  canDelete: boolean;
}

export interface UpdateOwnProfileInput {
  full_name?: string;
  avatar_url?: string | null;
  avatar_path?: string | null;
}

export interface PeoplePage {
  items: Person[];
  nextCursor: string | null;
}

export type BackupTable =
  | 'people'
  | 'profiles'
  | 'families'
  | 'children'
  | 'contributions'
  | 'events'
  | 'media'
  | 'achievements'
  | 'fund_transactions'
  | 'scholarships'
  | 'clan_articles'
  | 'cau_duong_pools'
  | 'cau_duong_assignments'
  | 'clan_documents'
  | 'clan_settings';

export interface BackupFileV2 {
  version: '2.0';
  exported_at: string;
  included_tables: BackupTable[];
  counts: Record<BackupTable, number>;
  tables: Partial<Record<BackupTable, Record<string, unknown>[]>>;
  checksum_sha256: string;
}

// Lightweight projections for tree rendering (7 columns instead of 30)
export type TreePerson = Pick<Person, 'id' | 'display_name' | 'gender' | 'generation' | 'is_living' | 'is_patrilineal' | 'chi' | 'avatar_url' | 'avatar_path' | 'birth_year' | 'death_year'>;
export type TreeFamily = Pick<Family, 'id' | 'father_id' | 'mother_id' | 'sort_order'>;

// Lightweight projection for search results (7 columns)
export type SearchPerson = Pick<Person, 'id' | 'display_name' | 'gender' | 'generation' | 'birth_year' | 'avatar_url' | 'is_living'>;

// ─── Family ───────────────────────────────────────────────────────────────────

export interface Family {
  id: string;
  handle: string;
  father_id?: string;
  mother_id?: string;
  marriage_date?: string;
  marriage_place?: string;
  divorce_date?: string;
  notes?: string;
  sort_order: number;
  created_at: string;
  updated_at: string;
}

export interface FamilyWithRelations extends Family {
  father?: Person;
  mother?: Person;
  children: Person[];
}

// ─── Child (Junction) ─────────────────────────────────────────────────────────

export interface Child {
  id: string;
  family_id: string;
  person_id: string;
  sort_order: number;
  created_at: string;
}

// ─── Profile (User) ───────────────────────────────────────────────────────────

export type UserRole = 'admin' | 'editor' | 'viewer';

export interface Profile {
  id: string;
  user_id: string;
  email: string;
  full_name?: string;
  role: UserRole;
  /** FK → people.id: which person in the tree this user IS */
  linked_person?: string;
  /** FK → people.id: subtree root this user can edit (null = global editor) */
  edit_root_person_id?: string;
  avatar_url?: string | null;
  avatar_path?: string | null;
  // Verification & Suspension (Sprint 8)
  is_verified: boolean;
  is_suspended: boolean;
  verified_at?: string;
  verified_by?: string;
  suspended_at?: string;
  suspended_reason?: string;
  created_at: string;
  updated_at: string;
}

// ─── Contribution ─────────────────────────────────────────────────────────────

export type ContributionStatus = 'pending' | 'approved' | 'rejected';
export type ChangeType = 'create' | 'update' | 'delete';

export interface Contribution {
  id: string;
  author_id: string;
  target_person: string | null;
  change_type: ChangeType;
  changes: Record<string, unknown>;
  reason?: string;
  status: ContributionStatus;
  reviewed_by?: string;
  reviewed_at?: string;
  review_notes?: string;
  created_at: string;
}

// ─── Event (Memorial) ─────────────────────────────────────────────────────────

export type EventType = 'gio' | 'hop_ho' | 'le_tet' | 'other';

export interface Event {
  id: string;
  title: string;
  description?: string;
  event_date?: string;
  event_lunar?: string;
  event_type: EventType;
  person_id?: string;
  location?: string;
  recurring: boolean;
  created_at: string;
}

// ─── Tree Layout ──────────────────────────────────────────────────────────────

export interface TreeNode {
  person: Person;
  x: number;
  y: number;
  generation: number;
}

export interface TreeConnection {
  id: string;
  fromX: number;
  fromY: number;
  toX: number;
  toY: number;
  type: 'parent-child' | 'couple';
}

export interface TreeLayout {
  nodes: TreeNode[];
  connections: TreeConnection[];
  width: number;
  height: number;
  generations: number;
}

// ─── Lunar Calendar ───────────────────────────────────────────────────────────

export interface LunarDate {
  day: number;
  month: number;
  year: number;
  leap: boolean;
}

// ─── Media ────────────────────────────────────────────────────────────────────

export type MediaType = 'photo' | 'document' | 'video';

export interface Media {
  id: string;
  person_id: string;
  type: MediaType;
  url: string;
  storage_path?: string | null;
  caption?: string;
  is_primary: boolean;
  sort_order: number;
  created_at: string;
}

export type CreateMediaInput = Omit<Media, 'id' | 'created_at'>;

// ─── Achievement (Vinh danh) ──────────────────────────────────────────────────

export type AchievementCategory = 'hoc_tap' | 'su_nghiep' | 'cong_hien' | 'other';

export interface Achievement {
  id: string;
  person_id: string;
  title: string;
  category: AchievementCategory;
  description?: string;
  year?: number;
  awarded_by?: string;
  is_featured: boolean;
  created_at: string;
  updated_at: string;
}

export type CreateAchievementInput = Omit<Achievement, 'id' | 'created_at' | 'updated_at'>;
export type UpdateAchievementInput = Partial<CreateAchievementInput>;

// ─── Fund Transaction (Quản lý Quỹ) ──────────────────────────────────────────

export type FundTransactionType = 'income' | 'expense';
export type FundCategory = 'dong_gop' | 'hoc_bong' | 'khen_thuong' | 'xay_dung' | 'tu_thien' | 'hoat_dong' | 'other';

export const FUND_CATEGORY_LABELS: Record<FundCategory, string> = {
  dong_gop: 'Đóng góp',
  hoc_bong: 'Học bổng',
  khen_thuong: 'Khen thưởng',
  xay_dung: 'Xây dựng',
  tu_thien: 'Từ thiện',
  hoat_dong: 'Hoạt động',
  other: 'Khác',
};

export interface FundTransaction {
  id: string;
  type: FundTransactionType;
  category: FundCategory;
  amount: number;
  donor_name?: string;
  donor_person_id?: string;
  recipient_id?: string;
  description?: string;
  transaction_date: string;
  academic_year?: string;
  created_by?: string;
  created_at: string;
}

export type CreateFundTransactionInput = Omit<FundTransaction, 'id' | 'created_at'>;

export interface FundBalance {
  income: number;
  expense: number;
  balance: number;
}

// ─── Scholarship (Học bổng & Khen thưởng) ────────────────────────────────────

export type ScholarshipType = 'hoc_bong' | 'khen_thuong';
export type ScholarshipStatus = 'pending' | 'approved' | 'paid';

export interface Scholarship {
  id: string;
  person_id: string;
  type: ScholarshipType;
  amount: number;
  reason?: string;
  academic_year: string;
  school?: string;
  grade_level?: string;
  status: ScholarshipStatus;
  approved_by?: string;
  approved_at?: string;
  created_at: string;
}

export type CreateScholarshipInput = Omit<Scholarship, 'id' | 'approved_by' | 'approved_at' | 'created_at'>;

// ─── Clan Article (Hương ước) ─────────────────────────────────────────────────

export type ClanArticleCategory = 'gioi_thieu' | 'gia_huan' | 'quy_uoc' | 'loi_dan';

export interface ClanArticle {
  id: string;
  title: string;
  content: string;
  category: ClanArticleCategory;
  sort_order: number;
  is_featured: boolean;
  author_id?: string;
  created_at: string;
  updated_at: string;
}

export type CreateClanArticleInput = Omit<ClanArticle, 'id' | 'created_at' | 'updated_at'>;
export type UpdateClanArticleInput = Partial<CreateClanArticleInput>;

// ─── Cầu đương (Ceremony Rotation) ───────────────────────────────────────────

export interface CauDuongPool {
  id: string;
  name: string;
  ancestor_id: string;
  min_generation: number;
  max_age_lunar: number;   // Tuổi âm tối đa (mặc định 70)
  description?: string;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

export type CauDuongCeremonyType = 'tet' | 'ram_thang_gieng' | 'gio_to' | 'ram_thang_bay';
export type CauDuongStatus = 'scheduled' | 'completed' | 'delegated' | 'rescheduled' | 'cancelled';

export const CAU_DUONG_CEREMONY_LABELS: Record<CauDuongCeremonyType, string> = {
  tet: 'Tết Nguyên Đán (1/1 AL)',
  ram_thang_gieng: 'Rằm tháng Giêng (15/1 AL)',
  gio_to: 'Giỗ tổ (24/1 AL)',
  ram_thang_bay: 'Rằm tháng Bảy (15/7 AL)',
};

export const CAU_DUONG_CEREMONY_ORDER: CauDuongCeremonyType[] = [
  'tet', 'ram_thang_gieng', 'gio_to', 'ram_thang_bay',
];

export interface CauDuongAssignment {
  id: string;
  pool_id: string;
  year: number;
  ceremony_type: CauDuongCeremonyType;
  host_person_id?: string;          // Người được phân công
  actual_host_person_id?: string;   // Người thực sự thực hiện (nếu ủy quyền)
  status: CauDuongStatus;
  scheduled_date?: string;          // Ngày dự kiến (dương lịch)
  actual_date?: string;             // Ngày thực hiện (nếu đổi)
  reason?: string;                  // Lý do ủy quyền / đổi ngày
  notes?: string;
  rotation_index?: number;          // Vị trí trong danh sách DFS khi phân công
  created_by?: string;
  created_at: string;
  updated_at: string;
}

// Thành viên đủ điều kiện làm Cầu đương (kết quả DFS)
export interface CauDuongEligibleMember {
  person: Person;
  dfsIndex: number;    // Thứ tự trong danh sách DFS (0-based)
  ageLunar: number;    // Tuổi âm hiện tại
  isMarried: boolean;  // Đã lập gia đình (là cha trong bảng families)
}

// ─── Person Relations ─────────────────────────────────────────────────────────

export interface PersonRelations {
  parentFamily: {
    family: Family;
    father: Person | null;
    mother: Person | null;
    siblings: Person[];
  } | null;
  ownFamilies: Array<{
    family: Family;
    spouse: Person | null;
    children: Person[];
  }>;
}

// ─── Recent Activity ────────────────────────────────────────────────────────

export type ActivityType =
  | 'person_added'
  | 'person_updated'
  | 'contribution'
  | 'event'
  | 'achievement'
  | 'fund'
  | 'article';

export interface RecentActivity {
  id: string;
  type: ActivityType;
  title: string;
  description?: string;
  timestamp: string;
  link?: string;
}

// ─── Zodiac ───────────────────────────────────────────────────────────────────

export const CAN = ['Canh', 'Tân', 'Nhâm', 'Quý', 'Giáp', 'Ất', 'Bính', 'Đinh', 'Mậu', 'Kỷ'] as const;
export const CHI = ['Thân', 'Dậu', 'Tuất', 'Hợi', 'Tý', 'Sửu', 'Dần', 'Mão', 'Thìn', 'Tỵ', 'Ngọ', 'Mùi'] as const;

export function getZodiacYear(year: number): string {
  return `${CAN[year % 10]} ${CHI[year % 12]}`;
}

// ─── Clan Document (Kho tài liệu) ──────────────────────────────────────────

export type DocumentCategory = 'gia_pha' | 'lich_su' | 'hinh_anh' | 'van_kien' | 'other';

export const DOCUMENT_CATEGORY_LABELS: Record<DocumentCategory, string> = {
  gia_pha: 'Gia phả',
  lich_su: 'Lịch sử',
  hinh_anh: 'Hình ảnh',
  van_kien: 'Văn kiện',
  other: 'Khác',
};

export interface ClanDocument {
  id: string;
  title: string;
  description?: string;
  category: DocumentCategory;
  file_url: string;
  file_path?: string | null;
  file_type?: string;
  file_size?: number;
  uploaded_by?: string;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

export type CreateClanDocumentInput = Pick<ClanDocument, 'title' | 'description' | 'category' | 'file_url' | 'file_path' | 'file_type' | 'file_size' | 'uploaded_by'>;
export type UpdateClanDocumentInput = Partial<CreateClanDocumentInput>;

// ─── Clan Settings (Cài đặt gia tộc) ────────────────────────────────────────

export interface ClanSettings {
  clan_name: string;
  clan_motto: string;
  contact_email: string;
  contact_phone: string;
  require_verification: boolean;
}
