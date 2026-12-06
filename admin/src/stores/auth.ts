import { defineStore } from 'pinia'
import { computed, ref } from 'vue'
import { fetchMe, login as apiLogin } from '../api/auth'
import { loadJson, saveJson } from '../utils/persist'

const STORAGE_KEY = 'cici_admin_auth'

interface AuthState {
  token: string
  username: string
  nickname: string
  role: string
}

const empty: AuthState = { token: '', username: '', nickname: '', role: '' }

export const useAuthStore = defineStore('auth', () => {
  const state = ref<AuthState>(loadJson(STORAGE_KEY, empty))

  const isLoggedIn = computed(() => Boolean(state.value.token))
  const isAdmin = computed(() => state.value.role === 'admin')

  function persist() {
    saveJson(STORAGE_KEY, state.value)
  }

  async function login(username: string, password: string) {
    const result = await apiLogin(username.trim(), password)
    if (result.role !== 'admin') {
      throw new Error('仅管理员可登录运营后台')
    }
    state.value = {
      token: result.access_token,
      username: username.trim(),
      nickname: result.nickname,
      role: result.role,
    }
    persist()
    return result
  }

  async function refreshMe() {
    if (!state.value.token) return null
    const me = await fetchMe(state.value.token)
    state.value = {
      ...state.value,
      username: me.username,
      nickname: me.nickname,
      role: me.role,
    }
    persist()
    return me
  }

  function logout() {
    state.value = { ...empty }
    persist()
  }

  return {
    state,
    isLoggedIn,
    isAdmin,
    login,
    refreshMe,
    logout,
  }
})
