import type { APIRequestContext } from '@playwright/test'

import { expect, expectToast, loginAsAdmin, openMenu, test, uniqueLabel } from './helpers'

const api = 'http://127.0.0.1:8000/api/v1'
const settingsUrl = `${api}/admin/homework/settings`

async function auth(request: APIRequestContext, username: string, password = '123456') {
  const resp = await request.post(`${api}/auth/login`, { data: { username, password } })
  expect(resp.ok()).toBeTruthy()
  return { Authorization: `Bearer ${(await resp.json()).access_token}` }
}

test('后台修改跟读过关分后保存生效，学生作业按新分数过关', async ({ page, request }) => {
  const admin = await auth(request, 'admin', 'test-only-pass')
  const current = async () =>
    (await (await request.get(settingsUrl, { headers: admin })).json()).speak_pass_score
  try {
    await loginAsAdmin(page)
    await openMenu(page, '作业设置')
    const input = page.getByRole('spinbutton')
    const save = page.getByRole('button', { name: '保存' })
    await expect(input).toHaveValue('60')

    await input.fill('')
    await input.blur()
    await save.click()
    await expectToast(page, '请填写跟读过关分（1–100）')
    expect(await current()).toBe(60)

    await page.route('**/admin/homework/settings', (route) =>
      route.request().method() === 'PUT'
        ? route.fulfill({ status: 500, json: { detail: '保存出了点问题' } })
        : route.continue(),
    )
    await input.fill('75')
    await input.blur()
    await save.click()
    await expectToast(page, '保存出了点问题')
    expect(await current()).toBe(60)
    await page.unroute('**/admin/homework/settings')

    await save.click()
    await expectToast(page, '作业设置已保存')
    expect(await current()).toBe(75)

    await openMenu(page, '概览')
    await expect(page.getByRole('heading', { name: '概览' })).toBeVisible()
    await openMenu(page, '作业设置')
    await expect(input).toHaveValue('75')

    const username = `1994${Date.now().toString().slice(-7)}`
    const created = await request.post(`${api}/admin/users`, {
      headers: admin,
      data: { username, password: '123456', role: 'student', nickname: '过关分学生' },
    })
    expect(created.status()).toBe(201)
    const teacher = await auth(request, '2001')
    const hw = await request.post(`${api}/teacher/homework`, {
      headers: teacher,
      data: {
        title: uniqueLabel('过关分作业'),
        words: [{ en: 'cat', zh: '猫' }],
        recipients: [{ student_id: (await created.json()).id, modes: ['speak'] }],
      },
    })
    expect(hw.status()).toBe(201)
    const hwId = (await hw.json()).id as number
    const student = await auth(request, username)
    await request.get('http://127.0.0.1:8000/__ui_test__/oral?overall=70&tip=0')
    try {
      const evaluated = await request.post(`${api}/speech/evaluate`, {
        headers: student,
        multipart: {
          ref_text: 'cat',
          word: 'cat',
          homework_id: String(hwId),
          audio: { name: 'a.wav', mimeType: 'audio/wav', buffer: Buffer.alloc(128) },
        },
      })
      expect(evaluated.ok()).toBeTruthy()
    } finally {
      await request.get('http://127.0.0.1:8000/__ui_test__/oral')
    }
    const view = async () =>
      (await (await request.get(`${api}/homework`, { headers: student })).json()).find(
        (row: { id: number }) => row.id === hwId,
      )
    expect((await view()).speak_pass_score).toBe(75)
    expect((await view()).mastered_count).toBe(0)

    await input.fill('70')
    await input.blur()
    await save.click()
    await expect.poll(current).toBe(70)
    expect((await view()).mastered_count).toBe(1)
  } finally {
    const reset = await request.put(settingsUrl, { headers: admin, data: { speak_pass_score: 60 } })
    expect(reset.ok()).toBeTruthy()
  }
})

test('作业设置加载失败时提示错误且不能保存', async ({ page }) => {
  await loginAsAdmin(page)
  await page.route('**/admin/homework/settings', (route) =>
    route.fulfill({ status: 500, json: { detail: '加载出了点问题' } }),
  )
  await openMenu(page, '作业设置')
  await expectToast(page, '加载出了点问题')
  await expect(page.getByRole('button', { name: '保存' })).toBeDisabled()
})
