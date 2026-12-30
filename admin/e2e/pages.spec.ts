import type { Page } from '@playwright/test'

import {
  cancelMessageBox,
  closeDialog,
  confirmMessageBox,
  expect,
  expectTableRow,
  expectToast,
  loginAsAdmin,
  openMenu,
  openReleaseMenu,
  openSelect,
  test,
  uniqueLabel,
} from './helpers'

test.beforeEach(async ({ page }) => {
  await loginAsAdmin(page)
})

test('侧栏各业务页都能打开且无空白崩溃', async ({ page }) => {
  const pages: Array<{ menu: string; heading: string | RegExp; proof: string }> = [
    { menu: '概览', heading: '概览', proof: '教材册数' },
    { menu: '教材词库', heading: '教材', proof: '鲁科版七上' },
    { menu: '作业设置', heading: '作业设置', proof: '跟读过关分' },
    { menu: '账号管理', heading: '账号管理', proof: '1001' },
    { menu: '积分商城', heading: /礼品上架/, proof: '上架礼品' },
    { menu: '意见反馈', heading: '意见反馈', proof: '内容' },
    { menu: 'AI 对话', heading: 'AI 对话', proof: '兴趣爱好' },
    { menu: '游戏', heading: '游戏', proof: 'Matchy 对对碰' },
    { menu: '协议管理', heading: '协议管理', proof: '保存并发布' },
  ]

  for (const item of pages) {
    await openMenu(page, item.menu)
    await expect(page.getByText(item.heading).first()).toBeVisible()
    await expect(page.getByText(item.proof).first()).toBeVisible()
  }

  await openReleaseMenu(page, '安卓更新')
  await expect(page.getByText('Android（APK）')).toBeVisible()

  await openReleaseMenu(page, 'iOS 更新')
  await expect(page.getByText('iOS（TestFlight）')).toBeVisible()
})

test('概览指标可跳到账号和教材', async ({ page }) => {
  await expect(page.getByText('用户', { exact: true })).toBeVisible()
  await expect(page.getByText('教材', { exact: true })).toBeVisible()
  await page.getByRole('button', { name: /用户/ }).click()
  await expect(page.getByText('账号管理')).toBeVisible()
  await openMenu(page, '概览')
  await page.getByRole('button', { name: /教材/ }).click()
  await expect(page.getByText('新建')).toBeVisible()
})

test('账号管理能看到种子学生和老师', async ({ page }) => {
  await openMenu(page, '账号管理')
  await expect(page.getByRole('button', { name: '添加用户' })).toBeVisible()
  await expect(page.getByText('1001')).toBeVisible()
  await expect(page.getByText('2001')).toBeVisible()
  await expect(page.getByText('测试学生').first()).toBeVisible()
  await expect(page.getByText('测试老师').first()).toBeVisible()
  await expect(page.getByText('七年级1班')).toBeVisible()
})

test('账号管理可搜索并按角色、状态筛选', async ({ page }) => {
  await openMenu(page, '账号管理')
  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill('1001')
  await expect(page.getByText('1001')).toBeVisible()
  await expect(page.getByText('2001')).toHaveCount(0)

  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill('七年级')
  await expect(page.getByText('1001')).toBeVisible()
  await expect(page.getByText('2001')).toHaveCount(0)

  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill('没有这个人xyz')
  await expect(page.getByText('1001')).toHaveCount(0)
  await expect(page.getByText('2001')).toHaveCount(0)

  await page.goto('/users')
  await openSelect(page, '角色')
  await page.getByRole('option', { name: '老师' }).click()
  await expect(page.getByText('2001')).toBeVisible()
  await expect(page.getByText('1001')).toHaveCount(0)

  await page.goto('/users')
  await openSelect(page, '角色')
  await page.getByRole('option', { name: '学生' }).click()
  await expect(page.getByText('1001')).toBeVisible()
  await expect(page.getByText('2001')).toHaveCount(0)

  await page.goto('/users')
  await openSelect(page, '状态')
  await page.getByRole('option', { name: '启用' }).click()
  await expect(page.getByText('1001')).toBeVisible()
  await expect(page.getByText('2001')).toBeVisible()

  await page.goto('/users')
  await openSelect(page, '状态')
  await page.getByRole('option', { name: '禁用' }).click()
  await expect(page.getByText('1001')).toHaveCount(0)
  await expect(page.getByText('2001')).toHaveCount(0)
})

test('账号管理可打开添加、编辑、调分、重置密码和积分明细弹层', async ({ page }) => {
  await openMenu(page, '账号管理')
  await page.getByRole('button', { name: '添加用户' }).click()
  await expect(page.getByRole('dialog').getByText('添加用户')).toBeVisible()
  await closeDialog(page)

  const studentRow = page.locator('.el-table__row', { hasText: '1001' })
  await studentRow.getByRole('button', { name: '编辑' }).click()
  await expect(page.getByRole('dialog').getByText('编辑用户')).toBeVisible()
  await expect(page.getByPlaceholder('显示名称')).toHaveValue('测试学生')
  await closeDialog(page)

  await studentRow.getByRole('button', { name: '调整积分' }).click()
  await expect(page.getByRole('dialog').getByText('调整积分')).toBeVisible()
  await expect(page.getByPlaceholder('如：课堂奖励 / 补发 / 纠错扣减')).toBeVisible()
  await closeDialog(page)

  await studentRow.getByRole('button', { name: '重置密码' }).click()
  await expect(page.getByPlaceholder('至少 4 位')).toHaveValue(/^[a-z2-9]{8}$/)
  await page.getByRole('dialog').getByRole('button', { name: '取消' }).click()
  await expect(page.getByPlaceholder('至少 4 位')).toBeHidden()

  await studentRow.getByRole('button', { name: '积分明细' }).click()
  const drawer = page.locator('.el-drawer')
  await expect(drawer.getByText('积分明细 · 测试学生')).toBeVisible()
  await expect(drawer.getByText('当前积分')).toBeVisible()
  await expect(drawer.getByText('新用户奖励')).toBeVisible()
  await drawer.getByPlaceholder('搜索说明').fill('没有这条明细xyz')
  await drawer.getByRole('button', { name: '搜索' }).click()
  await expect(drawer.getByText('新用户奖励')).toHaveCount(0)
  await drawer.getByPlaceholder('搜索说明').fill('新用户')
  await drawer.getByRole('button', { name: '搜索' }).click()
  await expect(drawer.getByText('新用户奖励')).toBeVisible()
  await page.keyboard.press('Escape')
  await expect(drawer).toBeHidden()
})

test('账号管理可新增、禁用、启用再删除一次性账号', async ({ page, request }) => {
  const disposableUser = uniqueLabel('1990')
  await openMenu(page, '账号管理')
  await page.getByRole('button', { name: '添加用户' }).click()
  await page.getByPlaceholder('如 13800138000').fill(disposableUser)
  await page.getByPlaceholder('显示名称').fill('UI自动化学生')
  await page.getByPlaceholder('可选').fill('自动化班')
  const passwordInput = page.getByPlaceholder('发给用户的初始密码')
  await expect(passwordInput).toHaveValue(/^[a-z2-9]{8}$/)
  const initialPassword = await passwordInput.inputValue()
  await page.getByRole('button', { name: '保存' }).click()
  await expect(page.getByText(`${disposableUser} 的初始密码：${initialPassword}`)).toBeVisible()
  await confirmMessageBox(page)
  await expect(page.locator('.el-message-box')).toBeHidden()
  await expect(page.getByText(disposableUser)).toBeVisible()
  const firstLogin = await request.post('http://127.0.0.1:8000/api/v1/auth/login', {
    data: { username: disposableUser, password: initialPassword },
  })
  expect(firstLogin.ok()).toBeTruthy()

  const total = page.locator('.el-pagination__total')
  await expect(total).toBeVisible()
  const totalBefore = (await total.innerText()).trim()
  const duplicateName = uniqueLabel('重复手机号')
  await page.getByRole('button', { name: '添加用户' }).click()
  await page.getByPlaceholder('如 13800138000').fill(disposableUser)
  await page.getByPlaceholder('显示名称').fill(duplicateName)
  await page.getByRole('button', { name: '保存' }).click()
  await expectToast(page, '手机号已存在')
  await expect(page.locator('.el-message-box')).toHaveCount(0)
  await closeDialog(page)
  await expect(total).toHaveText(totalBefore)
  await expect(page.locator('.el-table__row', { hasText: disposableUser })).toHaveCount(1)

  await page.goto('/users')
  await expect(page.getByText(disposableUser)).toBeVisible()
  await expect(total).toHaveText(totalBefore)
  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill(duplicateName)
  await expect(page.locator('.el-table__row')).toHaveCount(0)

  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill(disposableUser)
  const row = page.locator('.el-table__row', { hasText: disposableUser })
  await row.getByRole('button', { name: '禁用' }).click()
  await expect(page.getByText(`确认禁用用户 ${disposableUser}？`)).toBeVisible()
  await confirmMessageBox(page)
  await expect(row.getByRole('button', { name: '启用' })).toBeVisible()

  await page.goto('/users')
  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill(disposableUser)
  const disabledRow = page.locator('.el-table__row', { hasText: disposableUser })
  await expect(disabledRow.getByRole('button', { name: '启用' })).toBeVisible()
  await disabledRow.getByRole('button', { name: '启用' }).click()
  await confirmMessageBox(page)
  await expect(disabledRow.getByRole('button', { name: '禁用' })).toBeVisible()

  await disabledRow.getByRole('button', { name: '调整积分' }).click()
  await page.locator('.el-dialog').getByRole('spinbutton').fill('1')
  await page.getByPlaceholder('如：课堂奖励 / 补发 / 纠错扣减').fill('UI自动化调分')
  await page.getByRole('button', { name: '确认调整' }).click()
  await expect(page.getByRole('dialog')).toHaveCount(0)

  await disabledRow.getByRole('button', { name: '积分明细' }).click()
  await expect(page.locator('.el-drawer').getByText('UI自动化调分').first()).toBeVisible()
  await page.keyboard.press('Escape')

  await disabledRow.getByRole('button', { name: '删除' }).click()
  await expect(page.getByText(`删除用户 ${disposableUser}？此操作不可恢复。`)).toBeVisible()
  await confirmMessageBox(page)
  await expect(page.getByText(disposableUser)).toHaveCount(0)
})

test('教材词库展示种子教材并可打开新建和导入', async ({ page }) => {
  await openMenu(page, '教材词库')
  await expect(page.locator('.tree-label', { hasText: '鲁科版七上' })).toBeVisible()
  await expect(page.locator('.tree-label', { hasText: '新概念英语 1' })).toBeVisible()
  await expect(page.locator('.tree-label', { hasText: '练习词表' })).toBeVisible()

  await page.getByRole('button', { name: '新建' }).click()
  await expect(page.getByRole('dialog').getByText('新建教材')).toBeVisible()
  await closeDialog(page)

  await page.locator('.tree-label', { hasText: '鲁科版七上' }).click()
  await expect(page.getByRole('button', { name: '加单元' })).toBeVisible()
  await expect(page.getByText('Unit 2')).toBeVisible()
  await expect(page.getByText('music', { exact: true })).toBeVisible()
  await page.getByPlaceholder('筛选英文 / 释义').fill('music')
  await expect(page.getByText('music', { exact: true })).toBeVisible()
  await page.getByPlaceholder('筛选英文 / 释义').fill('没有这个词xyz')
  await expect(page.getByText('该单元暂无词条')).toBeVisible()
  await page.getByPlaceholder('筛选英文 / 释义').fill('')

  await page.getByRole('button', { name: '添加词条' }).click()
  await expect(page.getByRole('dialog').getByText('添加词条')).toBeVisible()
  await closeDialog(page)

  const musicRow = page.locator('.el-table__row', { hasText: 'music' })
  await musicRow.getByRole('button', { name: '编辑' }).click()
  await expect(page.getByRole('dialog').getByText('编辑词条')).toBeVisible()
  await closeDialog(page)

  await page.getByRole('button', { name: '导入', exact: true }).click()
  await expect(page.getByRole('dialog').getByText('导入教材内容')).toBeVisible()
  await expect(page.getByText('单词表', { exact: true })).toBeVisible()
  await expect(page.getByText('闪卡 Excel', { exact: true })).toBeVisible()
  await closeDialog(page)

  await page.getByRole('button', { name: '编辑书册' }).click()
  await expect(page.getByRole('dialog').getByText('编辑教材')).toBeVisible()
  await closeDialog(page)

  await page.getByRole('button', { name: '加单元' }).click()
  await expect(page.getByText('添加单元')).toBeVisible()
  await cancelMessageBox(page)

  await page.getByRole('button', { name: '改名' }).click()
  await expect(page.getByText('重命名单元')).toBeVisible()
  await cancelMessageBox(page)
})

test('教材词库可在一次性教材上增删单元和词条', async ({ page }) => {
  const disposableBook = uniqueLabel('UI自动化教材')
  await openMenu(page, '教材词库')
  await page.getByRole('button', { name: '新建' }).click()
  await page.getByLabel('书名').fill(disposableBook)
  await page.getByPlaceholder('如 鲁科版 / 新概念').fill('测试')
  await page.getByRole('button', { name: '保存' }).click()
  await expect(page.locator('.tree-label', { hasText: disposableBook })).toBeVisible()
  await page.locator('.tree-label', { hasText: disposableBook }).click()

  await page.getByRole('button', { name: '加单元' }).click()
  const unitInput = page.locator('.el-message-box input')
  await expect(unitInput).toBeVisible()
  await unitInput.fill('UI Unit')
  await confirmMessageBox(page)
  await expect(page.getByText('UI Unit')).toBeVisible()
  const unitNode = page.locator('.tree-label', { hasText: 'UI Unit' })
  if (await unitNode.count()) {
    await unitNode.click()
  }

  await page.getByRole('button', { name: '添加词条' }).click()
  await page.getByRole('textbox', { name: '* 英文' }).fill('uiauto')
  await page.getByRole('textbox', { name: '* 释义' }).fill('自动化')
  await page.getByRole('button', { name: '保存' }).click()
  await expect(page.getByText('uiauto')).toBeVisible()

  const entryRow = page.locator('.el-table__row', { hasText: 'uiauto' })
  await entryRow.getByRole('button', { name: '编辑' }).click()
  await page.getByRole('textbox', { name: '* 释义' }).fill('自动化已改')
  await page.getByRole('button', { name: '保存' }).click()
  await expect(page.getByText('自动化已改')).toBeVisible()

  await entryRow.getByRole('button', { name: '删除' }).click()
  await expect(page.getByText('删除词条「uiauto」？')).toBeVisible()
  await confirmMessageBox(page)
  await expect(page.getByText('uiauto')).toHaveCount(0)

  await page.getByRole('button', { name: '删单元' }).click()
  await expect(page.getByText('删除单元「UI Unit」？')).toBeVisible()
  await confirmMessageBox(page)
  await expect(page.getByText('UI Unit')).toHaveCount(0)

  await page.getByRole('button', { name: '删除书册' }).click()
  await expect(page.getByText(`删除教材「${disposableBook}」及全部词条？`)).toBeVisible()
  await confirmMessageBox(page)
  await expect(page.locator('.tree-label', { hasText: disposableBook })).toHaveCount(0)
})

test('积分商城可搜索种子礼品并切换兑换页签', async ({ page }) => {
  await openMenu(page, '积分商城')
  await expect(page.getByRole('button', { name: '上架礼品' })).toBeVisible()
  await expect(page.getByText('文具套装')).toBeVisible()
  await page.getByPlaceholder('搜索礼品').fill('文具')
  await expect(page.getByText('文具套装')).toBeVisible()
  await page.getByPlaceholder('搜索礼品').fill('没有这个礼品xyz')
  await expect(page.getByText('文具套装')).toHaveCount(0)
  await page.getByPlaceholder('搜索礼品').fill('')

  const giftRow = page.locator('.el-table__row', { hasText: '文具套装' })
  await giftRow.getByRole('button', { name: '下架' }).click()
  await expect(giftRow.getByText('下架')).toBeVisible()
  await giftRow.getByRole('button', { name: '上架' }).click()
  await expect(giftRow.getByText('上架')).toBeVisible()

  await page.getByRole('tab', { name: /兑换发放/ }).click()
  await expect(page.getByPlaceholder('礼品 / 账号 / 昵称')).toBeVisible()
  await expect(page.getByRole('button', { name: '刷新订单' })).toBeVisible()
  await page.getByPlaceholder('礼品 / 账号 / 昵称').fill('没有订单xyz')
  const orderPanel = page.getByRole('tabpanel', { name: /兑换发放/ })
  await expect(orderPanel.locator('.el-table__row')).toHaveCount(0)
  await expect(orderPanel.locator('.el-table__empty-text')).toHaveText('暂无数据')
  await openSelect(page, '状态')
  await page.getByRole('option', { name: '待发放' }).click()
  await page.getByRole('button', { name: '刷新订单' }).click()
})

test('积分商城可打开编辑礼品弹窗并取消', async ({ page }) => {
  await openMenu(page, '积分商城')
  const row = page.locator('.el-table__row', { hasText: '文具套装' })
  await row.getByRole('button', { name: '编辑' }).click()
  await expect(page.getByRole('dialog').getByText('编辑礼品')).toBeVisible()
  await closeDialog(page)
})

test('积分商城可上架再删除一次性礼品', async ({ page }) => {
  const disposableGift = uniqueLabel('UI自动化礼品')
  await openMenu(page, '积分商城')
  await page.getByRole('button', { name: '上架礼品' }).click()
  await page.getByLabel('名称').fill(disposableGift)
  await page.getByRole('button', { name: '保存' }).click()
  await expect(page.getByText(disposableGift)).toBeVisible()

  const row = page.locator('.el-table__row', { hasText: disposableGift })
  await row.getByRole('button', { name: '编辑' }).click()
  await page.getByLabel('名称').fill(`${disposableGift}-改`)
  await page.getByRole('button', { name: '保存' }).click()
  await expect(page.getByText(`${disposableGift}-改`)).toBeVisible()

  const edited = page.locator('.el-table__row', { hasText: `${disposableGift}-改` })
  await edited.getByRole('button', { name: '删除' }).click()
  await expect(page.getByText(`删除礼品「${disposableGift}-改」？`)).toBeVisible()
  await confirmMessageBox(page)
  await expect(page.getByText(`${disposableGift}-改`)).toHaveCount(0)
})

test('意见反馈列表能显示刚提交的原文', async ({ page, request }) => {
  const content = uniqueLabel('UI自动化反馈')
  const login = await request.post('http://127.0.0.1:8000/api/v1/auth/login', {
    data: { username: '1001', password: '123456' },
  })
  expect(login.ok()).toBeTruthy()
  const token = (await login.json()).access_token as string
  const created = await request.post('http://127.0.0.1:8000/api/v1/feedback', {
    headers: { Authorization: `Bearer ${token}` },
    data: { content },
  })
  expect(created.status()).toBe(201)

  await openMenu(page, '意见反馈')
  await expect(page.getByRole('main').getByText('意见反馈')).toBeVisible()
  const row = page.locator('.el-table__row', { hasText: content })
  await expect(row).toBeVisible()
  await expect(row.getByText('测试学生 (1001)')).toBeVisible()
  await expect(page.getByText('暂无反馈')).toHaveCount(0)
})

test('AI 对话添加和编辑后列表能看到结果', async ({ page }) => {
  await openMenu(page, 'AI 对话')
  await expect(page.getByRole('tab', { name: '话题分类' })).toBeVisible()
  await expect(page.getByText('兴趣爱好').first()).toBeVisible()

  const category = uniqueLabel('UI分类')
  const categoryEdited = `${category}-改`
  await page.getByRole('button', { name: '添加分类' }).click()
  await expect(page.getByRole('dialog').getByText('添加分类')).toBeVisible()
  await closeDialog(page)
  await page.getByRole('button', { name: '添加分类' }).click()
  await page.getByRole('dialog').getByLabel('名称').fill(category)
  await page.getByRole('dialog').getByRole('button', { name: '保存' }).click()
  await expectToast(page, '已保存')
  let row = await expectTableRow(page, category)
  await row.getByRole('button', { name: '编辑' }).click()
  await page.getByRole('dialog').getByLabel('名称').fill(categoryEdited)
  await page.getByRole('dialog').getByRole('button', { name: '保存' }).click()
  await expectToast(page, '已保存')
  row = await expectTableRow(page, categoryEdited)
  await expect(page.getByText(category, { exact: true })).toHaveCount(0)
  await row.getByRole('button', { name: '删除' }).click()
  await expect(page.getByText(`删除分类「${categoryEdited}」？`)).toBeVisible()
  await confirmMessageBox(page)
  await expectToast(page, '已删除')
  await expect(page.getByText(categoryEdited)).toHaveCount(0)

  await page.getByRole('tab', { name: '话题', exact: true }).click()
  await expect(page.getByText('业余爱好').first()).toBeVisible()
  const topic = uniqueLabel('UI话题')
  const topicEdited = `${topic}-改`
  await page.getByRole('button', { name: '添加话题' }).click()
  await page.getByPlaceholder('如：业余爱好').fill(topic)
  await page.getByRole('dialog').getByRole('button', { name: '保存' }).click()
  await expectToast(page, '已保存')
  row = await expectTableRow(page, topic)
  await row.getByRole('button', { name: '编辑' }).click()
  await page.getByPlaceholder('如：业余爱好').fill(topicEdited)
  await page.getByRole('dialog').getByRole('button', { name: '保存' }).click()
  await expectToast(page, '已保存')
  row = await expectTableRow(page, topicEdited)
  await row.getByRole('button', { name: '删除' }).click()
  await expect(page.getByText(`删除话题「${topicEdited}」？`)).toBeVisible()
  await confirmMessageBox(page)
  await expectToast(page, '已删除')
  await expect(page.getByText(topicEdited)).toHaveCount(0)

  await page.getByRole('tab', { name: '场景' }).click()
  await expect(page.getByText('打招呼').first()).toBeVisible()
  const scene = uniqueLabel('UI场景')
  const sceneEdited = `${scene}-改`
  await page.getByRole('button', { name: '添加场景' }).click()
  await page.getByPlaceholder('如：打招呼').fill(scene)
  await page.getByRole('dialog').getByRole('button', { name: '保存' }).click()
  await expectToast(page, '已保存')
  row = await expectTableRow(page, scene)
  await row.getByRole('button', { name: '编辑' }).click()
  await page.getByPlaceholder('如：打招呼').fill(sceneEdited)
  await page.getByRole('dialog').getByRole('button', { name: '保存' }).click()
  await expectToast(page, '已保存')
  row = await expectTableRow(page, sceneEdited)
  await row.getByRole('button', { name: '删除' }).click()
  await expect(page.getByText(`删除场景「${sceneEdited}」？`)).toBeVisible()
  await confirmMessageBox(page)
  await expectToast(page, '已删除')
  await expect(page.getByText(sceneEdited)).toHaveCount(0)
})

test('游戏改名后列表回读，上下架确认后状态改变', async ({ page }) => {
  await openMenu(page, '游戏')
  await expect(page.getByText('Matchy 对对碰')).toBeVisible()
  await expect(page.getByText('星词突击')).toBeVisible()
  const row = page.locator('.el-table__row', { hasText: 'Matchy 对对碰' })
  await row.getByRole('button', { name: '编辑' }).click()
  const dialog = page.getByRole('dialog')
  await expect(dialog.getByText('编辑游戏')).toBeVisible()
  const name = dialog.getByLabel('游戏名')
  await expect(name).toHaveValue('Matchy 对对碰')
  await closeDialog(page)

  await row.getByRole('button', { name: '编辑' }).click()
  const renamed = 'Matchy 对对碰-回读'
  await page.getByRole('dialog').getByLabel('游戏名').fill(renamed)
  await page.getByRole('dialog').getByRole('button', { name: '保存' }).click()
  await expectToast(page, '已保存')
  const renamedRow = page.locator('.el-table__row', { hasText: renamed })
  await expect(renamedRow).toBeVisible()
  await renamedRow.getByRole('button', { name: '编辑' }).click()
  await page.getByRole('dialog').getByLabel('游戏名').fill('Matchy 对对碰')
  await page.getByRole('dialog').getByRole('button', { name: '保存' }).click()
  await expectToast(page, '已保存')
  await expect(page.locator('.el-table__row', { hasText: 'Matchy 对对碰' })).toBeVisible()
  await expect(page.getByText(renamed)).toHaveCount(0)

  const matchy = page.locator('.el-table__row', { hasText: 'Matchy 对对碰' })
  try {
    await matchy.getByRole('button', { name: '下架' }).click()
    await expect(page.getByText('确定下架「Matchy 对对碰」？下架后 App 列表将隐藏。')).toBeVisible()
    await confirmMessageBox(page)
    await expectToast(page, '已下架')
    await expect(matchy.locator('.el-tag')).toHaveText('下架')
    await expect(matchy.getByRole('button', { name: '上架' })).toBeVisible()

    await matchy.getByRole('button', { name: '上架' }).click()
    await expect(page.getByText('确定上架「Matchy 对对碰」？')).toBeVisible()
    await confirmMessageBox(page)
    await expectToast(page, '已上架')
    await expect(matchy.locator('.el-tag')).toHaveText('上架')
    await expect(matchy.getByRole('button', { name: '下架' })).toBeVisible()
  } finally {
    const restore = page.locator('.el-table__row', { hasText: 'Matchy 对对碰' })
    const publish = restore.getByRole('button', { name: '上架' })
    if (await publish.isVisible().catch(() => false)) {
      await publish.click()
      await confirmMessageBox(page)
    }
  }
})

test('协议管理可切换用户协议和隐私政策并看到正文', async ({ page }) => {
  await openMenu(page, '协议管理')
  const title = page.getByLabel('标题')
  const updatedAt = page.getByLabel('更新日期')
  const body = page.getByLabel('正文')
  const reload = page.getByRole('button', { name: '重新加载' })
  const save = page.getByRole('button', { name: '保存并发布' })
  const userTab = page.getByRole('tab', { name: '用户协议' })
  const waitForUserAgreement = async () => {
    await expect(userTab).toHaveAttribute('aria-selected', 'true')
    await expect(page.getByText('/legal/user-agreement.html')).toBeVisible()
    await expect(reload).toBeEnabled()
    for (const field of [title, updatedAt, body]) {
      await expect(field).toHaveValue(/\S/)
    }
  }
  await expect(title).toBeVisible()
  await expect(body).toBeVisible()
  await waitForUserAgreement()
  const originalTitle = await title.inputValue()
  const originalDate = await updatedAt.inputValue()
  const originalBody = await body.inputValue()
  const assertOriginalsPresent = () => {
    for (const value of [originalTitle, originalDate, originalBody]) {
      expect(value.trim().length).toBeGreaterThan(0)
    }
  }
  assertOriginalsPresent()
  const marker = `回读标记${Date.now().toString().slice(-6)}`
  try {
    await body.fill(`${originalBody}\n${marker}`)
    await page.getByRole('button', { name: '保存并发布' }).click()
    await expectToast(page, '已保存并发布到公开页')
    await openMenu(page, '概览')
    await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
    await openMenu(page, '协议管理')
    await expect(body).toHaveValue(new RegExp(marker))
    await expect(title).toHaveValue(originalTitle)
  } finally {
    assertOriginalsPresent()
    await openMenu(page, '协议管理')
    await expect(userTab).toBeVisible()
    if ((await userTab.getAttribute('aria-selected')) !== 'true') {
      await expect(reload).toBeEnabled()
      await userTab.click()
    }
    await waitForUserAgreement()
    await title.fill(originalTitle)
    await updatedAt.fill(originalDate)
    await body.fill(originalBody)
    await expect(title).toHaveValue(originalTitle)
    await expect(updatedAt).toHaveValue(originalDate)
    await expect(body).toHaveValue(originalBody)
    const restored = page.waitForResponse(
      (resp) => resp.url().endsWith('/admin/legal/user-agreement') && resp.request().method() === 'PUT',
    )
    await save.click()
    const resp = await restored
    expect(resp.ok()).toBeTruthy()
    expect(await resp.json()).toMatchObject({
      title: originalTitle.trim(),
      updated_at: originalDate.trim(),
      body: originalBody.replace(/\r\n/g, '\n').trim(),
    })
    await expectToast(page, '已保存并发布到公开页')
  }

  await page.getByRole('tab', { name: '隐私政策' }).click()
  await expect(page.getByLabel('正文')).not.toHaveValue('')
  await expect(page.getByRole('button', { name: '保存并发布' })).toBeVisible()
})

test('重置密码确认后学生能用新密码登录', async ({ page, request }) => {
  const username = `1991${Date.now().toString().slice(-7)}`
  await openMenu(page, '账号管理')
  await page.getByRole('button', { name: '添加用户' }).click()
  await page.getByPlaceholder('如 13800138000').fill(username)
  await page.getByPlaceholder('显示名称').fill('重置密码学生')
  await page.getByPlaceholder('发给用户的初始密码').fill('654321')
  await page.getByRole('button', { name: '保存' }).click()
  await confirmMessageBox(page)
  await expect(page.locator('.el-message-box')).toBeHidden()
  await expect(page.getByText(username)).toBeVisible()

  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill(username)
  const row = page.locator('.el-table__row', { hasText: username })
  try {
    await row.getByRole('button', { name: '重置密码' }).click()
    const input = page.getByPlaceholder('至少 4 位')
    await expect(input).toHaveValue(/^[a-z2-9]{8}$/)
    const nextPassword = await input.inputValue()
    await page.getByRole('button', { name: '确认重置' }).click()
    await expect(page.getByText(`${username} 的新密码：${nextPassword}`)).toBeVisible()
    await confirmMessageBox(page)

    const oldLogin = await request.post('http://127.0.0.1:8000/api/v1/auth/login', {
      data: { username, password: '654321' },
    })
    expect(oldLogin.status()).toBe(401)
    const nextLogin = await request.post('http://127.0.0.1:8000/api/v1/auth/login', {
      data: { username, password: nextPassword },
    })
    expect(nextLogin.ok()).toBeTruthy()
  } finally {
    await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill(username)
    const leftover = page.locator('.el-table__row', { hasText: username })
    if (await leftover.getByRole('button', { name: '删除' }).isVisible().catch(() => false)) {
      await leftover.getByRole('button', { name: '删除' }).click()
      await confirmMessageBox(page)
      await expect(page.getByText(username)).toHaveCount(0)
    }
  }
})

test('安卓和 iOS 更新保存后重新进入仍是刚提交的内容', async ({ page }) => {
  await saveReleaseAndReread(page, 'android')
  await saveReleaseAndReread(page, 'ios')
})

async function saveReleaseAndReread(page: Page, platform: 'android' | 'ios') {
  const menu = platform === 'android' ? '安卓更新' : 'iOS 更新'
  await openReleaseMenu(page, menu)

  const title = page.getByLabel('弹窗标题')
  const notes = page.getByLabel('更新说明（给用户看）')
  await expect(title).toBeVisible()

  const originalTitle = await title.inputValue()
  const originalNotes = await notes.inputValue()
  const stamp = Date.now().toString().slice(-6)
  const nextTitle = `回读标题${stamp}`
  const nextNotes = `回读说明${stamp}`

  if (platform === 'android') {
    const version = page.getByLabel('现在要推的版本号')
    await expect(version).toBeVisible()
    const originalVersion = await version.inputValue()
    const nextVersion = `8.8.${stamp.slice(-3)}`
    try {
      await version.fill(nextVersion)
      await title.fill(nextTitle)
      await notes.fill(nextNotes)
      await page.getByRole('button', { name: '保存' }).click()
      await expectToast(page, '已保存')
      await expect(version).toHaveValue(nextVersion)
      await expect(page.getByText('上次保存')).toBeVisible()

      await openMenu(page, '概览')
      await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
      await openReleaseMenu(page, menu)
      await expect(version).toHaveValue(nextVersion)
      await expect(title).toHaveValue(nextTitle)
      await expect(notes).toHaveValue(nextNotes)
    } finally {
      await openReleaseMenu(page, menu)
      await version.fill(originalVersion)
      await title.fill(originalTitle)
      await notes.fill(originalNotes)
      await page.getByRole('button', { name: '保存' }).click()
      await expectToast(page, '已保存')
    }
    return
  }

  // iOS：构建号已改为 App Store Connect 同步的只读展示，不再有「现在要推的构建号」输入框。
  // 这里只回读 iOS 表单仍可编辑的字段：弹窗标题/说明，以及 ASC 未配置时显示的备用下载链接。
  const fallbackUrl = page.getByPlaceholder('https://testflight.apple.com/join/xxxx')
  const hasFallback = await fallbackUrl.isVisible().catch(() => false)
  const originalFallback = hasFallback ? await fallbackUrl.inputValue() : ''
  const nextFallback = hasFallback ? `https://testflight.apple.com/join/${stamp}` : ''

  try {
    await title.fill(nextTitle)
    await notes.fill(nextNotes)
    if (hasFallback) await fallbackUrl.fill(nextFallback)
    await page.getByRole('button', { name: '保存' }).click()
    await expectToast(page, '已保存')
    await expect(title).toHaveValue(nextTitle)
    await expect(page.getByText('上次保存')).toBeVisible()

    await openMenu(page, '概览')
    await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
    await openReleaseMenu(page, menu)
    await expect(title).toHaveValue(nextTitle)
    await expect(notes).toHaveValue(nextNotes)
    if (hasFallback) await expect(fallbackUrl).toHaveValue(nextFallback)
  } finally {
    await openReleaseMenu(page, menu)
    await title.fill(originalTitle)
    await notes.fill(originalNotes)
    if (hasFallback) await fallbackUrl.fill(originalFallback)
    await page.getByRole('button', { name: '保存' }).click()
    await expectToast(page, '已保存')
  }
}

test('退出登录可取消，确认后回到登录页', async ({ page }) => {
  await page.getByRole('button', { name: '退出登录' }).click()
  await expect(page.getByText('确定退出登录吗？')).toBeVisible()
  await cancelMessageBox(page)
  await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()

  await page.getByRole('button', { name: '退出登录' }).click()
  await page.locator('.el-message-box').getByRole('button', { name: '退出' }).click()
  await expect(page).toHaveURL(/\/login/)
  await expect(page.getByText('运营后台')).toBeVisible()
})
