<script setup>
import Input from 'dashboard/components-next/input/Input.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';

defineProps({
  title: { type: String, required: true },
  kicker: { type: String, default: '' },
  description: { type: String, default: '' },
  showSearch: { type: Boolean, default: false },
  searchPlaceholder: { type: String, default: '' },
  isLoading: { type: Boolean, default: false },
  totalItems: { type: Number, default: 0 },
  itemsPerPage: { type: Number, default: 25 },
  showPagination: { type: Boolean, default: false },
});

const search = defineModel('search', { type: String, default: '' });
const currentPage = defineModel('currentPage', { type: Number, default: 1 });
</script>

<template>
  <section class="flex flex-col w-full h-full overflow-hidden bg-n-surface-1">
    <header class="sticky top-0 z-10 px-6">
      <div
        class="flex flex-col sm:flex-row sm:items-center justify-between w-full py-6 gap-4 mx-auto max-w-5xl"
      >
        <div class="flex flex-col min-w-0 gap-1">
          <span
            v-if="kicker"
            class="uppercase text-label-small tracking-wide text-n-brand"
          >
            {{ kicker }}
          </span>
          <span class="text-heading-1 truncate text-n-slate-12">
            {{ title }}
          </span>
          <span v-if="description" class="text-body-main text-n-slate-11">
            {{ description }}
          </span>
        </div>
        <div class="flex items-center flex-shrink-0 gap-3">
          <div v-if="showSearch" class="relative flex items-center">
            <Icon
              icon="i-lucide-search"
              class="absolute size-4 text-n-slate-10 start-2.5"
            />
            <Input
              v-model="search"
              type="search"
              :placeholder="searchPlaceholder"
              :custom-input-class="['h-8 !ps-8 !py-1']"
            />
          </div>
          <slot name="actions" />
        </div>
      </div>
    </header>
    <main class="flex-1 px-6 overflow-y-auto">
      <div class="w-full mx-auto max-w-5xl pb-6">
        <div v-if="isLoading" class="flex justify-center py-20">
          <Spinner />
        </div>
        <slot v-else />
      </div>
    </main>
    <!-- Dialogs stay mounted while the page loads, so header actions can open them at once. -->
    <slot name="dialogs" />
    <footer v-if="showPagination" class="sticky bottom-0">
      <PaginationFooter
        v-model:current-page="currentPage"
        current-page-info="CATALOG.PAGINATION"
        :total-items="totalItems"
        :items-per-page="itemsPerPage"
        class="max-w-[67rem]"
      />
    </footer>
  </section>
</template>
