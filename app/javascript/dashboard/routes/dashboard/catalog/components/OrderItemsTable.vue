<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { formatCurrency } from '../helpers';

// The lines of an order, each kit followed by its components.
const props = defineProps({
  items: { type: Array, required: true },
});

const { t, locale } = useI18n();

const lines = computed(() =>
  props.items
    .filter(item => !item.parent_item_id)
    .flatMap(item => [
      item,
      ...props.items.filter(child => child.parent_item_id === item.id),
    ])
);

const money = value => formatCurrency(value, locale.value);
</script>

<template>
  <table v-if="lines.length" class="w-full">
    <thead>
      <tr
        class="text-label-small text-n-slate-11 [&>th]:px-4 [&>th]:py-2 [&>th]:font-normal [&>th]:bg-n-alpha-1 [&>th]:border-b [&>th]:border-n-weak"
      >
        <th class="text-start">{{ t('CATALOG.ORDERS.ITEM_TABLE.PRODUCT') }}</th>
        <th class="text-end">{{ t('CATALOG.ORDERS.ITEM_TABLE.PRICE') }}</th>
        <th class="text-end">{{ t('CATALOG.ORDERS.ITEM_TABLE.QUANTITY') }}</th>
        <th class="text-end">{{ t('CATALOG.ORDERS.ITEM_TABLE.TOTAL') }}</th>
      </tr>
    </thead>
    <tbody class="divide-y divide-n-weak">
      <tr v-for="line in lines" :key="line.id">
        <td class="px-4 py-2.5">
          <div
            class="flex items-center gap-3 min-w-0"
            :class="{ 'ps-8': line.parent_item_id }"
          >
            <img
              v-if="line.image_url"
              :src="line.image_url"
              alt=""
              loading="lazy"
              class="object-cover border rounded-md size-9 shrink-0 border-n-weak"
            />
            <span
              v-else
              class="grid rounded-md size-9 place-items-center shrink-0 bg-n-alpha-2 text-n-slate-10"
            >
              <span
                class="size-4"
                :class="
                  line.kind === 'service'
                    ? 'i-lucide-wrench'
                    : 'i-lucide-package'
                "
              />
            </span>
            <div class="flex flex-col min-w-0">
              <span class="truncate text-label text-n-slate-12">
                {{ line.name }}
              </span>
              <span class="truncate text-label-small text-n-slate-10">
                {{ line.sku || '-' }}
                <template v-if="line.kind !== 'product'">
                  · {{ t(`CATALOG.RULE_KINDS.${line.kind}`) }}
                </template>
              </span>
            </div>
          </div>
        </td>
        <td
          class="px-4 py-2.5 text-body-main text-n-slate-11 text-end whitespace-nowrap"
        >
          {{ money(line.unit_price) }}
        </td>
        <td
          class="px-4 py-2.5 text-body-main text-n-slate-11 text-end whitespace-nowrap"
        >
          {{ Number(line.quantity) }}
        </td>
        <td
          class="px-4 py-2.5 text-label text-n-slate-12 text-end whitespace-nowrap"
        >
          {{ money(line.total) }}
        </td>
      </tr>
    </tbody>
  </table>
  <p v-else class="!m-0 p-4 text-center text-body-main text-n-slate-11">
    {{ t('CATALOG.ORDERS.NO_ITEMS') }}
  </p>
</template>
