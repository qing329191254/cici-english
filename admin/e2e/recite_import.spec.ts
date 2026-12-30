import { expect, expectToast, loginAsAdmin, openMenu, test, uniqueLabel } from './helpers'

const API = 'http://127.0.0.1:8000/api/v1'

test('背诵清单导入预览保留完整中英对照，取消不建书，确认后学生能读到', async ({ page, request }) => {
  const bookTitle = uniqueLabel('背诵清单教材')
  const text = [
    'of prep. ……的',
    'UK 英国',
    '1.make use of 使用……2.take a shower 淋浴',
    '英语',
    '汉语',
    'get shocked',
    '遭受电击',
    'on fire',
    '着火',
    'Good afternoon. 下午好。',
    'rush hour n. 交通高',
    '峰期',
  ].join('\n')

  const adminLogin = await request.post(`${API}/auth/login`, {
    data: { username: 'admin', password: 'test-only-pass' },
  })
  const adminHeaders = { Authorization: `Bearer ${(await adminLogin.json()).access_token}` }
  const adminBooks = async () =>
    (await (await request.get(`${API}/admin/books`, { headers: adminHeaders })).json()) as Array<{
      id: number
      title: string
    }>

  await loginAsAdmin(page)
  await openMenu(page, '教材词库')
  const dialog = page.getByRole('dialog')
  const open = async () => {
    await page.getByRole('button', { name: '导入', exact: true }).click()
    await expect(dialog.getByText('导入教材内容')).toBeVisible()
    await dialog.locator('.el-radio', { hasText: '背诵清单' }).click()
    await dialog.locator('.el-radio', { hasText: '新建教材（推荐，默认用文件名）' }).click()
    await page.getByPlaceholder('默认使用原文件名').fill(bookTitle)
  }

  await open()
  await dialog.locator('textarea').fill('husband\nwife')
  await dialog.getByRole('button', { name: '预览' }).click()
  await expectToast(page, '没有解析到带中文释义的词条')

  await dialog.locator('textarea').fill(text)
  await dialog.getByRole('button', { name: '预览' }).click()
  await expect(dialog.getByText('预览：8 条')).toBeVisible()
  await expect(dialog.getByText('UK 英国')).toBeVisible()
  await expect(dialog.getByText('take a shower 淋浴')).toBeVisible()
  await expect(dialog.getByText('of ……的')).toBeVisible()
  await dialog.getByRole('button', { name: '取消' }).click()
  await expect(dialog).toBeHidden()
  expect((await adminBooks()).some((b) => b.title === bookTitle)).toBe(false)

  await open()
  await dialog.locator('textarea').fill(text)
  await dialog.getByRole('button', { name: '预览' }).click()
  await expect(dialog.getByText('预览：8 条')).toBeVisible()
  await dialog.getByRole('button', { name: '确认导入' }).click()
  await expect(page.getByText(`已导入到「${bookTitle}」`)).toBeVisible()

  const studentLogin = await request.post(`${API}/auth/login`, {
    data: { username: '1001', password: '123456' },
  })
  const books = (await (
    await request.get(`${API}/books`, {
      headers: { Authorization: `Bearer ${(await studentLogin.json()).access_token}` },
    })
  ).json()) as Array<{ id: number; title: string; units: Array<{ entries: Array<{ en: string; zh: string }> }> }>
  const book = books.find((b) => b.title === bookTitle)!
  expect(book.units.flatMap((u) => u.entries.map((e) => [e.en, e.zh]))).toEqual([
    ['of', '……的'],
    ['UK', '英国'],
    ['make use of', '使用……'],
    ['take a shower', '淋浴'],
    ['get shocked', '遭受电击'],
    ['on fire', '着火'],
    ['Good afternoon.', '下午好。'],
    ['rush hour', '交通高峰期'],
  ])
  await request.delete(`${API}/admin/books/${book.id}`, { headers: adminHeaders })
})
