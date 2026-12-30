import { createRouter, createWebHistory } from 'vue-router'
import AdminLayout from '../layouts/AdminLayout.vue'
import { useAuthStore } from '../stores/auth'

const router = createRouter({
  history: createWebHistory(import.meta.env.BASE_URL),
  routes: [
    {
      path: '/login',
      name: 'login',
      component: () => import('../views/LoginView.vue'),
      meta: { title: '登录', public: true },
    },
    {
      path: '/',
      component: AdminLayout,
      redirect: '/dashboard',
      children: [
        {
          path: 'dashboard',
          name: 'dashboard',
          component: () => import('../views/DashboardView.vue'),
          meta: { title: '概览' },
        },
        {
          path: 'books',
          name: 'books',
          component: () => import('../views/BooksView.vue'),
          meta: { title: '教材词库' },
        },
        {
          path: 'homework-settings',
          name: 'homework-settings',
          component: () => import('../views/HomeworkSettingsView.vue'),
          meta: { title: '作业设置' },
        },
        {
          path: 'users',
          name: 'users',
          component: () => import('../views/UsersView.vue'),
          meta: { title: '账号管理' },
        },
        {
          path: 'mall',
          name: 'mall',
          component: () => import('../views/MallView.vue'),
          meta: { title: '积分商城' },
        },
        {
          path: 'feedback',
          name: 'feedback',
          component: () => import('../views/FeedbackView.vue'),
          meta: { title: '意见反馈' },
        },
        {
          path: 'practice',
          name: 'practice',
          component: () => import('../views/PracticeView.vue'),
          meta: { title: 'AI 对话' },
        },
        {
          path: 'games',
          name: 'games',
          component: () => import('../views/GamesView.vue'),
          meta: { title: '游戏' },
        },
        {
          path: 'legal',
          name: 'legal',
          component: () => import('../views/LegalView.vue'),
          meta: { title: '协议管理' },
        },
        {
          path: 'app-releases',
          redirect: '/app-releases/android',
        },
        {
          path: 'app-releases/android',
          name: 'app-releases-android',
          component: () => import('../views/AppReleaseView.vue'),
          meta: { title: '安卓更新', platform: 'android' },
        },
        {
          path: 'app-releases/ios',
          name: 'app-releases-ios',
          component: () => import('../views/AppReleaseView.vue'),
          meta: { title: 'iOS 更新', platform: 'ios' },
        },
      ],
    },
  ],
})

router.beforeEach(async (to) => {
  const auth = useAuthStore()
  const isPublic = Boolean(to.meta.public)

  if (!auth.isLoggedIn && !isPublic) {
    return {
      path: '/login',
      query: { redirect: to.fullPath },
    }
  }

  if (auth.isLoggedIn && to.name === 'login') {
    return { path: '/' }
  }

  if (auth.isLoggedIn && !isPublic) {
    try {
      if (!auth.state.username || auth.state.role !== 'admin') {
        await auth.refreshMe()
      }
      if (auth.state.role && auth.state.role !== 'admin') {
        auth.logout()
        return { path: '/login' }
      }
    } catch {
      auth.logout()
      return {
        path: '/login',
        query: { redirect: to.fullPath },
      }
    }
  }

  return true
})

export default router
