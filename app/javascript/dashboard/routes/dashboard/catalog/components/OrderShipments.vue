<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogOrdersAPI from 'dashboard/api/catalog/orders';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { SHIPMENT_STATUSES } from '../constants';
import { formatDateTime } from '../helpers';

// The packages of the order with their tracking; the customer gets the tracking on request.
const props = defineProps({
  order: { type: Object, required: true },
});
const emit = defineEmits(['updated']);

const { t, locale } = useI18n();

const emptyForm = () => ({
  carrier: '',
  tracking_code: '',
  tracking_url: '',
  status: 'in_transit',
});

const isAdding = ref(false);
const isSaving = ref(false);
const form = ref(emptyForm());

const isCancelled = computed(() => props.order.status === 'cancelled');
const statusOptions = computed(() =>
  SHIPMENT_STATUSES.map(value => ({
    value,
    label: t(`CATALOG.SHIPMENTS.STATUSES.${value}`),
  }))
);

const run = async (request, success) => {
  isSaving.value = true;
  try {
    const { data } = await request();
    emit('updated', data);
    if (success) useAlert(success);
    return true;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
    return false;
  } finally {
    isSaving.value = false;
  }
};

const add = async () => {
  const added = await run(() =>
    CatalogOrdersAPI.addShipment(props.order.id, form.value)
  );
  if (added) {
    form.value = emptyForm();
    isAdding.value = false;
  }
};

const changeStatus = (shipment, status) =>
  run(() =>
    CatalogOrdersAPI.updateShipment(props.order.id, shipment.id, { status })
  );

const remove = shipment =>
  run(() => CatalogOrdersAPI.removeShipment(props.order.id, shipment.id));

const notify = shipment =>
  run(
    () => CatalogOrdersAPI.notifyShipment(props.order.id, shipment.id),
    t('CATALOG.SHIPMENTS.NOTIFIED')
  );
</script>

<template>
  <section
    class="flex flex-col gap-3 p-5 border rounded-xl border-n-weak bg-n-solid-1"
  >
    <div class="flex items-center justify-between gap-2">
      <span class="text-heading-3 text-n-slate-12">
        {{ t('CATALOG.SHIPMENTS.TITLE') }}
      </span>
      <Button
        v-if="!isCancelled && !isAdding"
        :label="t('CATALOG.SHIPMENTS.ADD')"
        icon="i-lucide-truck"
        variant="faded"
        color="slate"
        size="sm"
        @click="isAdding = true"
      />
    </div>

    <form
      v-if="isAdding"
      class="grid grid-cols-2 gap-3 p-3 rounded-lg bg-n-alpha-1"
      @submit.prevent="add"
    >
      <Input
        v-model="form.carrier"
        :label="t('CATALOG.SHIPMENTS.CARRIER')"
        :placeholder="t('CATALOG.SHIPMENTS.CARRIER_PLACEHOLDER')"
      />
      <Input
        v-model="form.tracking_code"
        :label="t('CATALOG.SHIPMENTS.TRACKING_CODE')"
      />
      <Input
        v-model="form.tracking_url"
        class="col-span-2"
        type="url"
        :label="t('CATALOG.SHIPMENTS.TRACKING_URL')"
        placeholder="https://"
      />
      <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
        {{ t('CATALOG.SHIPMENTS.STATUS') }}
        <Select v-model="form.status" :options="statusOptions" />
      </label>
      <div class="flex items-end justify-end gap-2">
        <Button
          :label="t('CATALOG.COMMON.CANCEL')"
          variant="ghost"
          color="slate"
          size="sm"
          @click="isAdding = false"
        />
        <Button
          type="submit"
          :label="t('CATALOG.COMMON.SAVE')"
          size="sm"
          :is-loading="isSaving"
        />
      </div>
    </form>

    <p
      v-if="!order.shipments.length && !isAdding"
      class="!m-0 text-body-main text-n-slate-11"
    >
      {{ t('CATALOG.SHIPMENTS.EMPTY') }}
    </p>
    <ul v-else class="flex flex-col !m-0 list-none divide-y divide-n-weak">
      <li
        v-for="shipment in order.shipments"
        :key="shipment.id"
        class="flex flex-col gap-2 py-3"
      >
        <div class="flex items-start justify-between gap-3">
          <div class="flex flex-col min-w-0">
            <span class="text-body-main text-n-slate-12">
              {{ shipment.carrier || t('CATALOG.SHIPMENTS.NO_CARRIER') }}
              <template v-if="shipment.tracking_code">
                · {{ shipment.tracking_code }}
              </template>
            </span>
            <a
              v-if="shipment.tracking_url"
              :href="shipment.tracking_url"
              target="_blank"
              rel="noopener noreferrer"
              class="truncate text-label-small text-n-blue-11 hover:underline"
            >
              {{ shipment.tracking_url }}
            </a>
            <span class="text-label-small text-n-slate-10">
              <template v-if="shipment.delivered_at">
                {{
                  t('CATALOG.SHIPMENTS.DELIVERED_AT', {
                    date: formatDateTime(shipment.delivered_at, locale),
                  })
                }}
              </template>
              <template v-else-if="shipment.shipped_at">
                {{
                  t('CATALOG.SHIPMENTS.SHIPPED_AT', {
                    date: formatDateTime(shipment.shipped_at, locale),
                  })
                }}
              </template>
            </span>
          </div>
          <div class="flex items-center gap-1 shrink-0">
            <Select
              :model-value="shipment.status"
              :options="statusOptions"
              :disabled="isSaving"
              @update:model-value="status => changeStatus(shipment, status)"
            />
            <Button
              v-tooltip.top="t('CATALOG.SHIPMENTS.NOTIFY')"
              icon="i-lucide-send"
              variant="ghost"
              color="slate"
              size="xs"
              :disabled="isSaving || !order.conversation_id"
              :aria-label="t('CATALOG.SHIPMENTS.NOTIFY')"
              @click="notify(shipment)"
            />
            <Button
              v-tooltip.top="t('CATALOG.COMMON.DELETE')"
              icon="i-lucide-trash-2"
              variant="ghost"
              color="ruby"
              size="xs"
              :disabled="isSaving"
              :aria-label="t('CATALOG.COMMON.DELETE')"
              @click="remove(shipment)"
            />
          </div>
        </div>
      </li>
    </ul>
  </section>
</template>
