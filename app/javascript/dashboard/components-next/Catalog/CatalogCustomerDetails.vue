<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogCustomersAPI from 'dashboard/api/catalog/customers';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import CatalogAddressDialog from './CatalogAddressDialog.vue';
import { formatAddress } from 'dashboard/routes/dashboard/catalog/helpers';

// What selling to the contact needs, as in Starrp: person type, CPF or CNPJ, and the
// delivery and billing addresses. Saving an address quotes the freight of open carts.
const props = defineProps({
  contactId: { type: [Number, String], required: true },
});

const emit = defineEmits(['changed']);
const { t } = useI18n();

const PERSON_TYPES = ['individual', 'company'];

const profile = ref(null);
const documentNumber = ref('');
const addressDialogRef = ref(null);
const isSaving = ref(false);

const personTypeOptions = computed(() =>
  PERSON_TYPES.map(value => ({
    value,
    label: t(`CATALOG.CUSTOMER.PERSON_TYPES.${value}`),
  }))
);

const fetchProfile = async () => {
  const { data } = await CatalogCustomersAPI.get(props.contactId);
  profile.value = data;
  documentNumber.value = data.document_formatted || '';
};

const save = async (changes, successMessage) => {
  isSaving.value = true;
  try {
    const { data } = await CatalogCustomersAPI.update(props.contactId, changes);
    profile.value = data;
    documentNumber.value = data.document_formatted || '';
    useAlert(successMessage);
    emit('changed');
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const removeAddress = async address => {
  try {
    await CatalogCustomersAPI.deleteAddress(props.contactId, address.id);
    await fetchProfile();
    emit('changed');
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  }
};

const onAddressSaved = async () => {
  await fetchProfile();
  emit('changed');
};

watch(() => props.contactId, fetchProfile, { immediate: true });
</script>

<template>
  <div v-if="profile" class="flex flex-col gap-4 px-4 pb-4">
    <div class="flex flex-col gap-2">
      <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
        {{ t('CATALOG.CUSTOMER.PERSON_TYPE') }}
        <Select
          :model-value="profile.person_type"
          :options="personTypeOptions"
          @update:model-value="
            personType =>
              save(
                { person_type: personType },
                t('CATALOG.CUSTOMER.PROFILE_SAVED')
              )
          "
        />
      </label>
      <form
        class="flex items-end gap-1"
        @submit.prevent="
          save(
            { document: documentNumber },
            t('CATALOG.CUSTOMER.PROFILE_SAVED')
          )
        "
      >
        <Input
          v-model="documentNumber"
          class="flex-1"
          :label="t('CATALOG.CUSTOMER.DOCUMENT')"
          :placeholder="t('CATALOG.CUSTOMER.DOCUMENT_PLACEHOLDER')"
        />
        <Button
          type="submit"
          icon="i-lucide-check"
          size="sm"
          :is-loading="isSaving"
          :aria-label="t('CATALOG.COMMON.SAVE')"
        />
      </form>
    </div>
    <p
      v-if="profile.document_source === 'backfill'"
      class="!m-0 -mt-3 text-label-small text-n-amber-11"
    >
      {{ t('CATALOG.CUSTOMER.DOCUMENT_FROM_BACKFILL') }}
    </p>

    <div class="flex flex-col gap-2">
      <div class="flex items-center justify-between">
        <span class="text-label-small text-n-slate-11">
          {{ t('CATALOG.CUSTOMER.ADDRESSES') }}
        </span>
        <Button
          icon="i-lucide-plus"
          :label="t('CATALOG.CUSTOMER.ADD_ADDRESS')"
          variant="faded"
          size="xs"
          @click="addressDialogRef.open(null)"
        />
      </div>
      <p
        v-if="!profile.addresses.length"
        class="!m-0 text-body-main text-n-slate-11"
      >
        {{ t('CATALOG.CUSTOMER.NO_ADDRESSES') }}
      </p>
      <div
        v-for="address in profile.addresses"
        :key="address.id"
        class="flex items-start gap-2 p-2 border rounded-lg border-n-weak"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <div class="flex flex-wrap items-center gap-1">
            <span class="text-body-main text-n-slate-12">
              {{ address.label || t('CATALOG.CUSTOMER.ADDRESS') }}
            </span>
            <span
              v-if="address.is_default"
              class="px-1.5 rounded text-label-small bg-n-teal-3 text-n-teal-11"
            >
              {{ t('CATALOG.CUSTOMER.DELIVERY') }}
            </span>
            <span
              v-if="address.is_billing"
              class="px-1.5 rounded text-label-small bg-n-amber-3 text-n-amber-11"
            >
              {{ t('CATALOG.CUSTOMER.BILLING') }}
            </span>
          </div>
          <span class="text-label-small text-n-slate-11">
            {{ formatAddress(address) }}
          </span>
        </div>
        <Button
          icon="i-lucide-pencil"
          variant="ghost"
          color="slate"
          size="xs"
          :aria-label="t('CATALOG.COMMON.EDIT')"
          @click="addressDialogRef.open(address)"
        />
        <Button
          icon="i-lucide-trash-2"
          variant="ghost"
          color="ruby"
          size="xs"
          :aria-label="t('CATALOG.COMMON.DELETE')"
          @click="removeAddress(address)"
        />
      </div>
      <label
        v-if="profile.addresses.length > 1"
        class="flex items-center gap-2 text-body-main text-n-slate-12"
      >
        <Switch
          :model-value="profile.billing_same_as_delivery"
          @update:model-value="
            same =>
              save(
                { billing_same_as_delivery: same },
                t('CATALOG.CUSTOMER.PROFILE_SAVED')
              )
          "
        />
        {{ t('CATALOG.CUSTOMER.BILLING_SAME_AS_DELIVERY') }}
      </label>
    </div>

    <CatalogAddressDialog
      ref="addressDialogRef"
      :contact-id="contactId"
      @saved="onAddressSaved"
    />
  </div>
  <template v-else />
</template>
