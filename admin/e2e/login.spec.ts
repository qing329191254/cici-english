import { expect, expectToast, loginAsAdmin, test } from './helpers'

test('未登录访问业务页会回到登录页', async ({ page }) => {
  await page.goto('/users')
  await expect(page).toHaveURL(/\/login/)
  await expect(page.getByText('运营后台')).toBeVisible()
})

test('空表单不能登录', async ({ page }) => {
  await page.goto('/login')
  await page.getByRole('button', { name: '登录' }).click()
  await expect(page.getByText('请输入账号和密码').first()).toBeVisible()
  await expect(page).toHaveURL(/\/login/)
})

test('错误密码不能进入后台', async ({ page }) => {
  await page.goto('/login')
  await page.getByPlaceholder('管理员账号').fill('admin')
  await page.getByPlaceholder('密码').fill('wrong-pass')
  await page.getByRole('button', { name: '登录' }).click()
  await expectToast(page, '手机号或密码错误')
  await expect(page.getByText('运营后台')).toBeVisible()
  await expect(page).toHaveURL(/\/login/)
})

test('学生账号不能登录运营后台', async ({ page }) => {
  await page.goto('/login')
  await page.getByPlaceholder('管理员账号').fill('1001')
  await page.getByPlaceholder('密码').fill('123456')
  await page.getByRole('button', { name: '登录' }).click()
  await expect(page.getByText('仅管理员可登录运营后台')).toBeVisible()
  await expect(page).toHaveURL(/\/login/)
})

test('老师账号不能登录运营后台', async ({ page }) => {
  await page.goto('/login')
  await page.getByPlaceholder('管理员账号').fill('2001')
  await page.getByPlaceholder('密码').fill('123456')
  await page.getByRole('button', { name: '登录' }).click()
  await expect(page.getByText('仅管理员可登录运营后台')).toBeVisible()
  await expect(page).toHaveURL(/\/login/)
})

test('管理员登录后进入概览', async ({ page }) => {
  await loginAsAdmin(page)
  await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
  await expect(page.getByText('账号', { exact: true })).toBeVisible()
  await expect(page.getByText('教材册数')).toBeVisible()
  await expect(page.getByText('词条数')).toBeVisible()
  await expect(page.getByText('学生', { exact: true })).toBeVisible()
  await expect(page.getByText('老师', { exact: true })).toBeVisible()
  await expect(page.getByText('礼品数')).toBeVisible()
  await expect(page.getByText('单元数')).toBeVisible()
  await expect(page.getByText('启用中')).toBeVisible()
})

test('已登录再打开登录页会回到后台', async ({ page }) => {
  await loginAsAdmin(page)
  await page.goto('/login')
  await expect(page).not.toHaveURL(/\/login/)
  await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
})
