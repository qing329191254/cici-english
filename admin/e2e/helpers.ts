import { expect, test as base, type Page } from '@playwright/test'

export { expect }

export const test = base.extend({
  page: async ({ page }, use) => {
    const remote: string[] = []
    page.on('request', (req) => {
      const url = req.url()
      if (!url.includes('/api/v1/')) return
      try {
        const host = new URL(url).hostname
        if (host !== '127.0.0.1' && host !== 'localhost') remote.push(url)
      } catch {
        remote.push(url)
      }
    })
    await use(page)
    expect(remote, 'UI e2e 只能打本地隔离 API，不能打生产').toEqual([])
  },
})

export const adminUser = process.env.UI_E2E_ADMIN_USER || 'admin'
export const adminPass = process.env.UI_E2E_ADMIN_PASS || 'test-only-pass'

export async function assertBrowserApiIsLocal(page: Page) {
  const urls = await page.evaluate(() =>
    performance
      .getEntriesByType('resource')
      .map((entry) => entry.name)
      .filter((name) => name.includes('/api/v1/')),
  )
  const remote = urls.filter((url) => {
    try {
      const host = new URL(url).hostname
      return host !== '127.0.0.1' && host !== 'localhost'
    } catch {
      return false
    }
  })
  if (remote.length) {
    throw new Error(
      `运营后台 e2e 打到了非本地 API：${remote[0]}。禁止复用指向生产的 Vite。`,
    )
  }
}

export async function loginAsAdmin(page: Page) {
  await page.goto('/login')
  await page.getByPlaceholder('管理员账号').fill(adminUser)
  await page.getByPlaceholder('密码').fill(adminPass)
  await page.getByRole('button', { name: '登录' }).click()
  await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
  await assertBrowserApiIsLocal(page)
}

export async function openMenu(page: Page, name: string) {
  await page.getByRole('menuitem', { name }).click()
}

export async function openReleaseMenu(page: Page, name: '安卓更新' | 'iOS 更新') {
  const item = page.getByRole('menuitem', { name })
  if (!(await item.isVisible().catch(() => false))) {
    await page.getByRole('menuitem', { name: 'App 更新' }).click()
  }
  await item.click()
}

export async function openSelect(page: Page, label: string) {
  await page.locator('.el-select').filter({ hasText: label }).first().click()
}

export async function confirmMessageBox(page: Page) {
  const box = page.locator('.el-message-box')
  await expect(box).toBeVisible()
  await box.getByRole('button', { name: '确定' }).click()
}

export async function cancelMessageBox(page: Page) {
  const box = page.locator('.el-message-box')
  await expect(box).toBeVisible()
  await box.getByRole('button', { name: '取消' }).click()
}

export async function closeDialog(page: Page) {
  const dialog = page.getByRole('dialog')
  await expect(dialog).toBeVisible()
  await dialog.getByRole('button', { name: '取消' }).click()
  await expect(dialog).toHaveCount(0)
}

export function uniqueLabel(prefix: string) {
  return `${prefix}-${Date.now().toString().slice(-6)}`
}

export async function expectToast(page: Page, text: string) {
  await expect(page.locator('.el-message').getByText(text).last()).toBeVisible()
}

export async function expectTableRow(page: Page, text: string) {
  await expect(page.getByRole('dialog')).toHaveCount(0)
  const row = () => page.locator('.el-table__row', { hasText: text }).first()
  const pager = page.locator('.el-pagination').filter({ visible: true }).last()
  for (let i = 0; i < 20; i++) {
    if (await row().isVisible().catch(() => false)) return row()
    const next = pager.getByRole('button', { name: '下一页' })
    if ((await next.count()) === 0 || (await next.isDisabled())) break
    const active = pager.locator('.is-active')
    const before = (await active.count()) ? await active.first().innerText() : ''
    await next.click()
    if (before) await expect(active.first()).not.toHaveText(before)
  }
  await expect(row()).toBeVisible()
  return row()
}
