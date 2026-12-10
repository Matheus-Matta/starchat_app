<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogServiceGroupsAPI from 'dashboard/api/catalog/serviceGroups';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';

// The groups the customer picks one service of, edited in place: name and order.
const { t } = useI18n();

const groups = ref([]);
const newName = ref('');
const dialogRef = ref(null);

const fetchGroups = async () => {
  const { data } = await CatalogServiceGroupsAPI.get();
  groups.value = data.payload;
};

const request = async action => {
  try {
    await action();
    await fetchGroups();
    return true;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
    return false;
  }
};

const create = async () => {
  const created = await request(() =>
    CatalogServiceGroupsAPI.create({
      service_group: { name: newName.value, position: groups.value.length },
    })
  );
  if (created) newName.value = '';
};

const update = group =>
  request(() =>
    CatalogServiceGroupsAPI.update(group.id, {
      service_group: { name: group.name, position: group.position },
    })
  );

const remove = group => request(() => CatalogServiceGroupsAPI.delete(group.id));

defineExpose({
  open: async () => {
    await fetchGroups();
    dialogRef.value.open();
  },
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="t('CATALOG.SERVICE_GROUPS.TITLE')"
    :description="t('CATALOG.SERVICE_GROUPS.DESCRIPTION')"
    :show-confirm-button="false"
    :cancel-button-label="t('CATALOG.SERVICE_GROUPS.CLOSE')"
  >
    <div class="flex flex-col gap-2">
      <p v-if="!groups.length" class="!m-0 text-body-main text-n-slate-11">
        {{ t('CATALOG.SERVICE_GROUPS.EMPTY') }}
      </p>
      <form
        v-for="group in groups"
        :key="group.id"
        class="grid grid-cols-[1fr_5rem_auto_auto] items-center gap-2"
        @submit.prevent="update(group)"
      >
        <Input
          v-model="group.name"
          :aria-label="t('CATALOG.SERVICE_GROUPS.NAME')"
        />
        <Input
          v-model="group.position"
          type="number"
          min="0"
          :aria-label="t('CATALOG.SERVICE_GROUPS.POSITION')"
        />
        <Button
          type="submit"
          icon="i-lucide-check"
          variant="ghost"
          color="slate"
          size="sm"
          :aria-label="t('CATALOG.COMMON.SAVE')"
        />
        <Button
          icon="i-lucide-trash-2"
          variant="ghost"
          color="ruby"
          size="sm"
          :aria-label="t('CATALOG.COMMON.DELETE')"
          @click="remove(group)"
        />
      </form>
      <form class="flex items-center gap-2 pt-2" @submit.prevent="create">
        <Input
          v-model="newName"
          class="flex-1"
          :placeholder="t('CATALOG.SERVICE_GROUPS.NEW_PLACEHOLDER')"
        />
        <Button
          type="submit"
          icon="i-lucide-plus"
          :label="t('CATALOG.SERVICE_GROUPS.ADD')"
          size="sm"
          :disabled="!newName.trim()"
        />
      </form>
    </div>
  </Dialog>
</template>
