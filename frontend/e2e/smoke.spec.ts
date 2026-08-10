import { expect, test, type Page } from '@playwright/test';

const LOCAL_PASSWORD = process.env.E2E_PASSWORD ?? 'LocalPassword123!';

async function signIn(page: Page, email: string) {
  await page.goto('/login');
  await page.getByLabel('Email').fill(email);
  await page.getByLabel('Mật khẩu').fill(LOCAL_PASSWORD);
  await page.getByRole('button', { name: 'Đăng nhập', exact: true }).click();
  await expect(page).not.toHaveURL(/\/login(?:\?|$)/);
}

test.describe('public and protected navigation', () => {
  test('renders the login entry point', async ({ page }) => {
    await page.goto('/login');
    await expect(page.getByRole('heading', { name: 'Đăng nhập' })).toBeVisible();
    await expect(page.getByLabel('Email')).toBeVisible();
    await expect(page.getByLabel('Mật khẩu')).toBeVisible();
  });

  test('redirects an anonymous visitor away from person creation', async ({ page }) => {
    await page.goto('/people/new');
    await expect(page).toHaveURL(/\/login(?:\?|$)/);
  });

  test('redirects an anonymous visitor away from settings', async ({ page }) => {
    await page.goto('/settings');
    await expect(page).toHaveURL(/\/login(?:\?|$)/);
  });
});

test.describe('seeded privacy and capability flows', () => {
  test('verified viewer sees a suggestion action but no level-2 contact data', async ({ page }) => {
    await signIn(page, process.env.E2E_VIEWER_EMAIL ?? 'viewer@example.test');
    await page.goto('/people/10000000-0000-0000-0000-000000000004');
    await expect(page.getByRole('heading', { name: 'Linked Private Person' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Gửi đề xuất' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Liên hệ' })).toHaveCount(0);
    await page.goto('/people/10000000-0000-0000-0000-000000000004/edit');
    await expect(page.getByText('Cần quyền chỉnh sửa')).toBeVisible();
  });

  test('linked viewer can see level-2 contact data without edit controls', async ({ page }) => {
    await signIn(page, process.env.E2E_LINKED_VIEWER_EMAIL ?? 'linked-viewer@example.test');
    await page.goto('/people/10000000-0000-0000-0000-000000000004');
    await expect(page.getByRole('heading', { name: 'Liên hệ' })).toBeVisible();
    await expect(page.getByText('0900000004')).toBeVisible();
    await expect(page.getByRole('link', { name: 'Chỉnh sửa' })).toHaveCount(0);
  });

  test('scoped editor gets an edit capability inside the configured subtree', async ({ page }) => {
    await signIn(page, process.env.E2E_SCOPED_EDITOR_EMAIL ?? 'scoped-editor@example.test');
    await page.goto('/people/10000000-0000-0000-0000-000000000003');
    await expect(page.getByRole('link', { name: 'Chỉnh sửa' })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Xóa' })).toHaveCount(0);
  });

  test('admin can reach the session-bound data safety page', async ({ page }) => {
    await signIn(page, process.env.E2E_ADMIN_EMAIL ?? 'admin@example.test');
    await page.goto('/admin/settings');
    await expect(page.getByRole('heading', { name: 'Cài đặt hệ thống' })).toBeVisible();
    await expect(page.getByText('Sao lưu dữ liệu (Backup)')).toBeVisible();
  });

  test('admin backup endpoint returns v2 metadata and a signed download URL', async ({ page }) => {
    await signIn(page, process.env.E2E_ADMIN_EMAIL ?? 'admin@example.test');
    const origin = new URL(page.url()).origin;
    const response = await page.request.post('/api/admin/backup', {
      headers: { origin },
    });
    expect(response.ok()).toBeTruthy();
    const payload = await response.json();
    expect(payload.version).toBe('2.0');
    expect(payload.signedUrl).toMatch(/^https?:\/\//);
    expect(payload.expiresIn).toBe(600);
    const download = await page.request.get(payload.signedUrl);
    expect(download.ok()).toBeTruthy();
  });

  test('admin mapping dialog can close and reopen without stale form state', async ({ page }) => {
    await signIn(page, process.env.E2E_ADMIN_EMAIL ?? 'admin@example.test');
    await page.goto('/admin/users');

    const mappingButton = page.getByTitle('Gắn vào cây gia phả').first();
    await expect(mappingButton).toBeVisible();
    await mappingButton.click();
    await expect(page.getByRole('heading', { name: 'Gắn vào cây gia phả' })).toBeVisible();
    await page.getByRole('button', { name: 'Hủy' }).click();
    await expect(page.getByRole('heading', { name: 'Gắn vào cây gia phả' })).toHaveCount(0);

    await mappingButton.click();
    await expect(page.getByRole('heading', { name: 'Gắn vào cây gia phả' })).toBeVisible();
  });
});
