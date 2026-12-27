import {
  confirmMessageBox,
  expect,
  expectToast,
  loginAsAdmin,
  openMenu,
  test,
  uniqueLabel,
} from './helpers'

async function apiLogin(request: { post: Function }, username: string, password: string) {
  const resp = await request.post('http://127.0.0.1:8000/api/v1/auth/login', {
    data: { username, password },
  })
  expect(resp.ok()).toBeTruthy()
  return (await resp.json()) as { access_token: string; user_id: number; points: number }
}

test('学生兑换后后台能看到待发放并标记已发放', async ({ page, request }) => {
  const giftTitle = uniqueLabel('闭环礼品')
  const admin = await apiLogin(request, 'admin', 'test-only-pass')
  const created = await request.post('http://127.0.0.1:8000/api/v1/admin/mall/gifts', {
    headers: { Authorization: `Bearer ${admin.access_token}` },
    data: { title: giftTitle, cost: 10, stock: 2, enabled: true },
  })
  expect(created.status()).toBe(201)
  const gift = await created.json()

  const student = await apiLogin(request, '1001', '123456')
  const funded = await request.post('http://127.0.0.1:8000/api/v1/admin/points/adjust', {
    headers: { Authorization: `Bearer ${admin.access_token}` },
    data: { user_id: student.user_id, delta: 10, title: '闭环兑换垫资' },
  })
  expect(funded.ok()).toBeTruthy()

  const redeem = await request.post('http://127.0.0.1:8000/api/v1/mall/redeem', {
    headers: { Authorization: `Bearer ${student.access_token}` },
    data: { gift_id: gift.id },
  })
  expect(redeem.status()).toBe(201)
  const order = await redeem.json()

  await loginAsAdmin(page)
  await openMenu(page, '积分商城')
  await page.getByRole('tab', { name: /兑换发放/ }).click()
  const ordersPane = page.locator('.el-tab-pane').filter({
    has: page.getByPlaceholder('礼品 / 账号 / 昵称'),
  })
  const row = ordersPane.locator('.el-table__row', { hasText: giftTitle })
  await expect(row).toBeVisible()
  await expect(row.getByText('待发放')).toBeVisible()
  await row.getByRole('button', { name: '标记已发放' }).click()
  await expect(page.getByText(`确认已向`)).toBeVisible()
  await page.locator('.el-message-box').getByRole('button', { name: '确定' }).click()
  await expect(page.getByText('已标记发放')).toBeVisible()
  await expect(row.getByText('已发放')).toBeVisible()
  await expect(row.getByRole('button', { name: '标记已发放' })).toHaveCount(0)

  const orders = await request.get('http://127.0.0.1:8000/api/v1/mall/orders', {
    headers: { Authorization: `Bearer ${student.access_token}` },
  })
  expect(orders.ok()).toBeTruthy()
  const body = await orders.json()
  const mine = (body.items as Array<{ id: number; status: string }>).find((item) => item.id === order.id)
  expect(mine?.status).toBe('verified')
})

test('删除学生后兑换订单仍在，标账号已删除并能标记已发放', async ({ page, request }) => {
  const api = 'http://127.0.0.1:8000/api/v1'
  const admin = await apiLogin(request, 'admin', 'test-only-pass')
  const adminAuth = { Authorization: `Bearer ${admin.access_token}` }
  const giftTitle = uniqueLabel('删号礼品')
  const nickname = uniqueLabel('删号学生')
  const username = `1995${Date.now().toString().slice(-7)}`

  const created = await request.post(`${api}/admin/users`, {
    headers: adminAuth,
    data: { username, password: '123456', role: 'student', nickname },
  })
  expect(created.status()).toBe(201)
  const studentId = (await created.json()).id as number
  const gift = await request.post(`${api}/admin/mall/gifts`, {
    headers: adminAuth,
    data: { title: giftTitle, cost: 10, stock: 2, enabled: true },
  })
  expect(gift.status()).toBe(201)
  const giftId = (await gift.json()).id as number
  const funded = await request.post(`${api}/admin/points/adjust`, {
    headers: adminAuth,
    data: { user_id: studentId, delta: 10, title: '删号兑换垫资' },
  })
  expect(funded.ok()).toBeTruthy()
  const student = await apiLogin(request, username, '123456')
  const redeem = await request.post(`${api}/mall/redeem`, {
    headers: { Authorization: `Bearer ${student.access_token}` },
    data: { gift_id: giftId },
  })
  expect(redeem.status()).toBe(201)
  const orderId = (await redeem.json()).id as number

  await loginAsAdmin(page)
  await openMenu(page, '积分商城')
  await page.getByRole('tab', { name: /兑换发放/ }).click()
  const ordersPane = page.locator('.el-tab-pane').filter({
    has: page.getByPlaceholder('礼品 / 账号 / 昵称'),
  })
  await ordersPane.getByPlaceholder('礼品 / 账号 / 昵称').fill(giftTitle)
  const row = ordersPane.locator('.el-table__row', { hasText: giftTitle })
  await expect(row).toBeVisible()
  await expect(row.getByText(nickname)).toBeVisible()
  await expect(row.getByText('账号已删除')).toHaveCount(0)

  await openMenu(page, '账号管理')
  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill(username)
  const userRow = page.locator('.el-table__row', { hasText: username })
  await userRow.getByRole('button', { name: '删除' }).click()
  await confirmMessageBox(page)
  await expect(page.locator('.el-table__row', { hasText: username })).toHaveCount(0)

  await openMenu(page, '积分商城')
  await page.getByRole('tab', { name: /兑换发放/ }).click()
  await ordersPane.getByPlaceholder('礼品 / 账号 / 昵称').fill(giftTitle)
  await expect(row).toBeVisible()
  await expect(row.getByText(nickname)).toBeVisible()
  await expect(row.getByText(username)).toBeVisible()
  await expect(row.getByText('账号已删除')).toBeVisible()
  await expect(row.getByText('待发放')).toBeVisible()
  await row.getByRole('button', { name: '标记已发放' }).click()
  await expect(page.getByText(`确认已向 ${nickname} 发放「${giftTitle}」？`)).toBeVisible()
  await confirmMessageBox(page)
  await expectToast(page, '已标记发放')
  await expect(row.getByText('已发放')).toBeVisible()
  await expect(row.getByRole('button', { name: '标记已发放' })).toHaveCount(0)
  await expect(row.getByText('账号已删除')).toBeVisible()

  const orders = await request.get(`${api}/admin/mall/orders`, { headers: adminAuth })
  expect(orders.ok()).toBeTruthy()
  const order = ((await orders.json()) as Array<Record<string, unknown>>).find(
    (item) => item.id === orderId,
  )
  expect(order).toMatchObject({
    status: 'verified',
    user_id: null,
    user_deleted: true,
    username,
    nickname,
  })
})

test('后台导入教材后学生接口能读到，坏文件不会新建教材', async ({ page, request }) => {
  const bookTitle = uniqueLabel('闭环导入教材')
  await loginAsAdmin(page)
  await openMenu(page, '教材词库')
  await page.getByRole('button', { name: '导入', exact: true }).click()
  await expect(page.getByRole('dialog').getByText('导入教材内容')).toBeVisible()
  await page.getByRole('dialog').locator('.el-radio', { hasText: 'CSV' }).click()
  await page.getByRole('dialog').locator('.el-radio', { hasText: '新建教材（推荐，默认用文件名）' }).click()
  await page.getByPlaceholder('默认使用原文件名').fill(bookTitle)
  await page.locator('textarea').fill('en,zh\nclosedloopapple,闭环苹果\nclosedloopbook,闭环书')
  await page.getByRole('button', { name: '预览' }).click()
  await expect(page.getByText('预览：2 条')).toBeVisible()
  await page.getByRole('button', { name: '确认导入' }).click()
  await expect(page.getByText(`已导入到「${bookTitle}」`)).toBeVisible()
  await expect(page.locator('.tree-label', { hasText: bookTitle })).toBeVisible()

  const student = await apiLogin(request, '1001', '123456')
  const books = await request.get('http://127.0.0.1:8000/api/v1/books', {
    headers: { Authorization: `Bearer ${student.access_token}` },
  })
  expect(books.ok()).toBeTruthy()
  const list = (await books.json()) as Array<{
    title: string
    units: Array<{ entries: Array<{ en: string }> }>
  }>
  const imported = list.find((row) => row.title === bookTitle)
  expect(imported).toBeTruthy()
  const ens = imported!.units.flatMap((unit) => unit.entries.map((entry) => entry.en))
  expect(ens).toContain('closedloopapple')
  expect(ens).toContain('closedloopbook')

  const admin = await apiLogin(request, 'admin', 'test-only-pass')
  const before = await request.get('http://127.0.0.1:8000/api/v1/admin/books', {
    headers: { Authorization: `Bearer ${admin.access_token}` },
  })
  const countBefore = ((await before.json()) as unknown[]).length
  const bad = await request.post('http://127.0.0.1:8000/api/v1/admin/books/import/commit', {
    headers: { Authorization: `Bearer ${admin.access_token}` },
    multipart: {
      format: 'csv',
      destination: 'new_book',
      book_title: uniqueLabel('坏文件教材'),
      fill_examples: 'false',
      file: {
        name: 'bad.csv',
        mimeType: 'text/csv',
        buffer: Buffer.from([0xff, 0xfe, 0x00, 0x01]),
      },
    },
  })
  expect(bad.status()).toBe(400)
  const after = await request.get('http://127.0.0.1:8000/api/v1/admin/books', {
    headers: { Authorization: `Bearer ${admin.access_token}` },
  })
  expect(((await after.json()) as unknown[]).length).toBe(countBefore)
})

test('禁用一次性账号后该账号不能再登录', async ({ page, request }) => {
  const username = uniqueLabel('1990')
  await loginAsAdmin(page)
  await openMenu(page, '账号管理')
  await page.getByRole('button', { name: '添加用户' }).click()
  await page.getByPlaceholder('如 13800138000').fill(username)
  await page.getByPlaceholder('显示名称').fill('闭环禁用学生')
  await page.getByPlaceholder('发给用户的初始密码').fill('123456')
  await page.getByRole('button', { name: '保存' }).click()
  await confirmMessageBox(page)
  await expect(page.locator('.el-message-box')).toBeHidden()
  await expect(page.getByText(username)).toBeVisible()

  await page.getByPlaceholder('搜索手机号 / 昵称 / 班级').fill(username)
  const row = page.locator('.el-table__row', { hasText: username })
  await row.getByRole('button', { name: '禁用' }).click()
  await page.locator('.el-message-box').getByRole('button', { name: '确定' }).click()
  await expect(row.getByRole('button', { name: '启用' })).toBeVisible()

  const login = await request.post('http://127.0.0.1:8000/api/v1/auth/login', {
    data: { username, password: '123456' },
  })
  expect(login.status()).toBe(403)
  expect(await login.json()).toMatchObject({ detail: expect.stringContaining('禁用') })

  await row.getByRole('button', { name: '删除' }).click()
  await page.locator('.el-message-box').getByRole('button', { name: '确定' }).click()
  await expect(page.getByText(username)).toHaveCount(0)
})

test('后台改交作业积分后离开再进仍是新值，学生交作业按新值发分', async ({ page, request }) => {
  const api = 'http://127.0.0.1:8000/api/v1'
  const admin = await apiLogin(request, 'admin', 'test-only-pass')
  const adminAuth = { Authorization: `Bearer ${admin.access_token}` }
  try {
    await loginAsAdmin(page)
    await openMenu(page, '积分商城')
    await page.getByRole('tab', { name: '积分规则' }).click()
    const pane = page.locator('.el-tab-pane').filter({ hasText: '交作业积分' })
    const input = pane.locator('.el-input-number input')
    await expect(input).toHaveValue('5')
    await input.fill('9')
    await input.blur()
    await pane.getByRole('button', { name: '保存' }).click()
    await expectToast(page, '积分规则已保存')
    const saved = await request.get(`${api}/admin/points/settings`, { headers: adminAuth })
    expect((await saved.json()).homework_submit_points).toBe(9)

    await openMenu(page, '概览')
    await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
    await openMenu(page, '积分商城')
    await page.getByRole('tab', { name: '积分规则' }).click()
    await expect(input).toHaveValue('9')

    const username = `1996${Date.now().toString().slice(-7)}`
    const created = await request.post(`${api}/admin/users`, {
      headers: adminAuth,
      data: { username, password: '123456', role: 'student', nickname: '积分规则学生' },
    })
    expect(created.status()).toBe(201)
    const studentId = (await created.json()).id as number
    const teacher = await apiLogin(request, '2001', '123456')
    const hw = await request.post(`${api}/teacher/homework`, {
      headers: { Authorization: `Bearer ${teacher.access_token}` },
      data: {
        title: uniqueLabel('积分规则作业'),
        words: [{ en: 'cat', zh: '猫' }],
        recipients: [{ student_id: studentId, modes: ['cards'] }],
      },
    })
    expect(hw.status()).toBe(201)
    const hwId = (await hw.json()).id as number

    const student = await apiLogin(request, username, '123456')
    const studentAuth = { Authorization: `Bearer ${student.access_token}` }
    const before = (await (await request.get(`${api}/auth/me`, { headers: studentAuth })).json())
      .points as number
    const cards = await request.post(`${api}/homework/${hwId}/word-progress`, {
      headers: studentAuth,
      data: { word: 'cat', kind: 'cards' },
    })
    expect(cards.ok()).toBeTruthy()
    const done = await request.post(`${api}/homework/${hwId}/complete`, { headers: studentAuth })
    expect(done.ok()).toBeTruthy()
    expect((await done.json()).submit_points_delta).toBe(9)
    const after = (await (await request.get(`${api}/auth/me`, { headers: studentAuth })).json())
      .points as number
    expect(after).toBe(before + 9)
  } finally {
    const reset = await request.put(`${api}/admin/points/settings`, {
      headers: adminAuth,
      data: { homework_submit_points: 5 },
    })
    expect(reset.ok()).toBeTruthy()
  }
})

test('后台清空交作业积分点保存会提示且不改配置，离开再进仍是原值', async ({ page, request }) => {
  const api = 'http://127.0.0.1:8000/api/v1'
  const admin = await apiLogin(request, 'admin', 'test-only-pass')
  const adminAuth = { Authorization: `Bearer ${admin.access_token}` }
  try {
    const preset = await request.put(`${api}/admin/points/settings`, {
      headers: adminAuth,
      data: { homework_submit_points: 9 },
    })
    expect(preset.ok()).toBeTruthy()

    await loginAsAdmin(page)
    await openMenu(page, '积分商城')
    await page.getByRole('tab', { name: '积分规则' }).click()
    const pane = page.locator('.el-tab-pane').filter({ hasText: '交作业积分' })
    const input = pane.locator('.el-input-number input')
    await expect(input).toHaveValue('9')

    const settingsWrites: string[] = []
    page.on('request', (req) => {
      if (req.method() === 'PUT' && req.url().includes('/admin/points/settings')) {
        settingsWrites.push(req.postData() ?? '')
      }
    })
    await input.fill('')
    await input.blur()
    await expect(input).toHaveValue('')
    await pane.getByRole('button', { name: '保存' }).click()
    await expectToast(page, '请填写交作业积分（0–100）')
    await expect(page.locator('.el-message').getByText('积分规则已保存')).toHaveCount(0)
    expect(settingsWrites).toEqual([])
    const kept = await request.get(`${api}/admin/points/settings`, { headers: adminAuth })
    expect((await kept.json()).homework_submit_points).toBe(9)

    await openMenu(page, '概览')
    await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
    await openMenu(page, '积分商城')
    await page.getByRole('tab', { name: '积分规则' }).click()
    await expect(input).toHaveValue('9')
  } finally {
    const reset = await request.put(`${api}/admin/points/settings`, {
      headers: adminAuth,
      data: { homework_submit_points: 5 },
    })
    expect(reset.ok()).toBeTruthy()
  }
})

test('后台把交作业积分设成 0 能保存，离开再进仍是 0，学生交作业不加分', async ({ page, request }) => {
  const api = 'http://127.0.0.1:8000/api/v1'
  const admin = await apiLogin(request, 'admin', 'test-only-pass')
  const adminAuth = { Authorization: `Bearer ${admin.access_token}` }
  try {
    const preset = await request.put(`${api}/admin/points/settings`, {
      headers: adminAuth,
      data: { homework_submit_points: 9 },
    })
    expect(preset.ok()).toBeTruthy()

    await loginAsAdmin(page)
    await openMenu(page, '积分商城')
    await page.getByRole('tab', { name: '积分规则' }).click()
    const pane = page.locator('.el-tab-pane').filter({ hasText: '交作业积分' })
    const input = pane.locator('.el-input-number input')
    await expect(input).toHaveValue('9')
    await input.fill('0')
    await input.blur()
    await expect(input).toHaveValue('0')
    await pane.getByRole('button', { name: '保存' }).click()
    await expectToast(page, '积分规则已保存')
    await expect(page.locator('.el-message').getByText('请填写交作业积分（0–100）')).toHaveCount(0)
    const saved = await request.get(`${api}/admin/points/settings`, { headers: adminAuth })
    expect((await saved.json()).homework_submit_points).toBe(0)

    await openMenu(page, '概览')
    await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
    await openMenu(page, '积分商城')
    await page.getByRole('tab', { name: '积分规则' }).click()
    await expect(input).toHaveValue('0')

    const username = `1995${Date.now().toString().slice(-7)}`
    const created = await request.post(`${api}/admin/users`, {
      headers: adminAuth,
      data: { username, password: '123456', role: 'student', nickname: '零积分规则学生' },
    })
    expect(created.status()).toBe(201)
    const studentId = (await created.json()).id as number
    const teacher = await apiLogin(request, '2001', '123456')
    const hw = await request.post(`${api}/teacher/homework`, {
      headers: { Authorization: `Bearer ${teacher.access_token}` },
      data: {
        title: uniqueLabel('零积分规则作业'),
        words: [{ en: 'cat', zh: '猫' }],
        recipients: [{ student_id: studentId, modes: ['cards'] }],
      },
    })
    expect(hw.status()).toBe(201)
    const hwId = (await hw.json()).id as number

    const student = await apiLogin(request, username, '123456')
    const studentAuth = { Authorization: `Bearer ${student.access_token}` }
    const before = (await (await request.get(`${api}/auth/me`, { headers: studentAuth })).json())
      .points as number
    const cards = await request.post(`${api}/homework/${hwId}/word-progress`, {
      headers: studentAuth,
      data: { word: 'cat', kind: 'cards' },
    })
    expect(cards.ok()).toBeTruthy()
    const done = await request.post(`${api}/homework/${hwId}/complete`, { headers: studentAuth })
    expect(done.ok()).toBeTruthy()
    expect((await done.json()).submit_points_delta).toBe(0)
    const after = (await (await request.get(`${api}/auth/me`, { headers: studentAuth })).json())
      .points as number
    expect(after).toBe(before)
  } finally {
    const reset = await request.put(`${api}/admin/points/settings`, {
      headers: adminAuth,
      data: { homework_submit_points: 5 },
    })
    expect(reset.ok()).toBeTruthy()
  }
})
