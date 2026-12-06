// @ts-nocheck
/** Legacy demo seed data — not used when API stores are active. */
import type { MallGift, MallOrder, Textbook, WordEntry } from '../types'

function w(
  en: string,
  zh: string,
  ipaUk?: string,
  ipaUs?: string,
  exampleEn?: string,
  exampleZh?: string,
  kind: WordEntry['kind'] = 'word',
): WordEntry {
  return {
    id: `we_${en.replace(/\s+/g, '_')}`,
    en,
    zh,
    ipaUk,
    ipaUs,
    exampleEn,
    exampleZh,
    kind,
  }
}

const baseWords: WordEntry[] = [
  w('apple', '苹果', '/ˈæpl/', '/ˈæpl/', 'I eat an apple every day.', '我每天吃一个苹果。'),
  w('book', '书', '/bʊk/', '/bʊk/', 'This book is interesting.', '这本书很有趣。'),
  w('cat', '猫', '/kæt/', '/kæt/', 'The cat is sleeping.', '猫在睡觉。'),
  w('dog', '狗', '/dɒɡ/', '/dɔːɡ/', 'My dog likes running.', '我的狗喜欢跑步。'),
  w('school', '学校', '/skuːl/', '/skuːl/', 'We go to school at eight.', '我们八点去学校。'),
  w('water', '水', '/ˈwɔːtə/', '/ˈwɔːtər/', 'Please drink some water.', '请喝点水。'),
  w('happy', '开心的', '/ˈhæpi/', '/ˈhæpi/', 'She looks very happy today.', '她今天看起来很开心。'),
  w('friend', '朋友', '/frend/', '/frend/', 'He is my best friend.', '他是我最好的朋友。'),
  w('music', '音乐', '/ˈmjuːzɪk/', '/ˈmjuːzɪk/', 'I love listening to music.', '我喜欢听音乐。'),
  w('orange', '橙子', '/ˈɒrɪndʒ/', '/ˈɔːrɪndʒ/', 'Would you like an orange?', '你想吃个橙子吗？'),
  w('run', '跑步', '/rʌn/', '/rʌn/', 'They run in the park.', '他们在公园跑步。'),
  w('jump', '跳', '/dʒʌmp/', '/dʒʌmp/', 'Can you jump high?', '你能跳得高吗？'),
]

function pick(...ens: string[]): WordEntry[] {
  return ens.map((en) => {
    const found = baseWords.find((x) => x.en === en)
    return found ? { ...found, id: `we_${en}_${Math.random().toString(36).slice(2, 5)}` } : w(en, en)
  })
}

export const seedBooks: Textbook[] = [
  {
    id: 'tb_luke',
    title: '鲁科版七上',
    series: '鲁科版',
    subtitle: '七年级上册教材词库',
    updatedAt: '2025-11-20T10:00:00.000Z',
    units: [
      {
        id: 'tb_luke_u2',
        title: 'Unit 2',
        entries: pick(
          'music',
          'orange',
          'run',
          'jump',
          'apple',
          'book',
          'cat',
          'dog',
          'school',
          'water',
        ),
      },
    ],
  },
  {
    id: 'tb_nce1',
    title: '新概念英语 1',
    series: '新概念',
    subtitle: '基础问候与日常用语',
    updatedAt: '2025-11-21T10:00:00.000Z',
    units: [
      {
        id: 'tb_nce1_u1',
        title: 'Lesson 1',
        entries: [
          w(
            'excuse me',
            '打扰一下',
            '/ɪkˈskjuːz miː/',
            '/ɪkˈskjuːz miː/',
            'Excuse me, is this your bag?',
            '打扰一下，这是你的包吗？',
            'phrase',
          ),
          w('yes', '是的', '/jes/', '/jes/', 'Yes, it is.', '是的，它是。'),
          w(
            'thank you',
            '谢谢',
            '/ˈθæŋk juː/',
            '/ˈθæŋk juː/',
            'Thank you very much.',
            '非常感谢。',
            'phrase',
          ),
          w(
            'goodbye',
            '再见',
            '/ˌɡʊdˈbaɪ/',
            '/ˌɡʊdˈbaɪ/',
            'Goodbye, see you tomorrow.',
            '再见，明天见。',
          ),
          ...pick('friend', 'school'),
        ],
      },
    ],
  },
  {
    id: 'tb_demo',
    title: '练习词表',
    series: '机构自编',
    subtitle: '通用练习兜底词库',
    updatedAt: '2025-11-22T10:00:00.000Z',
    units: [
      {
        id: 'tb_demo_all',
        title: '基础词汇',
        entries: baseWords.map((x, i) => ({ ...x, id: `we_demo_${i}` })),
      },
    ],
  },
]

export const seedGifts: MallGift[] = [
  {
    id: 'avatar_frame',
    title: '学习达人头像框',
    cost: 180,
    kind: 'virtual',
    description: '兑换后立即生效，可在个人资料展示。不邮寄。',
    stock: 99,
    enabled: true,
  },
  {
    id: 'title_star',
    title: '称号：进步之星',
    cost: 220,
    kind: 'virtual',
    description: '虚拟称号即时到账，展示在个人页。不邮寄。',
    stock: 99,
    enabled: true,
  },
  {
    id: 'sticker_pack',
    title: '英语贴纸包',
    cost: 120,
    kind: 'offline',
    description: '线下小奖品。兑换后生成核销码，找老师领取，不邮寄。',
    stock: 40,
    enabled: true,
  },
  {
    id: 'notebook',
    title: '定制笔记本',
    cost: 300,
    kind: 'offline',
    description: '机构周边。兑换成功后待核销，前台/老师处领取，不邮寄。',
    stock: 20,
    enabled: true,
  },
  {
    id: 'game_boost',
    title: '额外游戏次数 ×3',
    cost: 150,
    kind: 'virtual',
    description: '虚拟道具即时到账，可用于游戏模式。不邮寄。',
    stock: 99,
    enabled: true,
  },
  {
    id: 'stationery',
    title: '文具套装',
    cost: 500,
    kind: 'offline',
    description: '线下领取礼品。兑换后状态为待核销，找老师确认领取。',
    stock: 15,
    enabled: true,
  },
]

export const seedOrders: MallOrder[] = [
  {
    id: 'ord_seed_1',
    giftId: 'sticker_pack',
    giftTitle: '英语贴纸包',
    cost: 120,
    kind: 'offline',
    status: 'pending',
    code: 'CICI100001',
    username: '1001',
    nickname: '学生小明',
    createdAt: '2025-11-28T07:30:00.000Z',
  },
  {
    id: 'ord_seed_2',
    giftId: 'notebook',
    giftTitle: '定制笔记本',
    cost: 300,
    kind: 'offline',
    status: 'pending',
    code: 'CICI100002',
    username: 'xiaomei',
    nickname: '小美',
    createdAt: '2025-11-29T03:15:00.000Z',
  },
  {
    id: 'ord_seed_3',
    giftId: 'avatar_frame',
    giftTitle: '学习达人头像框',
    cost: 180,
    kind: 'virtual',
    status: 'verified',
    code: 'CICI100003',
    username: '1002',
    nickname: '学生小红',
    createdAt: '2025-11-27T10:00:00.000Z',
  },
]
