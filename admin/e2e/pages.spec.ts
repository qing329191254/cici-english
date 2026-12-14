import {
  cancelMessageBox,
  closeDialog,
  confirmMessageBox,
  expect,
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
  const pages: Array<{ menu: string; heading: string | RegExp }> = [
    { menu: '概览', heading: '概览' },
    { menu: '教材词库', heading: '教材' },
    { menu: '账号管理', heading: '账号管理' },
    { menu: '积分商城', heading: /礼品上架/ },
    { menu: '意见反馈', heading: '意见反馈' },
    { menu: 'AI 对话', heading: 'AI 对话' },
    { menu: '游戏', heading: '游戏' },
    { menu: '协议管理', heading: '协议管理' },
  ]

  for (const item of pages) {
    await openMenu(page, item.menu)
    await expect(page.getByText(item.heading).first()).toBeVisible()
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
  await expect(page.getByText('将 1001 的密码重置为 123456？')).toBeVisible()
  await cancelMessageBox(page)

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

test('账号管理可新增、禁用、启用再删除一次性账号', async ({ page }) => {
  const disposableUser = uniqueLabel('1990')
  await openMenu(page, '账号管理')
  await page.getByRole('button', { name: '添加用户' }).click()
  await page.getByPlaceholder('如 13800138000').fill(disposableUser)
  await page.getByPlaceholder('显示名称').fill('UI自动化学生')
  await page.getByPlaceholder('可选').fill('自动化班')
  await page.getByPlaceholder('发给用户的初始密码').fill('123456')
  await page.getByRole('button', { name: '保存' }).click()
  await expect(page.getByText(disposableUser)).toBeVisible()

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

test('意见反馈能看到学生刚提交的内容', async ({ page, request }) => {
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

test('AI 对话可切换分类、话题、场景并打开添加和编辑弹窗', async ({ page }) => {
  await openMenu(page, 'AI 对话')
  await expect(page.getByRole('tab', { name: '话题分类' })).toBeVisible()
  await expect(page.getByText('兴趣爱好').first()).toBeVisible()
  await page.getByRole('button', { name: '添加分类' }).click()
  await expect(page.getByRole('dialog').getByText('添加分类')).toBeVisible()
  await closeDialog(page)
  await page.getByRole('button', { name: '编辑' }).first().click()
  await expect(page.getByRole('dialog').getByText('编辑分类')).toBeVisible()
  await closeDialog(page)

  await page.getByRole('tab', { name: '话题', exact: true }).click()
  await expect(page.getByText('业余爱好').first()).toBeVisible()
  await page.getByRole('tabpanel', { name: '话题' }).getByText('按分类筛选').click()
  await page.getByRole('option', { name: '兴趣爱好' }).click()
  await expect(page.getByText('业余爱好').first()).toBeVisible()
  await page.getByRole('button', { name: '添加话题' }).click()
  await expect(page.getByPlaceholder('如：业余爱好')).toBeVisible()
  await closeDialog(page)
  await page.getByRole('button', { name: '编辑' }).first().click()
  await expect(page.getByRole('dialog').getByText('编辑话题')).toBeVisible()
  await closeDialog(page)

  await page.getByRole('tab', { name: '场景' }).click()
  await expect(page.getByText('打招呼').first()).toBeVisible()
  await page.getByRole('button', { name: '添加场景' }).click()
  await expect(page.getByPlaceholder('如：打招呼')).toBeVisible()
  await closeDialog(page)
  await page.getByRole('button', { name: '编辑' }).first().click()
  await expect(page.getByRole('dialog').getByText('编辑场景')).toBeVisible()
  await closeDialog(page)
})

test('游戏页能看到种子玩法并打开编辑、上下架确认', async ({ page }) => {
  await openMenu(page, '游戏')
  await expect(page.getByText('Matchy 对对碰')).toBeVisible()
  await expect(page.getByText('星词突击')).toBeVisible()
  await expect(page.getByText('当前仅支持配置已有玩法')).toBeVisible()
  await page.getByRole('button', { name: '编辑' }).first().click()
  await expect(page.getByRole('dialog').getByText('编辑游戏')).toBeVisible()
  await expect(page.getByLabel('游戏名')).toBeVisible()
  await closeDialog(page)

  const published = page.getByRole('button', { name: '下架' }).first()
  if (await published.isVisible().catch(() => false)) {
    await published.click()
    await expect(page.getByText(/确定下架/)).toBeVisible()
    await cancelMessageBox(page)
  } else {
    await page.getByRole('button', { name: '上架' }).first().click()
    await expect(page.getByText(/确定上架/)).toBeVisible()
    await cancelMessageBox(page)
  }
})

test('协议管理可切换用户协议和隐私政策并看到正文', async ({ page }) => {
  await openMenu(page, '协议管理')
  await expect(page.getByLabel('标题')).toBeVisible()
  await expect(page.getByLabel('标题')).not.toHaveValue('')
  await expect(page.getByRole('button', { name: '保存并发布' })).toBeVisible()
  await expect(page.getByRole('button', { name: '重新加载' })).toBeVisible()
  await expect(page.getByText('打开公开页')).toBeVisible()
  await page.getByRole('tab', { name: '隐私政策' }).click()
  await expect(page.getByLabel('标题')).not.toHaveValue('')
  await page.getByRole('button', { name: '重新加载' }).click()
  await page.getByRole('tab', { name: '用户协议' }).click()
  await expect(page.getByRole('tab', { name: '用户协议' })).toBeVisible()
})

test('安卓和 iOS 更新页都有保存入口', async ({ page }) => {
  await openReleaseMenu(page, '安卓更新')
  await expect(page.getByText('现在要推的版本号')).toBeVisible()
  await expect(page.getByText('开启更新提醒')).toBeVisible()
  await expect(page.getByText('强制更新')).toBeVisible()
  await expect(page.getByRole('button', { name: '保存' })).toBeVisible()
  await expect(page.getByRole('button', { name: '选择并上传 APK' })).toBeVisible()

  await openReleaseMenu(page, 'iOS 更新')
  await expect(page.getByText('现在要推的构建号')).toBeVisible()
  await expect(page.getByPlaceholder('https://testflight.apple.com/join/xxxx')).toBeVisible()
  await expect(page.getByRole('button', { name: '保存' })).toBeVisible()
})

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
