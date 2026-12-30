<template>
  <el-card v-loading="loading">
    <el-form label-width="110px" class="form">
      <el-form-item label="跟读过关分">
        <el-input-number
          v-model="speakPassScore"
          :min="1"
          :max="100"
          :step="1"
          step-strictly
          :disabled="!loaded"
        />
        <span class="unit">分</span>
      </el-form-item>
      <el-form-item>
        <el-button type="primary" :loading="saving" :disabled="!loaded" @click="save">
          保存
        </el-button>
      </el-form-item>
    </el-form>
    <p class="note">
      作业里的跟读达到这个分数才算过关，可填 1–100。保存后对所有作业生效，已有的跟读记录也会按新分数重新判断。
    </p>
  </el-card>
</template>

<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { ElMessage } from 'element-plus'
import { fetchHomeworkSettings, updateHomeworkSettings } from '../api/homework'
import { useAuthStore } from '../stores/auth'

const auth = useAuthStore()
const loading = ref(false)
const loaded = ref(false)
const saving = ref(false)
const speakPassScore = ref<number | undefined>(60)

onMounted(async () => {
  if (!auth.state.token) return
  loading.value = true
  try {
    const s = await fetchHomeworkSettings(auth.state.token)
    speakPassScore.value = s.speak_pass_score
    loaded.value = true
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '加载作业设置失败')
  } finally {
    loading.value = false
  }
})

async function save() {
  if (!auth.state.token) return
  const value = speakPassScore.value
  if (value == null || Number.isNaN(value)) {
    ElMessage.warning('请填写跟读过关分（1–100）')
    return
  }
  saving.value = true
  try {
    const s = await updateHomeworkSettings(auth.state.token, {
      speak_pass_score: Math.round(value),
    })
    speakPassScore.value = s.speak_pass_score
    ElMessage.success('作业设置已保存')
  } catch (e) {
    ElMessage.error(e instanceof Error ? e.message : '保存失败')
  } finally {
    saving.value = false
  }
}
</script>

<style scoped>
.form {
  max-width: 520px;
}
.unit {
  margin-left: 8px;
  color: var(--el-text-color-secondary);
}
.note {
  margin: 0;
  font-size: 13px;
  color: var(--el-text-color-secondary);
}
</style>
